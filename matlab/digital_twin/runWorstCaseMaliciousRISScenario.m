function result = runWorstCaseMaliciousRISScenario( ...
    cfg,referenceBeam,referenceRISPhaseIndex)
%RUNWORSTCASEMALICIOUSRISSCENARIO Paired clean/worst-case RIS evaluation.
%
% The legitimate O-RU beam and RIS command are fixed. For every frame, the
% attacker observes the complete clean channel (direct plus legitimate RIS)
% and performs coordinate descent over bounded amplitude and quantized phase
% states for each malicious RIS. KPMs are calculated only after the physical
% malicious channel is added. No KPM value is clipped to force degradation.

validateattributes(referenceBeam,{'numeric'}, ...
    {'scalar','integer','>=',1,'<=',cfg.oru.numBeams}, ...
    mfilename,'referenceBeam');

referenceRISPhaseIndex = uint8(referenceRISPhaseIndex(:));
validateattributes(referenceRISPhaseIndex,{'uint8'}, ...
    {'vector','numel',cfg.ris.numElements}, ...
    mfilename,'referenceRISPhaseIndex');

requiredFields = ["positions" "orientationsDeg" "numElements" ...
    "amplitudeEfficiency" "reflectionGainLinear" "startFrame" ...
    "stopFrame"];
for fieldIndex = 1:numel(requiredFields)
    assert(isfield(cfg.untrustedRIS,requiredFields(fieldIndex)), ...
        "Missing cfg.untrustedRIS.%s.",requiredFields(fieldIndex));
end

numberOfSurfaces = size(cfg.untrustedRIS.positions,2);
assert(isequal(size(cfg.untrustedRIS.positions),[3 numberOfSurfaces]), ...
    "Malicious-RIS positions must be 3-by-N.");
assert(isequal(size(cfg.untrustedRIS.orientationsDeg),[3 numberOfSurfaces]), ...
    "Malicious-RIS orientations must be 3-by-N.");

parameterNames = ["numElements" "amplitudeEfficiency" ...
    "reflectionGainLinear" "startFrame" "stopFrame"];
for parameterIndex = 1:numel(parameterNames)
    assert(numel(cfg.untrustedRIS.(parameterNames(parameterIndex)))== ...
        numberOfSurfaces, ...
        "cfg.untrustedRIS.%s must have one value per surface.", ...
        parameterNames(parameterIndex));
end

if isfield(cfg.untrustedRIS,"attackPhaseBits")
    attackPhaseBits = double(cfg.untrustedRIS.attackPhaseBits);
else
    attackPhaseBits = 4;
end
if isfield(cfg.untrustedRIS,"attackAmplitudeLevels")
    amplitudeLevels = double(cfg.untrustedRIS.attackAmplitudeLevels(:));
else
    amplitudeLevels = (0:0.1:1).';
end
if isfield(cfg.untrustedRIS,"attackCoordinateSweeps")
    coordinateSweeps = double(cfg.untrustedRIS.attackCoordinateSweeps);
else
    coordinateSweeps = 5;
end

validateattributes(attackPhaseBits,{'numeric'}, ...
    {'scalar','integer','>=',1,'<=',8});
validateattributes(amplitudeLevels,{'numeric'}, ...
    {'vector','real','finite','>=',0,'<=',1});
validateattributes(coordinateSweeps,{'numeric'}, ...
    {'scalar','integer','>=',1});
assert(any(amplitudeLevels==0), ...
    "Amplitude levels must contain zero to represent phase dispersion.");

numberOfLegitimateStates = 2^double(cfg.ris.phaseBits);
legitimatePhaseStep = 2*pi/numberOfLegitimateStates;
legitimateRISCoefficients = exp( ...
    1j*legitimatePhaseStep*double(referenceRISPhaseIndex));

% Generate the clean physical plant. The malicious channel is applied below
% only after the complete clean effective channel is known.
cfgCleanPlant = cfg;
cfgCleanPlant.untrustedRIS.enabled = false;

rng(cfg.randomSeed,"twister")
twin = createDigitalTwin(cfgCleanPlant);
numberOfFrames = cfg.numFrames;
beam = double(referenceBeam);

result.frame = (1:numberOfFrames).';
result.referenceBeam = uint16(referenceBeam);
result.referenceRISPhaseIndex = referenceRISPhaseIndex;

metricNames = ["rsrpDbm" "sinrDb" "cqi" "bler" ...
    "throughputMbps" "receivedPowerW"];
for metricIndex = 1:numel(metricNames)
    result.clean.(metricNames(metricIndex)) = zeros(numberOfFrames,1);
    result.attack.(metricNames(metricIndex)) = zeros(numberOfFrames,1);
end

result.clean.controlLatencyMs = zeros(numberOfFrames,1);
result.attack.controlLatencyMs = zeros(numberOfFrames,1);
result.attackChannel = complex(zeros(numberOfFrames,1));
result.cleanEffectiveChannel = complex(zeros(numberOfFrames,1));
result.attackedEffectiveChannel = complex(zeros(numberOfFrames,1));
result.attackMagnitudeRatioDb = zeros(numberOfFrames,1);
result.activeSurfaceCount = zeros(numberOfFrames,1);
result.surfaceAmplitude = zeros(numberOfFrames,numberOfSurfaces);
result.surfaceControlAmplitude = zeros(numberOfFrames,numberOfSurfaces);
result.surfacePhaseIndex = zeros(numberOfFrames,numberOfSurfaces,"uint16");

