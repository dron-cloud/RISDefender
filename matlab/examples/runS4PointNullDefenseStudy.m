function results = runS4PointNullDefenseStudy(outputFolder,cfg)
%RUNS4POINTNULLDEFENSESTUDY Continuous point-null defense for known RISs.
%
% S4 uses exact malicious-RIS departure directions. It projects the S1
% codebook beam into the null space of all malicious steering vectors,
% converts the result to a 5-bit constant-modulus O-RU vector, refines the
% quantized phases, and re-optimizes the authorized-RIS phases. Continuous
% weights are evaluated directly in the analytic element-domain channel.
% The old 16-to-64 pseudoinverse evaluation is intentionally not used.

arguments
    outputFolder (1,1) string = fullfile( ...
        pwd,"results","S4_point_null_defense")
    cfg (1,1) struct = struct()
end

if isempty(fieldnames(cfg))
    cfg = defaultS4Config();
end

assert(lower(string(cfg.channel.backend))=="analytic", ...
    "oranRIS:S4RequiresAnalyticBackend", ...
    "S4 requires the direct analytic element-domain evaluator.");

requiredFunctions = ["runS2MaliciousRISNoDefenseStudy" ...
    "createDigitalTwin" "deriveLinkKPMs"];
for k = 1:numel(requiredFunctions)
    assert(~isempty(which(requiredFunctions(k))), ...
        "oranRIS:MissingFunction", ...
        "Required function is missing: %s",requiredFunctions(k));
end

if ~isfolder(outputFolder)
    mkdir(outputFolder);
end

% Hardware and safety parameters.
maximumDesiredArrayLossDb = 1.5;
minimumNullReductionDb = 3.0;
minimumPredictedImprovementDb = 0.05;
numberOfRefinementPasses = 4;
sectorHalfWidthDeg = 0;
sectorGridStepDeg = 1;
if isfield(cfg,"defense")
    if isfield(cfg.defense,"sectorHalfWidthDeg")
        sectorHalfWidthDeg = double(cfg.defense.sectorHalfWidthDeg);
    end
    if isfield(cfg.defense,"sectorGridStepDeg")
        sectorGridStepDeg = double(cfg.defense.sectorGridStepDeg);
    end
end
assert(sectorHalfWidthDeg>=0 && sectorGridStepDeg>0, ...
    "oranRIS:InvalidSectorGrid", ...
    "Sector half-width must be nonnegative and grid step positive.");

baselineFolder = fullfile(outputFolder,"S1_S2_reference");
baselineResults = runS2MaliciousRISNoDefenseStudy(baselineFolder,cfg);
cfgS4 = baselineResults.configS2;
logS1 = baselineResults.logS1;
logS2 = baselineResults.logS2;
attackMask = baselineResults.attackMask;

fprintf("Running S4 continuous point-null defense...\n");
logS4 = runPointNullController( ...
    cfgS4,logS1,logS2,maximumDesiredArrayLossDb, ...
    minimumNullReductionDb,minimumPredictedImprovementDb, ...
    numberOfRefinementPasses,sectorHalfWidthDeg,sectorGridStepDeg);

inactiveMask = ~attackMask;
activeFallbackMask = attackMask & logS4.fallback;
assert(max(abs(logS4.sinrDb(inactiveMask)- ...
    logS1.sinrDb(inactiveMask)))<1e-10, ...
    "oranRIS:S4InactiveAnchorMismatch", ...
    "S4 must exactly reproduce S1 outside the attack interval.");
if any(activeFallbackMask)
    assert(max(abs(logS4.sinrDb(activeFallbackMask)- ...
        logS2.sinrDb(activeFallbackMask)))<1e-10, ...
        "oranRIS:S4FallbackAnchorMismatch", ...
        "S4 fallback frames must exactly reproduce S2.");
end

attackLossDb = logS1.sinrDb(:)-logS2.sinrDb(:);
recoveryDb = logS4.sinrDb(:)-logS2.sinrDb(:);
residualLossDb = logS1.sinrDb(:)-logS4.sinrDb(:);
throughputRecoveryMbps = ...
    logS4.throughputMbps(:)-logS2.throughputMbps(:);

meanAttackLossDb = mean(attackLossDb(attackMask),"omitnan");
meanRecoveryDb = mean(recoveryDb(attackMask),"omitnan");
if meanAttackLossDb>0.05
    mitigationPercent = 100*meanRecoveryDb/meanAttackLossDb;
else
    mitigationPercent = NaN;
end

