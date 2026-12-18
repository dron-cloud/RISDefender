%% ========================================================================
% RQ5: Robustness to U-RIS location / direction error
%
% The attack plant always uses the TRUE U-RIS positions.  RISDefender uses
% only perturbed controller-side U-RIS position estimates.  Each estimate
% preserves the true O-RU-to-U-RIS range but has an exact angular error:
%
%   DeltaOmega = {0,1,2,5,10} degrees.
%
% For each nonzero error, several directions on the error cone are tested to
% avoid drawing a conclusion from one favorable perturbation direction.
%% ========================================================================

clear functions
close all
clc
rehash toolboxcache

projectRoot = "/Users/dron/Downloads/oran_ris_twin_gptoss_testbed";
addpath(genpath(fullfile(projectRoot,"matlab")));

assert(~isempty(which("runS7DeterministicNoLLMAblationStudy")), ...
    "RQ5:MissingS7", ...
    "runS7DeterministicNoLLMAblationStudy.m is not on the path.");
assert(~isempty(which("buildRQ5AngularPerturbation")), ...
    "RQ5:MissingPerturbationHelper", ...
    "buildRQ5AngularPerturbation.m is not on the path.");

%% ========================================================================
% 1. RQ5 sweep
% ========================================================================

angularErrorsDeg = [0 1 2 5 10];
numberOfNonzeroErrorRealizations = 8;
attackMode = "destructive";

%% ========================================================================
% 2. Common system configuration
% ========================================================================

cfgBase = defaultConfig;
cfgBase.channel.backend = "analytic";
cfgBase.numFrames = 500;
cfgBase.randomSeed = 31;

if ~isfield(cfgBase,"output")
    cfgBase.output = struct();
end
cfgBase.output.enablePlots = false;

cfgBase.network.sendRISPackets = false;
cfgBase.network.sendCSIPackets = false;

% Hardware point used by the main RISDefender evaluation.
cfgBase.oru.phaseBits = 5;
cfgBase.ris.phaseBits = 2;
if isfield(cfgBase,"cdrl") && isfield(cfgBase.cdrl,"phaseBits")
    cfgBase.cdrl.phaseBits = cfgBase.oru.phaseBits;
end

%% ========================================================================
% 3. Fixed true geometry used by the plant and attacker
% ========================================================================

cfgBase.position.oru = [0;0;12];
cfgBase.position.ris = [20;8;6];
cfgBase.position.ue = [38;4;1.5];
if isfield(cfgBase.position,"activeUEIndex")
    cfgBase.position.activeUEIndex = 1;
end

cfgBase.untrustedRIS.enabled = true;

% Same two-U-RIS deployment used in the RQ2 comparison.
cfgBase.untrustedRIS.positions = [ ...
    21.650635    30; ...
    12.5        -15; ...
    7.0          9];
numberOfURIS = size(cfgBase.untrustedRIS.positions,2);

% Keep the physical U-RIS orientation fixed across all RQ5 runs.  These
% values affect the attack plant, but are not perturbed by localization error.
% Use the same calibrated two-U-RIS geometry as RQ2/RQ3.
cfgBase.untrustedRIS.orientationsDeg = [ ...
    -120    70; ...
    25   -15; ...
    15    10];

cfgBase.untrustedRIS.numElements = [400 400];
cfgBase.untrustedRIS.amplitudeEfficiency = [0.80 0.75];
cfgBase.untrustedRIS.reflectionGainLinear = [1.0 1.0];
cfgBase.untrustedRIS.startFrame = [51 51];
cfgBase.untrustedRIS.stopFrame = [450 450];
cfgBase.untrustedRIS.mode = repmat(attackMode,1,numberOfURIS);

% Canonical attack-model parameters.
cfgBase.untrustedRIS.attackPhaseBits = 2;
cfgBase.untrustedRIS.phaseBits = cfgBase.untrustedRIS.attackPhaseBits;
cfgBase.untrustedRIS.randomSearchTrials = 16;
cfgBase.untrustedRIS.randomSearchCandidates = ...
    cfgBase.untrustedRIS.randomSearchTrials;
