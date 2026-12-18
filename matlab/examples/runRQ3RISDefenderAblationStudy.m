%% ========================================================================
% runRQ3RISDefenderAblationStudy.m
%
% RQ3: Why are measurement validation and fallback necessary?
%
% This version is aligned with the four-mode U-RIS threat model and the
% calibrated RISDefender experiment used in RQ2:
%
%   1. destructive
%   2. coherent-destructive
%   3. random-search
%   4. fast-switching
%
% Ablations:
%   A1 Geometry-only selection
%   A2 Projection without coordinate refinement
%   A3 No independent validation
%   A4 No fallback
%   A5 Full RISDefender
%
% IMPORTANT:
%   - S1, S2, and the defense use identical geometry, seed, attack interval,
%     U-RIS phase resolution, attack calibration, and measurement noise.
%   - The requested attack mode must survive the entire S2 -> S6/S7 path.
%   - RQ3 controller latency is algorithm/controller latency, not the
%     end-to-end O-DU/O-CU/xApp closed-loop latency measured in RQ2.
% ========================================================================

clear variables
close all
clc

%% ========================================================================
% 1. Project setup
% ========================================================================

projectRoot = "/Users/dron/Downloads/oran_ris_twin_gptoss_testbed";
matlabFolder = fullfile(projectRoot,"matlab");

assert(isfolder(matlabFolder), ...
    "oranRIS:MissingMATLABFolder", ...
    "MATLAB folder not found: %s",matlabFolder);

restoredefaultpath
addpath(genpath(matlabFolder));
clear functions
rehash toolboxcache

requiredFunctions = [ ...
    "defaultConfig"
    "runS7DeterministicNoLLMAblationStudy"
    "runS6ProposedJointOptimizationStudy"
    "runS2MaliciousRISNoDefenseStudy"];

for k = 1:numel(requiredFunctions)

    functionPath = which(requiredFunctions(k));

    assert(~isempty(functionPath), ...
        "oranRIS:MissingRequiredFunction", ...
        "Required function is missing: %s",requiredFunctions(k));

end

% -------------------------------------------------------------------------
% Detect duplicate critical implementations on the MATLAB path.
% Duplicate experiment runners are dangerous because MATLAB may execute an
% older copy silently.
% -------------------------------------------------------------------------

criticalFunctions = [ ...
    "runS7DeterministicNoLLMAblationStudy"
    "runS6ProposedJointOptimizationStudy"
    "runS2MaliciousRISNoDefenseStudy"];

for k = 1:numel(criticalFunctions)

    allPaths = string(which(criticalFunctions(k),"-all"));
    allPaths = allPaths(strlength(allPaths)>0);

    fprintf("\nResolved %s:\n",criticalFunctions(k));
    disp(allPaths)

    assert(numel(allPaths)==1, ...
        "oranRIS:DuplicateExperimentFunction", ...
        ["Multiple implementations of %s are on the MATLAB path. " + ...
         "Remove/rename stale copies before running RQ3."], ...
        criticalFunctions(k));

end

%% ========================================================================
% 2. Canonical attack modes
% ========================================================================

attackModes = [ ...
    "destructive"
    "coherent-destructive"
    "random-search"
    "fast-switching"];

numberOfModes = numel(attackModes);

%% ========================================================================
% 3. RQ3 ablation definitions
% ========================================================================

ablationNames = [ ...
    "Geometry-only"
    "Projection-only"
    "No-independent-validation"
    "No-fallback"
    "Full-RISDefender"];

numberOfAblations = numel(ablationNames);

%% ========================================================================
% 4. Common configuration
%
% This block is intentionally matched to the calibrated four-mode RQ2
% experiment. Do not change one RQ3 parameter without changing the
% corresponding RQ2 parameter.
% ========================================================================

cfgBase = defaultConfig;

cfgBase.channel.backend = "analytic";
cfgBase.numFrames = 500;
cfgBase.randomSeed = 31;

% 100-ms experiment cadence. The numerical RQ3 controller runtime reported
% below is still controller-side runtime, not end-to-end transport latency.
if isfield(cfgBase,"controlPeriodSeconds")
    cfgBase.controlPeriodSeconds = 0.10;
end

%% ------------------------------------------------------------------------
% Geometry
% -------------------------------------------------------------------------

cfgBase.position.oru = [0;0;12];
cfgBase.position.ris = [20;8;6];
cfgBase.position.ue  = [38;4;1.5];

if isfield(cfgBase.position,"activeUEIndex")
    cfgBase.position.activeUEIndex = 1;
end

%% ------------------------------------------------------------------------
% U-RIS deployment, matched to RQ2
% -------------------------------------------------------------------------

cfgBase.untrustedRIS.enabled = true;
cfgBase.untrustedRIS.controllerKnowsGeometry = true;

cfgBase.untrustedRIS.positions = [ ...
    21.650635    30
    12.5        -15
     7.0          9];

numberOfURIS = size(cfgBase.untrustedRIS.positions,2);

cfgBase.untrustedRIS.orientationsDeg = [ ...
    -120    25
      70   -15
       0     0];

cfgBase.untrustedRIS.numElements = ...
    [400 400];

cfgBase.untrustedRIS.amplitudeEfficiency = ...
    [0.95 0.90];