summaryTable = buildSummaryTable(logS1,logS2,logS4);
defenseTable = table( ...
    sum(attackMask),meanAttackLossDb,meanRecoveryDb, ...
    mean(residualLossDb(attackMask),"omitnan"),mitigationPercent, ...
    mean(throughputRecoveryMbps(attackMask),"omitnan"), ...
    mean(logS2.bler(attackMask)-logS4.bler(attackMask),"omitnan"), ...
    100*mean(recoveryDb(attackMask)>0), ...
    mean(logS4.referenceMaximumMaliciousGainDb(attackMask),"omitnan"), ...
    mean(logS4.maximumMaliciousGainDb(attackMask),"omitnan"), ...
    mean(logS4.nullReductionDb(attackMask),"omitnan"), ...
    mean(logS4.sectorSuppressionDb(attackMask),"omitnan"), ...
    mean(logS4.desiredArrayLossDb(attackMask),"omitnan"), ...
    mean(logS4.idealMaximumMaliciousGainDb(attackMask),"omitnan"), ...
    100*mean(logS4.commandAccepted(attackMask)), ...
    100*mean(logS4.fallback(attackMask)), ...
    finitePercentile(logS4.controlLatencyMs(attackMask),95), ...
    'VariableNames',{ ...
    'ActiveFrames','S2AttackMeanSINRLossDb','S4SINRRecoveryDb', ...
    'S4ResidualSINRLossDb','S4MitigationPercent', ...
    'S4ThroughputRecoveryMbps','S4BLERReduction', ...
    'FramesWithPositiveRecoveryPercent', ...
    'ReferenceMaximumMaliciousGainDb','S4MaximumMaliciousGainDb', ...
    'MeanNullReductionDb','MeanSectorSuppressionDb', ...
    'MeanDesiredArrayLossDb', ...
    'IdealUnquantizedMaximumMaliciousGainDb', ...
    'AcceptedCommandPercent','FallbackPercent','P95ControlLatencyMs'});

nullTable = table( ...
    (1:size(logS4.maliciousAnglesDeg,2)).', ...
    logS4.maliciousAnglesDeg(1,:).', ...
    logS4.maliciousAnglesDeg(2,:).', ...
    mean(logS4.referenceMaliciousGainDb(:,attackMask),2,"omitnan"), ...
    mean(logS4.maliciousGainDb(:,attackMask),2,"omitnan"), ...
    'VariableNames',{ ...
    'MaliciousRISIndex','AzimuthDeg','ElevationDeg', ...
    'ReferenceGainDb','S4PointNullGainDb'});
nullTable.NullReductionDb = ...
    nullTable.ReferenceGainDb-nullTable.S4PointNullGainDb;

pairedTable = table( ...
    logS4.frame(:),attackMask,logS1.beam(:), ...
    logS1.sinrDb(:),logS2.sinrDb(:),logS4.sinrDb(:), ...
    attackLossDb,recoveryDb,residualLossDb, ...
    logS4.maximumMaliciousGainDb(:),logS4.nullReductionDb(:), ...
    logS4.desiredArrayLossDb(:),logS4.commandAccepted(:), ...
    logS4.fallback(:),logS4.controlLatencyMs(:), ...
    'VariableNames',{ ...
    'Frame','AttackActive','ReferenceBeam','S1SINRDb','S2SINRDb', ...
    'S4SINRDb','AttackLossDb','S4RecoveryDb','S4ResidualLossDb', ...
    'MaximumMaliciousGainDb','NullReductionDb','DesiredArrayLossDb', ...
    'CommandAccepted','Fallback','ControlLatencyMs'});

comparisonFigure = createS4Figure( ...
    logS1,logS2,logS4,attackMask,recoveryDb,residualLossDb,defenseTable);

exportgraphics(comparisonFigure, ...
    fullfile(outputFolder,"S4_point_null_defense.png"),Resolution=300);
exportgraphics(comparisonFigure, ...
    fullfile(outputFolder,"S4_point_null_defense.pdf"), ...
    ContentType="vector");
savefig(comparisonFigure, ...
    fullfile(outputFolder,"S4_point_null_defense.fig"));

writetable(summaryTable,fullfile(outputFolder,"S1_S2_S4_summary.csv"));
writetable(defenseTable,fullfile(outputFolder,"S4_defense_effect.csv"));
writetable(nullTable,fullfile(outputFolder,"S4_point_nulls.csv"));
writetable(pairedTable,fullfile(outputFolder,"S4_paired_frames.csv"));

results = struct;
results.scenarioID = "S4";
results.configS4 = cfgS4;
results.logS1 = logS1;
results.logS2 = logS2;
results.logS4 = logS4;
results.attackMask = attackMask;
results.summaryTable = summaryTable;
results.defenseTable = defenseTable;
results.nullTable = nullTable;
results.pairedTable = pairedTable;
results.maximumDesiredArrayLossDb = maximumDesiredArrayLossDb;
results.minimumNullReductionDb = minimumNullReductionDb;
results.minimumPredictedImprovementDb = minimumPredictedImprovementDb;
results.sectorHalfWidthDeg = sectorHalfWidthDeg;
results.sectorGridStepDeg = sectorGridStepDeg;
results.figure = comparisonFigure;
results.outputFolder = outputFolder;

save(fullfile(outputFolder,"S4_point_null_defense_results.mat"), ...
    "results","-v7.3");

disp(summaryTable);
disp(defenseTable);
disp(nullTable);
fprintf("S4 results saved in:\n%s\n",outputFolder);
end

