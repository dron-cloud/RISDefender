function results = runS6ProposedJointOptimizationStudy(outputFolder,cfg)
%RUNS6PROPOSEDJOINTOPTIMIZATIONSTUDY Joint O-RU and authorized-RIS defense.
%
% The controller does not know the UE location. It uses the S1 measured best
% beam as the desired-direction proxy. For U-RIS geometry, it uses either the
% configured controller-visible localization estimates or, only when explicitly
% enabled, the true U-RIS geometry. It suppresses illumination toward estimated
% malicious-RIS directions and preserves both
% the measured serving-beam response and illumination of the authorized RIS.
% The S1 authorized-RIS command already contains the learned RIS-to-UE phase
% alignment. S6 applies only the common first-hop phase correction caused by
% changing the O-RU weight vector. The true UE position is used exclusively
% by the digital-twin plant for independent physical evaluation.

arguments
    outputFolder (1,1) string = fullfile( ...
        pwd,"results","S6_proposed_joint_optimization")
    cfg (1,1) struct = struct()
end

if isempty(fieldnames(cfg))
    cfg = defaultS6Config();
end

assert(lower(string(cfg.channel.backend))=="analytic", ...
    "oranRIS:S6RequiresAnalyticBackend", ...
    "S6 requires cfg.channel.backend to be analytic.");
assert(~isempty(which("runS2MaliciousRISNoDefenseStudy")), ...
    "oranRIS:MissingS2Runner", ...
    "Required function is missing: runS2MaliciousRISNoDefenseStudy");
assert(~isempty(which("createDigitalTwin")), ...
    "oranRIS:MissingDigitalTwin", ...
    "Required function is missing: createDigitalTwin");
assert(~isempty(which("deriveLinkKPMs")), ...
    "oranRIS:MissingKPMFunction", ...
    "Required function is missing: deriveLinkKPMs");

if ~isfolder(outputFolder)
    mkdir(outputFolder);
end

cfg.network.sendRISPackets = false;
cfg.network.sendCSIPackets = false;

% Preserve the experiment driver's geometry-access policy. Do not force the
% controller to use hidden plant geometry. Standalone/default S6 may still set
% controllerKnowsGeometry=true explicitly in defaultS6Config().
if ~isfield(cfg.untrustedRIS,"controllerKnowsGeometry")
    cfg.untrustedRIS.controllerKnowsGeometry = true;
end

numberOfMaliciousRISs = size(cfg.untrustedRIS.positions,2);

% Preserve the attack selected by the experiment driver.
cfg = validateCanonicalAttackConfiguration(cfg,numberOfMaliciousRISs);

options = getS6Options(cfg);

baselineFolder = fullfile(outputFolder,"S1_S2_reference");
baselineResults = runS2MaliciousRISNoDefenseStudy( ...
    baselineFolder,cfg);

cfgS6 = baselineResults.configS2;

% Re-apply controller-visible localization and geometry-access settings from
% the experiment driver. Older S1/S2 helpers may return a configuration that
% predates these fields or may modify them internally.
cfgS6.untrustedRIS.controllerKnowsGeometry = ...
    logical(cfg.untrustedRIS.controllerKnowsGeometry);
if isfield(cfg,"localization")
    cfgS6.localization = cfg.localization;
end

% Re-apply the canonical attack fields from the experiment driver in case an
% older S2 helper modified any of them internally while generating S1.
canonicalFields = [ ...
    "mode"
    "attackPhaseBits"
    "phaseBits"
    "randomSearchTrials"
    "randomSearchCandidates"
    "calibrationMode"
    "targetAmplitudeRatio"
    "referenceBeamIndex"];

for fieldIndex = 1:numel(canonicalFields)
    fieldName = canonicalFields(fieldIndex);
    if isfield(cfg.untrustedRIS,fieldName)
        cfgS6.untrustedRIS.(fieldName) = ...
            cfg.untrustedRIS.(fieldName);
    end
end

logS1 = baselineResults.logS1;
attackMask = logical(baselineResults.attackMask(:));

% IMPORTANT: rebuild S2 using the same canonical four-mode U-RIS model used
% for candidate probing and validation. This removes dependence on an older
% S2 attack implementation and guarantees that S2 and RISDefender see the
% same attacker.
logS2 = rebuildCanonicalS2Log(cfgS6,logS1,attackMask);

fprintf("Running S6 proposed joint optimization...\n");
logS6 = runJointController(cfgS6,logS1,logS2,attackMask,options);

inactiveMask = ~attackMask;
fallbackMask = attackMask & logS6.fallback;
assert(max(abs(logS6.sinrDb(inactiveMask)- ...
    logS1.sinrDb(inactiveMask)))<1e-10, ...
    "oranRIS:S6InactiveAnchorMismatch", ...
    "S6 must exactly reproduce S1 outside the attack interval.");
if any(fallbackMask)
    assert(max(abs(logS6.sinrDb(fallbackMask)- ...
        logS2.sinrDb(fallbackMask)))<1e-10, ...
        "oranRIS:S6FallbackAnchorMismatch", ...
        "S6 fallback frames must exactly reproduce S2.");
end

attackLossDb = logS1.sinrDb(:)-logS2.sinrDb(:);
recoveryDb = logS6.sinrDb(:)-logS2.sinrDb(:);
residualLossDb = logS1.sinrDb(:)-logS6.sinrDb(:);
throughputRecoveryMbps = ...
    logS6.throughputMbps(:)-logS2.throughputMbps(:);

meanAttackLossDb = mean(attackLossDb(attackMask),"omitnan");
meanRecoveryDb = mean(recoveryDb(attackMask),"omitnan");
if meanAttackLossDb>0.05
    mitigationPercent = 100*meanRecoveryDb/meanAttackLossDb;
else
    mitigationPercent = NaN;
end

summaryTable = buildSummaryTable(logS1,logS2,logS6);
defenseTable = table( ...
    sum(attackMask), ...
    meanAttackLossDb, ...
    meanRecoveryDb, ...
    mean(residualLossDb(attackMask),"omitnan"), ...
    mitigationPercent, ...
    mean(throughputRecoveryMbps(attackMask),"omitnan"), ...
    mean(logS2.bler(attackMask)-logS6.bler(attackMask),"omitnan"), ...
    100*mean(recoveryDb(attackMask)>0), ...
    mean(logS6.referenceMaximumMaliciousGainDb(attackMask),"omitnan"), ...
    mean(logS6.maximumMaliciousGainDb(attackMask),"omitnan"), ...
    mean(logS6.nullReductionDb(attackMask),"omitnan"), ...
    mean(logS6.nominalDesiredLossDb(attackMask),"omitnan"), ...
    mean(logS6.measuredRecoveryDb(attackMask),"omitnan"), ...
    mean(logS6.numberOfCSIRSProbes(attackMask),"omitnan"), ...
    100*mean(logS6.commandAccepted(attackMask)), ...
    100*mean(logS6.fallback(attackMask)), ...
    finitePercentile(logS6.controlLatencyMs(attackMask),95), ...
    'VariableNames',{ ...
    'ActiveFrames','S2AttackMeanSINRLossDb','S6SINRRecoveryDb', ...
    'S6ResidualSINRLossDb','S6MitigationPercent', ...
    'S6ThroughputRecoveryMbps','S6BLERReduction', ...
    'FramesWithPositiveRecoveryPercent', ...
    'ReferenceMaximumMaliciousGainDb','S6MaximumMaliciousGainDb', ...
    'MeanNullReductionDb','MeanNominalDesiredLossDb', ...
    'MeanMeasuredSelectionMarginDb','MeanCSIRSProbesPerActiveFrame', ...
    'AcceptedCommandPercent','FallbackPercent','P95ControlLatencyMs'});
defenseTable.LLMCandidateProbedFramePercent = ...
    100*mean(logS6.llmCandidateProbed(attackMask));
defenseTable.LLMGeneratedWeightsAppliedPercent = ...
    100*mean(logS6.llmGeneratedWeightsApplied(attackMask));
defenseTable.MeanEffectiveMinimumNullReductionDb = mean( ...
    logS6.effectiveMinimumNullReductionDb(attackMask),"omitnan");
defenseTable.MeanFeasibleCandidateCount = mean( ...
    logS6.feasibleCandidateCount(attackMask),"omitnan");
defenseTable.MeanShortlistCandidateCount = mean( ...
    logS6.shortlistCandidateCount(attackMask),"omitnan");
defenseTable.MeanBestProbedRecoveryDb = mean( ...
    logS6.bestProbedRecoveryDb(attackMask),"omitnan");
defenseTable.AllMaliciousRISAcceptableFramePercent = ...
    100*mean(logS6.allMaliciousRISAcceptable(attackMask));
defenseTable.MaximumAllowedMaliciousGainDb = ...
    options.maximumAllowedMaliciousGainDb;
defenseTable.MinimumPerRISReductionDb = ...
    options.minimumPerRISReductionDb;

nullTable = table( ...
    (1:numberOfMaliciousRISs).', ...
    logS6.maliciousAnglesDeg(1,:).', ...
    logS6.maliciousAnglesDeg(2,:).', ...
    mean(logS6.referenceMaliciousGainDb(:,attackMask),2,"omitnan"), ...
    mean(logS6.maliciousGainDb(:,attackMask),2,"omitnan"), ...
    'VariableNames',{ ...
    'MaliciousRISIndex','AzimuthDeg','ElevationDeg', ...
    'ReferenceGainDb','S6JointGainDb'});
nullTable.NullReductionDb = ...
    nullTable.ReferenceGainDb-nullTable.S6JointGainDb;
nullTable.WorstAppliedGainDb = max( ...
    logS6.maliciousGainDb(:,attackMask),[],2);
nullTable.MeanRemainingPowerPercent = mean( ...
    logS6.remainingPowerPercent(:,attackMask),2,"omitnan");
nullTable.PassesAbsoluteGainLimitFramePercent = 100*mean( ...
    logS6.passesAbsoluteGainLimit(:,attackMask),2);
nullTable.PassesRelativeReductionFramePercent = 100*mean( ...
    logS6.passesRelativeReductionTarget(:,attackMask),2);
nullTable.AcceptableFramePercent = 100*mean( ...
    logS6.perRISAcceptable(:,attackMask),2);