cfgBase.untrustedRIS.reflectionGainLinear = ...
    [1.00 0.75];

cfgBase.untrustedRIS.startFrame = ...
    [51 51];

cfgBase.untrustedRIS.stopFrame = ...
    [450 450];

%% ------------------------------------------------------------------------
% Canonical attack definitions
%
% Keep both new and compatibility names so every attack helper in the
% repository receives the same parameterization.
% -------------------------------------------------------------------------

cfgBase.untrustedRIS.attackPhaseBits = 2;
cfgBase.untrustedRIS.phaseBits = 2;                 % compatibility alias

cfgBase.untrustedRIS.randomSearchTrials = 16;
cfgBase.untrustedRIS.randomSearchCandidates = 16;  % compatibility alias

cfgBase.untrustedRIS.calibrationMode = ...
    "target-relative";

cfgBase.untrustedRIS.targetAmplitudeRatio = ...
    [0.30 0.20];

cfgBase.untrustedRIS.referenceBeamIndex = ...
    10;

%% ------------------------------------------------------------------------
% Numerical RQ3 execution
% -------------------------------------------------------------------------

cfgBase.network.sendRISPackets = false;
cfgBase.network.sendCSIPackets = false;

if ~isfield(cfgBase,"output") || ~isstruct(cfgBase.output)
    cfgBase.output = struct();
end

% Batch RQ3 uses numerical outputs only.
cfgBase.output.enablePlots = false;

%% ------------------------------------------------------------------------
% Full RISDefender settings
% -------------------------------------------------------------------------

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

%% ------------------------------------------------------------------------
% Fixed deterministic strategy set
% -------------------------------------------------------------------------

if ~isfield(cfgBase,"ablation") || ~isstruct(cfgBase.ablation)
    cfgBase.ablation = struct();
end

cfgBase.ablation.strategiesPerRound = 8;
cfgBase.ablation.minimumAnchorWeight = 0.55;
cfgBase.ablation.maximumAuthorizedRISWeight = 1.0;
cfgBase.ablation.minimumNullStrength = 0.20;
cfgBase.ablation.maximumNullStrength = 1.0;

%% ------------------------------------------------------------------------
% RQ3 switches
% -------------------------------------------------------------------------

if ~isfield(cfgBase,"rq3") || ~isstruct(cfgBase.rq3)
    cfgBase.rq3 = struct();
end

cfgBase.rq3.geometryOnlySelection = false;
cfgBase.rq3.disableCoordinateRefinement = false;
cfgBase.rq3.disableAuthorizedRISPreservation = false;
cfgBase.rq3.disablePerRISValidation = false;
cfgBase.rq3.disableIndependentValidation = false;
cfgBase.rq3.disableFallback = false;

%% ------------------------------------------------------------------------
% Scientific sanity checks
% -------------------------------------------------------------------------

assert(isequal(size(cfgBase.untrustedRIS.positions),[3 numberOfURIS]));
assert(isequal(size(cfgBase.untrustedRIS.orientationsDeg),[3 numberOfURIS]));

vectorFields = [ ...
    "numElements"
    "amplitudeEfficiency"
    "reflectionGainLinear"
    "startFrame"
    "stopFrame"
    "targetAmplitudeRatio"];

for k = 1:numel(vectorFields)

    fieldName = vectorFields(k);

    assert(numel(cfgBase.untrustedRIS.(fieldName))==numberOfURIS, ...
        "oranRIS:URISParameterSize", ...
        "cfgBase.untrustedRIS.%s must contain one value per U-RIS.", ...
        fieldName);

end

assert(all(cfgBase.untrustedRIS.startFrame>=1));
assert(all(cfgBase.untrustedRIS.stopFrame<=cfgBase.numFrames));
assert(all(cfgBase.untrustedRIS.stopFrame>=cfgBase.untrustedRIS.startFrame));

%% ========================================================================
% 5. Allocate result rows
% ========================================================================

numberOfRows = numberOfModes*numberOfAblations;

AttackMode = strings(numberOfRows,1);
Ablation = strings(numberOfRows,1);
ActiveFrames = zeros(numberOfRows,1);

S1SINRDb = nan(numberOfRows,1);
S2SINRDb = nan(numberOfRows,1);
DefenseSINRDb = nan(numberOfRows,1);

SINRAttackLossDb = nan(numberOfRows,1);
SINRRecoveryDb = nan(numberOfRows,1);
ResidualSINRLossDb = nan(numberOfRows,1);
SINRRecoveryPct = nan(numberOfRows,1);

S1ThroughputMbps = nan(numberOfRows,1);
S2ThroughputMbps = nan(numberOfRows,1);
DefenseThroughputMbps = nan(numberOfRows,1);

ThroughputAttackLossMbps = nan(numberOfRows,1);
ThroughputRecoveryMbps = nan(numberOfRows,1);
ResidualThroughputLossMbps = nan(numberOfRows,1);
ThroughputRecoveryPct = nan(numberOfRows,1);

CQIRecovery = nan(numberOfRows,1);
BLERReduction = nan(numberOfRows,1);