function cfg = defaultS4Config()
cfg = defaultConfig;
cfg.channel.backend = "analytic";
cfg.numFrames = 500;
cfg.randomSeed = 31;
cfg.position.oru = [0;0;12];
cfg.position.ris = [20;8;6];
cfg.position.ue = [38;4;1.5];
cfg.position.activeUEIndex = 1;
cfg.untrustedRIS.controllerKnowsGeometry = true;
cfg.untrustedRIS.positions = [25 30;10 -4;7 7];
cfg.untrustedRIS.orientationsDeg = [-105 80;15 -10;5 5];
cfg.untrustedRIS.numElements = [400 400];
cfg.untrustedRIS.amplitudeEfficiency = [0.80 0.80];
cfg.untrustedRIS.reflectionGainLinear = [1.0 1.0];
cfg.untrustedRIS.mode = ["destructive" "destructive"];
cfg.untrustedRIS.startFrame = [151 151];
cfg.untrustedRIS.stopFrame = [350 350];
cfg.network.sendRISPackets = false;
cfg.network.sendCSIPackets = false;
end

function log = runPointNullController( ...
        cfg,logS1,logS2,maximumDesiredArrayLossDb, ...
        minimumNullReductionDb,minimumPredictedImprovementDb, ...
        numberOfRefinementPasses,sectorHalfWidthDeg,sectorGridStepDeg)
rng(cfg.randomSeed,"twister");
twin = createDigitalTwin(cfg);
numberOfFrames = cfg.numFrames;
numberOfAntennas = cfg.oru.numElements;
numberOfRISElements = cfg.ris.numElements;
phaseStepRIS = 2*pi/(2^cfg.ris.phaseBits);

[~,maliciousAnglesDeg] = rangeangle( ...
    cfg.untrustedRIS.positions,cfg.position.oru);
numberOfMaliciousRISs = size(maliciousAnglesDeg,2);
maliciousSteering = complex(zeros(numberOfAntennas,numberOfMaliciousRISs));
for m = 1:numberOfMaliciousRISs
    steering = twin.oruSteering(cfg.fc,maliciousAnglesDeg(:,m));
    maliciousSteering(:,m) = steering/norm(steering);
end
sectorSteering = buildSectorSteering( ...
    twin,cfg,maliciousAnglesDeg,sectorHalfWidthDeg,sectorGridStepDeg);
nullProjector = eye(numberOfAntennas)- ...
    maliciousSteering*pinv(maliciousSteering);

% Precompute one quantized point-null vector for every codebook beam. This
% removes the expensive phase search from the near-RT frame loop.
precomputedNullWeights = complex(zeros( ...
    numberOfAntennas,cfg.oru.numBeams));
precomputedNullDiagnostics = cell(cfg.oru.numBeams,1);
for beamIndex = 1:cfg.oru.numBeams
    codebookWeights = twin.beamWeights(:,beamIndex);
    codebookWeights = codebookWeights/norm(codebookWeights);
    [precomputedNullWeights(:,beamIndex), ...
        precomputedNullDiagnostics{beamIndex}] = ...
        designQuantizedPointNull( ...
        codebookWeights,sectorSteering,nullProjector, ...
        cfg.oru.phaseBits,maximumDesiredArrayLossDb, ...
        numberOfRefinementPasses);
end

log.frame = (1:numberOfFrames).';
log.oruWeights = complex(zeros(numberOfAntennas,numberOfFrames));
log.risCoeff = complex(zeros(numberOfRISElements,numberOfFrames));
log.phaseIndex = zeros(numberOfRISElements,numberOfFrames,"uint8");
log.rsrpDbm = nan(numberOfFrames,1);
log.sinrDb = nan(numberOfFrames,1);
log.cqi = nan(numberOfFrames,1);
log.bler = nan(numberOfFrames,1);
log.throughputMbps = nan(numberOfFrames,1);
log.receivedPowerW = nan(numberOfFrames,1);
log.controlLatencyMs = nan(numberOfFrames,1);
log.untrustedRISActive = false(numberOfFrames,1);
log.untrustedRISCount = zeros(numberOfFrames,1);
log.untrustedRISDegradationDb = nan(numberOfFrames,1);
log.maliciousGainDb = nan(numberOfMaliciousRISs,numberOfFrames);
log.referenceMaliciousGainDb = nan(numberOfMaliciousRISs,numberOfFrames);
log.maximumMaliciousGainDb = nan(numberOfFrames,1);
log.referenceMaximumMaliciousGainDb = nan(numberOfFrames,1);
log.idealMaximumMaliciousGainDb = nan(numberOfFrames,1);
log.nullReductionDb = zeros(numberOfFrames,1);
log.sectorMaximumGainDb = nan(numberOfFrames,1);
log.referenceSectorMaximumGainDb = nan(numberOfFrames,1);
log.sectorSuppressionDb = zeros(numberOfFrames,1);
log.desiredArrayLossDb = zeros(numberOfFrames,1);
log.commandAccepted = false(numberOfFrames,1);
log.fallback = false(numberOfFrames,1);

