function results = runS6ProposedJointOptimizationStudy(outputFolder,cfg)
%RUNS6PROPOSEDJOINTOPTIMIZATIONSTUDY Joint O-RU and authorized-RIS defense.
%
% The controller knows all fixed RIS locations but does not know the UE
% location. It uses the S1 measured best beam as the desired-direction proxy.
% It suppresses illumination toward known malicious RISs and preserves both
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
cfg.untrustedRIS.controllerKnowsGeometry = true;
numberOfMaliciousRISs = size(cfg.untrustedRIS.positions,2);
cfg.untrustedRIS.mode = repmat("destructive",1,numberOfMaliciousRISs);

options = getS6Options(cfg);

baselineFolder = fullfile(outputFolder,"S1_S2_reference");
baselineResults = runS2MaliciousRISNoDefenseStudy( ...
    baselineFolder,cfg);

cfgS6 = baselineResults.configS2;
logS1 = baselineResults.logS1;
logS2 = baselineResults.logS2;
attackMask = logical(baselineResults.attackMask(:));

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

writetable(summaryTable,fullfile(outputFolder,"S1_S2_S6_summary.csv"));
writetable(defenseTable,fullfile(outputFolder,"S6_defense_effect.csv"));
writetable(nullTable,fullfile(outputFolder,"S6_malicious_gains.csv"));
writetable(pairedTable,fullfile(outputFolder,"S6_paired_frames.csv"));

