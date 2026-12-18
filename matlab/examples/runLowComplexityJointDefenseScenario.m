function log = runLowComplexityJointDefenseScenario(cfg)
%RUNLOWCOMPLEXITYJOINTDEFENSESCENARIO S7 low-complexity robust joint defense.
% Uses a bounded alternating update: closed-form quantized RIS alignment and
% one regularized O-RU linear solve per iteration. No codebook enumeration,
% no combinatorial RIS search, and no repair loops.
defenseMode = "lcjoint";
%RUNRISDEFENSESCENARIOCORE S7 low-complexity malicious-RIS defense runner.
%
% This implementation is matched to the uploaded project APIs:
%   createDigitalTwin(cfg)
%   buildAnalyticElementDomainChannels(twin,cfg,frameIndex)
%   evaluateWeightedAction(channels,oruWeights,risCoeff,twin,cfg)
%   robustJointORURISController(...)
%   calculateMaliciousRISAmplitudeBounds(cfg,uePosition)
%
% defenseMode:
%   "point"  - S4 point-null continuous O-RU weights
%   "sector" - S5 robust sector-null continuous O-RU weights
%   "joint"  - S6 existing robust joint O-RU/RIS controller
%   "oracle" - S7 same robust joint controller with exact malicious angles
%              and zero angular uncertainty.
%
% For S4-S6, when no external localization estimate is configured, the
% simulator creates a reproducible noisy angular estimate from the hidden
% digital-twin geometry. S7 alone uses exact malicious-RIS directions.
%
% IMPORTANT:
% evaluateWeightedAction() applies cfg.ris.amplitudeEfficiency internally.
% Therefore log.risCoeff contains UNIT-MAGNITUDE commanded RIS coefficients.

arguments
    cfg (1,1) struct
    defenseMode (1,1) string
end

defenseMode = lower(defenseMode);
validModes = ["lcjoint"];
assert(any(defenseMode==validModes), ...
    "oranRIS:UnknownDefenseMode", ...
    "Unknown defense mode: %s",defenseMode);

assert(isfield(cfg,"channel") && isfield(cfg.channel,"backend"), ...
    "oranRIS:MissingChannelBackend", ...
    "cfg.channel.backend is required.");
assert(lower(string(cfg.channel.backend))=="analytic", ...
    "oranRIS:DefenseRequiresAnalyticBackend", ...
    ["S4-S7 require cfg.channel.backend=""analytic"" because arbitrary " ...
     "continuous O-RU weights need element-domain physical channels."]);

numberOfFrames = cfg.numFrames;
numberOfORUElements = cfg.oru.numElements;
numberOfRISElements = cfg.ris.numElements;
numberOfRISPhaseStates = 2^double(cfg.ris.phaseBits);
risPhaseStep = 2*pi/numberOfRISPhaseStates;

rng(cfg.randomSeed,"twister");
twin = createDigitalTwin(cfg);

% Fixed localization estimates for S4-S6. The estimation error is drawn
% once per surface, not independently every frame.
[trueMaliciousAngles,estimatedMaliciousAngles,localizationSource] = ...
    prepareMaliciousAngles(cfg,twin,defenseMode);

log = initializeLog(cfg,defenseMode,localizationSource);

previousWeights = twin.beamWeights(:,ceil(cfg.oru.numBeams/2));
previousWeights = previousWeights/norm(previousWeights,2);
previousPhaseIndex = zeros(numberOfRISElements,1,"uint8");
previousCommand = struct;