cfgBase.untrustedRIS.calibrationMode = "target-relative";
cfgBase.untrustedRIS.targetAmplitudeRatio = [0.30 0.20];
cfgBase.untrustedRIS.referenceBeamIndex = 10;

%% ========================================================================
% 4. Localization interface: controller uses estimates, not true geometry
% ========================================================================

cfgBase.untrustedRIS.controllerKnowsGeometry = false;
cfgBase.localization.enabled = true;
cfgBase.localization.maliciousRISPositionEstimateM = ...
    cfgBase.untrustedRIS.positions;
% RQ5 isolates deterministic point-estimate bias.  The present controller
% uses the position estimate itself; covariance is retained as a zero-valued
% interface field and is not used to generate the candidate set.
cfgBase.localization.positionCovarianceM2 = ...
    zeros(3,3,numberOfURIS);
cfgBase.localization.confidence = ones(numberOfURIS,1);
cfgBase.localization.minimumConfidence = 0.70;
cfgBase.localization.maximumAgeSeconds = 5;
cfgBase.localization.timestampUtc = "RQ5-synthetic-estimate";
cfgBase.localization.allowDigitalTwinOracle = false;

%% ========================================================================
% 5. Full RISDefender configuration
% ========================================================================

cfgBase.defense.maximumAllowedMaliciousGainDb = -25;
cfgBase.defense.minimumPerRISReductionDb = 3;
cfgBase.defense.maximumDesiredLossDb = 2;
cfgBase.defense.maximumAuthorizedRISIlluminationLossDb = 2;
cfgBase.defense.minimumMeasuredRecoveryDb = 0.03;
cfgBase.defense.measurementNoiseStdDb = 0.02;
cfgBase.defense.numberOfSelectionRepetitions = 5;
cfgBase.defense.numberOfValidationRepetitions = 5;
cfgBase.defense.shortlistSize = 12;
cfgBase.defense.regularizationParameter = 1e-3;
cfgBase.defense.maximumPhaseOptimizationSweeps = 4;
cfgBase.defense.scoreSuppressionWeight = 0.50;
cfgBase.defense.scoreAuthorizedRISWeight = 0.75;
cfgBase.defense.scoreCommandCostWeight = 0.04;

% Same deterministic strategy set used by RQ2/RQ3/RQ4/RQ6.
cfgBase.ablation.strategiesPerRound = 8;
cfgBase.ablation.minimumAnchorWeight = 0.55;
cfgBase.ablation.maximumAuthorizedRISWeight = 1.0;
cfgBase.ablation.minimumNullStrength = 0.20;
cfgBase.ablation.maximumNullStrength = 1.0;

if ~isfield(cfgBase,"rq3")
    cfgBase.rq3 = struct();
end
cfgBase.rq3.geometryOnlySelection = false;
cfgBase.rq3.disableCoordinateRefinement = false;
cfgBase.rq3.disableAuthorizedRISPreservation = false;
cfgBase.rq3.disablePerRISValidation = false;
cfgBase.rq3.disableIndependentValidation = false;
cfgBase.rq3.disableFallback = false;

%% ========================================================================
% 6. Validate fixed configuration
% ========================================================================

assert(isequal(size(cfgBase.untrustedRIS.positions),[3 numberOfURIS]));
assert(isequal(size(cfgBase.untrustedRIS.orientationsDeg),[3 numberOfURIS]));
assert(numel(cfgBase.untrustedRIS.numElements)==numberOfURIS);
assert(numel(cfgBase.untrustedRIS.amplitudeEfficiency)==numberOfURIS);
assert(numel(cfgBase.untrustedRIS.reflectionGainLinear)==numberOfURIS);
assert(numel(cfgBase.untrustedRIS.startFrame)==numberOfURIS);
assert(numel(cfgBase.untrustedRIS.stopFrame)==numberOfURIS);
assert(numel(cfgBase.untrustedRIS.mode)==numberOfURIS);
assert(numel(cfgBase.untrustedRIS.targetAmplitudeRatio)==numberOfURIS);
assert(cfgBase.untrustedRIS.phaseBits==cfgBase.untrustedRIS.attackPhaseBits);
assert(cfgBase.untrustedRIS.randomSearchCandidates== ...
    cfgBase.untrustedRIS.randomSearchTrials);
