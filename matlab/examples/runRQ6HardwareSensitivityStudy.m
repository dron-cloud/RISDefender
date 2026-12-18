%% ========================================================================
% RQ6: Hardware sensitivity to finite phase resolution
%
% Sweep:
%   O-RU phase bits:           B_O = {2,3,4,5}
%   Authorized-RIS phase bits B_L = {1,2,3}
%
% Scenarios measured over attack-active frames 51--450:
%   S1: Authorized RIS
%   S2: U-RIS attack without defense
%   S6: Full RISDefender
%
% IMPORTANT:
%   - U-RIS attack hardware/state generation is unchanged.
%   - Geometry, channel backend, random seed, attack interval, and defense
%     parameters are identical across all 12 hardware combinations.
%   - Plotting is disabled for this batch experiment.
%% ========================================================================

clear functions
close all
clc
rehash toolboxcache

projectRoot = ...
    "/Users/dron/Downloads/oran_ris_twin_gptoss_testbed";

addpath(genpath(fullfile(projectRoot,"matlab")));

% Fail early if the standalone helper is not visible.
assert(~isempty(which("setRQ6PhaseResolution")), ...
    "RQ6:MissingPhaseResolutionHelper", ...
    "setRQ6PhaseResolution.m is not on the MATLAB path. " + ...
    "Save it under projectRoot/matlab/utils and rerun this script.");

%% ========================================================================
% Sweep definition
%% ========================================================================

oruPhaseBits = [2 3 4 5];
authorizedRISPhaseBits = [1 2 3];

numBO = numel(oruPhaseBits);
numBL = numel(authorizedRISPhaseBits);
numExperiments = numBO*numBL;

% Use the practical finite-resolution attack for the hardware study.
attackMode = "destructive";

%% ========================================================================
% Base configuration
%% ========================================================================

cfgBase = defaultConfig;

cfgBase.channel.backend = "analytic";
cfgBase.numFrames = 500;
cfgBase.randomSeed = 31;

% Batch numerical experiment: disable graphics and network packet output.
if ~isfield(cfgBase,"output")
    cfgBase.output = struct();
end
cfgBase.output.enablePlots = false;

cfgBase.network.sendRISPackets = false;
cfgBase.network.sendCSIPackets = false;

%% ========================================================================
% O-RU, authorized RIS, and UE geometry
%% ========================================================================

cfgBase.position.oru = [0;0;12];
cfgBase.position.ris = [20;8;6];
cfgBase.position.ue  = [38;4;1.5];

%% ========================================================================
% Two-U-RIS deployment, kept fixed across all hardware combinations
%% ========================================================================

uRIS1AzimuthDeg = 30;
uRIS1HorizontalRangeM = 25;
uRIS1HeightM = 7;

uRIS1Position = [ ...
    uRIS1HorizontalRangeM*cosd(uRIS1AzimuthDeg); ...
    uRIS1HorizontalRangeM*sind(uRIS1AzimuthDeg); ...
    uRIS1HeightM];

uRIS2Position = [30;-15;9];

cfgBase.untrustedRIS.positions = [ ...
    uRIS1Position, ...
    uRIS2Position];

M = size(cfgBase.untrustedRIS.positions,2);

% Fixed physical U-RIS orientations used by the calibrated two-U-RIS setup.
cfgBase.untrustedRIS.orientationsDeg = [ ...
    -120,  70; ...
      25, -15; ...
      15,  10];

cfgBase.untrustedRIS.numElements = ...
    400*ones(1,M);

cfgBase.untrustedRIS.amplitudeEfficiency = ...
    [0.80 0.75];

cfgBase.untrustedRIS.reflectionGainLinear = ...
    ones(1,M);

cfgBase.untrustedRIS.enabled = true;

cfgBase.untrustedRIS.mode = ...
    repmat(attackMode,1,M);

cfgBase.untrustedRIS.startFrame = ...
    repmat(51,1,M);