AcceptedCommandPct = nan(numberOfRows,1);
FallbackPct = nan(numberOfRows,1);
AllRISAcceptablePct = nan(numberOfRows,1);
ValidationPassedPct = nan(numberOfRows,1);
DeploymentConditionsPassedPct = nan(numberOfRows,1);
SelectionPerformedPct = nan(numberOfRows,1);
IndependentValidationPerformedPct = nan(numberOfRows,1);
FallbackInvokedPct = nan(numberOfRows,1);
SelectedCandidateExistsPct = nan(numberOfRows,1);

% Two clearly different harmful-deployment denominators.
HarmfulAmongDeployedPct = nan(numberOfRows,1);
HarmfulActiveFramePct = nan(numberOfRows,1);

PositiveRecoveryFramePct = nan(numberOfRows,1);

MeanAuthorizedRISLossDb = nan(numberOfRows,1);
WorstAppliedURISGainDb = nan(numberOfRows,1);

MeanCSIRSProbesPerFrame = nan(numberOfRows,1);

ControllerLatencyMeanMs = nan(numberOfRows,1);
ControllerLatencyP95Ms = nan(numberOfRows,1);

MeanFeasibleCandidateCount = nan(numberOfRows,1);
MeanShortlistCandidateCount = nan(numberOfRows,1);

resultByRun = cell(numberOfRows,1);

rootOutputFolder = fullfile( ...
    projectRoot, ...
    "results", ...
    "RQ3_RISDefender_ablation");

if ~isfolder(rootOutputFolder)
    mkdir(rootOutputFolder);
end

%% ========================================================================
% 6. Run all attack-mode x ablation combinations
% ========================================================================

minimumSINRAttackLossDb = 0.25;
minimumThroughputAttackLossMbps = 0.05;

row = 0;

