function log = runClosedLoop(cfg)
%RUNCLOSEDLOOP Execute measured-CSI beam/RIS control against the twin.
%
% The function records:
%   - selected O-RU codebook beam index;
%   - actual O-RU complex beam-weight vector;
%   - legitimate-RIS phase indices;
%   - legitimate-RIS complex reflection coefficients;
%   - physical-link KPMs;
%   - untrusted-RIS activity and degradation;
%   - controller latency and CSI availability.
%
% The O-RU weights stored in log.oruWeights are codebook vectors:
%
%   log.oruWeights(:,frame) =
%       twin.beamWeights(:,log.beam(frame)).
%
% These are not independently optimized continuous 64-element vectors.

rng(cfg.randomSeed,"twister");

twin = createDigitalTwin(cfg);

numberOfFrames = cfg.numFrames;
numberOfORUElements = cfg.oru.numElements;
numberOfRISElements = cfg.ris.numElements;

previousBeam = uint16(ceil(cfg.oru.numBeams/2));

previousPhase = zeros( ...
    numberOfRISElements,1,"uint8");

previousKPM = [-120;-20;0;1;0;0];

sequence = uint32(0);

%% Initialize frame-level log

log = struct;

log.frame = (1:numberOfFrames).';

% O-RU commands
log.beam = zeros(numberOfFrames,1);
log.oruWeights = complex(zeros( ...
    numberOfORUElements,numberOfFrames));

% Legitimate-RIS commands
log.phaseIndex = zeros( ...
    numberOfRISElements,numberOfFrames,"uint8");

log.risCoeff = complex(zeros( ...
    numberOfRISElements,numberOfFrames));

% Link-performance metrics
log.sinrDb = nan(numberOfFrames,1);
log.rsrpDbm = nan(numberOfFrames,1);
log.cqi = nan(numberOfFrames,1);
log.bler = nan(numberOfFrames,1);
log.throughputMbps = nan(numberOfFrames,1);
log.receivedPowerW = nan(numberOfFrames,1);

% Direct-link and legitimate-RIS metrics
log.directSinrDb = nan(numberOfFrames,1);
log.sinrImprovementDb = nan(numberOfFrames,1);

% Untrusted-RIS metrics
log.attack = false(numberOfFrames,1);
log.untrustedRISActive = false(numberOfFrames,1);
log.untrustedRISCount = zeros(numberOfFrames,1);
log.untrustedRISDegradationDb = nan(numberOfFrames,1);

% Controller metrics
log.latencyMs = nan(numberOfFrames,1);
log.phaseChangeFraction = nan(numberOfFrames,1);
log.csiValid = false(numberOfFrames,1);

%% Optional RIS-control socket

if cfg.network.sendRISPackets
    risSocket = udpport("datagram","IPV4");
else
    risSocket = [];
end

%% Closed-loop simulation