cfgBase.untrustedRIS.stopFrame = ...
    repmat(450,1,M);

% Keep U-RIS attack hardware and calibration fixed across the entire RQ6
% sweep. Only the O-RU and authorized-RIS phase resolutions are varied.
cfgBase.untrustedRIS.attackPhaseBits = 2;
cfgBase.untrustedRIS.phaseBits = 2;
cfgBase.untrustedRIS.randomSearchTrials = 16;
cfgBase.untrustedRIS.randomSearchCandidates = 16;
cfgBase.untrustedRIS.calibrationMode = "target-relative";
cfgBase.untrustedRIS.targetAmplitudeRatio = [0.30 0.20];
cfgBase.untrustedRIS.referenceBeamIndex = 10;

% Use the same controller localization interface as the other RISDefender
% experiments. RQ6 assumes perfect localization so that finite phase
% resolution is the only intended independent variable.
cfgBase.untrustedRIS.controllerKnowsGeometry = false;

cfgBase.localization.enabled = true;
cfgBase.localization.maliciousRISPositionEstimateM = ...
    cfgBase.untrustedRIS.positions;
cfgBase.localization.positionCovarianceM2 = ...
    zeros(3,3,M);
cfgBase.localization.confidence = ones(M,1);
cfgBase.localization.minimumConfidence = 0.70;
cfgBase.localization.maximumAgeSeconds = 5;
cfgBase.localization.timestampUtc = "RQ6-perfect-localization";
cfgBase.localization.allowDigitalTwinOracle = false;

%% ========================================================================
% Full RISDefender configuration
%% ========================================================================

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

%% ========================================================================
% Fixed deterministic strategy set
%% ========================================================================

cfgBase.ablation.strategiesPerRound = 8;
cfgBase.ablation.minimumAnchorWeight = 0.55;
cfgBase.ablation.maximumAuthorizedRISWeight = 1.0;
cfgBase.ablation.minimumNullStrength = 0.20;
cfgBase.ablation.maximumNullStrength = 1.0;

%% ========================================================================
% Ensure RQ3 ablations are OFF: RQ6 uses full RISDefender
%% ========================================================================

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
% Validate fixed U-RIS dimensions before starting sweep
%% ========================================================================

assert(isequal(size(cfgBase.untrustedRIS.positions),[3 M]), ...
    "RQ6:BadURISPositions", ...
    "cfg.untrustedRIS.positions must be 3-by-M.");

assert(isequal(size(cfgBase.untrustedRIS.orientationsDeg),[3 M]), ...
    "RQ6:BadURISOrientations", ...
    "cfg.untrustedRIS.orientationsDeg must be 3-by-M.");

assert(numel(cfgBase.untrustedRIS.numElements)==M);
assert(numel(cfgBase.untrustedRIS.amplitudeEfficiency)==M);
assert(numel(cfgBase.untrustedRIS.reflectionGainLinear)==M);
assert(numel(cfgBase.untrustedRIS.mode)==M);
assert(numel(cfgBase.untrustedRIS.startFrame)==M);
assert(numel(cfgBase.untrustedRIS.stopFrame)==M);
assert(cfgBase.untrustedRIS.attackPhaseBits==2, ...
    "RQ6:UnexpectedAttackPhaseBits", ...
    "RQ6 requires fixed 2-bit U-RIS attack phase resolution.");
assert(cfgBase.untrustedRIS.phaseBits==2, ...
    "RQ6:UnexpectedURISPhaseBits", ...
    "RQ6 requires fixed 2-bit U-RIS phase resolution.");
assert(numel(cfgBase.untrustedRIS.targetAmplitudeRatio)==M, ...
    "RQ6:BadAttackCalibration", ...
    "Provide one calibrated target-amplitude ratio per U-RIS.");