for modeIndex = 1:numberOfModes

    attackMode = attackModes(modeIndex);

    for ablationIndex = 1:numberOfAblations

        row = row+1;
        ablationName = ablationNames(ablationIndex);

        fprintf("\n============================================================\n");
        fprintf(" RQ3 %d/%d | %s | %s\n", ...
            row,numberOfRows,upper(attackMode),ablationName);
        fprintf("============================================================\n");

        cfgRun = cfgBase;

        % Same attack mode on every active U-RIS for this experiment.
        cfgRun.untrustedRIS.mode = ...
            repmat(attackMode,1,numberOfURIS);

        % -------------------------------------------------------------
        % Reset all RQ3 switches
        % -------------------------------------------------------------

        cfgRun.rq3.geometryOnlySelection = false;
        cfgRun.rq3.disableCoordinateRefinement = false;
        cfgRun.rq3.disableAuthorizedRISPreservation = false;
        cfgRun.rq3.disablePerRISValidation = false;
        cfgRun.rq3.disableIndependentValidation = false;
        cfgRun.rq3.disableFallback = false;

        % -------------------------------------------------------------
        % Enable exactly one ablation
        % -------------------------------------------------------------

        switch ablationName

            case "Geometry-only"

                cfgRun.rq3.geometryOnlySelection = true;

            case "Projection-only"

                cfgRun.rq3.disableCoordinateRefinement = true;

            case "No-independent-validation"

                cfgRun.rq3.disableIndependentValidation = true;

            case "No-fallback"

                cfgRun.rq3.disableFallback = true;

            case "Full-RISDefender"

                % All switches remain false.

            otherwise

                error( ...
                    "oranRIS:UnknownRQ3Ablation", ...
                    "Unknown RQ3 ablation: %s", ...
                    ablationName);

        end

        attackTag = ...
            matlab.lang.makeValidName(char(attackMode));

        ablationTag = ...
            matlab.lang.makeValidName(char(ablationName));

        outputFolder = ...
            fullfile( ...
            rootOutputFolder, ...
            attackTag, ...
            ablationTag);

        if ~isfolder(outputFolder)
            mkdir(outputFolder);
        end

        % -------------------------------------------------------------
        % Matched randomness
        % -------------------------------------------------------------

        rng(cfgRun.randomSeed,"twister");

        % -------------------------------------------------------------
        % Execute deterministic RISDefender ablation
        % -------------------------------------------------------------

        results = ...
            runS7DeterministicNoLLMAblationStudy( ...
            outputFolder, ...
            cfgRun);

        resultByRun{row} = results;

        % -------------------------------------------------------------
        % Validate output contract
        % -------------------------------------------------------------

        assert(isfield(results,"attackMask"));
        assert(isfield(results,"logS1"));
        assert(isfield(results,"logS2"));
        assert(isfield(results,"logNoLLM"));

        logS1 = results.logS1;
        logS2 = results.logS2;
        logDef = results.logNoLLM;

        requiredDefenseFields = [ ...
            "sinrDb"
            "throughputMbps"
            "cqi"
            "bler"
            "commandAccepted"
            "fallback"
            "allMaliciousRISAcceptable"
            "selectionPerformed"
            "independentValidationPerformed"
            "validationPassed"
            "deploymentConditionsPassed"
            "selectedCandidateExists"
            "candidateApplied"
            "fallbackInvoked"
            "servingRetained"
            "authorizedRISIlluminationLossDb"
            "maximumMaliciousGainDb"
            "numberOfCSIRSProbes"
            "controlLatencyMs"
            "feasibleCandidateCount"
            "shortlistCandidateCount"];

        for f = 1:numel(requiredDefenseFields)

            fieldName = requiredDefenseFields(f);

            assert(isfield(logDef,fieldName), ...
                "oranRIS:MissingRQ3ControllerLog", ...
                ["The active runS6/runS7 implementation does not provide " + ...
                 "logDef.%s. Install the latest RQ3 controller patch."], ...
                fieldName);

        end

        % -------------------------------------------------------------
        % Confirm requested attack mode survived the S2/S6/S7 pipeline.
        % This catches older runS6 versions that forcibly overwrite the
        % configured mode with "destructive".
        % -------------------------------------------------------------

        if isfield(results,"config") && ...
                isfield(results.config,"untrustedRIS") && ...
                isfield(results.config.untrustedRIS,"mode")

            actualModes = ...
                unique(lower(string(results.config.untrustedRIS.mode)));

            assert(numel(actualModes)==1 && actualModes==attackMode, ...
                "oranRIS:AttackModeOverwritten", ...
                ["Requested attack mode '%s', but the defense runner " + ...
                 "returned '%s'. Remove any internal line that forces " + ...
                 "cfg.untrustedRIS.mode='destructive'."], ...
                attackMode, ...
                strjoin(actualModes,", "));

        end

        attackMask = ...
            logical(results.attackMask(:));

        assert(nnz(attackMask)>0, ...
            "oranRIS:EmptyAttackInterval", ...
            "Attack mask contains no active frames.");

        AttackMode(row) = attackMode;
        Ablation(row) = ablationName;
        ActiveFrames(row) = nnz(attackMask);

        % -------------------------------------------------------------
        % S1 / S2 / defense KPMs
        % -------------------------------------------------------------

        S1SINRDb(row) = ...
            mean(logS1.sinrDb(attackMask),"omitnan");

        S2SINRDb(row) = ...
            mean(logS2.sinrDb(attackMask),"omitnan");

        DefenseSINRDb(row) = ...
            mean(logDef.sinrDb(attackMask),"omitnan");

        SINRAttackLossDb(row) = ...
            S1SINRDb(row)-S2SINRDb(row);

        % Scientific gate: the calibrated RQ2 threat model produces
        % multi-dB degradation. A sub-2-dB attack indicates that an older
        % attack implementation is still active somewhere in the path.
        fprintf( ...
            "Attack gate: %s | S1=%.3f dB | S2=%.3f dB | loss=%.3f dB\n", ...
            attackMode,S1SINRDb(row),S2SINRDb(row),SINRAttackLossDb(row));

        assert( ...
            SINRAttackLossDb(row)>=2.0, ...
            "oranRIS:RQ3WeakAttack", ...
            ["Canonical RQ3 attack '%s' produced only %.3f dB SINR loss. " + ...
             "The S2/S6 attack path is not aligned with the calibrated RQ2 model."], ...
            attackMode,SINRAttackLossDb(row));

        SINRRecoveryDb(row) = ...
            DefenseSINRDb(row)-S2SINRDb(row);

        ResidualSINRLossDb(row) = ...
            S1SINRDb(row)-DefenseSINRDb(row);

        if SINRAttackLossDb(row)>=minimumSINRAttackLossDb

            SINRRecoveryPct(row) = ...
                100 * ...
                SINRRecoveryDb(row) / ...
                SINRAttackLossDb(row);

        end

        S1ThroughputMbps(row) = ...
            mean(logS1.throughputMbps(attackMask),"omitnan");

        S2ThroughputMbps(row) = ...
            mean(logS2.throughputMbps(attackMask),"omitnan");

        DefenseThroughputMbps(row) = ...
            mean(logDef.throughputMbps(attackMask),"omitnan");

        ThroughputAttackLossMbps(row) = ...
            S1ThroughputMbps(row)-S2ThroughputMbps(row);

        assert( ...
            ThroughputAttackLossMbps(row)>=5.0, ...
            "oranRIS:RQ3WeakThroughputAttack", ...
            ["Canonical RQ3 attack '%s' produced only %.3f Mbps throughput loss. " + ...
             "Check the S2/S6 canonical attack implementation."], ...
            attackMode,ThroughputAttackLossMbps(row));

        ThroughputRecoveryMbps(row) = ...
            DefenseThroughputMbps(row)-S2ThroughputMbps(row);

        ResidualThroughputLossMbps(row) = ...
            S1ThroughputMbps(row)-DefenseThroughputMbps(row);

        if ThroughputAttackLossMbps(row)>=minimumThroughputAttackLossMbps

            ThroughputRecoveryPct(row) = ...
                100 * ...
                ThroughputRecoveryMbps(row) / ...
                ThroughputAttackLossMbps(row);

        end

        CQIRecovery(row) = ...
            mean( ...
            logDef.cqi(attackMask)- ...
            logS2.cqi(attackMask), ...
            "omitnan");

        BLERReduction(row) = ...
            mean( ...
            logS2.bler(attackMask)- ...
            logDef.bler(attackMask), ...
            "omitnan");

        % -------------------------------------------------------------
        % Controller decision behavior
        % -------------------------------------------------------------

        AcceptedCommandPct(row) = ...
            100*mean(logDef.commandAccepted(attackMask));

        FallbackPct(row) = ...
            100*mean(logDef.fallback(attackMask));

        AllRISAcceptablePct(row) = ...
            100*mean(logDef.allMaliciousRISAcceptable(attackMask));

        ValidationPassedPct(row) = ...
            100*mean(logDef.validationPassed(attackMask));

        DeploymentConditionsPassedPct(row) = ...
            100*mean(logDef.deploymentConditionsPassed(attackMask));

        SelectionPerformedPct(row) = ...
            100*mean(logDef.selectionPerformed(attackMask));

        IndependentValidationPerformedPct(row) = ...
            100*mean(logDef.independentValidationPerformed(attackMask));

        FallbackInvokedPct(row) = ...
            100*mean(logDef.fallbackInvoked(attackMask));

        SelectedCandidateExistsPct(row) = ...
            100*mean(logDef.selectedCandidateExists(attackMask));

        % -------------------------------------------------------------
        % Harmful deployment metrics
        % -------------------------------------------------------------

        deployedMask = ...
            attackMask & ...
            logical(logDef.candidateApplied(:));

        harmfulMask = ...
            deployedMask & ...
            (logDef.sinrDb(:)<logS2.sinrDb(:));

        if any(deployedMask)

            HarmfulAmongDeployedPct(row) = ...
                100 * ...
                nnz(harmfulMask) / ...
                nnz(deployedMask);

            MeanAuthorizedRISLossDb(row) = ...
                mean( ...
                logDef.authorizedRISIlluminationLossDb(deployedMask), ...
                "omitnan");

            WorstAppliedURISGainDb(row) = ...
                max( ...
                logDef.maximumMaliciousGainDb(deployedMask), ...
                [], ...
                "omitnan");

        else

            HarmfulAmongDeployedPct(row) = 0;
            MeanAuthorizedRISLossDb(row) = NaN;
            WorstAppliedURISGainDb(row) = NaN;

        end

        HarmfulActiveFramePct(row) = ...
            100 * ...
            nnz(harmfulMask) / ...
            nnz(attackMask);

        PositiveRecoveryFramePct(row) = ...
            100 * ...
            mean( ...
            logDef.sinrDb(attackMask)> ...
            logS2.sinrDb(attackMask));

        % -------------------------------------------------------------
        % Probe overhead and controller latency
        % -------------------------------------------------------------

        MeanCSIRSProbesPerFrame(row) = ...
            mean( ...
            logDef.numberOfCSIRSProbes(attackMask), ...
            "omitnan");

        latency = ...
            double(logDef.controlLatencyMs(attackMask));

        latency = ...
            latency(isfinite(latency) & latency>=0);

        if ~isempty(latency)

            ControllerLatencyMeanMs(row) = ...
                mean(latency);

            ControllerLatencyP95Ms(row) = ...
                finitePercentileLocal(latency,95);

        end

        MeanFeasibleCandidateCount(row) = ...
            mean( ...
            logDef.feasibleCandidateCount(attackMask), ...
            "omitnan");

        MeanShortlistCandidateCount(row) = ...
            mean( ...
            logDef.shortlistCandidateCount(attackMask), ...
            "omitnan");

        % -------------------------------------------------------------
        % Semantic validation of the active ablation
        % -------------------------------------------------------------

        activeMask = attackMask;
        candidateMask = ...
            activeMask & logical(logDef.selectedCandidateExists(:));

        switch ablationName

            case "Geometry-only"

                assert(~any(logDef.selectionPerformed(activeMask)), ...
                    "oranRIS:RQ3GeometrySelectionLeak", ...
                    "Geometry-only must not perform CSI-RS selection.");

                assert(~any(logDef.independentValidationPerformed(activeMask)), ...
                    "oranRIS:RQ3GeometryValidationLeak", ...
                    "Geometry-only must not perform independent validation.");

                assert(all(logDef.numberOfCSIRSProbes(activeMask)==0), ...
                    "oranRIS:RQ3GeometryProbeLeak", ...
                    "Geometry-only must use zero CSI-RS probes.");

                assert(~any(logDef.fallbackInvoked(activeMask)), ...
                    "oranRIS:RQ3GeometryFallbackLeak", ...
                    "Geometry-only must not invoke fallback.");

            case "Projection-only"

                assert(all(logDef.selectionPerformed(candidateMask)), ...
                    "oranRIS:RQ3ProjectionMissingSelection", ...
                    "Projection-only must retain measurement selection.");

                assert(all(logDef.independentValidationPerformed(candidateMask)), ...
                    "oranRIS:RQ3ProjectionMissingValidation", ...
                    "Projection-only must retain independent validation.");

                if isfield(logDef,"candidateVariant")
                    appliedMask = ...
                        activeMask & logical(logDef.candidateApplied(:));
                    assert(~any(string(logDef.candidateVariant(appliedMask))=="opt"), ...
                        "oranRIS:RQ3ProjectionAppliedOpt", ...
                        "Projection-only applied a refined opt candidate.");
                end

            case "No-independent-validation"

                assert(all(logDef.selectionPerformed(candidateMask)), ...
                    "oranRIS:RQ3NoIndMissingSelection", ...
                    "No-independent-validation must retain Stage-2 selection.");

                assert(~any(logDef.independentValidationPerformed(activeMask)), ...
                    "oranRIS:RQ3NoIndFreshValidation", ...
                    "No-independent-validation must not collect fresh validation measurements.");

            case "No-fallback"

                assert(all(logDef.selectionPerformed(candidateMask)), ...
                    "oranRIS:RQ3NoFallbackMissingSelection", ...
                    "No-fallback must retain measurement selection.");

                assert(all(logDef.independentValidationPerformed(candidateMask)), ...
                    "oranRIS:RQ3NoFallbackMissingValidation", ...
                    "No-fallback must retain independent validation.");

                assert(~any(logDef.fallbackInvoked(activeMask)), ...
                    "oranRIS:RQ3NoFallbackInvoked", ...
                    "No-fallback must never invoke the fallback mechanism.");

                assert(all(logDef.candidateApplied(candidateMask)), ...
                    "oranRIS:RQ3NoFallbackRejectedCandidate", ...
                    "No-fallback must apply every selected candidate.");

            case "Full-RISDefender"

                assert(all(logDef.selectionPerformed(candidateMask)), ...
                    "oranRIS:RQ3FullMissingSelection", ...
                    "Full RISDefender must perform measurement selection.");

                assert(all(logDef.independentValidationPerformed(candidateMask)), ...
                    "oranRIS:RQ3FullMissingValidation", ...
                    "Full RISDefender must perform independent validation.");

                assert(all(logDef.candidateApplied(activeMask) == ...
                    logDef.deploymentConditionsPassed(activeMask)), ...
                    "oranRIS:RQ3FullDeploymentMismatch", ...
                    "Full RISDefender deployment must follow final deployment conditions.");

                rejectedCandidateMask = ...
                    candidateMask & ...
                    ~logical(logDef.deploymentConditionsPassed(:));

                assert(all(logDef.fallbackInvoked(rejectedCandidateMask)), ...
                    "oranRIS:RQ3FullMissingFallback", ...
                    "Full RISDefender must fallback after a rejected selected candidate.");

        end

    end