assert(lower(string(cfgBase.untrustedRIS.calibrationMode))=="target-relative");
assert(cfgBase.untrustedRIS.referenceBeamIndex>=1);

%% ========================================================================
% 7. Count experiments and allocate raw results
% ========================================================================

numberOfExperiments = 1 + ...
    (numel(angularErrorsDeg)-1)*numberOfNonzeroErrorRealizations;

RequestedAngularErrorDeg = nan(numberOfExperiments,1);
Realization = nan(numberOfExperiments,1);
MeanActualAngularErrorDeg = nan(numberOfExperiments,1);
MaximumActualAngularErrorDeg = nan(numberOfExperiments,1);
MeanPositionErrorM = nan(numberOfExperiments,1);
MaximumPositionErrorM = nan(numberOfExperiments,1);
ActiveFrames = nan(numberOfExperiments,1);

S1TPMbps = nan(numberOfExperiments,1);
S2TPMbps = nan(numberOfExperiments,1);
RISDefenderTPMbps = nan(numberOfExperiments,1);
TPAttackLossMbps = nan(numberOfExperiments,1);
TPDefenseGainMbps = nan(numberOfExperiments,1);
TPRecoveryPct = nan(numberOfExperiments,1);
TPGapToS1Mbps = nan(numberOfExperiments,1);

S1SINRDb = nan(numberOfExperiments,1);
S2SINRDb = nan(numberOfExperiments,1);
RISDefenderSINRDb = nan(numberOfExperiments,1);
SINRAttackLossDb = nan(numberOfExperiments,1);
SINRDefenseGainDb = nan(numberOfExperiments,1);
SINRRecoveryPct = nan(numberOfExperiments,1);
SINRGapToS1Db = nan(numberOfExperiments,1);

AllRISAcceptablePct = nan(numberOfExperiments,1);
CommandAcceptancePct = nan(numberOfExperiments,1);
FallbackPct = nan(numberOfExperiments,1);
MeanFeasibleCandidates = nan(numberOfExperiments,1);
MeanShortlistCandidates = nan(numberOfExperiments,1);
MeanProbesPerFrame = nan(numberOfExperiments,1);
P95ControllerLatencyMs = nan(numberOfExperiments,1);
HarmfulActiveFramePct = nan(numberOfExperiments,1);

resultsByExperiment = cell(numberOfExperiments,1);
estimatesByExperiment = cell(numberOfExperiments,1);

rootOutputFolder = fullfile( ...
    projectRoot,"results","RQ5_URIS_location_error");
if ~isfolder(rootOutputFolder)
    mkdir(rootOutputFolder);
end

%% ========================================================================
% 8. Run RQ5
% ========================================================================

row = 0;
referenceS1TP = NaN;
referenceS2TP = NaN;
referenceS1SINR = NaN;
referenceS2SINR = NaN;