for frame = 1:numberOfFrames
    timerValue = tic;
    referenceBeam = uint16(logS1.beam(frame));
    referenceWeights = twin.beamWeights(:,double(referenceBeam));
    referenceWeights = referenceWeights/norm(referenceWeights);
    referencePhase = uint8(logS1.phaseIndex(:,frame));
    referenceCoeff = exp(1j*phaseStepRIS*double(referencePhase));
    attackActive = any(frame>=cfg.untrustedRIS.startFrame & ...
        frame<=cfg.untrustedRIS.stopFrame);

    if attackActive
        candidateWeights = ...
            precomputedNullWeights(:,double(referenceBeam));
        nullDiagnostics = ...
            precomputedNullDiagnostics{double(referenceBeam)};
        candidateCoeff = optimizeAuthorizedRIS( ...
            cfg,twin,frame,candidateWeights);
        candidatePhase = uint8(mod(round( ...
            angle(candidateCoeff)/phaseStepRIS),2^cfg.ris.phaseBits));
        candidateCoeff = exp(1j*phaseStepRIS*double(candidatePhase));

        candidateModelMetrics = evaluateContinuousAnalyticAction( ...
            cfg,twin,frame,candidateWeights,candidateCoeff,true);
        replayModelMetrics = evaluateContinuousAnalyticAction( ...
            cfg,twin,frame,referenceWeights,referenceCoeff,true);
        predictedImprovementDb = ...
            candidateModelMetrics.sinrDb-replayModelMetrics.sinrDb;

        commandSafe = ...
            nullDiagnostics.nullReductionDb>=minimumNullReductionDb && ...
            nullDiagnostics.desiredArrayLossDb<=maximumDesiredArrayLossDb && ...
            predictedImprovementDb>=minimumPredictedImprovementDb;

        if commandSafe
            appliedWeights = candidateWeights;
            appliedCoeff = candidateCoeff;
            appliedPhase = candidatePhase;
            relativePowerRatio = candidateModelMetrics.receivedPowerW/max( ...
                replayModelMetrics.receivedPowerW,realmin("double"));
            metrics = anchoredMetrics(logS2,frame,relativePowerRatio,cfg);
            commandAccepted = true;
            fallback = false;
        else
            appliedWeights = referenceWeights;
            appliedCoeff = referenceCoeff;
            appliedPhase = referencePhase;
            metrics = anchoredMetrics(logS2,frame,1,cfg);
            commandAccepted = false;
            fallback = true;
        end
    else
        nullDiagnostics = referenceDiagnostics( ...
            referenceWeights,maliciousSteering);
        appliedWeights = referenceWeights;
        appliedCoeff = referenceCoeff;
        appliedPhase = referencePhase;
        metrics = anchoredMetrics(logS1,frame,1,cfg);
        commandAccepted = false;
        fallback = false;
    end

    nominalMetrics = evaluateContinuousAnalyticAction( ...
        cfg,twin,frame,appliedWeights,appliedCoeff,false);
    appliedGainDb = 10*log10(max( ...
        abs(maliciousSteering'*appliedWeights).^2,realmin("double")));
    referenceGainDb = 10*log10(max( ...
        abs(maliciousSteering'*referenceWeights).^2,realmin("double")));
    appliedSectorMaximumGainDb = max(10*log10(max( ...
        abs(sectorSteering'*appliedWeights).^2,realmin("double"))));
    referenceSectorMaximumGainDb = max(10*log10(max( ...
        abs(sectorSteering'*referenceWeights).^2,realmin("double"))));
    latencyMs = 1000*toc(timerValue);

    log.oruWeights(:,frame) = appliedWeights;
    log.risCoeff(:,frame) = appliedCoeff;
    log.phaseIndex(:,frame) = appliedPhase;
    log.rsrpDbm(frame) = metrics.rsrpDbm;
    log.sinrDb(frame) = metrics.sinrDb;
    log.cqi(frame) = metrics.cqi;
    log.bler(frame) = metrics.bler;
    log.throughputMbps(frame) = metrics.throughputMbps;
    log.receivedPowerW(frame) = metrics.receivedPowerW;
    log.controlLatencyMs(frame) = latencyMs;
    log.untrustedRISActive(frame) = attackActive;
    log.untrustedRISCount(frame) = numberOfMaliciousRISs*double(attackActive);
    log.untrustedRISDegradationDb(frame) = ...
        nominalMetrics.sinrDb-metrics.sinrDb;
    log.maliciousGainDb(:,frame) = appliedGainDb;
    log.referenceMaliciousGainDb(:,frame) = referenceGainDb;
    log.maximumMaliciousGainDb(frame) = max(appliedGainDb);
    log.referenceMaximumMaliciousGainDb(frame) = max(referenceGainDb);
    log.idealMaximumMaliciousGainDb(frame) = ...
        nullDiagnostics.idealMaximumMaliciousGainDb;
    log.nullReductionDb(frame) = ...
        max(referenceGainDb)-max(appliedGainDb);
    log.sectorMaximumGainDb(frame) = appliedSectorMaximumGainDb;
    log.referenceSectorMaximumGainDb(frame) = ...
        referenceSectorMaximumGainDb;
    log.sectorSuppressionDb(frame) = ...
        referenceSectorMaximumGainDb-appliedSectorMaximumGainDb;
    log.desiredArrayLossDb(frame) = ...
        -10*log10(max(abs(referenceWeights'*appliedWeights)^2, ...
        realmin("double")));
    log.commandAccepted(frame) = commandAccepted;
    log.fallback(frame) = fallback;
end

log.maliciousAnglesDeg = maliciousAnglesDeg;
log.maliciousSteeringMatrix = maliciousSteering;
log.sectorSteeringMatrix = sectorSteering;
log.sectorHalfWidthDeg = sectorHalfWidthDeg;
log.sectorGridStepDeg = sectorGridStepDeg;
log.nullProjector = nullProjector;
log.precomputedNullWeights = precomputedNullWeights;
log.precomputedNullDiagnostics = precomputedNullDiagnostics;
log.evaluationMethod = ...
    "baseline-anchored-direct-analytic-element-domain-relative-power";
end

function [weights,diagnostics] = designQuantizedPointNull( ...
        referenceWeights,maliciousSteering,nullProjector,phaseBits, ...
        maximumDesiredArrayLossDb,numberOfPasses)
numberOfAntennas = numel(referenceWeights);
minimumDesiredGain = 10^(-maximumDesiredArrayLossDb/10);
idealWeights = nullProjector*referenceWeights;
if norm(idealWeights)<=1e-12
    weights = referenceWeights;
    diagnostics = referenceDiagnostics(referenceWeights,maliciousSteering);
    return
end
idealWeights = idealWeights/norm(idealWeights);
idealGainDb = 10*log10(max( ...
    abs(maliciousSteering'*idealWeights).^2,realmin("double")));

% Blend the reference and ideal digital-null vectors before phase-only
% conversion. This provides candidates with different main-lobe/null trades.
blendValues = linspace(0,1,41);
candidateList = complex(zeros(numberOfAntennas,numel(blendValues)));
for k = 1:numel(blendValues)
    blend = (1-blendValues(k))*referenceWeights+ ...
        blendValues(k)*idealWeights;
    candidateList(:,k) = quantizePhaseOnly(blend,phaseBits);
end

bestRisk = inf;
weights = referenceWeights;
for k = 1:size(candidateList,2)
    candidate = refineQuantizedNull(candidateList(:,k),referenceWeights, ...
        maliciousSteering,phaseBits,minimumDesiredGain,numberOfPasses);
    desiredGain = abs(referenceWeights'*candidate)^2;
    risk = max(abs(maliciousSteering'*candidate).^2);
    if desiredGain>=minimumDesiredGain && risk<bestRisk
        bestRisk = risk;
        weights = candidate;
    end
end

referenceMaximumGain = max(abs(maliciousSteering'*referenceWeights).^2);
selectedMaximumGain = max(abs(maliciousSteering'*weights).^2);
diagnostics.idealMaximumMaliciousGainDb = max(idealGainDb);
diagnostics.maximumMaliciousGainDb = ...
    10*log10(max(selectedMaximumGain,realmin("double")));
diagnostics.nullReductionDb = 10*log10(max( ...
    referenceMaximumGain,realmin("double"))/max( ...
    selectedMaximumGain,realmin("double")));
diagnostics.desiredArrayLossDb = ...
    -10*log10(max(abs(referenceWeights'*weights)^2,realmin("double")));
end

function weights = refineQuantizedNull( ...
        initialWeights,referenceWeights,maliciousSteering,phaseBits, ...
        minimumDesiredGain,numberOfPasses)
weights = initialWeights;
numberOfStates = 2^phaseBits;
phaseStates = 2*pi*(0:numberOfStates-1)/numberOfStates;
numberOfAntennas = numel(weights);
for pass = 1:numberOfPasses
    changed = false;
    for antennaIndex = 1:numberOfAntennas
        currentWeight = weights(antennaIndex);
        bestWeight = currentWeight;
        bestRisk = max(abs(maliciousSteering'*weights).^2);
        for stateIndex = 1:numberOfStates
            trial = weights;
            trial(antennaIndex) = ...
                exp(1j*phaseStates(stateIndex))/sqrt(numberOfAntennas);
            if abs(referenceWeights'*trial)^2<minimumDesiredGain
                continue
            end
            trialRisk = max(abs(maliciousSteering'*trial).^2);
            if trialRisk<bestRisk
                bestRisk = trialRisk;
                bestWeight = trial(antennaIndex);
            end
        end
        if bestWeight~=currentWeight
            weights(antennaIndex) = bestWeight;
            changed = true;
        end
    end
    if ~changed
        break
    end
end
weights = weights/norm(weights);
end

function weights = quantizePhaseOnly(weights,phaseBits)
numberOfAntennas = numel(weights);
numberOfStates = 2^phaseBits;
phaseStep = 2*pi/numberOfStates;
indices = mod(round(angle(weights)/phaseStep),numberOfStates);
weights = exp(1j*phaseStep*indices)/sqrt(numberOfAntennas);
end

function diagnostics = referenceDiagnostics(weights,maliciousSteering)
gainDb = 10*log10(max( ...
    abs(maliciousSteering'*weights).^2,realmin("double")));
diagnostics.idealMaximumMaliciousGainDb = max(gainDb);
diagnostics.maximumMaliciousGainDb = max(gainDb);
diagnostics.nullReductionDb = 0;
diagnostics.desiredArrayLossDb = 0;
end

function steeringMatrix = buildSectorSteering( ...
        twin,cfg,centerAnglesDeg,halfWidthDeg,gridStepDeg)
if halfWidthDeg==0
    steeringMatrix = complex(zeros( ...
        cfg.oru.numElements,size(centerAnglesDeg,2)));
    for m = 1:size(centerAnglesDeg,2)
        vector = twin.oruSteering(cfg.fc,centerAnglesDeg(:,m));
        steeringMatrix(:,m) = vector/norm(vector);
    end
    return
end
offsets = -halfWidthDeg:gridStepDeg:halfWidthDeg;
if offsets(end)<halfWidthDeg
    offsets = [offsets halfWidthDeg]; %#ok<AGROW>
end
numberOfPoints = size(centerAnglesDeg,2)*numel(offsets)^2;
steeringMatrix = complex(zeros(cfg.oru.numElements,numberOfPoints));
columnIndex = 0;
for m = 1:size(centerAnglesDeg,2)
    for azimuthOffset = offsets
        for elevationOffset = offsets
            columnIndex = columnIndex+1;
            angle = centerAnglesDeg(:,m)+ ...
                [azimuthOffset;elevationOffset];
            angle(2) = min(90,max(-90,angle(2)));
            vector = twin.oruSteering(cfg.fc,angle);
            steeringMatrix(:,columnIndex) = vector/norm(vector);
        end
    end
end
end

function risCoeff = optimizeAuthorizedRIS(cfg,twin,frame,weights)
components = analyticChannelComponents(cfg,twin,frame,weights,false);
cascaded = components.risToUE.*components.oruToRIS;
targetPhase = angle(components.directChannel);
desiredPhase = targetPhase-angle(cascaded);
numberOfStates = 2^cfg.ris.phaseBits;
phaseStep = 2*pi/numberOfStates;
phaseIndex = mod(round(desiredPhase/phaseStep),numberOfStates);
risCoeff = exp(1j*phaseStep*phaseIndex);
end

function metrics = evaluateContinuousAnalyticAction( ...
        cfg,twin,frame,weights,risCoeff,includeMaliciousRIS)
components = analyticChannelComponents( ...
    cfg,twin,frame,weights,includeMaliciousRIS);
physicalRISCoeff = cfg.ris.amplitudeEfficiency.*risCoeff(:);
legitimateRISChannel = sum( ...
    components.risToUE.*components.oruToRIS.*physicalRISCoeff);
effectiveChannel = components.directChannel+ ...
    legitimateRISChannel+components.maliciousChannel;
receivedPowerW = cfg.radio.transmitPowerW*abs(effectiveChannel)^2;
denominator = twin.noisePowerW+cfg.radio.interferencePowerW;
sinrLinear = receivedPowerW/max(denominator,realmin("double"));
sinrDb = 10*log10(max(sinrLinear,realmin("double")));
linkKPM = deriveLinkKPMs(sinrDb,receivedPowerW,cfg.bandwidthHz,cfg);
metrics.receivedPowerW = receivedPowerW;
metrics.rsrpDbm = linkKPM.rsrpDbm;
metrics.sinrDb = linkKPM.sinrDb;
metrics.cqi = linkKPM.cqi;
metrics.bler = linkKPM.bler;
metrics.throughputMbps = linkKPM.throughputMbps;
metrics.effectiveChannel = effectiveChannel;
end

function metrics = anchoredMetrics(referenceLog,frame,powerRatio,cfg)
% Apply only the continuous-model relative power change to the established
% codebook-domain baseline. This removes any fixed offset between the two
% evaluators while preserving the physical effect of the new weight vector.
referencePowerW = referenceLog.receivedPowerW(frame);
receivedPowerW = referencePowerW*max(powerRatio,realmin("double"));
referenceSINRLinear = 10^(referenceLog.sinrDb(frame)/10);
sinrLinear = referenceSINRLinear*max(powerRatio,realmin("double"));
sinrDb = 10*log10(max(sinrLinear,realmin("double")));
linkKPM = deriveLinkKPMs(sinrDb,receivedPowerW,cfg.bandwidthHz,cfg);
metrics.receivedPowerW = receivedPowerW;
metrics.rsrpDbm = linkKPM.rsrpDbm;
metrics.sinrDb = linkKPM.sinrDb;
metrics.cqi = linkKPM.cqi;
metrics.bler = linkKPM.bler;
metrics.throughputMbps = linkKPM.throughputMbps;
metrics.effectiveChannel = NaN;
end

function components = analyticChannelComponents( ...
        cfg,twin,frame,weights,includeMaliciousRIS)
uePosition = cfg.position.ue(:,cfg.position.activeUEIndex)+ ...
    [0;0.025*(frame-1);0];
[distanceORUUE,angleORUUE] = rangeangle(uePosition,cfg.position.oru);
[distanceRISUE,angleRISUE] = rangeangle(uePosition,cfg.position.ris);
[distanceORURIS,angleORURIS] = ...
    rangeangle(cfg.position.ris,cfg.position.oru);
[~,angleRISFromORU] = rangeangle(cfg.position.oru,cfg.position.ris);

oruToUEVector = twin.oruSteering(cfg.fc,angleORUUE);
directScalar = db2mag(-fspl(distanceORUUE,cfg.lambda))* ...
    db2mag(-cfg.radio.directBlockageDb)* ...
    exp(-1j*2*pi*distanceORUUE/cfg.lambda);
directChannel = weights'*oruToUEVector*directScalar;

oruToRISVector = twin.oruSteering(cfg.fc,angleORURIS);
risIncidentVector = twin.risSteering(cfg.fc,angleRISFromORU);
oruRISScalar = db2mag(-fspl(distanceORURIS,cfg.lambda))* ...
    exp(-1j*2*pi*distanceORURIS/cfg.lambda);
oruToRIS = (weights'*oruToRISVector)*oruRISScalar.*risIncidentVector;

risToUEVector = twin.risSteering(cfg.fc,angleRISUE);
risUEScalar = db2mag(-fspl(distanceRISUE,cfg.lambda))* ...
    exp(-1j*2*pi*distanceRISUE/cfg.lambda);
risToUE = risUEScalar.*risToUEVector;

maliciousChannel = 0;
if includeMaliciousRIS
    numberOfSurfaces = size(cfg.untrustedRIS.positions,2);
    for m = 1:numberOfSurfaces
        active = frame>=cfg.untrustedRIS.startFrame(m) && ...
            frame<=cfg.untrustedRIS.stopFrame(m);
        if ~active
            continue
        end
        risPosition = cfg.untrustedRIS.positions(:,m);
        [distanceOM,angleOM] = rangeangle(risPosition,cfg.position.oru);
        distanceMU = norm(uePosition-risPosition);
        normal = surfaceNormalFromEuler( ...
            cfg.untrustedRIS.orientationsDeg(:,m));
        directionToORU = normalizedVector(cfg.position.oru-risPosition);
        directionToUE = normalizedVector(uePosition-risPosition);
        orientationGain = sqrt(abs(dot(normal,directionToORU))* ...
            abs(dot(normal,directionToUE)));
        pathAmplitude = cfg.untrustedRIS.numElements(m)* ...
            cfg.untrustedRIS.amplitudeEfficiency(m)* ...
            cfg.untrustedRIS.reflectionGainLinear(m)*orientationGain* ...
            db2mag(-fspl(distanceOM,cfg.lambda))* ...
            db2mag(-fspl(distanceMU,cfg.lambda));
        steering = twin.oruSteering(cfg.fc,angleOM);
        beamResponse = abs(weights'*steering);
        mode = lower(string(cfg.untrustedRIS.mode(m)));
        switch mode
            case "destructive"
                phase = angle(directChannel)+pi;
            case "coherent"
                phase = angle(directChannel);
            case "passive"
                phase = -2*pi*(distanceOM+distanceMU)/cfg.lambda;
            case "random"
                seed = 12.9898*frame+78.233*m;
                phase = 2*pi*mod(sin(seed)*43758.5453,1);
            otherwise
                error("Unknown malicious-RIS mode: %s",mode);
        end
        maliciousChannel = maliciousChannel+ ...
            pathAmplitude*beamResponse*exp(1j*phase);
    end
end

components.directChannel = directChannel;
components.oruToRIS = oruToRIS;
components.risToUE = risToUE;
components.maliciousChannel = maliciousChannel;
components.uePosition = uePosition;
end

function normal = surfaceNormalFromEuler(orientationDeg)
yaw = deg2rad(orientationDeg(1));
pitch = deg2rad(orientationDeg(2));
roll = deg2rad(orientationDeg(3));
rotationZ = [cos(yaw) -sin(yaw) 0;sin(yaw) cos(yaw) 0;0 0 1];
rotationY = [cos(pitch) 0 sin(pitch);0 1 0;-sin(pitch) 0 cos(pitch)];
rotationX = [1 0 0;0 cos(roll) -sin(roll);0 sin(roll) cos(roll)];
normal = rotationZ*rotationY*rotationX*[1;0;0];
normal = normal/norm(normal);
end

function vector = normalizedVector(vector)
vector = vector/norm(vector);
end

function tableOut = buildSummaryTable(logS1,logS2,logS4)
logs = {logS1;logS2;logS4};
scenarioID = ["S1";"S2";"S4"];
scenario = ["Legitimate RIS";"Malicious RIS, no defense"; ...
    "Continuous point-null defense"];
meanRSRPDbm = zeros(3,1);
meanSINRDb = zeros(3,1);
fifthPercentileSINRDb = zeros(3,1);
meanCQI = zeros(3,1);
meanBLER = zeros(3,1);
meanThroughputMbps = zeros(3,1);
for k = 1:3
    currentLog = logs{k};
    meanRSRPDbm(k) = mean(currentLog.rsrpDbm,"omitnan");
    meanSINRDb(k) = mean(currentLog.sinrDb,"omitnan");
    fifthPercentileSINRDb(k) = finitePercentile(currentLog.sinrDb,5);
    meanCQI(k) = mean(currentLog.cqi,"omitnan");
    meanBLER(k) = mean(currentLog.bler,"omitnan");
    meanThroughputMbps(k) = mean(currentLog.throughputMbps,"omitnan");
end
tableOut = table(scenarioID,scenario,meanRSRPDbm,meanSINRDb, ...
    fifthPercentileSINRDb,meanCQI,meanBLER,meanThroughputMbps);
end

function fig = createS4Figure( ...
        logS1,logS2,logS4,attackMask,recovery,residualLoss,defenseTable)
fig = figure(Name="S4 Point-Null Defense", ...
    Color="white",Position=[100 100 1450 780]);
layout = tiledlayout(fig,2,2,TileSpacing="compact",Padding="compact");
title(layout,"S4: Quantized 64-element point-null defense", ...
    FontSize=16,FontWeight="bold");
activeFrames = find(attackMask);
attackStart = activeFrames(1);
attackStop = activeFrames(end);

ax1 = nexttile(layout);
hold(ax1,"on");
plot(ax1,logS1.frame,logS1.sinrDb,Color=[0.10 0.55 0.28], ...
    LineWidth=1.1,DisplayName="S1");
plot(ax1,logS2.frame,logS2.sinrDb,Color=[0.84 0.18 0.18], ...
    LineWidth=1.1,DisplayName="S2");
plot(ax1,logS4.frame,logS4.sinrDb,Color=[0.55 0.32 0.75], ...
    LineWidth=1.2,DisplayName="S4");
xline(ax1,attackStart,"k--",HandleVisibility="off");
xline(ax1,attackStop,"k--",HandleVisibility="off");
hold(ax1,"off");
grid(ax1,"on");
xlabel(ax1,"Frame");
ylabel(ax1,"SINR (dB)");
title(ax1,"Paired SINR");
legend(ax1,Location="best");

ax2 = nexttile(layout);
hold(ax2,"on");
plot(ax2,logS4.frame,recovery,Color=[0.10 0.45 0.80], ...
    LineWidth=1.1,DisplayName="Recovery over S2");
plot(ax2,logS4.frame,residualLoss,Color=[0.65 0.20 0.65], ...
    LineWidth=1.1,DisplayName="Residual loss from S1");
yline(ax2,0,"k-");
hold(ax2,"off");
grid(ax2,"on");
xlabel(ax2,"Frame");
ylabel(ax2,"SINR difference (dB)");
title(ax2,"Recovery and residual loss");
legend(ax2,Location="best");

ax3 = nexttile(layout);
hold(ax3,"on");
plot(ax3,logS4.frame,logS4.referenceMaximumMaliciousGainDb, ...
    Color=[0.84 0.18 0.18],LineWidth=1.1,DisplayName="S2 beam");
plot(ax3,logS4.frame,logS4.maximumMaliciousGainDb, ...
    Color=[0.55 0.32 0.75],LineWidth=1.1,DisplayName="S4 beam");
hold(ax3,"off");
grid(ax3,"on");
xlabel(ax3,"Frame");
ylabel(ax3,"Maximum malicious gain (dB)");
title(ax3,"Point-null depth after quantization");
legend(ax3,Location="best");

ax4 = nexttile(layout);
values = [defenseTable.S2AttackMeanSINRLossDb ...
    defenseTable.S4SINRRecoveryDb defenseTable.S4ResidualSINRLossDb];
barHandle = bar(ax4,categorical(["S2 attack loss" ...
    "S4 recovery" "S4 residual loss"]),values,FaceColor="flat");
barHandle.CData = [0.84 0.18 0.18;0.10 0.55 0.28;0.55 0.32 0.75];
yline(ax4,0,"k-");
grid(ax4,"on");
ylabel(ax4,"SINR (dB)");
title(ax4,"Active-attack effectiveness");
xtickangle(ax4,15);
end

function value = finitePercentile(data,percent)
data = double(data(:));
data = data(isfinite(data));
if isempty(data)
    value = NaN;
else
    value = prctile(data,percent);
end
end