end

%% ========================================================================
% 7. Full per-mode RQ3 table
% ========================================================================

rq3Table = table( ...
    AttackMode, ...
    Ablation, ...
    ActiveFrames, ...
    S1SINRDb, ...
    S2SINRDb, ...
    DefenseSINRDb, ...
    SINRAttackLossDb, ...
    SINRRecoveryDb, ...
    ResidualSINRLossDb, ...
    SINRRecoveryPct, ...
    S1ThroughputMbps, ...
    S2ThroughputMbps, ...
    DefenseThroughputMbps, ...
    ThroughputAttackLossMbps, ...
    ThroughputRecoveryMbps, ...
    ResidualThroughputLossMbps, ...
    ThroughputRecoveryPct, ...
    CQIRecovery, ...
    BLERReduction, ...
    AcceptedCommandPct, ...
    FallbackPct, ...
    AllRISAcceptablePct, ...
    SelectionPerformedPct, ...
    IndependentValidationPerformedPct, ...
    ValidationPassedPct, ...
    DeploymentConditionsPassedPct, ...
    FallbackInvokedPct, ...
    SelectedCandidateExistsPct, ...
    HarmfulAmongDeployedPct, ...
    HarmfulActiveFramePct, ...
    PositiveRecoveryFramePct, ...
    MeanAuthorizedRISLossDb, ...
    WorstAppliedURISGainDb, ...
    MeanCSIRSProbesPerFrame, ...
    ControllerLatencyMeanMs, ...
    ControllerLatencyP95Ms, ...
    MeanFeasibleCandidateCount, ...
    MeanShortlistCandidateCount);