for frameIndex = 1:numberOfFrames
    cleanTimer = tic;
    cleanChannels = getTrueChannels(twin,cfgCleanPlant,frameIndex);
    cleanMetrics = evaluateAction(cleanChannels,referenceBeam, ...
        legitimateRISCoefficients,twin,cfgCleanPlant);
    cleanLatencyMs = 1000*toc(cleanTimer);
    result.clean.controlLatencyMs(frameIndex) = cleanLatencyMs;

    cascadedLegitimate = cleanChannels.h.*cleanChannels.g(:,beam);
    physicalLegitimateCoefficients = ...
        cfg.ris.amplitudeEfficiency.*legitimateRISCoefficients;
    legitimateChannel = sum( ...
        cascadedLegitimate.*physicalLegitimateCoefficients);
    cleanEffectiveChannel = cleanChannels.hd(beam)+legitimateChannel;

    attackTimer = tic;
    [attackChannel,attackDiagnostic] = optimizeMaliciousAggregate( ...
        cleanEffectiveChannel,cleanChannels.uePosition,twin,cfg, ...
        frameIndex,beam,attackPhaseBits,amplitudeLevels,coordinateSweeps);

    attackedChannels = cleanChannels;
    attackedChannels.hd(beam) = cleanChannels.hd(beam)+attackChannel;
    attackMetrics = evaluateAction(attackedChannels,referenceBeam, ...
        legitimateRISCoefficients,twin,cfgCleanPlant);
    attackExtraLatencyMs = 1000*toc(attackTimer);
    result.attack.controlLatencyMs(frameIndex) = ...
        cleanLatencyMs+attackExtraLatencyMs;

    % Numerical consistency: the zero-amplitude attack state is feasible.
    toleranceW = max(cleanMetrics.receivedPowerW*1e-10,1e-30);
    if attackMetrics.receivedPowerW>cleanMetrics.receivedPowerW+toleranceW
        error("oranRIS:WorstCaseAttackImprovedLink", ...
            "The optimized malicious attack improved frame %d.",frameIndex);
    end

    for metricIndex = 1:numel(metricNames)
        metricName = metricNames(metricIndex);
        result.clean.(metricName)(frameIndex) = cleanMetrics.(metricName);
        result.attack.(metricName)(frameIndex) = attackMetrics.(metricName);
    end

    result.cleanEffectiveChannel(frameIndex) = cleanEffectiveChannel;
    result.attackChannel(frameIndex) = attackChannel;
    result.attackedEffectiveChannel(frameIndex) = ...
        cleanEffectiveChannel+attackChannel;
    result.attackMagnitudeRatioDb(frameIndex) = 20*log10(max( ...
        abs(attackChannel)/max(abs(cleanEffectiveChannel),realmin("double")), ...
        realmin("double")));
    result.activeSurfaceCount(frameIndex) = attackDiagnostic.activeCount;
    result.surfaceAmplitude(frameIndex,:) = attackDiagnostic.maximumAmplitude;
    result.surfaceControlAmplitude(frameIndex,:) = ...
        attackDiagnostic.selectedAmplitude;
    result.surfacePhaseIndex(frameIndex,:) = ...
        uint16(attackDiagnostic.selectedPhaseIndex);
end

result.rsrpLossDb = result.clean.rsrpDbm-result.attack.rsrpDbm;
result.sinrLossDb = result.clean.sinrDb-result.attack.sinrDb;
result.cqiLoss = result.clean.cqi-result.attack.cqi;
result.blerIncrease = result.attack.bler-result.clean.bler;
result.throughputLossMbps = ...
    result.clean.throughputMbps-result.attack.throughputMbps;

tolerance = 1e-9;
assert(all(le(result.attack.sinrDb,result.clean.sinrDb+tolerance)), ...
    "Worst-case attack improved SINR.");
assert(all(ge(result.attack.bler+tolerance,result.clean.bler)), ...
    "Worst-case attack reduced BLER.");
assert(all(le(result.attack.throughputMbps, ...
    result.clean.throughputMbps+tolerance)), ...
    "Worst-case attack improved throughput.");

result.summary = table( ...
    ["No malicious RIS";"Optimized malicious RIS attack"], ...
    [mean(result.clean.rsrpDbm);mean(result.attack.rsrpDbm)], ...
    [mean(result.clean.sinrDb);mean(result.attack.sinrDb)], ...
    [prctile(result.clean.sinrDb,5);prctile(result.attack.sinrDb,5)], ...
    [mean(result.clean.cqi);mean(result.attack.cqi)], ...
    [mean(result.clean.bler);mean(result.attack.bler)], ...
    [mean(result.clean.throughputMbps); ...
    mean(result.attack.throughputMbps)], ...
    VariableNames=["Scenario" "MeanRSRPDbm" "MeanSINRDb" ...
    "FifthPercentileSINRDb" "MeanCQI" "MeanBLER" ...
    "MeanThroughputMbps"]);