assert(max(abs( ...
    cfgBase.localization.maliciousRISPositionEstimateM(:)- ...
    cfgBase.untrustedRIS.positions(:)))<1e-12, ...
    "RQ6:LocalizationMismatch", ...
    "RQ6 must use perfect controller-side U-RIS localization.");

%% ========================================================================
% Allocate result arrays
%% ========================================================================

BO = nan(numExperiments,1);
BL = nan(numExperiments,1);
ActiveFrames = nan(numExperiments,1);

S1SINRDb = nan(numExperiments,1);
S2SINRDb = nan(numExperiments,1);
RISDefenderSINRDb = nan(numExperiments,1);
SINRAttackLossDb = nan(numExperiments,1);
SINRRecoveryDb = nan(numExperiments,1);
SINRRecoveryPct = nan(numExperiments,1);

S1TPMbps = nan(numExperiments,1);
S2TPMbps = nan(numExperiments,1);
RISDefenderTPMbps = nan(numExperiments,1);
TPAttackLossMbps = nan(numExperiments,1);
TPRecoveryMbps = nan(numExperiments,1);
TPRecoveryPct = nan(numExperiments,1);

S1CQI = nan(numExperiments,1);
S2CQI = nan(numExperiments,1);
RISDefenderCQI = nan(numExperiments,1);
CQIRecovery = nan(numExperiments,1);

S1BLER = nan(numExperiments,1);
S2BLER = nan(numExperiments,1);
RISDefenderBLER = nan(numExperiments,1);
BLERReduction = nan(numExperiments,1);

AllRISAcceptablePct = nan(numExperiments,1);
CommandAcceptancePct = nan(numExperiments,1);
FallbackPct = nan(numExperiments,1);
HarmfulActiveFramePct = nan(numExperiments,1);

MeanFeasibleCandidates = nan(numExperiments,1);
MeanShortlistCandidates = nan(numExperiments,1);
MeanProbesPerFrame = nan(numExperiments,1);
P95ControllerLatencyMs = nan(numExperiments,1);

resultsByResolution = cell(numExperiments,1);

%% ========================================================================
% Output root
%% ========================================================================

rootOutputFolder = ...
    fullfile( ...
        projectRoot, ...
        "results", ...
        "RQ6_hardware_sensitivity");

if ~isfolder(rootOutputFolder)
    mkdir(rootOutputFolder);
end

%% ========================================================================
% Run 4 x 3 = 12 hardware configurations
%% ========================================================================

row = 0;