pairedTable = table( ...
    logS6.frame(:),attackMask,logS1.beam(:),logS6.seedBeam(:), ...
    logS1.sinrDb(:),logS2.sinrDb(:),logS6.sinrDb(:), ...
    attackLossDb,recoveryDb,residualLossDb, ...
    logS6.referenceMaximumMaliciousGainDb(:), ...
    logS6.maximumMaliciousGainDb(:),logS6.nullReductionDb(:), ...
    logS6.nominalDesiredLossDb(:),logS6.commandAccepted(:), ...
    logS6.measuredRecoveryDb(:),logS6.numberOfCSIRSProbes(:), ...
    logS6.fallback(:),logS6.controlLatencyMs(:), ...
    'VariableNames',{ ...
    'Frame','AttackActive','S1Beam','S6SeedBeam','S1SINRDb', ...
    'S2SINRDb','S6SINRDb','AttackLossDb','S6RecoveryDb', ...
    'S6ResidualLossDb','ReferenceMaximumMaliciousGainDb', ...
    'S6MaximumMaliciousGainDb','NullReductionDb', ...
    'NominalDesiredLossDb','CommandAccepted','MeasuredSelectionMarginDb', ...
    'NumberOfCSIRSProbes','Fallback','ControlLatencyMs'});
pairedTable.CandidateSource = logS6.candidateSource;
pairedTable.CandidateVariant = logS6.candidateVariant;
pairedTable.StrategyIndex = logS6.strategyIndex;
pairedTable.DeterministicStrategyIndex = logS6.deterministicStrategyIndex;
pairedTable.LLMStrategyIndex = logS6.llmStrategyIndex;
pairedTable.LLMCandidateProbed = logS6.llmCandidateProbed;
pairedTable.LLMGeneratedWeightsApplied = ...
    logS6.llmGeneratedWeightsApplied;
pairedTable.EffectiveMinimumNullReductionDb = ...
    logS6.effectiveMinimumNullReductionDb;
pairedTable.FeasibleCandidateCount = logS6.feasibleCandidateCount;
pairedTable.ShortlistCandidateCount = logS6.shortlistCandidateCount;
pairedTable.BestProbedRecoveryDb = logS6.bestProbedRecoveryDb;
pairedTable.AllMaliciousRISAcceptable = ...
    logS6.allMaliciousRISAcceptable;
pairedTable.SelectionMeasuredRecoveryDb = ...
    logS6.selectionMeasuredRecoveryDb;
pairedTable.SelectionPerformed = ...
    logS6.selectionPerformed;
pairedTable.IndependentValidationPerformed = ...
    logS6.independentValidationPerformed;
pairedTable.ValidationPassed = ...
    logS6.validationPassed;
pairedTable.DeploymentConditionsPassed = ...
    logS6.deploymentConditionsPassed;
pairedTable.SelectedCandidateExists = ...
    logS6.selectedCandidateExists;
pairedTable.CandidateApplied = ...
    logS6.candidateApplied;
pairedTable.FallbackInvoked = ...
    logS6.fallbackInvoked;
pairedTable.ServingRetained = ...
    logS6.servingRetained;
pairedTable.HarmfulDeployment = ...
    logS6.harmfulDeployment;

enablePlots = true;
if isfield(cfg,"output") && isstruct(cfg.output) && ...
        isfield(cfg.output,"enablePlots")
    enablePlots = logical(cfg.output.enablePlots);
end

if enablePlots
    comparisonFigure = createS6Figure( ...
        logS1,logS2,logS6,attackMask,recoveryDb,residualLossDb,defenseTable);

    exportgraphics(comparisonFigure, ...
        fullfile(outputFolder,"S6_proposed_joint_optimization.png"), ...
        Resolution=300);
    exportgraphics(comparisonFigure, ...
        fullfile(outputFolder,"S6_proposed_joint_optimization.pdf"), ...
        ContentType="vector");
    savefig(comparisonFigure, ...
        fullfile(outputFolder,"S6_proposed_joint_optimization.fig"));
else
    comparisonFigure = [];
end

writetable(summaryTable,fullfile(outputFolder,"S1_S2_S6_summary.csv"));
writetable(defenseTable,fullfile(outputFolder,"S6_defense_effect.csv"));
writetable(nullTable,fullfile(outputFolder,"S6_malicious_gains.csv"));
writetable(pairedTable,fullfile(outputFolder,"S6_paired_frames.csv"));

results = struct;
results.scenarioID = "S6";
results.configS6 = cfgS6;
results.options = options;
results.ueLocationAvailableToController = false;
results.controllerGeometrySource = logS6.controllerGeometrySource;
results.controllerInputs = [ ...
    "S1 measured serving-beam index" ...
    "S1 measured authorized-RIS phase command" ...
    "Authorized-RIS location" ...
    "Controller-visible U-RIS location estimates" ...
    "CSI-RS SINR measurements and UE feedback" ...
    "O-RU array and phase-quantization constraints"];
results.logS1 = logS1;
results.logS2 = logS2;
results.logS6 = logS6;
results.attackMask = attackMask;
results.summaryTable = summaryTable;
results.defenseTable = defenseTable;
results.nullTable = nullTable;
results.perRISResultsTable = nullTable;
results.pairedTable = pairedTable;
results.figure = comparisonFigure;
results.outputFolder = outputFolder;

save(fullfile(outputFolder,"S6_proposed_joint_results.mat"), ...
    "results","-v7.3");

disp(summaryTable);
disp(defenseTable);
disp(nullTable);
fprintf("S6 results saved in:\n%s\n",outputFolder);
end

function cfg = defaultS6Config()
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

function options = getS6Options(cfg)
options.numberOfTradeoffPoints = getOption(cfg, ...
    "numberOfTradeoffPoints",21);
options.maximumAllowedMaliciousGainDb = getOption(cfg, ...
    "maximumAllowedMaliciousGainDb",-25.0);
options.minimumPerRISReductionDb = getOption(cfg, ...
    "minimumPerRISReductionDb",3.0);
options.maximumServingBeamLossDb = getOption(cfg, ...
    "maximumDesiredLossDb",1.0);
options.maximumAuthorizedRISIlluminationLossDb = getOption(cfg, ...
    "maximumAuthorizedRISIlluminationLossDb",1.0);
% Geometry-ranking weights: lambda_L, lambda_M, and lambda_C.
options.scoreAuthorizedRISWeight = getOption(cfg, ...
    "scoreAuthorizedRISWeight",getOption(cfg,"authorizedRISWeight",0.75));
options.scoreSuppressionWeight = getOption(cfg, ...
    "scoreSuppressionWeight",getOption(cfg,"nullPenaltyWeight",0.20));
options.scoreCommandCostWeight = getOption(cfg, ...
    "scoreCommandCostWeight",0.04);
options.defaultSynthesisAuthorizedRISWeight = getOption(cfg, ...
    "defaultSynthesisAuthorizedRISWeight",0.75);
options.maximumCandidateCount = getOption(cfg,"maximumCandidateCount",Inf);
options.shortlistSize = getOption(cfg,"shortlistSize",8);
options.minimumMeasuredRecoveryDb = getOption(cfg, ...
    "minimumMeasuredRecoveryDb",0.05);
options.measurementNoiseStdDb = getOption(cfg, ...
    "measurementNoiseStdDb",0.02);
legacyProbeRepetitions = getOption(cfg,"numberOfProbeRepetitions",3);
options.numberOfSelectionRepetitions = getOption(cfg, ...
    "numberOfSelectionRepetitions",legacyProbeRepetitions);
options.numberOfValidationRepetitions = getOption(cfg, ...
    "numberOfValidationRepetitions",legacyProbeRepetitions);
options.regularizationParameter = getOption(cfg, ...
    "regularizationParameter",1e-3);
options.includeDeterministicCandidates = logical(getOption(cfg, ...
    "includeDeterministicCandidates",true));
options.maximumPhaseOptimizationSweeps = getOption(cfg, ...
    "maximumPhaseOptimizationSweeps",4);
assert(options.numberOfTradeoffPoints>=1);
assert(isfinite(options.maximumAllowedMaliciousGainDb));
assert(options.minimumPerRISReductionDb>=0 && ...
    isfinite(options.minimumPerRISReductionDb));
assert(options.maximumServingBeamLossDb>=0);
assert(options.maximumAuthorizedRISIlluminationLossDb>=0);
assert(options.scoreAuthorizedRISWeight>=0);
assert(options.scoreSuppressionWeight>=0);
assert(options.scoreCommandCostWeight>=0);
assert(options.shortlistSize>=1 && mod(options.shortlistSize,1)==0);
assert(options.minimumMeasuredRecoveryDb>=0);
assert(options.measurementNoiseStdDb>=0);
assert(options.numberOfSelectionRepetitions>=1 && ...
    mod(options.numberOfSelectionRepetitions,1)==0);
assert(options.numberOfValidationRepetitions>=1 && ...
    mod(options.numberOfValidationRepetitions,1)==0);
assert(options.regularizationParameter>0 && ...
    isfinite(options.regularizationParameter));
assert(options.maximumPhaseOptimizationSweeps>=1 && ...
    mod(options.maximumPhaseOptimizationSweeps,1)==0);
end

function value = getOption(cfg,name,defaultValue)
value = defaultValue;
if isfield(cfg,"defense") && isfield(cfg.defense,name)
    value = double(cfg.defense.(name));
end
end

function log = runJointController(cfg,logS1,logS2,attackMask,options)
rng(cfg.randomSeed,"twister");
twin = createDigitalTwin(cfg);
rq3 = getRQ3Flags(cfg);
numberOfFrames = cfg.numFrames;
numberOfAntennas = cfg.oru.numElements;
numberOfRISElements = cfg.ris.numElements;
phaseStepRIS = 2*pi/(2^cfg.ris.phaseBits);

% Resolve only the geometry visible to the controller. The hidden plant and
% canonical attacker continue to use cfg.untrustedRIS.positions.
[controllerURISPositionEstimateM,controllerGeometrySource] = ...
    resolveControllerURISPositions(cfg);

[~,maliciousAnglesDeg] = rangeangle( ...
    controllerURISPositionEstimateM,cfg.position.oru);
numberOfMaliciousRISs = size(maliciousAnglesDeg,2);
maliciousSteering = complex(zeros(numberOfAntennas,numberOfMaliciousRISs));
for m = 1:numberOfMaliciousRISs
    steering = twin.oruSteering(cfg.fc,maliciousAnglesDeg(:,m));
    maliciousSteering(:,m) = steering/norm(steering,2);
end
[~,authorizedRISAngleDeg] = rangeangle( ...
    cfg.position.ris,cfg.position.oru);