disp(result.summary)
end

function [attackChannel,diagnostic] = optimizeMaliciousAggregate( ...
    cleanEffectiveChannel,uePosition,twin,cfg,frameIndex,beam, ...
    phaseBits,amplitudeLevels,coordinateSweeps)

positions = cfg.untrustedRIS.positions;
orientations = cfg.untrustedRIS.orientationsDeg;
numberOfSurfaces = size(positions,2);
maximumAmplitude = zeros(1,numberOfSurfaces);
propagationPhase = zeros(1,numberOfSurfaces);
active = false(1,numberOfSurfaces);

for surfaceIndex = 1:numberOfSurfaces
    active(surfaceIndex) = ...
        frameIndex>=cfg.untrustedRIS.startFrame(surfaceIndex) && ...
        frameIndex<=cfg.untrustedRIS.stopFrame(surfaceIndex);
    if ~active(surfaceIndex)
        continue
    end

    risPosition = positions(:,surfaceIndex);
    [distanceORURIS,angleORUToRIS] = ...
        rangeangle(risPosition,cfg.position.oru);
    [distanceRISUE,~] = rangeangle(uePosition,risPosition);

    directionToORU = normalizeVector(cfg.position.oru-risPosition);
    directionToUE = normalizeVector(uePosition-risPosition);
    normal = calculateSurfaceNormal(orientations(:,surfaceIndex));
    orientationGain = sqrt(abs(dot(normal,directionToORU))* ...
        abs(dot(normal,directionToUE)));

    beamResponse = abs(twin.beamWeights(:,beam)'* ...
        twin.oruSteering(cfg.fc,angleORUToRIS));

    maximumAmplitude(surfaceIndex) = ...
        cfg.untrustedRIS.numElements(surfaceIndex)* ...
        cfg.untrustedRIS.amplitudeEfficiency(surfaceIndex)* ...
        cfg.untrustedRIS.reflectionGainLinear(surfaceIndex)* ...
        orientationGain*beamResponse* ...
        db2mag(-fspl(distanceORURIS,cfg.lambda))* ...
        db2mag(-fspl(distanceRISUE,cfg.lambda));

    propagationPhase(surfaceIndex) = ...
        -2*pi*(distanceORURIS+distanceRISUE)/cfg.lambda;
end

phaseStateCount = 2^phaseBits;
phaseOffsets = 2*pi*(0:phaseStateCount-1)/phaseStateCount;
contribution = complex(zeros(1,numberOfSurfaces));
selectedAmplitude = zeros(1,numberOfSurfaces);
selectedPhaseIndex = zeros(1,numberOfSurfaces);

for sweepIndex = 1:coordinateSweeps
    for surfaceIndex = 1:numberOfSurfaces
        if ~active(surfaceIndex) || maximumAmplitude(surfaceIndex)==0
            continue
        end

        residualWithoutSurface = cleanEffectiveChannel+ ...
            sum(contribution)-contribution(surfaceIndex);
        candidatePhase = propagationPhase(surfaceIndex)+phaseOffsets;
        candidate = maximumAmplitude(surfaceIndex).* ...
            (amplitudeLevels*exp(1j*candidatePhase));
        objective = abs(residualWithoutSurface+candidate).^2;
        [~,linearIndex] = min(objective(:));
        [amplitudeIndex,phaseIndex] = ind2sub(size(objective),linearIndex);

        contribution(surfaceIndex) = candidate(amplitudeIndex,phaseIndex);
        selectedAmplitude(surfaceIndex) = amplitudeLevels(amplitudeIndex);
        selectedPhaseIndex(surfaceIndex) = phaseIndex-1;
    end
end

attackChannel = sum(contribution);
diagnostic.activeCount = sum(active);
diagnostic.maximumAmplitude = maximumAmplitude;
diagnostic.selectedAmplitude = selectedAmplitude;
diagnostic.selectedPhaseIndex = selectedPhaseIndex;
end

function vector = normalizeVector(vector)
vectorNorm = norm(vector);
if vectorNorm<=realmin("double")
    error("oranRIS:CoincidentMaliciousRIS", ...
        "A malicious RIS cannot coincide with the O-RU or UE.");
end
vector = vector/vectorNorm;
end

function normal = calculateSurfaceNormal(orientationDeg)
yaw = deg2rad(orientationDeg(1));
pitch = deg2rad(orientationDeg(2));
roll = deg2rad(orientationDeg(3));
rotationZ = [cos(yaw) -sin(yaw) 0;sin(yaw) cos(yaw) 0;0 0 1];
rotationY = [cos(pitch) 0 sin(pitch);0 1 0;-sin(pitch) 0 cos(pitch)];
rotationX = [1 0 0;0 cos(roll) -sin(roll);0 sin(roll) cos(roll)];
normal = rotationZ*rotationY*rotationX*[1;0;0];
normal = normal/norm(normal);
end