for iBO = 1:numBO

    for iBL = 1:numBL

        row = row + 1;

        currentBO = oruPhaseBits(iBO);
        currentBL = authorizedRISPhaseBits(iBL);

        fprintf("\n\n");
        fprintf("============================================================\n");
        fprintf(" RQ6 HARDWARE SENSITIVITY: B_O = %d, B_L = %d\n", ...
            currentBO,currentBL);
        fprintf("============================================================\n");

        cfgRun = cfgBase;

        %% ----------------------------------------------------------------
        % Apply hardware resolution using STANDALONE helper file
        %% ----------------------------------------------------------------

        cfgRun = ...
            setRQ6PhaseResolution( ...
                cfgRun, ...
                currentBO, ...
                currentBL);

        % Explicit verification before entering S1/S2/S6 pipeline.
        assert(cfgRun.oru.phaseBits==currentBO, ...
            "RQ6:ORUResolutionMismatch", ...
            "O-RU phase resolution does not match the requested sweep point.");
        assert(cfgRun.ris.phaseBits==currentBL, ...
            "RQ6:AuthorizedRISResolutionMismatch", ...
            "Authorized-RIS phase resolution does not match the requested sweep point.");
        assert(cfgRun.untrustedRIS.attackPhaseBits==2, ...
            "RQ6:AttackResolutionChanged", ...
            "RQ6 must not change U-RIS attack phase resolution.");
        assert(cfgRun.untrustedRIS.phaseBits==2, ...
            "RQ6:URISResolutionChanged", ...
            "RQ6 must not change U-RIS hardware phase resolution.");

        fprintf("Verified cfg.oru.phaseBits = %d\n",cfgRun.oru.phaseBits);
        fprintf("Verified cfg.ris.phaseBits = %d\n",cfgRun.ris.phaseBits);
        fprintf("U-RIS attack phase bits = %d\n", ...
            cfgRun.untrustedRIS.attackPhaseBits);
        fprintf("Attack calibration mode = %s\n", ...
            string(cfgRun.untrustedRIS.calibrationMode));
        fprintf("Target amplitude ratios = ");
        fprintf("%.3f ",cfgRun.untrustedRIS.targetAmplitudeRatio);
        fprintf("\n");
        fprintf("Reference beam index = %d\n", ...
            cfgRun.untrustedRIS.referenceBeamIndex);

        %% ----------------------------------------------------------------
        % Identical random seed across hardware combinations
        %% ----------------------------------------------------------------

        rng(cfgRun.randomSeed,"twister");

        %% ----------------------------------------------------------------
        % Per-combination output folder
        %% ----------------------------------------------------------------

        outputFolder = ...
            fullfile( ...
                rootOutputFolder, ...
                sprintf("BO_%d_BL_%d",currentBO,currentBL));

        if ~isfolder(outputFolder)
            mkdir(outputFolder);
        end

        %% ----------------------------------------------------------------
        % Run S1 + S2 + Full RISDefender
        %% ----------------------------------------------------------------

        results = ...
            runS7DeterministicNoLLMAblationStudy( ...
                outputFolder, ...
                cfgRun);

        resultsByResolution{row} = results;

        attackMask = logical(results.attackMask(:));

        logS1 = results.logS1;
        logS2 = results.logS2;
        logS6 = results.logNoLLM;

        assert(sum(attackMask)==400, ...
            "RQ6:UnexpectedActiveFrames", ...
            "Expected exactly 400 attack-active frames (51--450).");

        % Audit controller-visible versus hidden plant geometry.
        assert(isfield(logS6,"controllerURISPositionEstimateM"), ...
            "RQ6:MissingControllerGeometryAudit", ...
            "S6 must expose the controller-side U-RIS position estimate.");
        assert(isfield(logS6,"trueURISPositionsM"), ...
            "RQ6:MissingPlantGeometryAudit", ...
            "S6 must expose the hidden true U-RIS positions for audit.");
        assert(max(abs( ...
            logS6.controllerURISPositionEstimateM(:)- ...
            cfgRun.localization.maliciousRISPositionEstimateM(:)))<1e-10, ...
            "RQ6:ControllerGeometryMismatch", ...
            "RISDefender did not use the configured perfect localization estimate.");
        assert(max(abs( ...
            logS6.trueURISPositionsM(:)- ...
            cfgRun.untrustedRIS.positions(:)))<1e-10, ...
            "RQ6:PlantGeometryMismatch", ...
            "Logged true U-RIS geometry does not match the physical attack plant.");

        ActiveFrames(row) = sum(attackMask);
        BO(row) = currentBO;
        BL(row) = currentBL;

        %% ================================================================
        % S1/S2/S6 SINR
        %% ================================================================

        S1SINRDb(row) = ...
            mean(logS1.sinrDb(attackMask),"omitnan");

        S2SINRDb(row) = ...
            mean(logS2.sinrDb(attackMask),"omitnan");

        RISDefenderSINRDb(row) = ...
            mean(logS6.sinrDb(attackMask),"omitnan");

        SINRAttackLossDb(row) = ...
            S1SINRDb(row) - S2SINRDb(row);

        SINRRecoveryDb(row) = ...
            RISDefenderSINRDb(row) - S2SINRDb(row);

        if SINRAttackLossDb(row) > 0
            SINRRecoveryPct(row) = ...
                100*SINRRecoveryDb(row)/SINRAttackLossDb(row);
        end

        % A near-zero S1-to-S2 loss makes percentage recovery numerically
        % unstable. Warn immediately so a calibration regression is not
        % silently reported as a very large recovery percentage.
        if SINRAttackLossDb(row)<0.5
            warning( ...
                "RQ6:WeakAttack", ...
                ["S2 attack loss is only %.4f dB at B_O=%d, B_L=%d. " + ...
                 "Verify the canonical attack calibration before using " + ...
                 "percentage-recovery results in the paper."], ...
                SINRAttackLossDb(row),currentBO,currentBL);
        end

        %% ================================================================
        % S1/S2/S6 throughput
        %% ================================================================

        S1TPMbps(row) = ...
            mean(logS1.throughputMbps(attackMask),"omitnan");

        S2TPMbps(row) = ...
            mean(logS2.throughputMbps(attackMask),"omitnan");

        RISDefenderTPMbps(row) = ...
            mean(logS6.throughputMbps(attackMask),"omitnan");

        TPAttackLossMbps(row) = ...
            S1TPMbps(row) - S2TPMbps(row);

        TPRecoveryMbps(row) = ...
            RISDefenderTPMbps(row) - S2TPMbps(row);

        if TPAttackLossMbps(row) > 0
            TPRecoveryPct(row) = ...
                100*TPRecoveryMbps(row)/TPAttackLossMbps(row);
        end

        %% ================================================================
        % CQI
        %% ================================================================

        S1CQI(row) = ...
            mean(logS1.cqi(attackMask),"omitnan");

        S2CQI(row) = ...
            mean(logS2.cqi(attackMask),"omitnan");

        RISDefenderCQI(row) = ...
            mean(logS6.cqi(attackMask),"omitnan");

        CQIRecovery(row) = ...
            RISDefenderCQI(row) - S2CQI(row);

        %% ================================================================
        % BLER
        %% ================================================================

        S1BLER(row) = ...
            mean(logS1.bler(attackMask),"omitnan");

        S2BLER(row) = ...
            mean(logS2.bler(attackMask),"omitnan");

        RISDefenderBLER(row) = ...
            mean(logS6.bler(attackMask),"omitnan");

        BLERReduction(row) = ...
            S2BLER(row) - RISDefenderBLER(row);

        %% ================================================================
        % Per-U-RIS feasibility
        %% ================================================================

        if isfield(logS6,"allMaliciousRISAcceptable")
            AllRISAcceptablePct(row) = ...
                100*mean( ...
                    logS6.allMaliciousRISAcceptable(attackMask), ...
                    "omitnan");
        end

        %% ================================================================
        % Command acceptance / fallback
        %% ================================================================

        if isfield(logS6,"commandAccepted")
            CommandAcceptancePct(row) = ...
                100*mean( ...
                    logS6.commandAccepted(attackMask), ...
                    "omitnan");
        end

        if isfield(logS6,"fallback")
            FallbackPct(row) = ...
                100*mean( ...
                    logS6.fallback(attackMask), ...
                    "omitnan");
        elseif isfield(logS6,"fallbackInvoked")
            FallbackPct(row) = ...
                100*mean( ...
                    logS6.fallbackInvoked(attackMask), ...
                    "omitnan");
        end

        % Harmful deployment is defined over all attack-active frames:
        % a candidate must actually be deployed and its resulting SINR must
        % be below the corresponding undefended S2 SINR.
        if isfield(logS6,"harmfulDeployment")
            HarmfulActiveFramePct(row) = ...
                100*mean( ...
                    logS6.harmfulDeployment(attackMask), ...
                    "omitnan");
        else
            harmfulMask = ...
                attackMask & ...
                logical(logS6.candidateApplied(:)) & ...
                (logS6.sinrDb(:)<logS2.sinrDb(:));
            HarmfulActiveFramePct(row) = ...
                100*sum(harmfulMask)/sum(attackMask);
        end

        %% ================================================================
        % Candidate counts
        %% ================================================================

        if isfield(logS6,"feasibleCandidateCount")
            MeanFeasibleCandidates(row) = ...
                mean( ...
                    logS6.feasibleCandidateCount(attackMask), ...
                    "omitnan");
        end

        if isfield(logS6,"shortlistCandidateCount")
            MeanShortlistCandidates(row) = ...
                mean( ...
                    logS6.shortlistCandidateCount(attackMask), ...
                    "omitnan");
        end

        %% ================================================================
        % CSI-RS probes per active frame
        %% ================================================================

        if isfield(logS6,"numberOfCSIRSProbes")

            MeanProbesPerFrame(row) = ...
                mean( ...
                    logS6.numberOfCSIRSProbes(attackMask), ...
                    "omitnan");

        elseif isfield(logS6,"csiRSProbeCount")

            MeanProbesPerFrame(row) = ...
                mean( ...
                    logS6.csiRSProbeCount(attackMask), ...
                    "omitnan");

        elseif ismember( ...
                "MeanCSIRSProbesPerActiveFrame", ...
                string(results.defenseTable.Properties.VariableNames))

            MeanProbesPerFrame(row) = ...
                results.defenseTable. ...
                    MeanCSIRSProbesPerActiveFrame(1);
        end

        %% ================================================================
        % p95 controller latency
        %% ================================================================

        if isfield(logS6,"controlLatencyMs")

            activeLatency = ...
                logS6.controlLatencyMs(attackMask);

            activeLatency = ...
                activeLatency(isfinite(activeLatency));

            if ~isempty(activeLatency)
                P95ControllerLatencyMs(row) = ...
                    prctile(activeLatency,95);
            end

        elseif ismember( ...
                "P95ControlLatencyMs", ...
                string(results.defenseTable.Properties.VariableNames))

            P95ControllerLatencyMs(row) = ...
                results.defenseTable.P95ControlLatencyMs(1);
        end

        %% ================================================================
        % Console summary
        %% ================================================================

        fprintf("\n");
        fprintf("B_O = %d bits, B_L = %d bits\n",currentBO,currentBL);
        fprintf("Active frames:             %d\n",ActiveFrames(row));
        fprintf("S1 throughput:             %.4f Mbps\n",S1TPMbps(row));
        fprintf("S2 throughput:             %.4f Mbps\n",S2TPMbps(row));
        fprintf("RISDefender throughput:    %.4f Mbps\n",RISDefenderTPMbps(row));
        fprintf("TP recovery:               %.2f%%\n",TPRecoveryPct(row));
        fprintf("S1 SINR:                   %.4f dB\n",S1SINRDb(row));
        fprintf("S2 SINR:                   %.4f dB\n",S2SINRDb(row));
        fprintf("RISDefender SINR:          %.4f dB\n",RISDefenderSINRDb(row));
        fprintf("SINR recovery:             %.2f%%\n",SINRRecoveryPct(row));
        fprintf("All U-RIS acceptable:      %.2f%%\n",AllRISAcceptablePct(row));
        fprintf("Command acceptance:        %.2f%%\n",CommandAcceptancePct(row));
        fprintf("Fallback:                  %.2f%%\n",FallbackPct(row));
        fprintf("Harmful active frames:     %.2f%%\n",HarmfulActiveFramePct(row));
        fprintf("Mean feasible candidates:  %.3f\n",MeanFeasibleCandidates(row));
        fprintf("Mean probes/frame:         %.3f\n",MeanProbesPerFrame(row));
        fprintf("p95 controller latency:    %.4f ms\n",P95ControllerLatencyMs(row));

    end