for errorIndex = 1:numel(angularErrorsDeg)
    requestedErrorDeg = angularErrorsDeg(errorIndex);

    if requestedErrorDeg==0
        numberOfRealizations = 1;
    else
        numberOfRealizations = numberOfNonzeroErrorRealizations;
    end

    for realizationIndex = 1:numberOfRealizations
        row = row+1;

        fprintf("\n\n");
        fprintf("============================================================\n");
        fprintf(" RQ5: DeltaOmega = %.1f deg, realization %d/%d\n", ...
            requestedErrorDeg,realizationIndex,numberOfRealizations);
        fprintf("============================================================\n");

        cfgRun = cfgBase;

        perturbation = buildRQ5AngularPerturbation( ...
            cfgBase.untrustedRIS.positions, ...
            cfgBase.position.oru, ...
            requestedErrorDeg, ...
            realizationIndex, ...
            numberOfRealizations);

        % Audit the generated localization error before running the plant.
        angularToleranceDeg = 1e-8;
        assert(all(abs( ...
            perturbation.actualAngularErrorDeg(:)-requestedErrorDeg) < ...
            angularToleranceDeg), ...
            "RQ5:AngularErrorMismatch", ...
            "Generated perturbation does not match the requested angular error.");

        rangeToleranceM = 1e-10*max(1,max(perturbation.trueRangeM));
        assert(max(abs(perturbation.rangeErrorM)) < rangeToleranceM, ...
            "RQ5:RangeNotPreserved", ...
            "The localization perturbation changed an O-RU-to-U-RIS range.");

        % Only the controller-side estimate is perturbed.  DO NOT change
        % cfgRun.untrustedRIS.positions, which is the true attack geometry.
        cfgRun.localization.maliciousRISPositionEstimateM = ...
            perturbation.estimatedPositionsM;
        cfgRun.localization.confidence = ones(numberOfURIS,1);
        cfgRun.localization.allowDigitalTwinOracle = false;
        cfgRun.untrustedRIS.controllerKnowsGeometry = false;

        assert(max(abs( ...
            cfgRun.untrustedRIS.positions(:)- ...
            cfgBase.untrustedRIS.positions(:)))==0, ...
            "RQ5:TrueGeometryChanged", ...
            "RQ5 must not perturb the true attacker geometry.");

        % Same random seed for every localization-error experiment so that
        % the only intended change is the controller-side U-RIS estimate.
        rng(cfgRun.randomSeed,"twister");

        outputFolder = fullfile( ...
            rootOutputFolder, ...
            sprintf("error_%04.1fdeg_r%02d", ...
            requestedErrorDeg,realizationIndex));
        if ~isfolder(outputFolder)
            mkdir(outputFolder);
        end

        geometryTable = table( ...
            (1:numberOfURIS).', ...
            cfgRun.untrustedRIS.positions(1,:).', ...
            cfgRun.untrustedRIS.positions(2,:).', ...
            cfgRun.untrustedRIS.positions(3,:).', ...
            cfgRun.localization.maliciousRISPositionEstimateM(1,:).', ...
            cfgRun.localization.maliciousRISPositionEstimateM(2,:).', ...
            cfgRun.localization.maliciousRISPositionEstimateM(3,:).', ...
            perturbation.actualAngularErrorDeg(:), ...
            perturbation.positionErrorM(:), ...
            'VariableNames',{ ...
            'URIS','TrueX','TrueY','TrueZ', ...
            'EstimatedX','EstimatedY','EstimatedZ', ...
            'AngularErrorDeg','PositionErrorM'});
        writetable(geometryTable,fullfile(outputFolder,"RQ5_geometry.csv"));

        results = runS7DeterministicNoLLMAblationStudy( ...
            outputFolder,cfgRun);

        resultsByExperiment{row} = results;
        estimatesByExperiment{row} = perturbation;

        attackMask = logical(results.attackMask(:));
        logS1 = results.logS1;
        logS2 = results.logS2;
        logS6 = results.logNoLLM;

        assert(sum(attackMask)==400, ...
            "RQ5:UnexpectedActiveFrames", ...
            "Expected exactly 400 attack-active frames (51--450).");

        % Audit: patched S6 must use the supplied estimate.
        % Audit: patched S6 must use the supplied estimate.
        assert(isfield(logS6,"controllerURISPositionEstimateM"), ...
            "RQ5:MissingControllerEstimateAudit", ...
            "Patched runS6ProposedJointOptimizationStudy.m is required. " + ...
            "The current S6 does not expose controller-side geometry.");

        assert(max(abs( ...
            logS6.controllerURISPositionEstimateM(:)- ...
            cfgRun.localization.maliciousRISPositionEstimateM(:)))<1e-10, ...
            "RQ5:ControllerDidNotUseEstimate", ...
            "RISDefender did not use the supplied U-RIS location estimate.");

        assert(isfield(logS6,"trueURISPositionsM"), ...
            "RQ5:MissingTrueGeometryAudit", ...
            "The S6 log does not contain trueURISPositionsM.");

        assert(max(abs( ...
            logS6.trueURISPositionsM(:)- ...
            cfgRun.untrustedRIS.positions(:)))<1e-10, ...
            "RQ5:PlantGeometryAuditFailed", ...
            "Logged true U-RIS geometry does not match the attack plant.");
        assert(max(abs( ...
            logS6.controllerURISPositionEstimateM(:)- ...
            cfgRun.localization.maliciousRISPositionEstimateM(:)))<1e-10, ...
            "RQ5:ControllerDidNotUseEstimate", ...
            "RISDefender did not use the supplied U-RIS location estimate.");
        assert(max(abs( ...
            logS6.trueURISPositionsM(:)- ...
            cfgRun.untrustedRIS.positions(:)))<1e-10, ...
            "RQ5:PlantGeometryAuditFailed", ...
            "Logged true U-RIS geometry does not match the attack plant.");

        RequestedAngularErrorDeg(row) = requestedErrorDeg;
        Realization(row) = realizationIndex;
        MeanActualAngularErrorDeg(row) = ...
            mean(perturbation.actualAngularErrorDeg);
        MaximumActualAngularErrorDeg(row) = ...
            max(perturbation.actualAngularErrorDeg);
        MeanPositionErrorM(row) = perturbation.meanPositionErrorM;
        MaximumPositionErrorM(row) = perturbation.maximumPositionErrorM;
        ActiveFrames(row) = sum(attackMask);

        S1TPMbps(row) = mean(logS1.throughputMbps(attackMask),"omitnan");
        S2TPMbps(row) = mean(logS2.throughputMbps(attackMask),"omitnan");
        RISDefenderTPMbps(row) = ...
            mean(logS6.throughputMbps(attackMask),"omitnan");
        TPAttackLossMbps(row) = S1TPMbps(row)-S2TPMbps(row);
        TPDefenseGainMbps(row) = RISDefenderTPMbps(row)-S2TPMbps(row);
        TPRecoveryPct(row) = safeRecoveryPercentRQ5( ...
            TPDefenseGainMbps(row),TPAttackLossMbps(row));
        TPGapToS1Mbps(row) = S1TPMbps(row)-RISDefenderTPMbps(row);

        S1SINRDb(row) = mean(logS1.sinrDb(attackMask),"omitnan");
        S2SINRDb(row) = mean(logS2.sinrDb(attackMask),"omitnan");
        RISDefenderSINRDb(row) = mean(logS6.sinrDb(attackMask),"omitnan");
        SINRAttackLossDb(row) = S1SINRDb(row)-S2SINRDb(row);
        SINRDefenseGainDb(row) = RISDefenderSINRDb(row)-S2SINRDb(row);
        SINRRecoveryPct(row) = safeRecoveryPercentRQ5( ...
            SINRDefenseGainDb(row),SINRAttackLossDb(row));
        SINRGapToS1Db(row) = S1SINRDb(row)-RISDefenderSINRDb(row);

        AllRISAcceptablePct(row) = 100*mean( ...
            logS6.allMaliciousRISAcceptable(attackMask),"omitnan");
        CommandAcceptancePct(row) = 100*mean( ...
            logS6.commandAccepted(attackMask),"omitnan");
        FallbackPct(row) = 100*mean( ...
            logS6.fallback(attackMask),"omitnan");
        MeanFeasibleCandidates(row) = mean( ...
            logS6.feasibleCandidateCount(attackMask),"omitnan");
        MeanShortlistCandidates(row) = mean( ...
            logS6.shortlistCandidateCount(attackMask),"omitnan");
        MeanProbesPerFrame(row) = mean( ...
            logS6.numberOfCSIRSProbes(attackMask),"omitnan");
        P95ControllerLatencyMs(row) = finitePercentileRQ5( ...
            logS6.controlLatencyMs(attackMask),95);

        % Safety metric: fraction of all attack-active frames in which an
        % actually applied defense candidate performs worse than undefended S2.
        assert(isfield(logS6,"candidateApplied"), ...
            "RQ5:MissingCandidateAppliedAudit", ...
            "S6 must expose candidateApplied for the RQ5 safety metric.");
        harmfulMask = attackMask & ...
            logical(logS6.candidateApplied(:)) & ...
            (logS6.sinrDb(:) < logS2.sinrDb(:));
        HarmfulActiveFramePct(row) = ...
            100*sum(harmfulMask)/sum(attackMask);

        % S1/S2 should not move with localization error because only the
        % controller estimate changes.  Assert this after the first run.
        if row==1
            referenceS1TP = S1TPMbps(row);
            referenceS2TP = S2TPMbps(row);
            referenceS1SINR = S1SINRDb(row);
            referenceS2SINR = S2SINRDb(row);
        else
            assert(abs(S1TPMbps(row)-referenceS1TP)<1e-8, ...
                "RQ5:S1ChangedAcrossErrors", ...
                "S1 changed even though only localization error should vary.");
            assert(abs(S2TPMbps(row)-referenceS2TP)<1e-8, ...
                "RQ5:S2ChangedAcrossErrors", ...
                "S2 changed even though only localization error should vary.");
            assert(abs(S1SINRDb(row)-referenceS1SINR)<1e-8, ...
                "RQ5:S1SINRChangedAcrossErrors", ...
                "S1 SINR changed across localization-error runs.");
            assert(abs(S2SINRDb(row)-referenceS2SINR)<1e-8, ...
                "RQ5:S2SINRChangedAcrossErrors", ...
                "S2 SINR changed across localization-error runs.");
        end

        fprintf("Requested angular error: %.2f deg\n",requestedErrorDeg);
        fprintf("Mean induced position error: %.3f m\n",MeanPositionErrorM(row));
        fprintf("RISDefender TP: %.4f Mbps\n",RISDefenderTPMbps(row));
        fprintf("TP defense gain over S2: %.4f Mbps\n",TPDefenseGainMbps(row));
        fprintf("RISDefender SINR: %.4f dB\n",RISDefenderSINRDb(row));
        fprintf("SINR defense gain over S2: %.4f dB\n",SINRDefenseGainDb(row));
        fprintf("All-U-RIS acceptable: %.2f%%\n",AllRISAcceptablePct(row));
        fprintf("Command acceptance: %.2f%%\n",CommandAcceptancePct(row));
        fprintf("Feasible candidates: %.3f\n",MeanFeasibleCandidates(row));
        fprintf("Harmful active frames: %.3f%%%%\n",HarmfulActiveFramePct(row));
    end