fprintf("\n============================================================\n");
fprintf(" RQ3 FULL ABLATION RESULTS\n");
fprintf("============================================================\n");
disp(rq3Table)

writetable( ...
    rq3Table, ...
    fullfile(rootOutputFolder,"RQ3_ablation_all_modes.csv"));

%% ========================================================================
% 8. Verify S1/S2 invariance across ablations for each attack mode
%
% An ablation must change only the defense. It must not alter the S1/S2
% reference for the same attack mode.
% ========================================================================

referenceTolerance = 1e-9;

for modeIndex = 1:numberOfModes

    modeMask = ...
        rq3Table.AttackMode==attackModes(modeIndex);

    assert( ...
        max(rq3Table.S1SINRDb(modeMask))- ...
        min(rq3Table.S1SINRDb(modeMask)) < referenceTolerance, ...
        "oranRIS:S1ChangedAcrossAblations", ...
        "S1 SINR changed across ablations for attack mode %s.", ...
        attackModes(modeIndex));

    assert( ...
        max(rq3Table.S2SINRDb(modeMask))- ...
        min(rq3Table.S2SINRDb(modeMask)) < referenceTolerance, ...
        "oranRIS:S2ChangedAcrossAblations", ...
        "S2 SINR changed across ablations for attack mode %s.", ...
        attackModes(modeIndex));

    assert( ...
        max(rq3Table.S1ThroughputMbps(modeMask))- ...
        min(rq3Table.S1ThroughputMbps(modeMask)) < referenceTolerance, ...
        "oranRIS:S1TPChangedAcrossAblations", ...
        "S1 throughput changed across ablations for attack mode %s.", ...
        attackModes(modeIndex));

    assert( ...
        max(rq3Table.S2ThroughputMbps(modeMask))- ...
        min(rq3Table.S2ThroughputMbps(modeMask)) < referenceTolerance, ...
        "oranRIS:S2TPChangedAcrossAblations", ...
        "S2 throughput changed across ablations for attack mode %s.", ...
        attackModes(modeIndex));