for frame = 1:numberOfFrames

    loopTimer = tic;

    %% Generate the actual physical channel

    trueChannels = getTrueChannels( ...
        twin,cfg,frame);

    %% Generate measured CSI and KPM inputs

    measured = mockMeasuredInputs( ...
        trueChannels, ...
        previousKPM, ...
        cfg, ...
        frame);

    %% Joint codebook-beam and legitimate-RIS optimization

    [beamIndex,phaseIndex,risCoeff,~,diagnostics] = ...
        jointBeamRISOptimizer( ...
        measured.g, ...
        measured.h, ...
        measured.hd, ...
        measured.kpm, ...
        previousBeam, ...
        previousPhase, ...
        uint8(cfg.ris.phaseBits), ...
        cfg.controller.switchPenalty, ...
        cfg.controller.phaseChangePenalty, ...
        measured.csiValid);

    beamIndex = uint16(beamIndex);
    phaseIndex = uint8(phaseIndex(:));
    risCoeff = risCoeff(:);

    %% Validate the controller output

    if beamIndex<1 || beamIndex>cfg.oru.numBeams
        error( ...
            "oranRIS:InvalidBeamIndex", ...
            "Frame %d produced invalid beam index %d.", ...
            frame,double(beamIndex));
    end

    if numel(phaseIndex)~=numberOfRISElements
        error( ...
            "oranRIS:InvalidRISPhaseCount", ...
            ["Frame %d produced %d RIS phase indices; " ...
            "%d were expected."], ...
            frame,numel(phaseIndex),numberOfRISElements);
    end

    if numel(risCoeff)~=numberOfRISElements
        error( ...
            "oranRIS:InvalidRISCoefficientCount", ...
            ["Frame %d produced %d RIS coefficients; " ...
            "%d were expected."], ...
            frame,numel(risCoeff),numberOfRISElements);
    end

    %% Apply an authorized-RIS phase-corruption attack, if configured

    if measured.attacked && ...
            cfg.attack.type=="phase-corruption"

        numberCorrupted = max( ...
            1, ...
            round( ...
            cfg.attack.fraction* ...
            numberOfRISElements));

        corruptedElements = randperm( ...
            numberOfRISElements, ...
            numberCorrupted);

        numberOfPhaseStates = ...
            2^cfg.ris.phaseBits;

        phaseIndex(corruptedElements) = ...
            uint8(mod( ...
            double(phaseIndex(corruptedElements))+1, ...
            numberOfPhaseStates));

        phaseStep = ...
            2*pi/numberOfPhaseStates;

        risCoeff = exp( ...
            1j*phaseStep*double(phaseIndex));
    end

    %% Obtain the selected 64-element codebook weight vector

    oruWeights = twin.beamWeights( ...
        :,double(beamIndex));

    oruWeights = oruWeights(:);

    weightNorm = norm(oruWeights);

    if ~isfinite(weightNorm) || weightNorm<=0
        error( ...
            "oranRIS:InvalidORUWeights", ...
            "Frame %d produced invalid O-RU weights.", ...
            frame);
    end

    % Enforce unit-norm total-power normalization.
    oruWeights = oruWeights/weightNorm;

    %% Evaluate the physical attacked channel

    metrics = evaluateAction( ...
        trueChannels, ...
        beamIndex, ...
        risCoeff, ...
        twin, ...
        cfg);

    %% Evaluate the same command without the untrusted-RIS contribution

    %% ------------------------------------------------------------------------
    % Evaluate same action with all U-RIS effects removed
    % -------------------------------------------------------------------------

    nominalChannels = ...
        removeUntrustedRISEffects( ...
        trueChannels);

    nominalMetrics = ...
        evaluateAction( ...
        nominalChannels, ...
        beamIndex, ...
        risCoeff, ...
        twin, ...
        cfg);

    %% Evaluate the same physical channel without legitimate-RIS reflection

    zeroRISCoeff = complex(zeros( ...
        numberOfRISElements,1));

    directMetrics = evaluateAction( ...
        trueChannels, ...
        beamIndex, ...
        zeroRISCoeff, ...
        twin, ...
        cfg);

    %% Send the legitimate-RIS command, if networking is enabled

    sequence = sequence+1;

    if cfg.network.sendRISPackets

        packet = encodeRISCommand( ...
            sequence, ...
            beamIndex, ...
            phaseIndex, ...
            cfg);

        write( ...
            risSocket, ...
            packet, ...
            "uint8", ...
            cfg.network.risHost, ...
            cfg.network.risPort);
    end

    %% Calculate controller latency

    latencyMs = 1000*toc(loopTimer);

    %% Update KPM feedback for the next frame

    previousKPM = [ ...
        metrics.rsrpDbm
        metrics.sinrDb
        metrics.cqi
        metrics.bler
        metrics.throughputMbps
        latencyMs];

    %% Store O-RU and legitimate-RIS commands

    log.beam(frame) = double(beamIndex);

    log.oruWeights(:,frame) = ...
        oruWeights;

    log.phaseIndex(:,frame) = ...
        phaseIndex;

    log.risCoeff(:,frame) = ...
        risCoeff;

    %% Store physical-link metrics

    log.sinrDb(frame) = ...
        metrics.sinrDb;

    log.rsrpDbm(frame) = ...
        metrics.rsrpDbm;

    log.cqi(frame) = ...
        metrics.cqi;

    log.bler(frame) = ...
        metrics.bler;

    log.throughputMbps(frame) = ...
        metrics.throughputMbps;

    if isfield(metrics,"receivedPowerW")
        log.receivedPowerW(frame) = ...
            metrics.receivedPowerW;
    end

    %% Store legitimate-RIS performance

    log.directSinrDb(frame) = ...
        directMetrics.sinrDb;

    log.sinrImprovementDb(frame) = ...
        metrics.sinrDb-directMetrics.sinrDb;

    %% Store attack state

    untrustedActive = false;
    untrustedCount = 0;

    if isfield(trueChannels,"metadata")

        if isfield( ...
                trueChannels.metadata, ...
                "untrustedRISActive")

            untrustedActive = logical( ...
                trueChannels.metadata. ...
                untrustedRISActive);
        end

        if isfield( ...
                trueChannels.metadata, ...
                "untrustedRISActiveCount")

            untrustedCount = double( ...
                trueChannels.metadata. ...
                untrustedRISActiveCount);
        end
    end

    log.attack(frame) = ...
        logical(measured.attacked) || ...
        untrustedActive;

    log.untrustedRISActive(frame) = ...
        untrustedActive;

    log.untrustedRISCount(frame) = ...
        untrustedCount;

    log.untrustedRISDegradationDb(frame) = ...
        nominalMetrics.sinrDb- ...
        metrics.sinrDb;

    %% Store controller diagnostics

    log.latencyMs(frame) = ...
        latencyMs;

    if numel(diagnostics)>=4
        log.phaseChangeFraction(frame) = ...
            diagnostics(4);
    end

    log.csiValid(frame) = ...
        logical(measured.csiValid);

    %% Update the preceding command

    previousBeam = beamIndex;
    previousPhase = phaseIndex;
end

%% Record codebook information

log.beamAngles = twin.beamAngles;
log.beamCodebook = twin.beamWeights;

log.commandDescription = [ ...
    "beam contains the selected codebook index; " ...
    "oruWeights contains the corresponding unit-norm " ...
    "complex O-RU weight vector; phaseIndex and risCoeff " ...
    "contain the applied legitimate-RIS commands."];

%% Generate the standard summary

log.summary = summarizeValidation(log,cfg);

disp(log.summary)

%% Generate the standard validation plots

plotValidationResults(log,cfg);

end