end

assert(row==numberOfExperiments);

%% ========================================================================
% 9. Raw per-realization table
% ========================================================================

rq5RawTable = table( ...
    RequestedAngularErrorDeg,Realization, ...
    MeanActualAngularErrorDeg,MaximumActualAngularErrorDeg, ...
    MeanPositionErrorM,MaximumPositionErrorM,ActiveFrames, ...
    S1TPMbps,S2TPMbps,RISDefenderTPMbps, ...
    TPAttackLossMbps,TPDefenseGainMbps,TPRecoveryPct,TPGapToS1Mbps, ...
    S1SINRDb,S2SINRDb,RISDefenderSINRDb, ...
    SINRAttackLossDb,SINRDefenseGainDb,SINRRecoveryPct,SINRGapToS1Db, ...
    AllRISAcceptablePct,CommandAcceptancePct,FallbackPct, ...
    MeanFeasibleCandidates,MeanShortlistCandidates, ...
    MeanProbesPerFrame,P95ControllerLatencyMs,HarmfulActiveFramePct);

writetable(rq5RawTable,fullfile( ...
    rootOutputFolder,"RQ5_location_error_raw.csv"));

%% ========================================================================
% 10. Aggregate over perturbation directions
% ========================================================================

nErrors = numel(angularErrorsDeg);
ErrorDeg = angularErrorsDeg(:);
NumRealizations = zeros(nErrors,1);
MeanPositionError = nan(nErrors,1);
MeanDefTP = nan(nErrors,1);
StdDefTP = nan(nErrors,1);
MeanTPDefenseGain = nan(nErrors,1);
StdTPDefenseGain = nan(nErrors,1);
WorstTPDefenseGain = nan(nErrors,1);
MeanDefSINR = nan(nErrors,1);
StdDefSINR = nan(nErrors,1);
MeanSINRDefenseGain = nan(nErrors,1);
StdSINRDefenseGain = nan(nErrors,1);
WorstSINRDefenseGain = nan(nErrors,1);
MeanAllRISAcceptablePct = nan(nErrors,1);
MeanCommandAcceptancePct = nan(nErrors,1);
MeanFallbackPct = nan(nErrors,1);
MeanFeasibleCandidateCount = nan(nErrors,1);
MeanProbes = nan(nErrors,1);
MeanP95LatencyMs = nan(nErrors,1);
MeanHarmfulActiveFramePct = nan(nErrors,1);
MeanTPRecoveryPct = nan(nErrors,1);
StdTPRecoveryPct = nan(nErrors,1);
MeanSINRRecoveryPct = nan(nErrors,1);
StdSINRRecoveryPct = nan(nErrors,1);