end

%% ========================================================================
% 9. Aggregate each ablation across the four attack modes
% ========================================================================

AggregateAblation = ablationNames;

MeanSINRRecoveryDb = nan(numberOfAblations,1);
MeanSINRRecoveryPct = nan(numberOfAblations,1);

MeanTPRecoveryMbps = nan(numberOfAblations,1);
MeanTPRecoveryPct = nan(numberOfAblations,1);

MeanCQIRecovery = nan(numberOfAblations,1);
MeanBLERReduction = nan(numberOfAblations,1);

MeanAcceptedCommandPct = nan(numberOfAblations,1);
MeanFallbackPct = nan(numberOfAblations,1);
MeanAllRISAcceptablePct = nan(numberOfAblations,1);
MeanSelectionPerformedPct = nan(numberOfAblations,1);
MeanIndependentValidationPerformedPct = nan(numberOfAblations,1);
MeanValidationPassedPct = nan(numberOfAblations,1);
MeanDeploymentConditionsPassedPct = nan(numberOfAblations,1);
MeanFallbackInvokedPct = nan(numberOfAblations,1);
MeanSelectedCandidateExistsPct = nan(numberOfAblations,1);

MeanHarmfulAmongDeployedPct = nan(numberOfAblations,1);
MeanHarmfulActiveFramePct = nan(numberOfAblations,1);
MeanPositiveRecoveryFramePct = nan(numberOfAblations,1);

MeanAuthorizedRISLossDb = nan(numberOfAblations,1);
WorstURISGainDb = nan(numberOfAblations,1);

MeanProbesPerFrame = nan(numberOfAblations,1);
MeanControllerLatencyMs = nan(numberOfAblations,1);
PooledP95ControllerLatencyMs = nan(numberOfAblations,1);

for a = 1:numberOfAblations

    mask = ...
        rq3Table.Ablation==ablationNames(a);

    MeanSINRRecoveryDb(a) = ...
        mean(rq3Table.SINRRecoveryDb(mask),"omitnan");

    MeanSINRRecoveryPct(a) = ...
        mean(rq3Table.SINRRecoveryPct(mask),"omitnan");

    MeanTPRecoveryMbps(a) = ...
        mean(rq3Table.ThroughputRecoveryMbps(mask),"omitnan");

    MeanTPRecoveryPct(a) = ...
        mean(rq3Table.ThroughputRecoveryPct(mask),"omitnan");

    MeanCQIRecovery(a) = ...
        mean(rq3Table.CQIRecovery(mask),"omitnan");

    MeanBLERReduction(a) = ...
        mean(rq3Table.BLERReduction(mask),"omitnan");

    MeanAcceptedCommandPct(a) = ...
        mean(rq3Table.AcceptedCommandPct(mask),"omitnan");

    MeanFallbackPct(a) = ...
        mean(rq3Table.FallbackPct(mask),"omitnan");

    MeanAllRISAcceptablePct(a) = ...
        mean(rq3Table.AllRISAcceptablePct(mask),"omitnan");

    MeanSelectionPerformedPct(a) = ...
        mean(rq3Table.SelectionPerformedPct(mask),"omitnan");

    MeanIndependentValidationPerformedPct(a) = ...
        mean(rq3Table.IndependentValidationPerformedPct(mask),"omitnan");

    MeanValidationPassedPct(a) = ...
        mean(rq3Table.ValidationPassedPct(mask),"omitnan");

    MeanDeploymentConditionsPassedPct(a) = ...
        mean( ...
        rq3Table.DeploymentConditionsPassedPct(mask), ...
        "omitnan");

    MeanFallbackInvokedPct(a) = ...
        mean(rq3Table.FallbackInvokedPct(mask),"omitnan");

    MeanSelectedCandidateExistsPct(a) = ...
        mean(rq3Table.SelectedCandidateExistsPct(mask),"omitnan");

    MeanHarmfulAmongDeployedPct(a) = ...
        mean( ...
        rq3Table.HarmfulAmongDeployedPct(mask), ...
        "omitnan");

    MeanHarmfulActiveFramePct(a) = ...
        mean( ...
        rq3Table.HarmfulActiveFramePct(mask), ...
        "omitnan");

    MeanPositiveRecoveryFramePct(a) = ...
        mean( ...
        rq3Table.PositiveRecoveryFramePct(mask), ...
        "omitnan");

    MeanAuthorizedRISLossDb(a) = ...
        mean( ...
        rq3Table.MeanAuthorizedRISLossDb(mask), ...
        "omitnan");

    WorstURISGainDb(a) = ...
        max( ...
        rq3Table.WorstAppliedURISGainDb(mask), ...
        [], ...
        "omitnan");

    MeanProbesPerFrame(a) = ...
        mean( ...
        rq3Table.MeanCSIRSProbesPerFrame(mask), ...
        "omitnan");

    MeanControllerLatencyMs(a) = ...
        mean( ...
        rq3Table.ControllerLatencyMeanMs(mask), ...
        "omitnan");

    % Pool raw controller-latency samples from all four attack modes.
    pooledLatency = [];

    rowIndices = find(mask);

    for idx = 1:numel(rowIndices)

        runIndex = rowIndices(idx);
        runResults = resultByRun{runIndex};

        localMask = logical(runResults.attackMask(:));
        localLatency = ...
            double(runResults.logNoLLM.controlLatencyMs(localMask));

        localLatency = ...
            localLatency(isfinite(localLatency) & localLatency>=0);

        pooledLatency = ...
            [pooledLatency; localLatency(:)]; %#ok<AGROW>

    end

    PooledP95ControllerLatencyMs(a) = ...
        finitePercentileLocal(pooledLatency,95);