results = struct;
results.scenarioID = "S6";
results.configS6 = cfgS6;
results.options = options;
results.ueLocationAvailableToController = false;
results.controllerInputs = [ ...
    "S1 measured serving-beam index" ...
    "S1 measured authorized-RIS phase command" ...
    "Authorized-RIS location" ...
    "Malicious-RIS locations" ...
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
options.minimumNullReductionDb = getOption(cfg, ...
    "minimumNullReductionDb",0.10);
options.maximumAllowedMaliciousGainDb = getOption(cfg, ...
    "maximumAllowedMaliciousGainDb",-25.0);
options.minimumPerRISReductionDb = getOption(cfg, ...
    "minimumPerRISReductionDb",3.0);
options.maximumServingBeamLossDb = getOption(cfg, ...
    "maximumDesiredLossDb",1.0);
options.maximumAuthorizedRISIlluminationLossDb = getOption(cfg, ...
    "maximumAuthorizedRISIlluminationLossDb",1.0);
options.nullPenaltyWeight = getOption(cfg,"nullPenaltyWeight",0.20);
options.authorizedRISWeight = getOption(cfg,"authorizedRISWeight",0.75);
options.beamSwitchPenaltyDb = getOption(cfg,"beamSwitchPenaltyDb",0.02);
options.phaseChangePenaltyDb = getOption(cfg,"phaseChangePenaltyDb",0.02);
options.maximumCandidateCount = getOption(cfg,"maximumCandidateCount",Inf);
options.shortlistSize = getOption(cfg,"shortlistSize",8);
options.minimumMeasuredRecoveryDb = getOption(cfg, ...
    "minimumMeasuredRecoveryDb",0.05);
options.measurementNoiseStdDb = getOption(cfg, ...
    "measurementNoiseStdDb",0.02);
options.numberOfProbeRepetitions = getOption(cfg, ...
    "numberOfProbeRepetitions",3);
options.regularizationParameter = getOption(cfg, ...
    "regularizationParameter",1e-3);
options.includeDeterministicCandidates = logical(getOption(cfg, ...
    "includeDeterministicCandidates",true));
options.maximumPhaseOptimizationSweeps = getOption(cfg, ...
    "maximumPhaseOptimizationSweeps",4);
options.minimumFeasibleCandidateCount = getOption(cfg, ...
    "minimumFeasibleCandidateCount",4);
assert(options.numberOfTradeoffPoints>=2);
assert(options.minimumNullReductionDb>=0);
assert(isfinite(options.maximumAllowedMaliciousGainDb));
assert(options.minimumPerRISReductionDb>=0 && ...
    isfinite(options.minimumPerRISReductionDb));
assert(options.maximumServingBeamLossDb>=0);
assert(options.maximumAuthorizedRISIlluminationLossDb>=0);
assert(options.shortlistSize>=1 && mod(options.shortlistSize,1)==0);
assert(options.minimumMeasuredRecoveryDb>=0);
assert(options.measurementNoiseStdDb>=0);
assert(options.numberOfProbeRepetitions>=1 && ...
    mod(options.numberOfProbeRepetitions,1)==0);
assert(options.regularizationParameter>0 && ...
    isfinite(options.regularizationParameter));
assert(options.maximumPhaseOptimizationSweeps>=1 && ...
    mod(options.maximumPhaseOptimizationSweeps,1)==0);
assert(options.minimumFeasibleCandidateCount>=1 && ...
    mod(options.minimumFeasibleCandidateCount,1)==0);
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
numberOfFrames = cfg.numFrames;
numberOfAntennas = cfg.oru.numElements;
numberOfRISElements = cfg.ris.numElements;
numberOfBeams = cfg.oru.numBeams;
phaseStepRIS = 2*pi/(2^cfg.ris.phaseBits);

[~,maliciousAnglesDeg] = rangeangle( ...
    cfg.untrustedRIS.positions,cfg.position.oru);
numberOfMaliciousRISs = size(maliciousAnglesDeg,2);
maliciousSteering = complex(zeros(numberOfAntennas,numberOfMaliciousRISs));
for m = 1:numberOfMaliciousRISs
    steering = twin.oruSteering(cfg.fc,maliciousAnglesDeg(:,m));
    maliciousSteering(:,m) = steering/norm(steering,2);
end
% This angle is known because the authorized RIS is fixed infrastructure.
[~,authorizedRISAngleDeg] = rangeangle( ...
    cfg.position.ris,cfg.position.oru);
authorizedRISSteering = twin.oruSteering( ...
    cfg.fc,authorizedRISAngleDeg);
authorizedRISSteering = ...
    authorizedRISSteering/norm(authorizedRISSteering,2);

[candidateWeights,candidateSeedBeam,candidateBlend, ...
    candidateIsLLM,candidateLLMStrategyIndex] = ...
    buildCandidatePool(twin,cfg,maliciousSteering, ...
    authorizedRISSteering,options);
numberOfCandidates = size(candidateWeights,2);
fprintf("S6 candidate pairs per active frame: %d\n",numberOfCandidates);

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
log.remainingPowerPercent = 100*ones( ...
    numberOfMaliciousRISs,numberOfFrames);
log.perRISAcceptable = false(numberOfMaliciousRISs,numberOfFrames);
log.allMaliciousRISAcceptable = false(numberOfFrames,1);
log.passesAbsoluteGainLimit = false( ...
    numberOfMaliciousRISs,numberOfFrames);
log.passesRelativeReductionTarget = false( ...
    numberOfMaliciousRISs,numberOfFrames);
log.maximumMaliciousGainDb = nan(numberOfFrames,1);
log.referenceMaximumMaliciousGainDb = nan(numberOfFrames,1);
log.nullReductionDb = zeros(numberOfFrames,1);
log.effectiveMinimumNullReductionDb = zeros(numberOfFrames,1);
log.feasibleCandidateCount = zeros(numberOfFrames,1);
log.shortlistCandidateCount = zeros(numberOfFrames,1);
log.bestProbedRecoveryDb = zeros(numberOfFrames,1);
log.candidateSource = strings(numberOfFrames,1);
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
        % Stage 1: rank candidates using RIS geometry and the measured S1
        % serving beam. No UE coordinate or true UE channel is used here.
        referenceAuthorizedResponse = ...
            referenceWeights'*authorizedRISSteering;
        candidateScore = -inf(numberOfCandidates,1);
        candidateServingLossDb = inf(numberOfCandidates,1);
        candidateAuthorizedLossDb = inf(numberOfCandidates,1);
        candidateNullReductionDb = -inf(numberOfCandidates,1);
        candidateMinimumSpatialMarginDb = -inf(numberOfCandidates,1);
        candidateAllRISAcceptable = false(numberOfCandidates,1);
        candidateFeasible = false(numberOfCandidates,1);
        for candidateIndex = 1:numberOfCandidates
            weights = candidateWeights(:,candidateIndex);
            gainDb = steeringGainDb(maliciousSteering,weights);
            maximumGainDb = max(gainDb);
            nullReductionDb = max(referenceGainDb)-maximumGainDb;
            perRISReductionDb = referenceGainDb-gainDb;
            passesAbsoluteGainLimit = gainDb<= ...
                options.maximumAllowedMaliciousGainDb;
            passesRelativeReductionTarget = perRISReductionDb>= ...
                options.minimumPerRISReductionDb;
            perRISAcceptable = passesAbsoluteGainLimit | ...
                passesRelativeReductionTarget;
            perRISSpatialMarginDb = max( ...
                options.maximumAllowedMaliciousGainDb-gainDb, ...
                perRISReductionDb-options.minimumPerRISReductionDb);
            minimumSpatialMarginDb = min(perRISSpatialMarginDb);

            servingRetention = max(abs(referenceWeights'*weights)^2, ...
                realmin("double"));
            servingBeamLossDb = -10*log10(servingRetention);

            candidateAuthorizedResponse = ...
                weights'*authorizedRISSteering;
            authorizedRetention = abs(candidateAuthorizedResponse)^2/max( ...
                abs(referenceAuthorizedResponse)^2,realmin("double"));
            authorizedRISLossDb = ...
                -10*log10(max(authorizedRetention,realmin("double")));
            normalizedRISPhaseChange = abs(angle(exp(1j*( ...
                angle(referenceAuthorizedResponse)- ...
                angle(candidateAuthorizedResponse)))))/pi;
            score = -servingBeamLossDb- ...
                options.authorizedRISWeight*max(0,authorizedRISLossDb)+ ...
                options.nullPenaltyWeight*minimumSpatialMarginDb- ...
                options.beamSwitchPenaltyDb*double( ...
                candidateSeedBeam(candidateIndex)~=double(referenceBeam))- ...
                options.phaseChangePenaltyDb*normalizedRISPhaseChange;

            candidateScore(candidateIndex) = score;
            candidateServingLossDb(candidateIndex) = servingBeamLossDb;
            candidateAuthorizedLossDb(candidateIndex) = authorizedRISLossDb;
            candidateNullReductionDb(candidateIndex) = nullReductionDb;
            candidateMinimumSpatialMarginDb(candidateIndex) = ...
                minimumSpatialMarginDb;
            candidateAllRISAcceptable(candidateIndex) = ...
                all(perRISAcceptable);
            candidateFeasible(candidateIndex) = ...
                servingBeamLossDb<=options.maximumServingBeamLossDb && ...
                authorizedRISLossDb<= ...
                options.maximumAuthorizedRISIlluminationLossDb && ...
                candidateAllRISAcceptable(candidateIndex);
        end

        % Per-RIS safety limits are never relaxed to populate the shortlist.
        % If no candidate satisfies every malicious-RIS constraint, the
        % controller retains the verified S2 replay command.
        effectiveMinimumNullReductionDb = ...
            options.minimumPerRISReductionDb;

        shortlist = selectDiverseShortlist( ...
            candidateScore,candidateServingLossDb, ...
            candidateAuthorizedLossDb,candidateMinimumSpatialMarginDb, ...
            candidateFeasible,candidateLLMStrategyIndex, ...
            options.shortlistSize);

        % Stage 2: probe the S2 replay command using CSI-RS. In simulation,
        % evaluateAnalyticAction is the hidden plant. Only its noisy scalar
        % SINR feedback is exposed to the controller.
        replayAttacked = evaluateAnalyticAction( ...
            cfg,twin,frame,referenceWeights,referenceCoeff,true);
        replayMeasuredSINRDb = measureSINRUsingCSIRS( ...
            replayAttacked.sinrDb,options);

        bestMeasuredSINRDb = replayMeasuredSINRDb;
        bestCandidateMeasuredSINRDb = -Inf;
        best = struct;
        for shortlistIndex = 1:numel(shortlist)
            candidateIndex = shortlist(shortlistIndex);
            weights = candidateWeights(:,candidateIndex);
            candidateAuthorizedResponse = ...
                weights'*authorizedRISSteering;

            % Preserve the S1 RIS-to-UE alignment without UE coordinates.
            % The known first-hop phase change is subtracted from all
            % authorized-RIS elements, then quantized to hardware states.
            commonPhaseCorrection = ...
                angle(referenceAuthorizedResponse)- ...
                angle(candidateAuthorizedResponse);
            candidatePhase = uint8(mod(round( ...
                (angle(referenceCoeff)+commonPhaseCorrection)/ ...
                phaseStepRIS),2^cfg.ris.phaseBits));
            candidateCoeff = exp( ...
                1j*phaseStepRIS*double(candidatePhase));

            trialPlantMetrics = evaluateAnalyticAction( ...
                cfg,twin,frame,weights,candidateCoeff,true);
            trialMeasuredSINRDb = measureSINRUsingCSIRS( ...
                trialPlantMetrics.sinrDb,options);

            bestCandidateMeasuredSINRDb = max( ...
                bestCandidateMeasuredSINRDb,trialMeasuredSINRDb);

            if trialMeasuredSINRDb>bestMeasuredSINRDb
                bestMeasuredSINRDb = trialMeasuredSINRDb;
                best.weights = weights;
                best.risCoeff = candidateCoeff;
                best.risPhaseIndex = candidatePhase;
                best.plantMetrics = trialPlantMetrics;
                best.gainDb = steeringGainDb( ...
                    maliciousSteering,weights);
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
                best.llmStrategyIndex = ...
                    candidateLLMStrategyIndex(candidateIndex);
            end
        end

        measuredRecoveryDb = ...
            bestMeasuredSINRDb-replayMeasuredSINRDb;
        if isfinite(bestCandidateMeasuredSINRDb)
            bestProbedRecoveryDb = ...
                bestCandidateMeasuredSINRDb-replayMeasuredSINRDb;
        else
            bestProbedRecoveryDb = NaN;
        end
        measurementAccepted = isfield(best,"weights") && ...
            measuredRecoveryDb>=options.minimumMeasuredRecoveryDb;
        if isfield(best,"weights")
            bestPerRISReductionDb = referenceGainDb-best.gainDb;
            bestPassesAbsoluteGainLimit = best.gainDb<= ...
                options.maximumAllowedMaliciousGainDb;
            bestPassesRelativeReductionTarget = ...
                bestPerRISReductionDb>= ...
                options.minimumPerRISReductionDb;
            bestPerRISAcceptable = ...
                bestPassesAbsoluteGainLimit | ...
                bestPassesRelativeReductionTarget;
            bestAllRISAcceptable = all(bestPerRISAcceptable);
        else
            bestPerRISReductionDb = zeros(numberOfMaliciousRISs,1);
            bestPassesAbsoluteGainLimit = false( ...
                numberOfMaliciousRISs,1);
            bestPassesRelativeReductionTarget = false( ...
                numberOfMaliciousRISs,1);
            bestPerRISAcceptable = false(numberOfMaliciousRISs,1);
            bestAllRISAcceptable = false;
        end
        measurementAccepted = measurementAccepted && ...
            bestAllRISAcceptable;

        if measurementAccepted
            attackedMetrics = best.plantMetrics;
            replayNominal = evaluateAnalyticAction( ...
                cfg,twin,frame,referenceWeights,referenceCoeff,false);
            nominalMetrics = evaluateAnalyticAction( ...
                cfg,twin,frame,best.weights,best.risCoeff,false);
            recoveryDb = attackedMetrics.sinrDb-replayAttacked.sinrDb;
            nominalLossDb = replayNominal.sinrDb-nominalMetrics.sinrDb;
            appliedWeights = best.weights;
            appliedCoeff = best.risCoeff;
            appliedPhase = best.risPhaseIndex;
            relativePowerRatio = attackedMetrics.receivedPowerW/max( ...
                replayAttacked.receivedPowerW,realmin("double"));
            metrics = anchoredMetrics(logS2,frame,relativePowerRatio,cfg);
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
            status = "CSI-RS-validated-command";
            if best.isLLM
                status = "LLM-candidate-CSI-RS-validated";
            end
            selectedIsLLM = best.isLLM;
            selectedLLMStrategyIndex = best.llmStrategyIndex;
        else
            appliedWeights = referenceWeights;
            appliedCoeff = referenceCoeff;
            appliedPhase = referencePhase;
            metrics = anchoredMetrics(logS2,frame,1,cfg);
            selectedGainDb = referenceGainDb;
            selectedPerRISReductionDb = zeros(numberOfMaliciousRISs,1);
            selectedPassesAbsoluteGainLimit = referenceGainDb<= ...
                options.maximumAllowedMaliciousGainDb;
            selectedPassesRelativeReductionTarget = false( ...
                numberOfMaliciousRISs,1);
            selectedPerRISAcceptable = ...
                selectedPassesAbsoluteGainLimit;
            selectedAllRISAcceptable = all(selectedPerRISAcceptable);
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
            fallback = true;
            if isfield(best,"weights") && ~bestAllRISAcceptable
                status = "held-S2-replay-per-RIS-safety-fallback";
            else
                status = "held-S2-replay-command";
            end
            selectedIsLLM = false;
            selectedLLMStrategyIndex = 0;
        end
        numberOfProbes = 1+numel(shortlist);
        llmCandidateProbed = any(candidateIsLLM(shortlist));
        feasibleCandidateCount = sum(candidateFeasible);
        shortlistCandidateCount = numel(shortlist);
    else
        appliedWeights = referenceWeights;
        appliedCoeff = referenceCoeff;
        appliedPhase = referencePhase;
        metrics = anchoredMetrics(logS1,frame,1,cfg);
        selectedGainDb = referenceGainDb;
        selectedPerRISReductionDb = zeros(numberOfMaliciousRISs,1);
        selectedPassesAbsoluteGainLimit = referenceGainDb<= ...
            options.maximumAllowedMaliciousGainDb;
        selectedPassesRelativeReductionTarget = false( ...
            numberOfMaliciousRISs,1);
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
        status = "S1-command-replay";
        selectedIsLLM = false;
        selectedLLMStrategyIndex = 0;
        llmCandidateProbed = false;
        effectiveMinimumNullReductionDb = 0;
        feasibleCandidateCount = 0;
        shortlistCandidateCount = 0;
        bestProbedRecoveryDb = 0;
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
    log.authorizedRISIlluminationLossDb(frame) = ...
        selectedAuthorizedRISLossDb;
    log.controllerScore(frame) = selectedControllerScore;
    log.measuredRecoveryDb(frame) = measuredRecoveryDb;
    log.numberOfCSIRSProbes(frame) = numberOfProbes;
    log.maliciousGainDb(:,frame) = selectedGainDb;
    log.referenceMaliciousGainDb(:,frame) = referenceGainDb;
    log.perRISReductionDb(:,frame) = selectedPerRISReductionDb;
    log.remainingPowerPercent(:,frame) = ...
        100*10.^(-selectedPerRISReductionDb/10);
    log.passesAbsoluteGainLimit(:,frame) = ...
        selectedPassesAbsoluteGainLimit;
    log.passesRelativeReductionTarget(:,frame) = ...
        selectedPassesRelativeReductionTarget;
    log.perRISAcceptable(:,frame) = selectedPerRISAcceptable;
    log.allMaliciousRISAcceptable(frame) = ...
        selectedAllRISAcceptable;
    log.maximumMaliciousGainDb(frame) = max(selectedGainDb);
    log.referenceMaximumMaliciousGainDb(frame) = max(referenceGainDb);
    log.nullReductionDb(frame) = selectedNullReductionDb;
    log.effectiveMinimumNullReductionDb(frame) = ...
        effectiveMinimumNullReductionDb;
    log.feasibleCandidateCount(frame) = feasibleCandidateCount;
    log.shortlistCandidateCount(frame) = shortlistCandidateCount;
    log.bestProbedRecoveryDb(frame) = bestProbedRecoveryDb;
    log.controlLatencyMs(frame) = 1000*toc(timerValue);
    if selectedIsLLM
        log.candidateSource(frame) = "GPT-OSS";
    elseif fallback
        log.candidateSource(frame) = "S2-replay-fallback";
    else
        log.candidateSource(frame) = "deterministic";
    end
    log.llmStrategyIndex(frame) = selectedLLMStrategyIndex;
    log.llmCandidateProbed(frame) = llmCandidateProbed;
    log.llmGeneratedWeightsApplied(frame) = accepted && selectedIsLLM;
end

log.maliciousAnglesDeg = maliciousAnglesDeg;
log.authorizedRISAngleDeg = authorizedRISAngleDeg;
log.maliciousSteeringMatrix = maliciousSteering;
log.candidateWeights = candidateWeights;
log.candidateSeedBeam = candidateSeedBeam;
log.candidateBlend = candidateBlend;
log.candidateIsLLM = candidateIsLLM;
log.candidateLLMStrategyIndex = candidateLLMStrategyIndex;
log.evaluationMethod = ...
    "Per-RIS spatial safety plus CSI-RS measurement validation";
log.maximumAllowedMaliciousGainDb = ...
    options.maximumAllowedMaliciousGainDb;
log.minimumPerRISReductionDb = ...
    options.minimumPerRISReductionDb;
end

function shortlist = selectDiverseShortlist( ...
        score,servingLossDb,authorizedLossDb,nullReductionDb, ...
        feasible,llmStrategyIndex,maximumShortlistSize)
%SELECTDIVERSESHORTLIST Retain high-score and physically diverse candidates.
eligible = find(feasible & isfinite(score));
if isempty(eligible)
    shortlist = zeros(0,1);
    return
end

[~,scoreOrderLocal] = sort(score(eligible),"descend");
scoreOrder = eligible(scoreOrderLocal);
[~,bestServingLocal] = min(servingLossDb(eligible));
[~,bestAuthorizedLocal] = min(authorizedLossDb(eligible));
[~,bestNullLocal] = max(nullReductionDb(eligible));

priority = [ ...
    scoreOrder(1); ...
    eligible(bestServingLocal); ...
    eligible(bestAuthorizedLocal); ...
    eligible(bestNullLocal)];

% Preserve LLM strategy diversity before filling the remaining positions
% by the scalar geometry score J. For each strategy, retain its highest-J
% feasible candidate. Strategy index zero denotes a deterministic candidate.
strategyIDs = unique(llmStrategyIndex(eligible),"stable");
strategyIDs = strategyIDs(strategyIDs>0);
for strategyID = reshape(strategyIDs,1,[])
    strategyCandidates = eligible(llmStrategyIndex(eligible)==strategyID);
    [~,bestLocal] = max(score(strategyCandidates));
    priority(end+1,1) = strategyCandidates(bestLocal); %#ok<AGROW>
end
priority = [priority;scoreOrder(:)];
priority = unique(priority,"stable");
shortlist = priority(1:min(maximumShortlistSize,numel(priority)));
end

function measuredSINRDb = measureSINRUsingCSIRS(trueSINRDb,options)
%MEASURESINRUSINGCSIRS Model repeated CSI-RS measurement and UE feedback.
measurementValues = trueSINRDb+ ...
    options.measurementNoiseStdDb*randn( ...
    options.numberOfProbeRepetitions,1);
measuredSINRDb = mean(measurementValues,"omitnan");
end

function [weights,seedBeam,blendValue,isLLM,llmStrategyIndex] = ...
        buildCandidatePool( ...
        twin,cfg,maliciousSteering, ...
        authorizedRISSteering,options)
numberOfAntennas = cfg.oru.numElements;
numberOfBeams = cfg.oru.numBeams;
alphas = linspace(0,1,options.numberOfTradeoffPoints);
numberOfLLMStrategies = 0;
if isfield(cfg,"defense") && isfield(cfg.defense,"llmStrategies")
    numberOfLLMStrategies = numel(cfg.defense.llmStrategies);
end
numberOfDeterministicTradeoffs = 0;
if options.includeDeterministicCandidates
    numberOfDeterministicTradeoffs = numel(alphas);
end
maximumCandidates = numberOfBeams*( ...
    numberOfDeterministicTradeoffs+2*numberOfLLMStrategies);
weights = complex(zeros(numberOfAntennas,maximumCandidates));
seedBeam = zeros(maximumCandidates,1);
blendValue = zeros(maximumCandidates,1);
isLLM = false(maximumCandidates,1);
llmStrategyIndex = zeros(maximumCandidates,1);
candidateCount = 0;

% Regularized malicious-direction suppression matrix. With rho>0 this is
% an attenuation operator, not an exact orthogonal null-space projector.
maliciousGramMatrix = ...
    maliciousSteering'*maliciousSteering+ ...
    options.regularizationParameter*eye(size(maliciousSteering,2));
regularizedMaliciousOperator = maliciousSteering*( ...
    maliciousGramMatrix\maliciousSteering');

for beamIndex = 1:numberOfBeams
    reference = twin.beamWeights(:,beamIndex);
    reference = reference/norm(reference,2);
    if options.includeDeterministicCandidates
        for alpha = alphas
            rawWeights = (eye(numberOfAntennas)- ...
                alpha*regularizedMaliciousOperator)*reference;
            if norm(rawWeights,2)<=1e-12 || any(~isfinite(rawWeights))
                continue
            end
            candidate = quantizePhaseOnly(rawWeights,cfg.oru.phaseBits);
            duplicate = false;
            for oldIndex = 1:candidateCount
                if abs(candidate'*weights(:,oldIndex))>1-1e-12
                    duplicate = true;
                    break
                end
            end
            if ~duplicate
                candidateCount = candidateCount+1;
                weights(:,candidateCount) = candidate;
                seedBeam(candidateCount) = beamIndex;
                blendValue(candidateCount) = alpha;
                isLLM(candidateCount) = false;
                llmStrategyIndex(candidateCount) = 0;
            end
        end
    end

    % Optional S7 candidates. GPT-OSS supplies low-dimensional synthesis
    % coefficients. MATLAB expands them into hardware-feasible, constant-
    % modulus, phase-quantized N-element O-RU weights. The LLM never writes
    % arbitrary RF samples directly to the O-RU.
    for strategyIndex = 1:numberOfLLMStrategies
        strategy = cfg.defense.llmStrategies(strategyIndex);
        requiredFields = ["codebookAnchorWeight" ...
            "authorizedRISWeight" "nullStrength"];
        if ~all(isfield(strategy,requiredFields))
            continue
        end
        desiredWeights = ...
            double(strategy.codebookAnchorWeight)*reference+ ...
            double(strategy.authorizedRISWeight)*authorizedRISSteering;
        alpha = min(max(double(strategy.nullStrength),0),1);
        rawWeights = (eye(numberOfAntennas)- ...
            alpha*regularizedMaliciousOperator)*desiredWeights;
        if norm(rawWeights,2)<=1e-12 || any(~isfinite(rawWeights))
            continue
        end
        candidate = quantizePhaseOnly(rawWeights,cfg.oru.phaseBits);

        % The regularized projection supplies a physically meaningful
        % initialization. A discrete coordinate-ascent stage then repairs
        % distortion introduced by constant-modulus phase quantization. The
        % LLM coefficients define the tradeoff; MATLAB solves the resulting
        % hardware-constrained quadratic surrogate.
        servingWeight = max(double(strategy.codebookAnchorWeight),1e-6);
        authorizedWeight = max(double(strategy.authorizedRISWeight),0);
        maliciousWeight = max(alpha,1e-6);
        surrogateMatrix = ...
            servingWeight*(reference*reference')+ ...
            authorizedWeight*(authorizedRISSteering* ...
                authorizedRISSteering')- ...
            maliciousWeight*(maliciousSteering*maliciousSteering')/ ...
                max(1,size(maliciousSteering,2));
        surrogateMatrix = (surrogateMatrix+surrogateMatrix')/2;
        refinedCandidate = optimizeQuantizedPhaseBeam( ...
            candidate,surrogateMatrix,cfg.oru.phaseBits, ...
            options.maximumPhaseOptimizationSweeps);

        candidateVariants = [candidate refinedCandidate];
        for variantIndex = 1:size(candidateVariants,2)
            currentCandidate = candidateVariants(:,variantIndex);
            duplicate = false;
            for oldIndex = 1:candidateCount
                if abs(currentCandidate'*weights(:,oldIndex))>1-1e-12
                    duplicate = true;
                    break
                end
            end
            if ~duplicate
                candidateCount = candidateCount+1;
                weights(:,candidateCount) = currentCandidate;
                seedBeam(candidateCount) = beamIndex;
                blendValue(candidateCount) = alpha;
                isLLM(candidateCount) = true;
                llmStrategyIndex(candidateCount) = strategyIndex;
            end
        end
    end
end
weights = weights(:,1:candidateCount);
seedBeam = seedBeam(1:candidateCount);
blendValue = blendValue(1:candidateCount);
isLLM = isLLM(1:candidateCount);
llmStrategyIndex = llmStrategyIndex(1:candidateCount);
if isfinite(options.maximumCandidateCount) && ...
        candidateCount>options.maximumCandidateCount
    llmIndices = find(isLLM);
    deterministicIndices = find(~isLLM);
    maximumCount = options.maximumCandidateCount;
    if numel(llmIndices)>=maximumCount
        selected = llmIndices(round(linspace( ...
            1,numel(llmIndices),maximumCount)));
    else
        remainingCount = maximumCount-numel(llmIndices);
        if numel(deterministicIndices)>remainingCount
            deterministicIndices = deterministicIndices(round(linspace( ...
                1,numel(deterministicIndices),remainingCount)));
        end
        selected = [llmIndices(:);deterministicIndices(:)];
    end
    selected = unique(selected,"stable");
    weights = weights(:,selected);
    seedBeam = seedBeam(selected);
    blendValue = blendValue(selected);
    isLLM = isLLM(selected);
    llmStrategyIndex = llmStrategyIndex(selected);
end
end

function weights = optimizeQuantizedPhaseBeam( ...
        weights,surrogateMatrix,phaseBits,maximumSweeps)
%OPTIMIZEQUANTIZEDPHASEBEAM Coordinate ascent over hardware phase states.
%
% Maximizes real(w'*R*w) subject to constant modulus and the finite O-RU
% phase alphabet. Each element update is nondecreasing for the surrogate.
numberOfAntennas = numel(weights);
numberOfStates = 2^double(phaseBits);
phaseStep = 2*pi/numberOfStates;
phaseStates = exp(1j*phaseStep*(0:numberOfStates-1))/ ...
    sqrt(numberOfAntennas);
weights = quantizePhaseOnly(weights,phaseBits);
for sweep = 1:maximumSweeps
    changed = false;
    for antennaIndex = 1:numberOfAntennas
        coupling = surrogateMatrix(antennaIndex,:)*weights- ...
            surrogateMatrix(antennaIndex,antennaIndex)* ...
            weights(antennaIndex);
        if abs(coupling)<=1e-14
            continue
        end
        elementObjectives = 2*real(conj(phaseStates)*coupling);
        [~,bestStateIndex] = max(elementObjectives);
        newValue = phaseStates(bestStateIndex);
        if abs(newValue-weights(antennaIndex))>1e-14
            weights(antennaIndex) = newValue;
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
components = analyticChannelComponents( ...
    cfg,twin,frame,weights,false);
physicalRISCoeff = cfg.ris.amplitudeEfficiency.*risCoeff(:);
legitimateRISChannel = sum( ...
    components.risToUE.*components.oruToRIS.*physicalRISCoeff);
desiredChannel = components.directChannel+legitimateRISChannel;
maliciousChannel = 0;
if includeMaliciousRIS
    maliciousAmplitude = computeMaliciousAmplitude( ...
        cfg,twin,frame,weights,components.uePosition);
    maliciousChannel = maliciousAmplitude* ...
        exp(1j*(angle(desiredChannel)+pi));
end
effectiveChannel = desiredChannel+maliciousChannel;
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

function maliciousAmplitude = computeMaliciousAmplitude( ...
        cfg,twin,frame,weights,uePosition)
maliciousAmplitude = 0;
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
    maliciousAmplitude = maliciousAmplitude+pathAmplitude*beamResponse;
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
