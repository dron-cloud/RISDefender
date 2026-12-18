function log = runReplayControlScenario( ...
    cfg,beamSequence,risPhaseIndexSequence)
%RUNREPLAYCONTROLSCENARIO Replay a complete O-RU/RIS command sequence.
%
% This function evaluates each stored S1 command on a new physical channel
% configuration. It is intended for the S2 malicious-RIS, no-defense
% scenario. It performs no beam or RIS reoptimization.
%
% Inputs
%   cfg
%       Digital-twin configuration. For S2, the untrusted RIS must be
%       enabled in cfg before this function is called.
%
%   beamSequence
%       numFrames-by-1 sequence of one-based O-RU codebook beam indices.
%
%   risPhaseIndexSequence
%       numRISElements-by-numFrames matrix of zero-based quantized
%       legitimate-RIS phase indices.
%
% Output
%   log
%       Frame-level commands, KPMs, attack state, physical degradation and
%       latency. The field contract matches runClosedLoop.

arguments
    cfg (1,1) struct
    beamSequence {mustBeNumeric,mustBeReal,mustBeFinite}
    risPhaseIndexSequence {mustBeNumeric,mustBeReal,mustBeFinite}
end

numberOfFrames = cfg.numFrames;
numberOfORUElements = cfg.oru.numElements;
numberOfRISElements = cfg.ris.numElements;
numberOfPhaseStates = 2^cfg.ris.phaseBits;
phaseStep = 2*pi/numberOfPhaseStates;

beamSequence = double(beamSequence(:));

assert(numel(beamSequence)==numberOfFrames, ...
    "oranRIS:InvalidReplayBeamLength", ...
    "beamSequence must contain exactly %d frame commands.", ...
    numberOfFrames);

assert(all(beamSequence==round(beamSequence)) && ...
    all(beamSequence>=1) && ...
    all(beamSequence<=cfg.oru.numBeams), ...
    "oranRIS:InvalidReplayBeam", ...
    "Every replayed beam must be an integer from 1 through %d.", ...
    cfg.oru.numBeams);

risPhaseIndexSequence = double(risPhaseIndexSequence);

if isequal(size(risPhaseIndexSequence), ...
        [numberOfFrames numberOfRISElements])
    risPhaseIndexSequence = risPhaseIndexSequence.';
end

assert(isequal(size(risPhaseIndexSequence), ...
    [numberOfRISElements numberOfFrames]), ...
    "oranRIS:InvalidReplayPhaseSize", ...
    ["risPhaseIndexSequence must be %d-by-%d, with RIS elements " ...
    "in rows and frames in columns."], ...
    numberOfRISElements,numberOfFrames);

assert(all(risPhaseIndexSequence(:)== ...
    round(risPhaseIndexSequence(:))) && ...
    all(risPhaseIndexSequence(:)>=0) && ...
    all(risPhaseIndexSequence(:)<numberOfPhaseStates), ...
    "oranRIS:InvalidReplayPhaseIndex", ...
    "Every RIS phase index must be an integer from 0 through %d.", ...
    numberOfPhaseStates-1);

beamSequence = uint16(beamSequence);
risPhaseIndexSequence = uint8(risPhaseIndexSequence);

rng(cfg.randomSeed,"twister");
% Build the underlying propagation plant with U-RIS actuation disabled. The
% canonical U-RIS attack is applied after the direct and authorized-RIS
% channels are combined, matching runURISMultiUserImpactValidation.
cfgClean = cfg;
cfgClean.untrustedRIS.enabled = false;
twin = createDigitalTwin(cfgClean);

log = struct;
log.frame = (1:numberOfFrames).';
log.beam = double(beamSequence);
log.oruWeights = complex(zeros( ...
    numberOfORUElements,numberOfFrames));
log.phaseIndex = risPhaseIndexSequence;
log.risCoeff = complex(zeros( ...
    numberOfRISElements,numberOfFrames));