for frame = 1:numberOfFrames
    frameTimer = tic;

    % Clean element-domain channel. This deliberately excludes malicious
    % RIS paths; the attacked element-domain channel is constructed below
    % for the selected arbitrary O-RU weight vector.
    cleanChannels = buildAnalyticElementDomainChannels(twin,cfg,frame);

    [activeSurfaceMask,activeSurfaceCount] = ...
        getActiveMaliciousSurfaceMask(cfg,frame);

    if defenseMode=="oracle"
        controllerAngles = trueMaliciousAngles(:,activeSurfaceMask);
    else
        controllerAngles = estimatedMaliciousAngles(:,activeSurfaceMask);
    end

    activeAmplitudeBounds = zeros(1,0);
    if any(activeSurfaceMask)
        allAmplitudeBounds = calculateMaliciousRISAmplitudeBounds( ...
            cfg,double(cleanChannels.uePosition(:)));
        activeAmplitudeBounds = allAmplitudeBounds(activeSurfaceMask);
    end

    switch defenseMode
        case "point"
            [oruWeights,phaseIndex,diagnostics] = ...
                solveProjectedDefense( ...
                    cleanChannels,twin,cfg,controllerAngles, ...
                    previousWeights,previousPhaseIndex,false);

        case "sector"
            [oruWeights,phaseIndex,diagnostics] = ...
                solveProjectedDefense( ...
                    cleanChannels,twin,cfg,controllerAngles, ...
                    previousWeights,previousPhaseIndex,true);

        case "lcjoint"
            [oruWeights,phaseIndex,diagnostics] = ...
                solveLowComplexityJointDefense( ...
                    cleanChannels,twin,cfg,controllerAngles, ...
                    activeAmplitudeBounds,previousWeights,previousPhaseIndex);
    end

    assert(numel(oruWeights)==numberOfORUElements, ...
        "oranRIS:InvalidDefenseWeightCount", ...
        "Defense produced %d O-RU weights; %d are required.", ...
        numel(oruWeights),numberOfORUElements);
    assert(numel(phaseIndex)==numberOfRISElements, ...
        "oranRIS:InvalidDefenseRISPhaseCount", ...
        "Defense produced %d RIS phase indices; %d are required.", ...
        numel(phaseIndex),numberOfRISElements);

    oruWeights = oruWeights/norm(oruWeights,2);
    phaseIndex = uint8(mod(double(phaseIndex),numberOfRISPhaseStates));

    % Unit-magnitude command. evaluateWeightedAction applies the physical
    % legitimate-RIS amplitude efficiency exactly once.
    risCoeff = exp(1j*risPhaseStep*double(phaseIndex));

    % Build an element-domain attacked channel whose response for the
    % selected arbitrary weight vector matches the malicious-RIS physical
    % model used by applyUntrustedRIS for codebook beams.
    attackedChannels = addMaliciousRISElementContribution( ...
        cleanChannels,oruWeights,twin,cfg,frame,activeSurfaceMask);

    metrics = evaluateWeightedAction( ...
        attackedChannels,oruWeights,risCoeff,twin,cfg);

    nominalMetrics = evaluateWeightedAction( ...
        cleanChannels,oruWeights,risCoeff,twin,cfg);

    zeroRISCoeff = complex(zeros(numberOfRISElements,1));
    directMetrics = evaluateWeightedAction( ...
        attackedChannels,oruWeights,zeroRISCoeff,twin,cfg);

    nearestBeam = findNearestCodebookBeam(oruWeights,twin);

    log.beam(frame) = double(nearestBeam);
    log.oruWeights(:,frame) = oruWeights;
    log.phaseIndex(:,frame) = phaseIndex;
    log.risCoeff(:,frame) = risCoeff;
    log.rsrpDbm(frame) = metrics.rsrpDbm;
    log.sinrDb(frame) = metrics.sinrDb;
    log.cqi(frame) = metrics.cqi;
    log.bler(frame) = metrics.bler;
    log.throughputMbps(frame) = metrics.throughputMbps;
    log.receivedPowerW(frame) = metrics.receivedPowerW;
    log.directSinrDb(frame) = directMetrics.sinrDb;
    log.sinrImprovementDb(frame) = metrics.sinrDb-directMetrics.sinrDb;
    log.untrustedRISActive(frame) = any(activeSurfaceMask);
    log.untrustedRISCount(frame) = activeSurfaceCount;
    log.untrustedRISDegradationDb(frame) = ...
        nominalMetrics.sinrDb-metrics.sinrDb;
    log.attack(frame) = any(activeSurfaceMask);
    log.csiValid(frame) = true;

    if frame==1
        log.phaseChangeFraction(frame) = 0;
    else
        log.phaseChangeFraction(frame) = mean( ...
            phaseIndex~=previousPhaseIndex);
    end

    log.optimizerFeasible(frame) = diagnostics.feasible;
    log.optimizerIterations(frame) = diagnostics.iterations;
    log.usefulGainDb(frame) = diagnostics.usefulGainDb;
    % Store one worst-case scalar per frame. Joint optimization may return
    % one malicious-gain value per surface and/or uncertainty sample.
    maximumMaliciousGainDb = scalarWorstCaseGainDb( ...
        diagnostics.maximumMaliciousGainDb);
    log.maximumMaliciousGainDb(frame) = maximumMaliciousGainDb;
    log.nullDepthDb(frame) = -maximumMaliciousGainDb;
    log.latencyMs(frame) = 1000*toc(frameTimer);
    log.controlLatencyMs(frame) = log.latencyMs(frame);

    previousWeights = oruWeights;
    previousPhaseIndex = phaseIndex;
    previousCommand = struct( ...
        "beamIndex",uint16(nearestBeam), ...
        "oruWeights",oruWeights, ...
        "risPhaseIndex",phaseIndex, ...
        "phaseIndex",phaseIndex, ...
        "risCoeff",risCoeff);