for k = 1:nErrors
    mask = abs(RequestedAngularErrorDeg-angularErrorsDeg(k))<1e-12;
    NumRealizations(k) = sum(mask);
    MeanPositionError(k) = mean(MeanPositionErrorM(mask),"omitnan");
    MeanDefTP(k) = mean(RISDefenderTPMbps(mask),"omitnan");
    StdDefTP(k) = std(RISDefenderTPMbps(mask),0,"omitnan");
    MeanTPDefenseGain(k) = mean(TPDefenseGainMbps(mask),"omitnan");
    StdTPDefenseGain(k) = std(TPDefenseGainMbps(mask),0,"omitnan");
    MeanTPRecoveryPct(k) = mean(TPRecoveryPct(mask),"omitnan");
    StdTPRecoveryPct(k) = std(TPRecoveryPct(mask),0,"omitnan");
    WorstTPDefenseGain(k) = min(TPDefenseGainMbps(mask),[],"omitnan");
    MeanDefSINR(k) = mean(RISDefenderSINRDb(mask),"omitnan");
    StdDefSINR(k) = std(RISDefenderSINRDb(mask),0,"omitnan");
    MeanSINRDefenseGain(k) = mean(SINRDefenseGainDb(mask),"omitnan");
    StdSINRDefenseGain(k) = std(SINRDefenseGainDb(mask),0,"omitnan");
    MeanSINRRecoveryPct(k) = mean(SINRRecoveryPct(mask),"omitnan");
    StdSINRRecoveryPct(k) = std(SINRRecoveryPct(mask),0,"omitnan");
    WorstSINRDefenseGain(k) = min(SINRDefenseGainDb(mask),[],"omitnan");
    MeanAllRISAcceptablePct(k) = mean(AllRISAcceptablePct(mask),"omitnan");
    MeanCommandAcceptancePct(k) = mean(CommandAcceptancePct(mask),"omitnan");
    MeanFallbackPct(k) = mean(FallbackPct(mask),"omitnan");
    MeanFeasibleCandidateCount(k) = mean(MeanFeasibleCandidates(mask),"omitnan");
    MeanProbes(k) = mean(MeanProbesPerFrame(mask),"omitnan");
    MeanP95LatencyMs(k) = mean(P95ControllerLatencyMs(mask),"omitnan");
    MeanHarmfulActiveFramePct(k) = ...
        mean(HarmfulActiveFramePct(mask),"omitnan");