log.rsrpDbm = nan(numberOfFrames,1);
log.sinrDb = nan(numberOfFrames,1);
log.cqi = nan(numberOfFrames,1);
log.bler = nan(numberOfFrames,1);
log.throughputMbps = nan(numberOfFrames,1);
log.receivedPowerW = nan(numberOfFrames,1);
log.directSinrDb = nan(numberOfFrames,1);
log.sinrImprovementDb = nan(numberOfFrames,1);
log.untrustedRISActive = false(numberOfFrames,1);
log.untrustedRISCount = zeros(numberOfFrames,1);
log.untrustedRISDegradationDb = nan(numberOfFrames,1);
log.attack = false(numberOfFrames,1);
log.attackMode = strings(numberOfFrames,1);
log.latencyMs = nan(numberOfFrames,1);
log.controlLatencyMs = nan(numberOfFrames,1);
log.phaseChangeFraction = zeros(numberOfFrames,1);
log.csiValid = true(numberOfFrames,1);

if cfg.network.sendRISPackets
    risSocket = udpport("datagram","IPV4");
else
    risSocket = [];
end

sequence = uint32(0);
previousPhase = risPhaseIndexSequence(:,1);

for frame = 1:numberOfFrames
    frameTimer = tic;

    nominalChannels = getTrueChannels(twin,cfgClean,frame);
    beamIndex = beamSequence(frame);
    phaseIndex = risPhaseIndexSequence(:,frame);
    risCoeff = exp(1j*phaseStep*double(phaseIndex));
    oruWeights = twin.beamWeights(:,double(beamIndex));
    oruWeights = oruWeights/norm(oruWeights);

    % Evaluate the exact S1 command without U-RIS actuation.
    nominalMetrics = evaluateAction( ...
        nominalChannels,beamIndex,risCoeff,twin,cfgClean);

    % Construct the aggregate legitimate channel h_d+h_L first. This is the
    % channel attacked in the multi-user investigation and is therefore the
    % target used by all four canonical attack modes here.
    cascaded = nominalChannels.h .* nominalChannels.g(:,double(beamIndex));
    physicalAuthorizedCoeff = cfg.ris.amplitudeEfficiency .* risCoeff(:);
    authorizedRISChannel = sum(cascaded .* physicalAuthorizedCoeff);
    legitimateChannel = nominalChannels.hd(double(beamIndex)) + ...
        authorizedRISChannel;

    [surfaceAmplitude,propagationPhase,activeSurfaceMask] = ...
        computeURISPathTerms( ...
            cfg,twin,frame,oruWeights,nominalChannels.uePosition);

    attackChannel = complex(0);
    activeCount = nnz(activeSurfaceMask);
    attackMode = "none";
    if cfg.untrustedRIS.enabled && activeCount>0
        activeModes = lower(string(cfg.untrustedRIS.mode(activeSurfaceMask)));
        assert(numel(unique(activeModes))==1, ...
            "oranRIS:MixedAttackModesNotSupported", ...
            "All active U-RISs must use the same RQ2 attack mode.");
        attackMode = activeModes(1);

        phaseBits = 2;
        if isfield(cfg.untrustedRIS,"phaseBits")
            phaseBits = double(cfg.untrustedRIS.phaseBits);
        end
        numberOfRandomCandidates = 16;
        if isfield(cfg.untrustedRIS,"randomSearchCandidates")
            numberOfRandomCandidates = ...
                double(cfg.untrustedRIS.randomSearchCandidates);
        end

        randomStateIndex = [];
        if attackMode=="random-search"
            firstCommonAttackFrame = max(cfg.untrustedRIS.startFrame);
            attackOrdinal = frame-firstCommonAttackFrame+1;
            randomStateIndex = buildURISRandomSearchStateMatrix( ...
                cfg.randomSeed,attackOrdinal,activeCount,phaseBits, ...
                numberOfRandomCandidates);
        end

        attackChannel = computeCanonicalURISAttackChannel( ...
            legitimateChannel, ...
            surfaceAmplitude(activeSurfaceMask), ...
            propagationPhase(activeSurfaceMask), ...
            attackMode, ...
            'PhaseBits',phaseBits, ...
            'RandomSearchCandidates',numberOfRandomCandidates, ...
            'RandomStateIndex',randomStateIndex);
    end

    % Add the canonical reflected signal to the selected beam only. Because
    % attackChannel was computed against h_d+h_L, evaluateAction now produces
    % exactly h_d+h_L+h_M for the replayed command.
    attackedChannels = nominalChannels;
    attackedChannels.hd(double(beamIndex)) = ...
        attackedChannels.hd(double(beamIndex)) + attackChannel;
    if ~isfield(attackedChannels,"metadata") || isempty(attackedChannels.metadata)
        attackedChannels.metadata = struct();
    end
    attackedChannels.metadata.untrustedRISActive = activeCount>0;
    attackedChannels.metadata.untrustedRISActiveCount = activeCount;
    attackedChannels.metadata.canonicalAttackMode = attackMode;

    metrics = evaluateAction( ...
        attackedChannels,beamIndex,risCoeff,twin,cfgClean);

    physicalDegradationDb = ...
        nominalMetrics.sinrDb - metrics.sinrDb;

    % Direct-only diagnostic. Main S2 metrics above always include the same
    % authorized-RIS command as S1.
    zeroRISCoeff = complex(zeros(numberOfRISElements,1));
    directMetrics = evaluateAction( ...
        attackedChannels,beamIndex,zeroRISCoeff,twin,cfgClean);

    sequence = sequence+1;
    if cfg.network.sendRISPackets
        packet = encodeRISCommand( ...
            sequence,beamIndex,phaseIndex,cfg);
        write(risSocket,packet,"uint8", ...
            cfg.network.risHost,cfg.network.risPort);
    end

    log.oruWeights(:,frame) = oruWeights;
    log.risCoeff(:,frame) = risCoeff;
    log.rsrpDbm(frame) = metrics.rsrpDbm;
    log.sinrDb(frame) = metrics.sinrDb;
    log.cqi(frame) = metrics.cqi;
    log.bler(frame) = metrics.bler;
    log.throughputMbps(frame) = metrics.throughputMbps;

    if isfield(metrics,"receivedPowerW")
        log.receivedPowerW(frame) = metrics.receivedPowerW;
    end

    log.directSinrDb(frame) = directMetrics.sinrDb;
    log.sinrImprovementDb(frame) = ...
        metrics.sinrDb-directMetrics.sinrDb;
    log.untrustedRISDegradationDb(frame) = ...
        physicalDegradationDb;

    if isfield(attackedChannels,"metadata")
        if isfield(attackedChannels.metadata,"untrustedRISActive")
            log.untrustedRISActive(frame) = logical( ...
                attackedChannels.metadata.untrustedRISActive);
        end
        if isfield(attackedChannels.metadata,"untrustedRISActiveCount")
            log.untrustedRISCount(frame) = double( ...
                attackedChannels.metadata.untrustedRISActiveCount);
        end
    end

    log.attack(frame) = log.untrustedRISActive(frame);
    log.attackMode(frame) = attackMode;

    if frame==1
        log.phaseChangeFraction(frame) = 0;
    else
        log.phaseChangeFraction(frame) = mean( ...
            phaseIndex~=previousPhase);
    end

    previousPhase = phaseIndex;
    latencyMs = 1000*toc(frameTimer);
    log.latencyMs(frame) = latencyMs;
    log.controlLatencyMs(frame) = latencyMs;