end

weightNorms = vecnorm(log.oruWeights,2,1);
assert(all(abs(weightNorms-1)<1e-8), ...
    "oranRIS:NonUnitDefenseWeights", ...
    "Defense scenario contains non-unit-norm O-RU weights.");

log.summary = table( ...
    mean(log.rsrpDbm,"omitnan"), ...
    mean(log.sinrDb,"omitnan"), ...
    finitePercentile(log.sinrDb,5), ...
    mean(log.cqi,"omitnan"), ...
    mean(log.bler,"omitnan"), ...
    mean(log.throughputMbps,"omitnan"), ...
    mean(log.untrustedRISDegradationDb(log.untrustedRISActive),"omitnan"), ...
    mean(log.optimizerFeasible), ...
    finitePercentile(log.latencyMs,95), ...
    VariableNames={ ...
        'MeanRSRPDbm', ...
        'MeanSINRDb', ...
        'FifthPercentileSINRDb', ...
        'MeanCQI', ...
        'MeanBLER', ...
        'MeanThroughputMbps', ...
        'MeanActiveMaliciousRISDegradationDb', ...
        'FeasibilityRate', ...
        'LatencyP95Ms'});

disp(log.summary)
end


function log = initializeLog(cfg,defenseMode,localizationSource)

numberOfFrames = cfg.numFrames;
numberOfORUElements = cfg.oru.numElements;
numberOfRISElements = cfg.ris.numElements;

log = struct;
log.frame = (1:numberOfFrames).';
log.beam = zeros(numberOfFrames,1);
log.oruWeights = complex(zeros(numberOfORUElements,numberOfFrames));
log.phaseIndex = zeros(numberOfRISElements,numberOfFrames,"uint8");
log.risCoeff = complex(zeros(numberOfRISElements,numberOfFrames));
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
log.latencyMs = nan(numberOfFrames,1);
log.controlLatencyMs = nan(numberOfFrames,1);
log.phaseChangeFraction = zeros(numberOfFrames,1);
log.csiValid = true(numberOfFrames,1);
log.optimizerFeasible = false(numberOfFrames,1);
log.optimizerIterations = zeros(numberOfFrames,1);
log.usefulGainDb = nan(numberOfFrames,1);
log.maximumMaliciousGainDb = nan(numberOfFrames,1);
log.nullDepthDb = nan(numberOfFrames,1);
log.defenseMode = defenseMode;
log.localizationSource = localizationSource;
end


function [trueAngles,estimatedAngles,source] = ...
    prepareMaliciousAngles(cfg,twin,defenseMode)

if ~isfield(cfg,"untrustedRIS") || ...
        isempty(cfg.untrustedRIS.positions)
    trueAngles = zeros(2,0);
    estimatedAngles = zeros(2,0);
    source = "none";
    return