authorizedRISSteering = twin.oruSteering(cfg.fc,authorizedRISAngleDeg);
authorizedRISSteering = authorizedRISSteering/norm(authorizedRISSteering,2);

[candidateWeights,candidateSeedBeam,candidateBlend, ...
    candidateIsLLM,candidateStrategyIndex,candidateVariant] = ...
    buildCandidatePool(twin,cfg,maliciousSteering, ...
    authorizedRISSteering,options);
numberOfCandidates = size(candidateWeights,2);
fprintf("S6 candidate beams per active frame: %d\n",numberOfCandidates);

log.frame = (1:numberOfFrames).';
log.seedBeam = zeros(numberOfFrames,1);
log.blend = zeros(numberOfFrames,1);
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
log.commandAccepted = false(numberOfFrames,1);
log.fallback = false(numberOfFrames,1);
log.safetyStatus = strings(numberOfFrames,1);
log.predictedRecoveryDb = zeros(numberOfFrames,1);
log.nominalDesiredLossDb = zeros(numberOfFrames,1);
log.servingBeamLossDb = zeros(numberOfFrames,1);
log.authorizedRISIlluminationLossDb = zeros(numberOfFrames,1);
log.controllerScore = zeros(numberOfFrames,1);
log.measuredRecoveryDb = zeros(numberOfFrames,1);
log.numberOfCSIRSProbes = zeros(numberOfFrames,1);
log.maliciousGainDb = nan(numberOfMaliciousRISs,numberOfFrames);
log.referenceMaliciousGainDb = nan(numberOfMaliciousRISs,numberOfFrames);
log.perRISReductionDb = zeros(numberOfMaliciousRISs,numberOfFrames);
log.remainingPowerPercent = 100*ones(numberOfMaliciousRISs,numberOfFrames);
log.perRISAcceptable = false(numberOfMaliciousRISs,numberOfFrames);
log.allMaliciousRISAcceptable = false(numberOfFrames,1);
log.passesAbsoluteGainLimit = false(numberOfMaliciousRISs,numberOfFrames);
log.passesRelativeReductionTarget = false(numberOfMaliciousRISs,numberOfFrames);
log.maximumMaliciousGainDb = nan(numberOfFrames,1);
log.referenceMaximumMaliciousGainDb = nan(numberOfFrames,1);
log.nullReductionDb = zeros(numberOfFrames,1);
log.effectiveMinimumNullReductionDb = zeros(numberOfFrames,1);
log.feasibleCandidateCount = zeros(numberOfFrames,1);
log.shortlistCandidateCount = zeros(numberOfFrames,1);
log.bestProbedRecoveryDb = zeros(numberOfFrames,1);
log.selectionMeasuredRecoveryDb = nan(numberOfFrames,1);
log.selectionPerformed = false(numberOfFrames,1);
log.independentValidationPerformed = false(numberOfFrames,1);
log.validationPassed = false(numberOfFrames,1);
log.deploymentConditionsPassed = false(numberOfFrames,1);
log.selectedCandidateExists = false(numberOfFrames,1);
log.candidateApplied = false(numberOfFrames,1);
log.fallbackInvoked = false(numberOfFrames,1);
log.servingRetained = false(numberOfFrames,1);
log.harmfulDeployment = false(numberOfFrames,1);
log.candidateSource = strings(numberOfFrames,1);
log.candidateVariant = strings(numberOfFrames,1);
log.strategyIndex = zeros(numberOfFrames,1);
log.deterministicStrategyIndex = zeros(numberOfFrames,1);
log.llmStrategyIndex = zeros(numberOfFrames,1);
log.llmCandidateProbed = false(numberOfFrames,1);
log.llmGeneratedWeightsApplied = false(numberOfFrames,1);