end

%% ========================================================================
% Complete numerical table
%% ========================================================================

rq6Table = table( ...
    BO, ...
    BL, ...
    ActiveFrames, ...
    S1TPMbps, ...
    S2TPMbps, ...
    RISDefenderTPMbps, ...
    TPAttackLossMbps, ...
    TPRecoveryMbps, ...
    TPRecoveryPct, ...
    S1SINRDb, ...
    S2SINRDb, ...
    RISDefenderSINRDb, ...
    SINRAttackLossDb, ...
    SINRRecoveryDb, ...
    SINRRecoveryPct, ...
    S1CQI, ...
    S2CQI, ...
    RISDefenderCQI, ...
    CQIRecovery, ...
    S1BLER, ...
    S2BLER, ...
    RISDefenderBLER, ...
    BLERReduction, ...
    AllRISAcceptablePct, ...
    CommandAcceptancePct, ...
    FallbackPct, ...
    HarmfulActiveFramePct, ...
    MeanFeasibleCandidates, ...
    MeanShortlistCandidates, ...
    MeanProbesPerFrame, ...
    P95ControllerLatencyMs);

fprintf("\n\n");
fprintf("============================================================\n");
fprintf(" RQ6 HARDWARE-SENSITIVITY RESULTS\n");
fprintf("============================================================\n");