end

% Retention relative to perfect localization.  This measures how much of the
% zero-error defense gain remains under localization error.
zeroTPGain = MeanTPDefenseGain(ErrorDeg==0);
zeroSINRGain = MeanSINRDefenseGain(ErrorDeg==0);

assert(isscalar(zeroTPGain) && isfinite(zeroTPGain) && zeroTPGain>0, ...
    "RQ5:InvalidZeroErrorTPGain", ...
    "Zero-error throughput defense gain must be positive and finite.");
assert(isscalar(zeroSINRGain) && isfinite(zeroSINRGain) && zeroSINRGain>0, ...
    "RQ5:InvalidZeroErrorSINRGain", ...
    "Zero-error SINR defense gain must be positive and finite.");
TPGainRetentionPct = 100*MeanTPDefenseGain/zeroTPGain;
SINRGainRetentionPct = 100*MeanSINRDefenseGain/zeroSINRGain;

rq5AggregateTable = table( ...
    ErrorDeg,NumRealizations,MeanPositionError, ...
    repmat(referenceS1TP,nErrors,1), ...
    repmat(referenceS2TP,nErrors,1), ...
    MeanDefTP,StdDefTP,MeanTPDefenseGain,StdTPDefenseGain, ...
    MeanTPRecoveryPct,StdTPRecoveryPct, ...
    WorstTPDefenseGain,TPGainRetentionPct, ...
    repmat(referenceS1SINR,nErrors,1), ...
    repmat(referenceS2SINR,nErrors,1), ...
    MeanDefSINR,StdDefSINR,MeanSINRDefenseGain,StdSINRDefenseGain, ...
    MeanSINRRecoveryPct,StdSINRRecoveryPct, ...
    WorstSINRDefenseGain,SINRGainRetentionPct, ...
    MeanAllRISAcceptablePct,MeanCommandAcceptancePct,MeanFallbackPct, ...
    MeanFeasibleCandidateCount,MeanProbes,MeanP95LatencyMs, ...
    MeanHarmfulActiveFramePct, ...
    'VariableNames',{ ...
    'AngularErrorDeg','NumRealizations','MeanPositionErrorM', ...
    'S1TPMbps','S2TPMbps','RISDefenderTPMbps','RISDefenderTPStdMbps', ...
    'TPDefenseGainMbps','TPDefenseGainStdMbps', ...
    'TPRecoveryPct','TPRecoveryStdPct','WorstTPDefenseGainMbps', ...
    'TPGainRetentionPct', ...
    'S1SINRDb','S2SINRDb','RISDefenderSINRDb','RISDefenderSINRStdDb', ...
    'SINRDefenseGainDb','SINRDefenseGainStdDb', ...
    'SINRRecoveryPct','SINRRecoveryStdPct','WorstSINRDefenseGainDb', ...
    'SINRGainRetentionPct', ...
    'AllRISAcceptablePct','CommandAcceptancePct','FallbackPct', ...
    'MeanFeasibleCandidates','MeanProbesPerFrame', ...
    'P95ControllerLatencyMs','HarmfulActiveFramePct'});