for frame = 1:numberOfFrames
    timerValue = tic;
    referenceBeam = uint16(logS1.beam(frame));
    referenceWeights = twin.beamWeights(:,double(referenceBeam));
    referenceWeights = referenceWeights/norm(referenceWeights,2);
    referencePhase = uint8(logS1.phaseIndex(:,frame));
    referenceCoeff = exp(1j*phaseStepRIS*double(referencePhase));
    referenceGainDb = steeringGainDb(maliciousSteering,referenceWeights);

    if attackMask(frame)
        % Stage 1: geometry-based feasibility and ranking relative to the
        % current serving command. No UE coordinate is exposed here.
        referenceAuthorizedResponse = ...
            authorizedRISSteering'*referenceWeights;
        candidateScore = -inf(numberOfCandidates,1);
        candidateServingLossDb = inf(numberOfCandidates,1);
        candidateAuthorizedLossDb = inf(numberOfCandidates,1);
        candidateNullReductionDb = -inf(numberOfCandidates,1);
        candidateMinimumSpatialMarginDb = -inf(numberOfCandidates,1);
        candidateFeasible = false(numberOfCandidates,1);

        for candidateIndex = 1:numberOfCandidates
            weights = candidateWeights(:,candidateIndex);
            gainDb = steeringGainDb(maliciousSteering,weights);
            perRISReductionDb = referenceGainDb-gainDb;
            perRISSpatialMarginDb = max( ...
                options.maximumAllowedMaliciousGainDb-gainDb, ...
                perRISReductionDb-options.minimumPerRISReductionDb);
            minimumSpatialMarginDb = min(perRISSpatialMarginDb);

            servingRetention = max(abs(referenceWeights'*weights)^2, ...
                realmin("double"));
            servingBeamLossDb = -10*log10(servingRetention);

            candidateAuthorizedResponse = authorizedRISSteering'*weights;
            authorizedRetention = abs(candidateAuthorizedResponse)^2/max( ...
                abs(referenceAuthorizedResponse)^2,realmin("double"));
            authorizedRISLossDb = ...
                -10*log10(max(authorizedRetention,realmin("double")));

            normalizedRISPhaseChange = abs(angle(exp(1j*( ...
                angle(referenceAuthorizedResponse)- ...
                angle(candidateAuthorizedResponse)))))/pi;
            commandChangeCost = 0.5*double( ...
                candidateSeedBeam(candidateIndex)~=double(referenceBeam))+ ...
                0.5*normalizedRISPhaseChange;

            authorizedPenaltyWeight = options.scoreAuthorizedRISWeight;
            if rq3.disableAuthorizedRISPreservation
                authorizedPenaltyWeight = 0;
            end

            score = -servingBeamLossDb- ...
                authorizedPenaltyWeight*max(0,authorizedRISLossDb)+ ...
                options.scoreSuppressionWeight*minimumSpatialMarginDb- ...
                options.scoreCommandCostWeight*commandChangeCost;

            candidateScore(candidateIndex) = score;
            candidateServingLossDb(candidateIndex) = servingBeamLossDb;
            candidateAuthorizedLossDb(candidateIndex) = authorizedRISLossDb;
            candidateNullReductionDb(candidateIndex) = ...
                max(referenceGainDb)-max(gainDb);
            candidateMinimumSpatialMarginDb(candidateIndex) = ...
                minimumSpatialMarginDb;
            passesServing = ...
                servingBeamLossDb<=options.maximumServingBeamLossDb;

            passesAuthorized = ...
                authorizedRISLossDb<= ...
                options.maximumAuthorizedRISIlluminationLossDb;

            passesPerRIS = ...
                minimumSpatialMarginDb>=0;

            if rq3.disableAuthorizedRISPreservation
                passesAuthorized = true;
            end

            if rq3.disablePerRISValidation
                passesPerRIS = true;
            end

            candidateFeasible(candidateIndex) = ...
                passesServing && passesAuthorized && passesPerRIS;
        end

        effectiveMinimumNullReductionDb = options.minimumPerRISReductionDb;
        shortlist = selectTopKCandidates( ...
            candidateScore,candidateFeasible,options.shortlistSize);

        % The current serving command is the S1 command replayed under the
        % same canonical U-RIS attack used for candidate evaluation.
        replayAttacked = evaluateAnalyticAction( ...
            cfg,twin,frame,referenceWeights,referenceCoeff,true);

        best = struct;
        bestCandidateMeasuredSINRDb = NaN;
        servingSelectionSINRDb = NaN;
        selectionMeasuredRecoveryDb = NaN;
        selectionPerformed = false;
        independentValidationPerformed = false;
        validationPassed = false;
        deploymentConditionsPassed = false;
        selectedCandidateExists = false;
        fallbackInvoked = false;
        servingRetained = false;

        % -------------------------------------------------------------
        % Stage 2: candidate selection
        % -------------------------------------------------------------

        if ~isempty(shortlist)

            if rq3.geometryOnlySelection

                % Geometry-only ablation: choose the highest geometry-ranked
                % feasible candidate. No CSI-RS selection or independent
                % validation is used.
                candidateIndex = shortlist(1);
                weights = candidateWeights(:,candidateIndex);

                candidateAuthorizedResponse = ...
                    authorizedRISSteering'*weights;

                commonPhaseCorrection = ...
                    angle(referenceAuthorizedResponse)- ...
                    angle(candidateAuthorizedResponse);

                candidatePhase = uint8(mod(round( ...
                    (angle(referenceCoeff)+commonPhaseCorrection)/ ...
                    phaseStepRIS),2^cfg.ris.phaseBits));

                candidateCoeff = ...
                    exp(1j*phaseStepRIS*double(candidatePhase));

                trialPlantMetrics = ...
                    evaluateAnalyticAction( ...
                    cfg,twin,frame,weights,candidateCoeff,true);

                bestCandidateMeasuredSINRDb = ...
                    trialPlantMetrics.sinrDb;

                best.index = candidateIndex;
                best.weights = weights;
                best.risCoeff = candidateCoeff;
                best.risPhaseIndex = candidatePhase;
                best.plantMetrics = trialPlantMetrics;
                best.gainDb = steeringGainDb(maliciousSteering,weights);
                best.nullReductionDb = ...
                    candidateNullReductionDb(candidateIndex);
                best.servingBeamLossDb = ...
                    candidateServingLossDb(candidateIndex);
                best.authorizedRISLossDb = ...
                    candidateAuthorizedLossDb(candidateIndex);
                best.seedBeam = candidateSeedBeam(candidateIndex);
                best.blend = candidateBlend(candidateIndex);
                best.controllerScore = candidateScore(candidateIndex);
                best.isLLM = candidateIsLLM(candidateIndex);
                best.strategyIndex = candidateStrategyIndex(candidateIndex);
                best.variant = candidateVariant(candidateIndex);

                selectedCandidateExists = true;

                % Plant-side diagnostic only. Geometry-only does not use
                % this value for candidate selection or deployment.
                selectionMeasuredRecoveryDb = ...
                    best.plantMetrics.sinrDb-replayAttacked.sinrDb;

            else

                bestCandidateMeasuredSINRDb = -Inf;

                for shortlistIndex = 1:numel(shortlist)

                    candidateIndex = shortlist(shortlistIndex);
                    weights = candidateWeights(:,candidateIndex);

                    candidateAuthorizedResponse = ...
                        authorizedRISSteering'*weights;

                    commonPhaseCorrection = ...
                        angle(referenceAuthorizedResponse)- ...
                        angle(candidateAuthorizedResponse);

                    candidatePhase = uint8(mod(round( ...
                        (angle(referenceCoeff)+commonPhaseCorrection)/ ...
                        phaseStepRIS),2^cfg.ris.phaseBits));

                    candidateCoeff = ...
                        exp(1j*phaseStepRIS*double(candidatePhase));

                    trialPlantMetrics = ...
                        evaluateAnalyticAction( ...
                        cfg,twin,frame,weights,candidateCoeff,true);

                    trialMeasuredSINRDb = ...
                        measureSINRUsingCSIRS( ...
                        trialPlantMetrics.sinrDb, ...
                        options, ...
                        options.numberOfSelectionRepetitions);

                    if trialMeasuredSINRDb>bestCandidateMeasuredSINRDb

                        bestCandidateMeasuredSINRDb = ...
                            trialMeasuredSINRDb;

                        best.index = candidateIndex;
                        best.weights = weights;
                        best.risCoeff = candidateCoeff;
                        best.risPhaseIndex = candidatePhase;
                        best.plantMetrics = trialPlantMetrics;
                        best.gainDb = ...
                            steeringGainDb(maliciousSteering,weights);
                        best.nullReductionDb = ...
                            candidateNullReductionDb(candidateIndex);
                        best.servingBeamLossDb = ...
                            candidateServingLossDb(candidateIndex);
                        best.authorizedRISLossDb = ...
                            candidateAuthorizedLossDb(candidateIndex);
                        best.seedBeam = ...
                            candidateSeedBeam(candidateIndex);
                        best.blend = ...
                            candidateBlend(candidateIndex);
                        best.controllerScore = ...
                            candidateScore(candidateIndex);
                        best.isLLM = ...
                            candidateIsLLM(candidateIndex);
                        best.strategyIndex = ...
                            candidateStrategyIndex(candidateIndex);
                        best.variant = ...
                            candidateVariant(candidateIndex);

                    end
                end

                servingSelectionSINRDb = ...
                    measureSINRUsingCSIRS( ...
                    replayAttacked.sinrDb, ...
                    options, ...
                    options.numberOfSelectionRepetitions);

                selectionMeasuredRecoveryDb = ...
                    bestCandidateMeasuredSINRDb- ...
                    servingSelectionSINRDb;

                selectionPerformed = true;
                selectedCandidateExists = true;

            end
        end

        % -------------------------------------------------------------
        % Stage 3: independent measurement validation
        % -------------------------------------------------------------

        if isfield(best,"weights")

            if rq3.geometryOnlySelection

                % Geometry-only intentionally performs no measurement-based
                % validation. The plant-side recovery is logged only for
                % analysis and is not used by the controller.
                measuredRecoveryDb = ...
                    best.plantMetrics.sinrDb-replayAttacked.sinrDb;

                validationPassed = false;
                independentValidationPerformed = false;

            elseif rq3.disableIndependentValidation

                % Reuse the Stage-2 selection comparison as the deployment
                % test. No fresh validation measurements are collected.
                measuredRecoveryDb = ...
                    selectionMeasuredRecoveryDb;

                validationPassed = ...
                    measuredRecoveryDb>= ...
                    options.minimumMeasuredRecoveryDb;

                independentValidationPerformed = false;

            else

                candidateValidationSINRDb = ...
                    measureSINRUsingCSIRS( ...
                    best.plantMetrics.sinrDb, ...
                    options, ...
                    options.numberOfValidationRepetitions);

                servingValidationSINRDb = ...
                    measureSINRUsingCSIRS( ...
                    replayAttacked.sinrDb, ...
                    options, ...
                    options.numberOfValidationRepetitions);

                measuredRecoveryDb = ...
                    candidateValidationSINRDb- ...
                    servingValidationSINRDb;

                validationPassed = ...
                    measuredRecoveryDb>= ...
                    options.minimumMeasuredRecoveryDb;

                independentValidationPerformed = true;

            end

            bestProbedRecoveryDb = ...
                best.plantMetrics.sinrDb-replayAttacked.sinrDb;

        else

            measuredRecoveryDb = -Inf;
            bestProbedRecoveryDb = NaN;
            validationPassed = false;

        end

        % -------------------------------------------------------------
        % Per-U-RIS deployment conditions
        % -------------------------------------------------------------

        if isfield(best,"weights")

            bestPerRISReductionDb = ...
                referenceGainDb-best.gainDb;

            bestPassesAbsoluteGainLimit = ...
                best.gainDb<= ...
                options.maximumAllowedMaliciousGainDb;

            bestPassesRelativeReductionTarget = ...
                bestPerRISReductionDb>= ...
                options.minimumPerRISReductionDb;

            bestPerRISAcceptable = ...
                bestPassesAbsoluteGainLimit | ...
                bestPassesRelativeReductionTarget;

            bestAllRISAcceptable = ...
                all(bestPerRISAcceptable);

        else

            bestPerRISReductionDb = ...
                zeros(numberOfMaliciousRISs,1);

            bestPassesAbsoluteGainLimit = ...
                false(numberOfMaliciousRISs,1);

            bestPassesRelativeReductionTarget = ...
                false(numberOfMaliciousRISs,1);

            bestPerRISAcceptable = ...
                false(numberOfMaliciousRISs,1);

            bestAllRISAcceptable = false;

        end

        if rq3.disablePerRISValidation
            spatialDeploymentPassed = isfield(best,"weights");
        else
            spatialDeploymentPassed = bestAllRISAcceptable;
        end

        if rq3.geometryOnlySelection
            recoveryDeploymentPassed = isfield(best,"weights");
        else
            recoveryDeploymentPassed = validationPassed;
        end

        deploymentConditionsPassed = ...
            isfield(best,"weights") && ...
            recoveryDeploymentPassed && ...
            spatialDeploymentPassed;

        % -------------------------------------------------------------
        % Stage 4: deployment / fallback
        % -------------------------------------------------------------

        applyCandidate = deploymentConditionsPassed;

        if rq3.disableFallback && isfield(best,"weights")
            applyCandidate = true;
        end

        if applyCandidate

            attackedMetrics = best.plantMetrics;

            replayNominal = ...
                evaluateAnalyticAction( ...
                cfg,twin,frame,referenceWeights,referenceCoeff,false);

            nominalMetrics = ...
                evaluateAnalyticAction( ...
                cfg,twin,frame,best.weights,best.risCoeff,false);

            recoveryDb = ...
                attackedMetrics.sinrDb-replayAttacked.sinrDb;

            nominalLossDb = ...
                replayNominal.sinrDb-nominalMetrics.sinrDb;

            appliedWeights = best.weights;
            appliedCoeff = best.risCoeff;
            appliedPhase = best.risPhaseIndex;

            relativePowerRatio = ...
                attackedMetrics.receivedPowerW / ...
                max( ...
                replayAttacked.receivedPowerW, ...
                realmin("double"));

            metrics = ...
                anchoredMetrics( ...
                logS2, ...
                frame, ...
                relativePowerRatio, ...
                cfg);

            selectedGainDb = best.gainDb;
            selectedPerRISReductionDb = bestPerRISReductionDb;
            selectedPassesAbsoluteGainLimit = ...
                bestPassesAbsoluteGainLimit;
            selectedPassesRelativeReductionTarget = ...
                bestPassesRelativeReductionTarget;
            selectedPerRISAcceptable = bestPerRISAcceptable;
            selectedAllRISAcceptable = bestAllRISAcceptable;
            selectedNullReductionDb = best.nullReductionDb;
            selectedRecoveryDb = recoveryDb;
            selectedNominalLossDb = nominalLossDb;
            selectedServingBeamLossDb = best.servingBeamLossDb;
            selectedAuthorizedRISLossDb = best.authorizedRISLossDb;
            selectedControllerScore = best.controllerScore;
            selectedSeedBeam = best.seedBeam;
            selectedBlend = best.blend;
            accepted = true;
            fallback = false;
            fallbackInvoked = false;
            servingRetained = false;
            selectedIsLLM = best.isLLM;
            selectedLLMStrategyIndex = best.strategyIndex;
            selectedVariant = best.variant;

            if rq3.geometryOnlySelection
                status = "geometry-only-applied";
            elseif deploymentConditionsPassed
                status = "candidate-validated";
            else
                status = "candidate-forced-no-fallback";
            end

        else

            appliedWeights = referenceWeights;
            appliedCoeff = referenceCoeff;
            appliedPhase = referencePhase;

            metrics = ...
                anchoredMetrics( ...
                logS2, ...
                frame, ...
                1, ...
                cfg);

            selectedGainDb = referenceGainDb;
            selectedPerRISReductionDb = ...
                zeros(numberOfMaliciousRISs,1);

            selectedPassesAbsoluteGainLimit = ...
                referenceGainDb<= ...
                options.maximumAllowedMaliciousGainDb;

            selectedPassesRelativeReductionTarget = ...
                false(numberOfMaliciousRISs,1);

            selectedPerRISAcceptable = ...
                selectedPassesAbsoluteGainLimit;

            selectedAllRISAcceptable = ...
                all(selectedPerRISAcceptable);

            selectedNullReductionDb = 0;
            selectedRecoveryDb = 0;
            selectedNominalLossDb = 0;
            selectedServingBeamLossDb = 0;
            selectedAuthorizedRISLossDb = 0;
            selectedControllerScore = 0;
            measuredRecoveryDb = 0;
            selectedSeedBeam = double(referenceBeam);
            selectedBlend = 0;
            accepted = false;
            servingRetained = true;
            selectedIsLLM = false;
            selectedLLMStrategyIndex = 0;
            selectedVariant = "serv";

            if rq3.disableFallback
                % No-fallback disables the fallback action. If no candidate
                % exists, the current serving state simply remains active.
                fallback = false;
                fallbackInvoked = false;
                status = "no-candidate-serving-retained";
            else
                fallback = true;
                fallbackInvoked = true;

                if isempty(shortlist)
                    status = "no-feasible-candidate-fallback";
                else
                    status = "validation-fallback";
                end
            end

        end

        % -------------------------------------------------------------
        % Measurement/probe accounting
        % -------------------------------------------------------------

        if rq3.geometryOnlySelection

            numberOfProbes = 0;

        else

            numberOfProbes = ...
                numel(shortlist) * ...
                options.numberOfSelectionRepetitions;

            if ~isempty(shortlist)

                % One serving-command Stage-2 measurement set.
                numberOfProbes = ...
                    numberOfProbes + ...
                    options.numberOfSelectionRepetitions;

                if ~rq3.disableIndependentValidation

                    % Independent candidate + serving validation sets.
                    numberOfProbes = ...
                        numberOfProbes + ...
                        2*options.numberOfValidationRepetitions;

                end
            end
        end

        llmCandidateProbed = ...
            any(candidateIsLLM(shortlist));

        feasibleCandidateCount = ...
            sum(candidateFeasible);

        shortlistCandidateCount = ...
            numel(shortlist);
    else
        appliedWeights = referenceWeights;
        appliedCoeff = referenceCoeff;
        appliedPhase = referencePhase;
        metrics = anchoredMetrics(logS1,frame,1,cfg);
        selectedGainDb = referenceGainDb;
        selectedPerRISReductionDb = zeros(numberOfMaliciousRISs,1);
        selectedPassesAbsoluteGainLimit = referenceGainDb<= ...
            options.maximumAllowedMaliciousGainDb;
        selectedPassesRelativeReductionTarget = false(numberOfMaliciousRISs,1);
        selectedPerRISAcceptable = selectedPassesAbsoluteGainLimit;
        selectedAllRISAcceptable = all(selectedPerRISAcceptable);
        selectedNullReductionDb = 0;
        selectedRecoveryDb = 0;
        selectedNominalLossDb = 0;
        selectedServingBeamLossDb = 0;
        selectedAuthorizedRISLossDb = 0;
        selectedControllerScore = 0;
        measuredRecoveryDb = 0;
        numberOfProbes = 0;
        selectedSeedBeam = double(referenceBeam);
        selectedBlend = 0;
        accepted = false;
        fallback = false;
        status = "S1-serving-command";
        selectedIsLLM = false;
        selectedLLMStrategyIndex = 0;
        selectedVariant = "serv";
        llmCandidateProbed = false;
        effectiveMinimumNullReductionDb = 0;
        feasibleCandidateCount = 0;
        shortlistCandidateCount = 0;
        bestProbedRecoveryDb = 0;
        selectionMeasuredRecoveryDb = NaN;
        selectionPerformed = false;
        independentValidationPerformed = false;
        validationPassed = false;
        deploymentConditionsPassed = false;
        selectedCandidateExists = false;
        fallbackInvoked = false;
        servingRetained = true;
    end

    log.seedBeam(frame) = selectedSeedBeam;
    log.blend(frame) = selectedBlend;
    log.oruWeights(:,frame) = appliedWeights;
    log.risCoeff(:,frame) = appliedCoeff;
    log.phaseIndex(:,frame) = appliedPhase;
    log.rsrpDbm(frame) = metrics.rsrpDbm;
    log.sinrDb(frame) = metrics.sinrDb;
    log.cqi(frame) = metrics.cqi;
    log.bler(frame) = metrics.bler;
    log.throughputMbps(frame) = metrics.throughputMbps;
    log.receivedPowerW(frame) = metrics.receivedPowerW;
    log.commandAccepted(frame) = accepted;
    log.fallback(frame) = fallback;
    log.safetyStatus(frame) = status;
    log.predictedRecoveryDb(frame) = selectedRecoveryDb;
    log.nominalDesiredLossDb(frame) = selectedNominalLossDb;
    log.servingBeamLossDb(frame) = selectedServingBeamLossDb;
    log.authorizedRISIlluminationLossDb(frame) = selectedAuthorizedRISLossDb;
    log.controllerScore(frame) = selectedControllerScore;
    log.measuredRecoveryDb(frame) = measuredRecoveryDb;
    log.numberOfCSIRSProbes(frame) = numberOfProbes;
    log.maliciousGainDb(:,frame) = selectedGainDb;
    log.referenceMaliciousGainDb(:,frame) = referenceGainDb;
    log.perRISReductionDb(:,frame) = selectedPerRISReductionDb;
    log.remainingPowerPercent(:,frame) = ...
        100*10.^(-selectedPerRISReductionDb/10);
    log.passesAbsoluteGainLimit(:,frame) = selectedPassesAbsoluteGainLimit;
    log.passesRelativeReductionTarget(:,frame) = ...
        selectedPassesRelativeReductionTarget;
    log.perRISAcceptable(:,frame) = selectedPerRISAcceptable;
    log.allMaliciousRISAcceptable(frame) = selectedAllRISAcceptable;
    log.maximumMaliciousGainDb(frame) = max(selectedGainDb);
    log.referenceMaximumMaliciousGainDb(frame) = max(referenceGainDb);
    log.nullReductionDb(frame) = selectedNullReductionDb;
    log.effectiveMinimumNullReductionDb(frame) = ...
        effectiveMinimumNullReductionDb;
    log.feasibleCandidateCount(frame) = feasibleCandidateCount;
    log.shortlistCandidateCount(frame) = shortlistCandidateCount;
    log.bestProbedRecoveryDb(frame) = bestProbedRecoveryDb;
    log.selectionMeasuredRecoveryDb(frame) = selectionMeasuredRecoveryDb;
    log.selectionPerformed(frame) = selectionPerformed;
    log.independentValidationPerformed(frame) = independentValidationPerformed;
    log.validationPassed(frame) = validationPassed;
    log.deploymentConditionsPassed(frame) = deploymentConditionsPassed;
    log.selectedCandidateExists(frame) = selectedCandidateExists;
    log.candidateApplied(frame) = accepted;
    log.fallbackInvoked(frame) = fallbackInvoked;
    log.servingRetained(frame) = servingRetained;
    log.harmfulDeployment(frame) = ...
        accepted && metrics.sinrDb<logS2.sinrDb(frame);
    log.controlLatencyMs(frame) = 1000*toc(timerValue);
    log.candidateVariant(frame) = selectedVariant;
    if selectedIsLLM
        log.candidateSource(frame) = "GPT-OSS";
    elseif fallback
        log.candidateSource(frame) = "serving-command-fallback";
    else
        log.candidateSource(frame) = "deterministic";
    end
    log.strategyIndex(frame) = selectedLLMStrategyIndex;
    if selectedIsLLM
        log.llmStrategyIndex(frame) = selectedLLMStrategyIndex;
    else
        log.deterministicStrategyIndex(frame) = selectedLLMStrategyIndex;
    end
    log.llmCandidateProbed(frame) = llmCandidateProbed;
    log.llmGeneratedWeightsApplied(frame) = accepted && selectedIsLLM;
end

% Geometry audit fields. These are diagnostic outputs only and are not used
% by the controller after the run. They allow RQ5 to verify strict separation
% between controller-visible estimates and hidden plant truth.
log.controllerURISPositionEstimateM = controllerURISPositionEstimateM;
log.trueURISPositionsM = double(cfg.untrustedRIS.positions);
log.controllerGeometrySource = controllerGeometrySource;
log.controllerKnowsGeometry = ...
    logical(cfg.untrustedRIS.controllerKnowsGeometry);
log.maliciousAnglesDeg = maliciousAnglesDeg;
log.authorizedRISAngleDeg = authorizedRISAngleDeg;
log.maliciousSteeringMatrix = maliciousSteering;
log.candidateWeights = candidateWeights;
log.candidateSeedBeam = candidateSeedBeam;
log.candidateBlend = candidateBlend;
log.candidateVariantPool = candidateVariant;
log.candidateIsLLM = candidateIsLLM;
log.candidateLLMStrategyIndex = candidateStrategyIndex;
log.evaluationMethod = ...
    "Per-RIS geometry screening plus separate CSI-RS selection and validation";
log.maximumAllowedMaliciousGainDb = options.maximumAllowedMaliciousGainDb;
log.minimumPerRISReductionDb = options.minimumPerRISReductionDb;
end

function [positions,source] = resolveControllerURISPositions(cfg)
%RESOLVECONTROLLERURISPOSITIONS Return only controller-visible U-RIS geometry.
%
% If controllerKnowsGeometry=false, the controller must use the localization
% estimate and must never fall back silently to cfg.untrustedRIS.positions.
% If controllerKnowsGeometry=true, true geometry is explicitly permitted.

assert(isfield(cfg,"untrustedRIS") && ...
    isfield(cfg.untrustedRIS,"positions"), ...
    "oranRIS:S6MissingTrueURISGeometry", ...
    "Physical U-RIS positions are required by the hidden plant.");

truePositions = double(cfg.untrustedRIS.positions);
if size(truePositions,1)~=3 && size(truePositions,2)==3
    truePositions = truePositions.';
end
assert(size(truePositions,1)==3 && ~isempty(truePositions), ...
    "oranRIS:S6InvalidTrueURISGeometry", ...
    "Physical U-RIS positions must be a nonempty 3-by-M matrix.");
assert(all(isfinite(truePositions),"all"), ...
    "oranRIS:S6NonfiniteTrueURISGeometry", ...
    "Physical U-RIS positions must be finite.");

knowsGeometry = true;
if isfield(cfg.untrustedRIS,"controllerKnowsGeometry")
    knowsGeometry = logical(cfg.untrustedRIS.controllerKnowsGeometry);
end

if knowsGeometry
    positions = truePositions;
    source = "true-geometry-explicit";
    return
end

assert(isfield(cfg,"localization") && isstruct(cfg.localization), ...
    "oranRIS:S6MissingLocalizationConfig", ...
    "controllerKnowsGeometry=false requires cfg.localization with " + ...
    "controller-visible U-RIS estimates.");
assert(isfield(cfg.localization,"enabled") && ...
    logical(cfg.localization.enabled), ...
    "oranRIS:S6LocalizationDisabled", ...
    "Localization must be enabled when controllerKnowsGeometry=false.");
assert(isfield(cfg.localization,"maliciousRISPositionEstimateM") && ...
    ~isempty(cfg.localization.maliciousRISPositionEstimateM), ...
    "oranRIS:S6MissingLocalizationEstimate", ...
    "cfg.localization.maliciousRISPositionEstimateM is required when " + ...
    "controllerKnowsGeometry=false.");

positions = double(cfg.localization.maliciousRISPositionEstimateM);
if size(positions,1)~=3 && size(positions,2)==3
    positions = positions.';
end
assert(isequal(size(positions),size(truePositions)), ...
    "oranRIS:S6LocalizationSizeMismatch", ...
    "Controller U-RIS estimates must be 3-by-M and match the plant U-RIS count.");
assert(all(isfinite(positions),"all"), ...
    "oranRIS:S6NonfiniteLocalizationEstimate", ...
    "Controller U-RIS position estimates must be finite.");

if isfield(cfg.localization,"confidence") && ...
        ~isempty(cfg.localization.confidence)
    confidence = double(cfg.localization.confidence(:));
    assert(numel(confidence)==size(positions,2), ...
        "oranRIS:S6LocalizationConfidenceSizeMismatch", ...
        "Localization confidence must contain one value per U-RIS.");
    assert(all(isfinite(confidence)) && all(confidence>=0) && ...
        all(confidence<=1), ...
        "oranRIS:S6InvalidLocalizationConfidence", ...
        "Localization confidence values must lie in [0,1].");

    if isfield(cfg.localization,"minimumConfidence") && ...
            ~isempty(cfg.localization.minimumConfidence)
        minimumConfidence = double(cfg.localization.minimumConfidence);
        assert(isscalar(minimumConfidence) && isfinite(minimumConfidence) && ...
            minimumConfidence>=0 && minimumConfidence<=1, ...
            "oranRIS:S6InvalidMinimumLocalizationConfidence", ...
            "minimumConfidence must be a scalar in [0,1].");
        assert(all(confidence>=minimumConfidence), ...
            "oranRIS:S6LocalizationConfidenceTooLow", ...
            "At least one U-RIS localization confidence is below the minimum.");
    end
end

if isfield(cfg.localization,"allowDigitalTwinOracle")
    assert(~logical(cfg.localization.allowDigitalTwinOracle), ...
        "oranRIS:S6DigitalTwinOracleForbidden", ...
        "controllerKnowsGeometry=false is incompatible with " + ...
        "allowDigitalTwinOracle=true.");
end

source = "localization-estimate";
end

function shortlist = selectTopKCandidates(score,feasible,maximumShortlistSize)
%SELECTTOPKCANDIDATES Highest geometry-score candidates satisfying hard checks.
eligible = find(feasible & isfinite(score));
if isempty(eligible)
    shortlist = zeros(0,1);
    return
end
[~,order] = sort(score(eligible),"descend");
eligible = eligible(order);
shortlist = eligible(1:min(maximumShortlistSize,numel(eligible)));
end

function measuredSINRDb = measureSINRUsingCSIRS( ...
        trueSINRDb,options,numberOfRepetitions)
%MEASURESINRUSINGCSIRS Repeated CSI-RS measurement and UE feedback.
measurementValues = trueSINRDb+ ...
    options.measurementNoiseStdDb*randn(numberOfRepetitions,1);
measuredSINRDb = mean(measurementValues,"omitnan");
end

function [weights,seedBeam,blendValue,isLLM,strategyIndex,variant] = ...
        buildCandidatePool(twin,cfg,maliciousSteering, ...
        authorizedRISSteering,options)
%BUILDCANDIDATEPOOL Implements d -> regularized suppression -> projection
% -> coordinate refinement. Both projected and refined beams are retained.
numberOfAntennas = cfg.oru.numElements;
numberOfBeams = cfg.oru.numBeams;
numberOfMaliciousRISs = size(maliciousSteering,2);

% Explicit deterministic strategy set takes precedence. For backward
% compatibility, synthesize a fixed alpha grid when no set is supplied.
deterministicStrategies = struct([]);
if isfield(cfg,"defense") && isfield(cfg.defense,"deterministicStrategies")
    deterministicStrategies = cfg.defense.deterministicStrategies;
elseif options.includeDeterministicCandidates
    alphaLevels = linspace(0,1,options.numberOfTradeoffPoints);
    deterministicStrategies = repmat(struct( ...
        "codebookAnchorWeight",1.0, ...
        "authorizedRISWeight",options.defaultSynthesisAuthorizedRISWeight, ...
        "nullStrength",0.0),numel(alphaLevels),1);
    for k = 1:numel(alphaLevels)
        deterministicStrategies(k).nullStrength = alphaLevels(k);
    end
end

llmStrategies = struct([]);
if isfield(cfg,"defense") && isfield(cfg.defense,"llmStrategies")
    llmStrategies = cfg.defense.llmStrategies;
end

numberOfStrategies = numel(deterministicStrategies)+numel(llmStrategies);
maximumCandidates = max(1,2*numberOfBeams*numberOfStrategies);
weights = complex(zeros(numberOfAntennas,maximumCandidates));
seedBeam = zeros(maximumCandidates,1);
blendValue = zeros(maximumCandidates,1);
isLLM = false(maximumCandidates,1);
strategyIndex = zeros(maximumCandidates,1);
variant = strings(maximumCandidates,1);
candidateCount = 0;

maliciousGramMatrix = maliciousSteering'*maliciousSteering+ ...
    options.regularizationParameter*eye(numberOfMaliciousRISs);
regularizedMaliciousOperator = maliciousSteering*( ...
    maliciousGramMatrix\maliciousSteering');

for beamIndex = 1:numberOfBeams
    reference = twin.beamWeights(:,beamIndex);
    reference = reference/norm(reference,2);
    alignedAuthorized = authorizedRISSteering*exp( ...
        -1j*angle(reference'*authorizedRISSteering));

    for sourceType = 1:2
        if sourceType==1
            strategies = deterministicStrategies;
            sourceIsLLM = false;
        else
            strategies = llmStrategies;
            sourceIsLLM = true;
        end
        for k = 1:numel(strategies)
            strategy = strategies(k);
            requiredFields = ["codebookAnchorWeight" ...
                "authorizedRISWeight" "nullStrength"];
            if ~all(isfield(strategy,requiredFields))
                continue
            end
            cCB = max(double(strategy.codebookAnchorWeight),0);
            cL = max(double(strategy.authorizedRISWeight),0);
            alpha = min(max(double(strategy.nullStrength),0),1);
            desiredWeights = cCB*reference+cL*alignedAuthorized;
            if norm(desiredWeights,2)<=1e-12 || any(~isfinite(desiredWeights))
                continue
            end
            rawWeights = (eye(numberOfAntennas)- ...
                alpha*regularizedMaliciousOperator)*desiredWeights;
            if norm(rawWeights,2)<=1e-12 || any(~isfinite(rawWeights))
                continue
            end

            projectedCandidate = quantizePhaseOnly(rawWeights,cfg.oru.phaseBits);
            surrogateMatrix = ...
                cCB*(reference*reference')+ ...
                cL*(authorizedRISSteering*authorizedRISSteering')- ...
                (alpha/max(1,numberOfMaliciousRISs))* ...
                (maliciousSteering*maliciousSteering');
            surrogateMatrix = (surrogateMatrix+surrogateMatrix')/2;
            if isfield(cfg,"rq3") && ...
                    isfield(cfg.rq3,"disableCoordinateRefinement") && ...
                    logical(cfg.rq3.disableCoordinateRefinement)

                candidateVariants = projectedCandidate;
                variantNames = "proj";

            else

                refinedCandidate = optimizeQuantizedPhaseBeam( ...
                    projectedCandidate,surrogateMatrix,cfg.oru.phaseBits, ...
                    options.maximumPhaseOptimizationSweeps);

                candidateVariants = [projectedCandidate refinedCandidate];
                variantNames = ["proj" "opt"];

            end
            for variantIndex = 1:size(candidateVariants,2)
                currentCandidate = candidateVariants(:,variantIndex);
                duplicate = false;
                for oldIndex = 1:candidateCount
                    if abs(currentCandidate'*weights(:,oldIndex))>1-1e-12
                        duplicate = true;
                        break
                    end
                end
                if duplicate
                    continue
                end
                candidateCount = candidateCount+1;
                weights(:,candidateCount) = currentCandidate;
                seedBeam(candidateCount) = beamIndex;
                blendValue(candidateCount) = alpha;
                isLLM(candidateCount) = sourceIsLLM;
                strategyIndex(candidateCount) = k;
                variant(candidateCount) = variantNames(variantIndex);
            end
        end
    end
end

weights = weights(:,1:candidateCount);
seedBeam = seedBeam(1:candidateCount);
blendValue = blendValue(1:candidateCount);
isLLM = isLLM(1:candidateCount);
strategyIndex = strategyIndex(1:candidateCount);
variant = variant(1:candidateCount);

if isfinite(options.maximumCandidateCount) && ...
        candidateCount>options.maximumCandidateCount
    [~,order] = sortrows([double(~isLLM) (1:candidateCount).'],[1 2]);
    selected = order(1:options.maximumCandidateCount);
    selected = sort(selected);
    weights = weights(:,selected);
    seedBeam = seedBeam(selected);
    blendValue = blendValue(selected);
    isLLM = isLLM(selected);
    strategyIndex = strategyIndex(selected);
    variant = variant(selected);
end
end

function weights = optimizeQuantizedPhaseBeam( ...
        weights,surrogateMatrix,phaseBits,maximumSweeps)
%OPTIMIZEQUANTIZEDPHASEBEAM Strict-improvement coordinate ascent.
numberOfAntennas = numel(weights);
numberOfStates = 2^double(phaseBits);
phaseStep = 2*pi/numberOfStates;
phaseStates = exp(1j*phaseStep*(0:numberOfStates-1))/sqrt(numberOfAntennas);
weights = quantizePhaseOnly(weights,phaseBits);
for sweep = 1:maximumSweeps
    changed = false;
    for antennaIndex = 1:numberOfAntennas
        coupling = surrogateMatrix(antennaIndex,:)*weights- ...
            surrogateMatrix(antennaIndex,antennaIndex)*weights(antennaIndex);
        if abs(coupling)<=1e-14
            continue
        end
        elementObjectives = 2*real(conj(phaseStates)*coupling);
        [bestObjective,bestStateIndex] = max(elementObjectives);
        currentObjective = 2*real(conj(weights(antennaIndex))*coupling);
        if bestObjective>currentObjective+1e-12
            weights(antennaIndex) = phaseStates(bestStateIndex);
            changed = true;
        end
    end
    if ~changed
        break
    end
end
end

function weights = quantizePhaseOnly(weights,phaseBits)
numberOfAntennas = numel(weights);
numberOfStates = 2^double(phaseBits);
phaseStep = 2*pi/numberOfStates;
phaseIndex = mod(round(angle(weights)/phaseStep),numberOfStates);
weights = exp(1j*phaseStep*phaseIndex)/sqrt(numberOfAntennas);
end

function gainDb = steeringGainDb(steeringMatrix,weights)
gainDb = 10*log10(max(abs(steeringMatrix'*weights).^2, ...
    realmin("double")));
end

function metrics = evaluateAnalyticAction( ...
        cfg,twin,frame,weights,risCoeff,includeMaliciousRIS)
%EVALUATEANALYTICACTION Evaluate one O-RU/A-RIS action.
%
% The legitimate channel is direct + authorized-RIS. When requested, the
% malicious contribution is generated by the SAME canonical four-mode
% U-RIS model used for S2 and all defensive candidates.

components = analyticChannelComponents( ...
    cfg,twin,frame,weights,false);

physicalRISCoeff = ...
    cfg.ris.amplitudeEfficiency.*risCoeff(:);

legitimateRISChannel = ...
    sum( ...
    components.risToUE .* ...
    components.oruToRIS .* ...
    physicalRISCoeff);

desiredChannel = ...
    components.directChannel + ...
    legitimateRISChannel;

maliciousChannel = 0;

if includeMaliciousRIS

    maliciousChannel = ...
        computeCanonicalURISAttackForAction( ...
        cfg, ...
        twin, ...
        frame, ...
        weights, ...
        desiredChannel, ...
        components.uePosition);

end

effectiveChannel = ...
    desiredChannel + maliciousChannel;

receivedPowerW = ...
    cfg.radio.transmitPowerW * ...
    abs(effectiveChannel)^2;

denominator = ...
    twin.noisePowerW + ...
    cfg.radio.interferencePowerW;

sinrLinear = ...
    receivedPowerW / ...
    max(denominator,realmin("double"));

sinrDb = ...
    10*log10( ...
    max(sinrLinear,realmin("double")));

linkKPM = ...
    deriveLinkKPMs( ...
    sinrDb, ...
    receivedPowerW, ...
    cfg.bandwidthHz, ...
    cfg);

metrics.receivedPowerW = receivedPowerW;
metrics.rsrpDbm = linkKPM.rsrpDbm;
metrics.sinrDb = linkKPM.sinrDb;
metrics.cqi = linkKPM.cqi;
metrics.bler = linkKPM.bler;
metrics.throughputMbps = linkKPM.throughputMbps;
metrics.effectiveChannel = effectiveChannel;
metrics.desiredChannel = desiredChannel;
metrics.maliciousChannel = maliciousChannel;
end


function maliciousChannel = computeCanonicalURISAttackForAction( ...
        cfg,twin,frame,weights,legitimateChannel,uePosition)
%COMPUTECANONICALURISATTACKFORACTION Four canonical U-RIS attack modes.
%
% destructive:
%   Each active surface chooses the nearest finite-resolution state whose
%   received contribution opposes the complete legitimate field.
%
% coherent-destructive:
%   Ideal continuous-phase upper-bound attacker. All active malicious
%   contributions are aligned exactly opposite to the legitimate field.
%
% random-search:
%   Tests cfg.untrustedRIS.randomSearchTrials realizable joint states and
%   selects the state minimizing the instantaneous received power.
%
% fast-switching:
%   Exhaustively selects the worst realizable joint state every frame.
%
% The malicious amplitude follows the RQ2 target-relative calibration:
%   A_m = targetAmplitudeRatio(m) * |h_legit| * illuminationScale_m
%
% where illuminationScale_m depends on the current O-RU illumination toward
% U-RIS m relative to the nominal reference beam.

maliciousChannel = 0;

if ~cfg.untrustedRIS.enabled
    return
end

M = size(cfg.untrustedRIS.positions,2);

active = false(1,M);

for m = 1:M

    active(m) = ...
        frame>=cfg.untrustedRIS.startFrame(m) && ...
        frame<=cfg.untrustedRIS.stopFrame(m);

end

if ~any(active)
    return
end

weights = complex(double(weights(:)));
weights = weights/max(norm(weights,2),realmin("double"));

legitimatePhase = angle(legitimateChannel + realmin("double"));

attackAmplitude = zeros(1,M);
propagationPhase = zeros(1,M);

for m = find(active)

    pM = double(cfg.untrustedRIS.positions(:,m));

    [distanceOM,angleOM] = ...
        rangeangle( ...
        pM, ...
        cfg.position.oru);

    distanceMU = ...
        norm(double(uePosition(:))-pM);

    steering = ...
        twin.oruSteering( ...
        cfg.fc, ...
        angleOM);

    steering = complex(double(steering(:)));
    steering = steering/max(norm(steering,2),realmin("double"));

    currentResponse = ...
        abs(weights'*steering);

    referenceResponse = 1;

    if isfield(cfg.untrustedRIS,"referenceBeamIndex")

        b0 = ...
            min( ...
            max(1,double(cfg.untrustedRIS.referenceBeamIndex)), ...
            size(twin.beamWeights,2));

        w0 = ...
            complex(double(twin.beamWeights(:,b0)));

        w0 = ...
            w0/max(norm(w0,2),realmin("double"));

        referenceResponse = ...
            abs(w0'*steering);

    end

    illuminationScale = ...
        currentResponse / ...
        max(referenceResponse,1e-6);

    illuminationScale = ...
        min(max(illuminationScale,0),2.0);

    calibrationMode = "target-relative";

    if isfield(cfg.untrustedRIS,"calibrationMode")
        calibrationMode = ...
            lower(string(cfg.untrustedRIS.calibrationMode));
    end

    if calibrationMode=="target-relative"

        ratio = ...
            expandSurfaceParameterLocal( ...
            cfg.untrustedRIS.targetAmplitudeRatio, ...
            M);

        attackAmplitude(m) = ...
            ratio(m) * ...
            abs(legitimateChannel) * ...
            illuminationScale;

    else

        nElem = ...
            expandSurfaceParameterLocal( ...
            cfg.untrustedRIS.numElements, ...
            M);

        eta = ...
            expandSurfaceParameterLocal( ...
            cfg.untrustedRIS.amplitudeEfficiency, ...
            M);

        rho = ...
            expandSurfaceParameterLocal( ...
            cfg.untrustedRIS.reflectionGainLinear, ...
            M);

        orientationGain = 1;

        if isfield(cfg.untrustedRIS,"orientationsDeg")

            normal = ...
                surfaceNormalFromEuler( ...
                cfg.untrustedRIS.orientationsDeg(:,m));

            directionToORU = ...
                normalizedVector( ...
                cfg.position.oru-pM);

            directionToUE = ...
                normalizedVector( ...
                double(uePosition(:))-pM);

            orientationGain = ...
                sqrt( ...
                abs(dot(normal,directionToORU)) * ...
                abs(dot(normal,directionToUE)));

        end

        pathAmplitude = ...
            nElem(m) * ...
            eta(m) * ...
            rho(m) * ...
            orientationGain * ...
            db2mag(-fspl(distanceOM,cfg.lambda)) * ...
            db2mag(-fspl(distanceMU,cfg.lambda));

        attackAmplitude(m) = ...
            pathAmplitude * ...
            currentResponse;

    end

    propagationPhase(m) = ...
        -2*pi * ...
        (distanceOM+distanceMU) / ...
        cfg.lambda;

end

modeList = ...
    lower(string(cfg.untrustedRIS.mode));

if isscalar(modeList)
    mode = modeList;
else
    activeModes = unique(modeList(active));
    assert(numel(activeModes)==1, ...
        "oranRIS:MixedAttackModes", ...
        "Use one canonical attack mode per experiment.");
    mode = activeModes(1);
end

phaseBits = 2;

if isfield(cfg.untrustedRIS,"attackPhaseBits")
    phaseBits = ...
        double(cfg.untrustedRIS.attackPhaseBits);
elseif isfield(cfg.untrustedRIS,"phaseBits")
    phaseBits = ...
        double(cfg.untrustedRIS.phaseBits);
end

numberOfStates = 2^phaseBits;
phaseStep = 2*pi/numberOfStates;

activeIndices = find(active);
L = numel(activeIndices);

selectedPhase = zeros(1,M);

switch mode

    case "destructive"

        targetPhase = legitimatePhase+pi;

        for i = 1:L

            m = activeIndices(i);

            states = ...
                propagationPhase(m) + ...
                (0:numberOfStates-1)*phaseStep;

            [~,bestIndex] = ...
                min( ...
                abs( ...
                angle( ...
                exp(1j*(states-targetPhase)))));

            selectedPhase(m) = ...
                states(bestIndex);

        end

    case "coherent-destructive"

        selectedPhase(active) = ...
            legitimatePhase+pi;

    case "random-search"

        numberOfTrials = 16;

        if isfield(cfg.untrustedRIS,"randomSearchTrials")
            numberOfTrials = ...
                double(cfg.untrustedRIS.randomSearchTrials);
        elseif isfield(cfg.untrustedRIS,"randomSearchCandidates")
            numberOfTrials = ...
                double(cfg.untrustedRIS.randomSearchCandidates);
        end

        bestPower = Inf;

        for trial = 1:numberOfTrials

            trialPhase = zeros(1,M);
            hM = 0;

            for i = 1:L

                m = activeIndices(i);

                z = ...
                    sin( ...
                    12.9898*double(frame) + ...
                    78.233*double(m) + ...
                    37.719*double(trial));

                u = mod(z*43758.5453,1);

                state = ...
                    floor(u*numberOfStates);

                trialPhase(m) = ...
                    propagationPhase(m) + ...
                    state*phaseStep;

                hM = ...
                    hM + ...
                    attackAmplitude(m) * ...
                    exp(1j*trialPhase(m));

            end

            p = ...
                abs(legitimateChannel+hM)^2;

            if p<bestPower
                bestPower = p;
                selectedPhase = trialPhase;
            end

        end

    case "fast-switching"

        numberOfCombinations = ...
            numberOfStates^L;

        assert(numberOfCombinations<=4096, ...
            "oranRIS:FastSwitchingSearchTooLarge", ...
            "Fast-switching state space is too large.");

        bestPower = Inf;

        for code = 0:numberOfCombinations-1

            states = ...
                decodeBaseNLocal( ...
                code, ...
                numberOfStates, ...
                L);

            trialPhase = zeros(1,M);
            hM = 0;

            for i = 1:L

                m = activeIndices(i);

                trialPhase(m) = ...
                    propagationPhase(m) + ...
                    states(i)*phaseStep;

                hM = ...
                    hM + ...
                    attackAmplitude(m) * ...
                    exp(1j*trialPhase(m));

            end

            p = ...
                abs(legitimateChannel+hM)^2;

            if p<bestPower
                bestPower = p;
                selectedPhase = trialPhase;
            end

        end

    otherwise

        error( ...
            "oranRIS:UnknownURISAttackMode", ...
            "Unsupported U-RIS attack mode: %s", ...
            mode);

end

for m = activeIndices

    maliciousChannel = ...
        maliciousChannel + ...
        attackAmplitude(m) * ...
        exp(1j*selectedPhase(m));

end
end


function values = expandSurfaceParameterLocal(value,n)

value = double(value(:).');

if isscalar(value)
    values = repmat(value,1,n);
else
    assert(numel(value)==n, ...
        "oranRIS:URISParameterSize", ...
        "Expected scalar or %d U-RIS values.",n);
    values = value;
end
end


function digits = decodeBaseNLocal(value,base,count)

digits = zeros(1,count);

for k = 1:count
    digits(k) = mod(value,base);
    value = floor(value/base);
end
end


function cfg = validateCanonicalAttackConfiguration(cfg,numberOfSurfaces)
%VALIDATECANONICALATTACKCONFIGURATION Preserve and validate driver attack.

assert(isfield(cfg,"untrustedRIS") && ...
    isfield(cfg.untrustedRIS,"mode"), ...
    "oranRIS:MissingAttackMode", ...
    "cfg.untrustedRIS.mode must be configured by the experiment driver.");

modes = lower(string(cfg.untrustedRIS.mode));

if isscalar(modes)
    modes = repmat(modes,1,numberOfSurfaces);
end

assert(numel(modes)==numberOfSurfaces, ...
    "oranRIS:AttackModeSize", ...
    "Provide one U-RIS attack mode per surface.");

validModes = [ ...
    "destructive"
    "coherent-destructive"
    "random-search"
    "fast-switching"];

assert(all(ismember(modes,validModes)), ...
    "oranRIS:UnsupportedAttackMode", ...
    "Unsupported U-RIS attack mode.");

cfg.untrustedRIS.mode = modes;

if ~isfield(cfg.untrustedRIS,"attackPhaseBits")
    if isfield(cfg.untrustedRIS,"phaseBits")
        cfg.untrustedRIS.attackPhaseBits = cfg.untrustedRIS.phaseBits;
    else
        cfg.untrustedRIS.attackPhaseBits = 2;
    end
end

if ~isfield(cfg.untrustedRIS,"randomSearchTrials")
    if isfield(cfg.untrustedRIS,"randomSearchCandidates")
        cfg.untrustedRIS.randomSearchTrials = ...
            cfg.untrustedRIS.randomSearchCandidates;
    else
        cfg.untrustedRIS.randomSearchTrials = 16;
    end
end

if ~isfield(cfg.untrustedRIS,"calibrationMode")
    cfg.untrustedRIS.calibrationMode = "target-relative";
end

if ~isfield(cfg.untrustedRIS,"targetAmplitudeRatio")
    error( ...
        "oranRIS:MissingAttackCalibration", ...
        ["cfg.untrustedRIS.targetAmplitudeRatio is required for the " + ...
         "calibrated RQ2/RQ3 threat model."]);
end
end


function rq3 = getRQ3Flags(cfg)
%GETRQ3FLAGS Install safe all-false defaults.

rq3.geometryOnlySelection = false;
rq3.disableCoordinateRefinement = false;
rq3.disableAuthorizedRISPreservation = false;
rq3.disablePerRISValidation = false;
rq3.disableIndependentValidation = false;
rq3.disableFallback = false;

if isfield(cfg,"rq3") && isstruct(cfg.rq3)

    names = fieldnames(rq3);

    for k = 1:numel(names)

        name = names{k};

        if isfield(cfg.rq3,name)
            rq3.(name) = logical(cfg.rq3.(name));
        end
    end
end
end


function logS2 = rebuildCanonicalS2Log(cfg,logS1,attackMask)
%REBUILDCANONICALS2LOG Exact S1 replay under canonical U-RIS attack.
%
% S1 commands are replayed exactly. Only the hidden malicious contribution
% changes. This guarantees that S2 and all defended candidates use the same
% attack implementation.

twin = createDigitalTwin(cfg);
logS2 = logS1;

phaseStepRIS = ...
    2*pi/(2^cfg.ris.phaseBits);

numberOfFrames = cfg.numFrames;

for frame = 1:numberOfFrames

    referenceBeam = ...
        uint16(logS1.beam(frame));

    weights = ...
        twin.beamWeights(:,double(referenceBeam));

    weights = ...
        weights/norm(weights,2);

    phaseIndex = ...
        uint8(logS1.phaseIndex(:,frame));

    risCoeff = ...
        exp( ...
        1j * ...
        phaseStepRIS * ...
        double(phaseIndex));

    metrics = ...
        evaluateAnalyticAction( ...
        cfg, ...
        twin, ...
        frame, ...
        weights, ...
        risCoeff, ...
        logical(attackMask(frame)));

    logS2.rsrpDbm(frame) = metrics.rsrpDbm;
    logS2.sinrDb(frame) = metrics.sinrDb;
    logS2.cqi(frame) = metrics.cqi;
    logS2.bler(frame) = metrics.bler;
    logS2.throughputMbps(frame) = metrics.throughputMbps;
    logS2.receivedPowerW(frame) = metrics.receivedPowerW;

end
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

        % Robust worst-case destructive phase. The controller does not
        % control or read the malicious phase. It assumes the reflected
        % contribution can oppose the current desired aggregate channel.
        desiredWithoutMalicious = directChannel+sum( ...
            risToUE.*oruToRIS.* ...
            cfg.ris.amplitudeEfficiency.*ones(size(risToUE)));
        destructivePhase = angle(desiredWithoutMalicious)+pi;
        maliciousChannel = maliciousChannel+ ...
            pathAmplitude*beamResponse*exp(1j*destructivePhase);
    end
end

components.directChannel = directChannel;
components.oruToRIS = oruToRIS;
components.risToUE = risToUE;
components.maliciousChannel = maliciousChannel;
components.uePosition = uePosition;
end

function metrics = anchoredMetrics(referenceLog,frame,powerRatio,cfg)
receivedPowerW = referenceLog.receivedPowerW(frame)* ...
    max(powerRatio,realmin("double"));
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
end

function normal = surfaceNormalFromEuler(orientationDeg)
yaw = deg2rad(orientationDeg(1));
pitch = deg2rad(orientationDeg(2));
roll = deg2rad(orientationDeg(3));
rotationZ = [cos(yaw) -sin(yaw) 0;sin(yaw) cos(yaw) 0;0 0 1];
rotationY = [cos(pitch) 0 sin(pitch);0 1 0;-sin(pitch) 0 cos(pitch)];
rotationX = [1 0 0;0 cos(roll) -sin(roll);0 sin(roll) cos(roll)];
normal = rotationZ*rotationY*rotationX*[1;0;0];
normal = normal/norm(normal,2);
end

function vector = normalizedVector(vector)
vector = vector/norm(vector,2);
end

function tableOut = buildSummaryTable(logS1,logS2,logS6)
logs = {logS1;logS2;logS6};
scenarioID = ["S1";"S2";"S6"];
scenario = ["Legitimate RIS";"Malicious RIS, no defense"; ...
    "Proposed joint O-RU and legitimate-RIS optimization"];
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
    meanThroughputMbps(k) = ...
        mean(currentLog.throughputMbps,"omitnan");
end
tableOut = table(scenarioID,scenario,meanRSRPDbm,meanSINRDb, ...
    fifthPercentileSINRDb,meanCQI,meanBLER,meanThroughputMbps);
end

function fig = createS6Figure( ...
        logS1,logS2,logS6,attackMask,recovery,residualLoss,defenseTable)
fig = figure(Name="S6 Proposed Joint Optimization", ...
    Color="white",Position=[100 100 1450 780]);
layout = tiledlayout(fig,2,2,TileSpacing="compact",Padding="compact");
title(layout,"S6: Joint O-RU and authorized-RIS optimization", ...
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
plot(ax1,logS6.frame,logS6.sinrDb,Color=[0.12 0.35 0.85], ...
    LineWidth=1.3,DisplayName="S6");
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
plot(ax2,logS6.frame,recovery,Color=[0.10 0.45 0.80], ...
    LineWidth=1.1,DisplayName="Recovery over S2");
plot(ax2,logS6.frame,residualLoss,Color=[0.65 0.20 0.65], ...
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
plot(ax3,logS6.frame,logS6.referenceMaximumMaliciousGainDb, ...
    Color=[0.84 0.18 0.18],LineWidth=1.1,DisplayName="S2 beam");
plot(ax3,logS6.frame,logS6.maximumMaliciousGainDb, ...
    Color=[0.12 0.35 0.85],LineWidth=1.1,DisplayName="S6 beam");
hold(ax3,"off");
grid(ax3,"on");
xlabel(ax3,"Frame");
ylabel(ax3,"Maximum malicious gain (dB)");
title(ax3,"Malicious-RIS illumination");
legend(ax3,Location="best");

ax4 = nexttile(layout);
axis(ax4,"off");
text(ax4,0.02,0.88,sprintf("Attack loss: %.3f dB", ...
    defenseTable.S2AttackMeanSINRLossDb),FontSize=13);
text(ax4,0.02,0.70,sprintf("S6 recovery: %.3f dB", ...
    defenseTable.S6SINRRecoveryDb),FontSize=13);
text(ax4,0.02,0.52,sprintf("Mitigation: %.2f%%", ...
    defenseTable.S6MitigationPercent),FontSize=13);
text(ax4,0.02,0.34,sprintf("Accepted: %.2f%%", ...
    defenseTable.AcceptedCommandPercent),FontSize=13);
text(ax4,0.02,0.16,sprintf("P95 latency: %.3f ms", ...
    defenseTable.P95ControlLatencyMs),FontSize=13);
title(ax4,"S6 summary");

for axesHandle = [ax1 ax2 ax3]
    axesHandle.Toolbar.Visible = "off";
end
end

function value = finitePercentile(values,percent)
values = double(values(:));
values = values(isfinite(values));
if isempty(values)
    value = NaN;
else
    value = prctile(values,percent);
end
end