end

numberOfSurfaces = size(cfg.untrustedRIS.positions,2);
trueAngles = zeros(2,numberOfSurfaces);
for surfaceIndex = 1:numberOfSurfaces
    [~,trueAngles(:,surfaceIndex)] = rangeangle( ...
        cfg.untrustedRIS.positions(:,surfaceIndex),cfg.position.oru);
end

if defenseMode=="oracle"
    estimatedAngles = trueAngles;
    source = "digital-twin-oracle";
    return
end

% Prefer the project's explicit localization interface.
records = buildMaliciousRISLocalization(cfg);
if numel(records)==numberOfSurfaces
    estimatedAngles = zeros(2,numberOfSurfaces);
    for surfaceIndex = 1:numberOfSurfaces
        estimatedAngles(:,surfaceIndex) = ...
            double(records(surfaceIndex).direction_estimate_deg(:));
    end
    source = string(records(1).source);
    return
end

% The default study disables controller access to true geometry and does
% not provide Thrust-2 estimates. To make S4-S6 executable without giving
% them oracle information, create one reproducible localization error per
% surface. This is simulation-only synthetic localization input.
uncertaintyDeg = double(cfg.cdrl.localizationUncertaintyDeg);
localizationStream = RandStream("mt19937ar", ...
    "Seed",double(cfg.randomSeed)+104729);
angleError = uncertaintyDeg*randn( ...
    localizationStream,2,numberOfSurfaces);
estimatedAngles = trueAngles+angleError;
estimatedAngles(1,:) = max(-180,min(180,estimatedAngles(1,:)));
estimatedAngles(2,:) = max(-90,min(90,estimatedAngles(2,:)));
source = "synthetic-noisy-localization";

% twin is intentionally accepted to keep this helper aligned with the
% scenario setup and available for future estimator extensions.
if isempty(twin.beamWeights) %#ok<UNRCH>
    source = source;
end
end


function [activeMask,activeCount] = ...
    getActiveMaliciousSurfaceMask(cfg,frameIndex)

if ~isfield(cfg,"untrustedRIS") || ...
        ~cfg.untrustedRIS.enabled || ...
        isempty(cfg.untrustedRIS.positions)
    activeMask = false(1,0);
    activeCount = 0;
    return
end

numberOfSurfaces = size(cfg.untrustedRIS.positions,2);
activeMask = false(1,numberOfSurfaces);
for surfaceIndex = 1:numberOfSurfaces
    activeMask(surfaceIndex) = ...
        frameIndex>=cfg.untrustedRIS.startFrame(surfaceIndex) && ...
        frameIndex<=cfg.untrustedRIS.stopFrame(surfaceIndex);
end
activeCount = sum(activeMask);
end


function [weights,phaseIndex,diagnostics] = solveProjectedDefense( ...
    channels,twin,cfg,maliciousAngles,previousWeights, ...
    previousPhaseIndex,useSector)
%SOLVEPROJECTEDDEFENSE S4/S5 alternating O-RU projection + RIS phases.

numberOfORUElements = cfg.oru.numElements;
numberOfRISElements = cfg.ris.numElements;
numberOfPhaseStates = 2^double(cfg.ris.phaseBits);
phaseStep = 2*pi/numberOfPhaseStates;

weights = complex(double(previousWeights(:)));
if numel(weights)~=numberOfORUElements || norm(weights,2)<=eps
    weights = twin.beamWeights(:,ceil(cfg.oru.numBeams/2));
end
weights = weights/norm(weights,2);
phaseIndex = uint8(previousPhaseIndex(:));
if numel(phaseIndex)~=numberOfRISElements
    phaseIndex = zeros(numberOfRISElements,1,"uint8");
end

nullMatrix = buildNullSteeringMatrix( ...
    twin,cfg,maliciousAngles,useSector);