fprintf("\n\n============================================================\n");
fprintf(" RQ5 AGGREGATED PAPER RESULTS\n");
fprintf("============================================================\n");
disp(rq5AggregateTable)

rq5PaperTable = rq5AggregateTable(:,{ ...
    'AngularErrorDeg','MeanPositionErrorM', ...
    'TPRecoveryPct','TPGainRetentionPct', ...
    'SINRRecoveryPct','SINRGainRetentionPct', ...
    'CommandAcceptancePct','FallbackPct', ...
    'AllRISAcceptablePct','HarmfulActiveFramePct', ...
    'MeanFeasibleCandidates','MeanProbesPerFrame'});

fprintf("\n============================================================\n");
fprintf(" RQ5 PAPER TABLE\n");
fprintf("============================================================\n");
disp(rq5PaperTable)

writetable(rq5AggregateTable,fullfile( ...
    rootOutputFolder,"RQ5_location_error_aggregate.csv"));
writetable(rq5PaperTable,fullfile( ...
    rootOutputFolder,"RQ5_location_error_paper_table.csv"));

save(fullfile(rootOutputFolder,"RQ5_location_error_results.mat"), ...
    "rq5RawTable","rq5AggregateTable","rq5PaperTable", ...
    "resultsByExperiment","estimatesByExperiment", ...
    "angularErrorsDeg","numberOfNonzeroErrorRealizations", ...
    "cfgBase","-v7.3");

fprintf("\nRQ5 results saved to:\n%s\n",rootOutputFolder);
fprintf("RQ5 location-error robustness study completed.\n");

%% ========================================================================
% Local helpers
% ========================================================================
function value = safeRecoveryPercentRQ5(defenseGain,attackLoss)
%SAFERECOVERYPERCENTRQ5 Return recovery percentage with a safe denominator.
if ~isfinite(defenseGain) || ~isfinite(attackLoss) || attackLoss<=0
    value = NaN;
else
    value = 100*defenseGain/attackLoss;
end
end

function value = finitePercentileRQ5(values,percentileValue)
values = double(values(:));
values = values(isfinite(values));
if isempty(values)
    value = NaN;
    return
end
value = prctile(values,percentileValue);
end