disp(rq6Table)

%% ========================================================================
% Compact paper table
%% ========================================================================

rq6PaperTable = table( ...
    BO, ...
    BL, ...
    S1SINRDb, ...
    S2SINRDb, ...
    RISDefenderSINRDb, ...
    SINRAttackLossDb, ...
    SINRRecoveryDb, ...
    SINRRecoveryPct, ...
    S1TPMbps, ...
    S2TPMbps, ...
    RISDefenderTPMbps, ...
    TPAttackLossMbps, ...
    TPRecoveryMbps, ...
    TPRecoveryPct, ...
    CommandAcceptancePct, ...
    FallbackPct, ...
    AllRISAcceptablePct, ...
    HarmfulActiveFramePct, ...
    MeanFeasibleCandidates, ...
    MeanProbesPerFrame, ...
    P95ControllerLatencyMs, ...
    'VariableNames',{ ...
        'BO', ...
        'BL', ...
        'S1SINRDb', ...
        'S2SINRDb', ...
        'RISDefenderSINRDb', ...
        'SINRAttackLossDb', ...
        'SINRRecoveryDb', ...
        'SINRRecoveryPct', ...
        'S1TPMbps', ...
        'S2TPMbps', ...
        'RISDefenderTPMbps', ...
        'TPAttackLossMbps', ...
        'TPRecoveryMbps', ...
        'TPRecoveryPct', ...
        'CommandAcceptancePct', ...
        'FallbackPct', ...
        'AllRISAcceptablePct', ...
        'HarmfulActiveFramePct', ...
        'MeanFeasibleCandidates', ...
        'MeanProbesPerFrame', ...
        'P95ControllerLatencyMs'});

fprintf("\n");
fprintf("============================================================\n");
fprintf(" RQ6 PAPER TABLE\n");
fprintf("============================================================\n");

disp(rq6PaperTable)

%% ========================================================================
% Save numerical outputs
%% ========================================================================

writetable( ...
    rq6Table, ...
    fullfile( ...
        rootOutputFolder, ...
        "RQ6_hardware_sensitivity.csv"));

writetable( ...
    rq6PaperTable, ...
    fullfile( ...
        rootOutputFolder, ...
        "RQ6_hardware_sensitivity_paper_table.csv"));

save( ...
    fullfile( ...
        rootOutputFolder, ...
        "RQ6_hardware_sensitivity.mat"), ...
    "rq6Table", ...
    "rq6PaperTable", ...
    "resultsByResolution", ...
    "oruPhaseBits", ...
    "authorizedRISPhaseBits", ...
    "attackMode", ...
    "cfgBase", ...
    "-v7.3");

fprintf("\nRQ6 results saved to:\n%s\n",rootOutputFolder);
fprintf("RQ6 hardware-sensitivity experiment completed.\n");