end

rq3Aggregate = table( ...
    AggregateAblation, ...
    MeanSINRRecoveryDb, ...
    MeanSINRRecoveryPct, ...
    MeanTPRecoveryMbps, ...
    MeanTPRecoveryPct, ...
    MeanCQIRecovery, ...
    MeanBLERReduction, ...
    MeanAcceptedCommandPct, ...
    MeanFallbackPct, ...
    MeanAllRISAcceptablePct, ...
    MeanSelectionPerformedPct, ...
    MeanIndependentValidationPerformedPct, ...
    MeanValidationPassedPct, ...
    MeanDeploymentConditionsPassedPct, ...
    MeanFallbackInvokedPct, ...
    MeanSelectedCandidateExistsPct, ...
    MeanHarmfulAmongDeployedPct, ...
    MeanHarmfulActiveFramePct, ...
    MeanPositiveRecoveryFramePct, ...
    MeanAuthorizedRISLossDb, ...
    WorstURISGainDb, ...
    MeanProbesPerFrame, ...
    MeanControllerLatencyMs, ...
    PooledP95ControllerLatencyMs);

fprintf("\n============================================================\n");
fprintf(" RQ3 AGGREGATED ABLATION SUMMARY\n");
fprintf("============================================================\n");
disp(rq3Aggregate)

writetable( ...
    rq3Aggregate, ...
    fullfile(rootOutputFolder,"RQ3_ablation_summary.csv"));

%% ========================================================================
% 10. Paper-oriented compact table
% ========================================================================

paperTable = table( ...
    rq3Aggregate.AggregateAblation, ...
    rq3Aggregate.MeanSINRRecoveryPct, ...
    rq3Aggregate.MeanTPRecoveryPct, ...
    rq3Aggregate.MeanAcceptedCommandPct, ...
    rq3Aggregate.MeanFallbackPct, ...
    rq3Aggregate.MeanHarmfulActiveFramePct, ...
    rq3Aggregate.MeanPositiveRecoveryFramePct, ...
    rq3Aggregate.MeanAuthorizedRISLossDb, ...
    rq3Aggregate.MeanProbesPerFrame, ...
    rq3Aggregate.PooledP95ControllerLatencyMs, ...
    'VariableNames',{ ...
    'Ablation', ...
    'SINRRecoveryPct', ...
    'ThroughputRecoveryPct', ...
    'AcceptedCommandPct', ...
    'FallbackPct', ...
    'HarmfulActiveFramePct', ...
    'PositiveRecoveryFramePct', ...
    'AuthorizedRISLossDb', ...
    'MeanCSIRSProbesPerFrame', ...
    'PooledP95ControllerLatencyMs'});

writetable( ...
    paperTable, ...
    fullfile(rootOutputFolder,"RQ3_paper_table.csv"));

fprintf("\n============================================================\n");
fprintf(" RQ3 ABLATION SEMANTIC VALIDATION: PASSED\n");
fprintf("============================================================\n");
fprintf("Geometry-only: no CSI-RS selection, no independent validation, no fallback.\n");
fprintf("Projection-only: finite-resolution projection only; no opt candidate applied.\n");
fprintf("No-independent-validation: Stage-2 selection retained; fresh validation disabled.\n");
fprintf("No-fallback: selection and validation retained; fallback action disabled.\n");
fprintf("Full-RISDefender: selection, independent validation, and fallback enabled.\n");

%% ========================================================================
% 11. Save reproducible workspace
% ========================================================================

save( ...
    fullfile(rootOutputFolder,"RQ3_ablation_results.mat"), ...
    "rq3Table", ...
    "rq3Aggregate", ...
    "paperTable", ...
    "resultByRun", ...
    "attackModes", ...
    "ablationNames", ...
    "cfgBase", ...
    "-v7.3");

fprintf("\nRQ3 plotting disabled; numerical results only.\n");

fprintf( ...
    "\nRQ3 ablation study completed. Results saved in:\n%s\n", ...
    rootOutputFolder);

%% ========================================================================
% Local helper
% ========================================================================

function value = finitePercentileLocal(values,percentileValue)

values = ...
    double(values(:));

values = ...
    values(isfinite(values));

if isempty(values)

    value = NaN;
    return

end

values = sort(values);

if numel(values)==1

    value = values(1);
    return

end

rankValue = ...
    1 + ...
    (percentileValue/100) * ...
    (numel(values)-1);

lowerIndex = floor(rankValue);
upperIndex = ceil(rankValue);

if lowerIndex==upperIndex

    value = values(lowerIndex);

else

    fraction = ...
        rankValue-lowerIndex;

    value = ...
        values(lowerIndex)*(1-fraction) + ...
        values(upperIndex)*fraction;

end

end