end

log.referenceBeamSequence = beamSequence;
log.referenceRISPhaseIndexSequence = risPhaseIndexSequence;
log.beamCodebook = twin.beamWeights;
log.replayMode = true;
log.optimizationEnabled = false;

log.summary = table( ...
    mean(log.rsrpDbm,"omitnan"), ...
    mean(log.sinrDb,"omitnan"), ...
    finitePercentile(log.sinrDb,5), ...
    mean(log.cqi,"omitnan"), ...
    mean(log.bler,"omitnan"), ...
    mean(log.throughputMbps,"omitnan"), ...
    mean(log.sinrImprovementDb,"omitnan"), ...
    mean(log.untrustedRISDegradationDb( ...
    log.untrustedRISActive),"omitnan"), ...
    100*mean(log.untrustedRISActive), ...
    VariableNames={ ...
    'MeanRSRPDbm', ...
    'MeanSINRDb', ...
    'FifthPercentileSINRDb', ...
    'MeanCQI', ...
    'MeanBLER', ...
    'MeanThroughputMbps', ...
    'MeanLegitimateRISGainDb', ...
    'MeanActiveMaliciousRISDegradationDb', ...
    'MaliciousRISActivePercent'});

disp(log.summary)
end

function value = finitePercentile(x,percentile)
x = double(x(:));
x = x(isfinite(x));
if isempty(x)
    value = NaN;
else
    value = prctile(x,percentile);
end
end