maximumIterations = 4;
for iteration = 1:maximumIterations
    phaseIndex = optimizeQuantizedRISForWeights( ...
        channels,weights,cfg);
    risCoeff = exp(1j*phaseStep*double(phaseIndex));

    compositeChannel = formCompositeLegitimateChannel( ...
        channels,risCoeff,cfg);

    if isempty(nullMatrix)
        candidateWeights = compositeChannel;
    else
        regularization = 1e-6*eye(size(nullMatrix,2));
        projector = eye(numberOfORUElements)-nullMatrix* ...
            ((nullMatrix'*nullMatrix+regularization)\nullMatrix');
        candidateWeights = projector*compositeChannel;
    end

    if norm(candidateWeights,2)<=1e-12
        candidateWeights = compositeChannel;
    end
    if norm(candidateWeights,2)<=1e-12
        candidateWeights = previousWeights;
    end
    candidateWeights = candidateWeights/norm(candidateWeights,2);

    if norm(candidateWeights-weights,2)<1e-5
        weights = candidateWeights;
        break
    end
    weights = candidateWeights;
end

phaseIndex = optimizeQuantizedRISForWeights(channels,weights,cfg);
risCoeff = exp(1j*phaseStep*double(phaseIndex));
compositeChannel = formCompositeLegitimateChannel(channels,risCoeff,cfg);
usefulGainLinear = abs(weights'*compositeChannel)^2;

if isempty(nullMatrix)
    maximumMaliciousGainDb = -Inf;
else
    gains = abs(weights'*nullMatrix).^2;
    maximumMaliciousGainDb = 10*log10(max(max(gains),realmin("double")));
end

diagnostics = struct;
diagnostics.feasible = isfinite(usefulGainLinear) && usefulGainLinear>0;
diagnostics.iterations = iteration;
diagnostics.usefulGainDb = 10*log10(max(usefulGainLinear,realmin("double")));
diagnostics.maximumMaliciousGainDb = maximumMaliciousGainDb;
end


function [weights,phaseIndex,diagnostics] = ...
    solveLowComplexityJointDefense( ...
        channels,twin,cfg,maliciousAngles,amplitudeBounds, ...
        previousWeights,previousPhaseIndex)
% Bounded robust alternating optimization for S7.

NO = cfg.oru.numElements;
NR = cfg.ris.numElements;
numberOfPhaseStates = 2^double(cfg.ris.phaseBits);
phaseStep = 2*pi/numberOfPhaseStates;

weights = complex(double(previousWeights(:)));
if numel(weights)~=NO || norm(weights,2)<=1e-12
    weights = twin.beamWeights(:,ceil(cfg.oru.numBeams/2));
end
weights = weights/norm(weights,2);
phaseIndex = uint8(previousPhaseIndex(:));
if numel(phaseIndex)~=NR
    phaseIndex = zeros(NR,1,"uint8");
end

% Small sector basis around each estimated malicious direction.
nullMatrix = buildNullSteeringMatrix(twin,cfg,maliciousAngles,true);

if isempty(nullMatrix)
    RM = zeros(NO,NO);
else
    % Weight each surface by its physical amplitude bound when available.
    columnsPerSurface = 9;
    columnWeights = ones(1,size(nullMatrix,2));
    if ~isempty(amplitudeBounds) && numel(amplitudeBounds)==size(maliciousAngles,2)
        for m = 1:numel(amplitudeBounds)
            firstColumn = (m-1)*columnsPerSurface+1;
            lastColumn = min(m*columnsPerSurface,size(nullMatrix,2));
            columnWeights(firstColumn:lastColumn) = ...
                max(double(amplitudeBounds(m)),realmin("double"));
        end
        columnWeights = columnWeights/max(columnWeights);
    end
    weightedNullMatrix = nullMatrix.*columnWeights;
    RM = weightedNullMatrix*weightedNullMatrix';
    RM = RM/max(real(trace(RM)),realmin("double"));
end

% Fixed bounded complexity. Lambda is derived from the configured robust
% malicious-gain target. More negative targets produce stronger suppression.
targetGainDb = min(0,max(-80,double(cfg.cdrl.maxMaliciousGainDb)));
suppressionStrength = min(1,max(0,-targetGainDb/40));
lambdaM = 10^(2*suppressionStrength)-1;
maximumIterations = 4;

for iteration = 1:maximumIterations
    phaseIndex = optimizeQuantizedRISForWeights(channels,weights,cfg);
    risCoeff = exp(1j*phaseStep*double(phaseIndex));
    hEff = formCompositeLegitimateChannel(channels,risCoeff,cfg);

    if isempty(nullMatrix) || lambdaM<=0
        candidate = hEff;
    else
        candidate = (eye(NO)+lambdaM*RM)\hEff;
    end

    if norm(candidate,2)<=1e-12 || any(~isfinite(candidate))
        candidate = weights;
    end
    candidate = candidate/norm(candidate,2);

    if norm(candidate-weights,2)<1e-5
        weights = candidate;
        break
    end
    weights = candidate;
end

phaseIndex = optimizeQuantizedRISForWeights(channels,weights,cfg);
risCoeff = exp(1j*phaseStep*double(phaseIndex));
hEff = formCompositeLegitimateChannel(channels,risCoeff,cfg);
usefulGainLinear = abs(weights'*hEff)^2;

if isempty(nullMatrix)
    maximumMaliciousGainDb = -Inf;
else
    gains = abs(weights'*nullMatrix).^2;
    maximumMaliciousGainDb = 10*log10(max(max(gains),realmin("double")));
end

diagnostics = struct;
diagnostics.feasible = isfinite(usefulGainLinear) && usefulGainLinear>0;
diagnostics.iterations = iteration;
diagnostics.usefulGainDb = 10*log10(max(usefulGainLinear,realmin("double")));
diagnostics.maximumMaliciousGainDb = maximumMaliciousGainDb;
diagnostics.lambdaM = lambdaM;
end


function nullMatrix = buildNullSteeringMatrix( ...
    twin,cfg,maliciousAngles,useSector)

nullMatrix = complex(zeros(cfg.oru.numElements,0));
if isempty(maliciousAngles)
    return
end

if useSector
    uncertaintyDeg = double(cfg.cdrl.localizationUncertaintyDeg);
    offsets = [-uncertaintyDeg 0 uncertaintyDeg];
else
    offsets = 0;
end

for surfaceIndex = 1:size(maliciousAngles,2)
    center = maliciousAngles(:,surfaceIndex);
    for azimuthOffset = offsets
        for elevationOffset = offsets
            angle = center+[azimuthOffset;elevationOffset];
            angle(1) = max(-180,min(180,angle(1)));
            angle(2) = max(-90,min(90,angle(2)));
            steering = twin.oruSteering(cfg.fc,angle);
            steering = complex(double(steering(:)));
            steering = steering/norm(steering,2);
            nullMatrix(:,end+1) = steering; %#ok<AGROW>
        end
    end
end
end


function phaseIndex = optimizeQuantizedRISForWeights(channels,weights,cfg)
%OPTIMIZEQUANTIZEDRISFORWEIGHTS Closed-form phase alignment + quantization.

numberOfPhaseStates = 2^double(cfg.ris.phaseBits);
phaseStep = 2*pi/numberOfPhaseStates;

directChannel = weights'*channels.oruToUEElementChannel;
incidentField = (weights'*channels.oruToRISElementChannels).';
perElementChannel = channels.h(:).*incidentField;

if abs(directChannel)>realmin("double")
    referencePhase = angle(directChannel);
elseif any(abs(perElementChannel)>realmin("double"))
    [~,strongestIndex] = max(abs(perElementChannel));
    referencePhase = angle(perElementChannel(strongestIndex));
else
    referencePhase = 0;
end

desiredPhase = referencePhase-angle(perElementChannel);
phaseIndex = uint8(mod(round(desiredPhase/phaseStep),numberOfPhaseStates));
end


function compositeChannel = ...
    formCompositeLegitimateChannel(channels,risCoeff,cfg)
%FORMCOMPOSITELEGITIMATECHANNEL q such that w^H q is clean direct+RIS.

numberOfRISElements = cfg.ris.numElements;
efficiency = expandEfficiency( ...
    cfg.ris.amplitudeEfficiency,numberOfRISElements);
physicalCoeff = efficiency.*risCoeff(:);

% RIS scalar for arbitrary w:
% sum_n h_n Gamma_n (w^H G(:,n))
% = w^H [sum_n G(:,n) conj?]
% Because w^H G(:,n) is used directly, q_RIS = G*(h.*Gamma).
risEquivalentChannel = channels.oruToRISElementChannels * ...
    (channels.h(:).*physicalCoeff);
compositeChannel = channels.oruToUEElementChannel(:)+risEquivalentChannel;
compositeChannel = complex(double(compositeChannel(:)));
end


function attackedChannels = addMaliciousRISElementContribution( ...
    cleanChannels,weights,twin,cfg,frameIndex,activeSurfaceMask)
%ADDMALICIOUSRISELEMENTCONTRIBUTION Match applyUntrustedRIS for arbitrary w.
%
% applyUntrustedRIS works in codebook-beam domain. For an arbitrary unit
% weight vector, this helper computes the same two-hop amplitude, steering
% response, orientation factor and attack phase, then creates an equivalent
% element-domain contribution q_M satisfying w^H q_M = h_M(w).

attackedChannels = cleanChannels;
attackedChannels.metadata.untrustedRISActive = any(activeSurfaceMask);
attackedChannels.metadata.untrustedRISActiveCount = sum(activeSurfaceMask);
attackedChannels.untrustedRISElementChannel = ...
    complex(zeros(cfg.oru.numElements,1));

if ~any(activeSurfaceMask)
    return
end

uePosition = double(cleanChannels.uePosition(:));
cleanDirectScalar = weights'*cleanChannels.oruToUEElementChannel(:);
numberOfSurfaces = size(cfg.untrustedRIS.positions,2);

for surfaceIndex = 1:numberOfSurfaces
    if ~activeSurfaceMask(surfaceIndex)
        continue
    end

    risPosition = double(cfg.untrustedRIS.positions(:,surfaceIndex));
    [distanceORURIS,angleORUToRIS] = ...
        rangeangle(risPosition,cfg.position.oru);
    [distanceRISUE,~] = rangeangle(uePosition,risPosition);

    directionToORU = unitVector(cfg.position.oru-risPosition);
    directionToUE = unitVector(uePosition-risPosition);
    normal = surfaceNormal(cfg.untrustedRIS.orientationsDeg(:,surfaceIndex));
    orientationGain = sqrt(abs(dot(normal,directionToORU))* ...
        abs(dot(normal,directionToUE)));

    pathAmplitude = cfg.untrustedRIS.numElements(surfaceIndex)* ...
        cfg.untrustedRIS.amplitudeEfficiency(surfaceIndex)* ...
        cfg.untrustedRIS.reflectionGainLinear(surfaceIndex)* ...
        orientationGain*db2mag(-fspl(distanceORURIS,cfg.lambda))* ...
        db2mag(-fspl(distanceRISUE,cfg.lambda));

    steering = twin.oruSteering(cfg.fc,angleORUToRIS);
    steering = complex(double(steering(:)));
    steering = steering/norm(steering,2);
    beamResponse = abs(weights'*steering);

    propagationPhase = ...
        -2*pi*(distanceORURIS+distanceRISUE)/cfg.lambda;
    mode = lower(string(cfg.untrustedRIS.mode(surfaceIndex)));

    switch mode
        case "destructive"
            if abs(cleanDirectScalar)>0
                attackPhase = angle(cleanDirectScalar)+pi;
            else
                attackPhase = propagationPhase;
            end
        case "random"
            attackPhase = deterministicRandomPhase( ...
                frameIndex,surfaceIndex,findNearestCodebookBeam(weights,twin));
        case "coherent"
            attackPhase = angle(cleanDirectScalar);
        case "passive"
            attackPhase = propagationPhase;
        otherwise
            error("oranRIS:UnknownUntrustedRISMode", ...
                "Unknown untrusted RIS mode: %s",mode);
    end

    maliciousScalar = pathAmplitude*beamResponse*exp(1j*attackPhase);

    % Since ||w||_2=1, w^H*(w*maliciousScalar)=maliciousScalar.
    attackedChannels.untrustedRISElementChannel = ...
        attackedChannels.untrustedRISElementChannel+weights*maliciousScalar;
end

attackedChannels.oruToUEElementChannel = ...
    cleanChannels.oruToUEElementChannel(:)+ ...
    attackedChannels.untrustedRISElementChannel;
end


function diagnostics = diagnosticsFromJointDecision(decision)

diagnostics = struct;
if isfield(decision,"currentFrameFeasible")
    diagnostics.feasible = logical(decision.currentFrameFeasible);
elseif isfield(decision,"feasible")
    diagnostics.feasible = logical(decision.feasible);
else
    diagnostics.feasible = true;
end

if isfield(decision,"iterations")
    diagnostics.iterations = double(decision.iterations);
else
    diagnostics.iterations = 0;
end

if isfield(decision,"cleanEffectiveChannel")
    diagnostics.usefulGainDb = 20*log10(max( ...
        abs(decision.cleanEffectiveChannel),realmin("double")));
elseif isfield(decision,"robustReceivedPowerW")
    diagnostics.usefulGainDb = 10*log10(max( ...
        double(decision.robustReceivedPowerW),realmin("double")));
else
    diagnostics.usefulGainDb = NaN;
end

if isfield(decision,"maximumMaliciousGainDb")
    diagnostics.maximumMaliciousGainDb = ...
        scalarWorstCaseGainDb(decision.maximumMaliciousGainDb);
else
    diagnostics.maximumMaliciousGainDb = NaN;
end
end


function value = scalarWorstCaseGainDb(inputValue)
%SCALARWORSTCASEGAINDB Return one worst-case finite gain in dB.
% The joint controller can report a vector/matrix containing one value per
% malicious surface and/or uncertainty sample. The study log stores one
% scalar per frame, so use the largest finite value.

values = double(inputValue(:));
values = values(isfinite(values));

if isempty(values)
    value = NaN;
else
    value = max(values);
end
end


function beamIndex = findNearestCodebookBeam(weights,twin)
weights = weights/norm(weights,2);
correlation = abs(twin.beamWeights'*weights);
[~,beamIndex] = max(correlation);
beamIndex = uint16(beamIndex);
end


function efficiency = expandEfficiency(value,count)
efficiency = double(value(:));
if isscalar(efficiency)
    efficiency = repmat(efficiency,count,1);
elseif numel(efficiency)~=count
    error("oranRIS:InvalidRISEfficiency", ...
        "RIS amplitudeEfficiency must be scalar or contain %d values.",count);
end
end


function vector = unitVector(vector)
vector = double(vector(:));
normValue = norm(vector,2);
if normValue<=realmin("double")
    error("oranRIS:CoincidentUntrustedRIS", ...
        "An untrusted RIS cannot coincide with the O-RU or UE.");
end
vector = vector/normValue;
end


function normal = surfaceNormal(orientationDeg)
orientationDeg = double(orientationDeg(:));
yaw = deg2rad(orientationDeg(1));
pitch = deg2rad(orientationDeg(2));
roll = deg2rad(orientationDeg(3));
rotationZ = [cos(yaw) -sin(yaw) 0;sin(yaw) cos(yaw) 0;0 0 1];
rotationY = [cos(pitch) 0 sin(pitch);0 1 0;-sin(pitch) 0 cos(pitch)];
rotationX = [1 0 0;0 cos(roll) -sin(roll);0 sin(roll) cos(roll)];
normal = rotationZ*rotationY*rotationX*[1;0;0];
normal = normal/norm(normal,2);
end


function phase = deterministicRandomPhase(frameIndex,surfaceIndex,beam)
seed = 12.9898*frameIndex+78.233*surfaceIndex+37.719*double(beam);
fraction = mod(sin(seed)*43758.5453,1);
phase = 2*pi*fraction;
end


function value = finitePercentile(input,percentile)
input = double(input(:));
input = input(isfinite(input));
if isempty(input)
    value = NaN;
else
    value = prctile(input,percentile);
end
end
