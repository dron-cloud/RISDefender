%% ========================================================================
% RQ4: Scalability with multiple U-RISs
%
% M in {1,2,4,6,8}
%
% Compares:
%   S2: U-RIS attack without defense
%   S6: Full RISDefender (deterministic no-LLM implementation)
%
% The U-RIS deployment is nested.  The M=1 deployment is a subset of M=2,
% which is a subset of M=4, etc.  All non-M experiment parameters remain
% fixed so the experiment isolates scalability with the number of U-RISs.
% ========================================================================

clear functions
close all
clc
rehash toolboxcache

projectRoot = "/Users/dron/Downloads/oran_ris_twin_gptoss_testbed";
addpath(genpath(fullfile(projectRoot,"matlab")));

%% ========================================================================
% Experiment settings
% ========================================================================

uRISCounts = [1 2 4 6 8];
attackMode = "destructive";

numberOfCases = numel(uRISCounts);

%% ========================================================================
% Base configuration
% ========================================================================

cfgBase = defaultConfig;

cfgBase.channel.backend = "analytic";
cfgBase.numFrames = 500;
cfgBase.randomSeed = 31;

% No figures in batch RQ4 runs.
if ~isfield(cfgBase,"output")
    cfgBase.output = struct();
end
cfgBase.output.enablePlots = false;

% Numerical study, no live UDP transmission.
cfgBase.network.sendRISPackets = false;
cfgBase.network.sendCSIPackets = false;

% Same O-RU, authorized RIS, and UE geometry used in RQ2/RQ3.
cfgBase.position.oru = [0;0;12];
cfgBase.position.ris = [20;8;6];
cfgBase.position.ue = [38;4;1.5];

%% ========================================================================
% Full RISDefender settings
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

cfgBase.ablation.strategiesPerRound = 8;
cfgBase.ablation.minimumAnchorWeight = 0.55;
cfgBase.ablation.maximumAuthorizedRISWeight = 1.0;
cfgBase.ablation.minimumNullStrength = 0.20;
cfgBase.ablation.maximumNullStrength = 1.0;

% RQ4 must run the complete RISDefender, not an RQ3 ablation.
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
% Fixed nested U-RIS pool
% ========================================================================

assert(~isempty(which("buildRQ4URISPool")), ...
    "oranRIS:RQ4MissingPoolHelper", ...
    "Missing helper: buildRQ4URISPool.m");
assert(~isempty(which("configureRQ4URISDeployment")), ...
    "oranRIS:RQ4MissingConfigHelper", ...
    "Missing helper: configureRQ4URISDeployment.m");
assert(~isempty(which("validateRQ4URISConfiguration")), ...
    "oranRIS:RQ4MissingValidationHelper", ...
    "Missing helper: validateRQ4URISConfiguration.m");

uRISPool = buildRQ4URISPool();

%% ========================================================================
% Result storage
% ========================================================================

MValues = zeros(numberOfCases,1);

S1MeanSINRDb = nan(numberOfCases,1);
S2MeanSINRDb = nan(numberOfCases,1);
S6MeanSINRDb = nan(numberOfCases,1);
SINRAttackLossDb = nan(numberOfCases,1);
SINRRecoveryDb = nan(numberOfCases,1);
SINRRecoveryPct = nan(numberOfCases,1);

S1MeanThroughputMbps = nan(numberOfCases,1);
S2MeanThroughputMbps = nan(numberOfCases,1);
S6MeanThroughputMbps = nan(numberOfCases,1);
TPAttackLossMbps = nan(numberOfCases,1);
TPRecoveryMbps = nan(numberOfCases,1);
TPRecoveryPct = nan(numberOfCases,1);

S2MeanCQI = nan(numberOfCases,1);
S6MeanCQI = nan(numberOfCases,1);
CQIRecovery = nan(numberOfCases,1);

S2MeanBLER = nan(numberOfCases,1);
S6MeanBLER = nan(numberOfCases,1);
BLERReduction = nan(numberOfCases,1);

CommandAcceptancePct = nan(numberOfCases,1);
FallbackPct = nan(numberOfCases,1);
AllRISAcceptablePct = nan(numberOfCases,1);
ValidationPassedPct = nan(numberOfCases,1);
HarmfulDeploymentPct = nan(numberOfCases,1);

MeanWorstURISGainDb = nan(numberOfCases,1);
WorstAppliedURISGainDb = nan(numberOfCases,1);
MeanMinimumPerRISReductionDb = nan(numberOfCases,1);

MeanFeasibleCandidateCount = nan(numberOfCases,1);
MeanShortlistCandidateCount = nan(numberOfCases,1);
MeanProbesPerFrame = nan(numberOfCases,1);
P95ControllerLatencyMs = nan(numberOfCases,1);

resultsByM = cell(numberOfCases,1);
geometryByM = cell(numberOfCases,1);

%% ========================================================================
% Run M = {1,2,4,6,8}
% ========================================================================

for caseIndex = 1:numberOfCases

    M = uRISCounts(caseIndex);

    fprintf("\n\n");
    fprintf("============================================================\n");
    fprintf(" RQ4 MULTI-U-RIS SCALABILITY: M = %d\n",M);
    fprintf("============================================================\n");

    cfgRun = cfgBase;
    cfgRun = configureRQ4URISDeployment( ...
        cfgRun,uRISPool,M,attackMode);

    % Reset the same random stream for every value of M.
    rng(cfgRun.randomSeed,"twister");

    %% --------------------------------------------------------------------
    % Record actual geometry used by this run
    % ---------------------------------------------------------------------

    [~,anglesDeg] = rangeangle( ...
        cfgRun.untrustedRIS.positions,cfgRun.position.oru);

    geometryTable = table( ...
        (1:M).', ...
        cfgRun.untrustedRIS.positions(1,:).', ...
        cfgRun.untrustedRIS.positions(2,:).', ...
        cfgRun.untrustedRIS.positions(3,:).', ...
        anglesDeg(1,:).', ...
        anglesDeg(2,:).', ...
        'VariableNames',{ ...
        'URISIndex','X_m','Y_m','Z_m','AzimuthDeg','ElevationDeg'});

    geometryByM{caseIndex} = geometryTable;
    disp(geometryTable)

    %% --------------------------------------------------------------------
    % Output folder
    % ---------------------------------------------------------------------

    outputFolder = fullfile( ...
        projectRoot,"results","RQ4_URIS_scalability", ...
        sprintf("M_%02d",M));

    if ~isfolder(outputFolder)
        mkdir(outputFolder);
    end

    writetable(geometryTable,fullfile(outputFolder,"URIS_geometry.csv"));

    %% --------------------------------------------------------------------
    % S2 + full deterministic RISDefender
    % ---------------------------------------------------------------------

    results = runS7DeterministicNoLLMAblationStudy( ...
        outputFolder,cfgRun);

    resultsByM{caseIndex} = results;

    attackMask = logical(results.attackMask(:));
    logS1 = results.logS1;
    logS2 = results.logS2;
    logS6 = results.logNoLLM;

    assert(sum(attackMask)==400, ...
        "oranRIS:RQ4UnexpectedActiveFrames", ...
        "Expected 400 attack-active frames, obtained %d.",sum(attackMask));

    %% --------------------------------------------------------------------
    % Service metrics
    % ---------------------------------------------------------------------

    MValues(caseIndex) = M;

    S1MeanSINRDb(caseIndex) = mean(logS1.sinrDb(attackMask),"omitnan");
    S2MeanSINRDb(caseIndex) = mean(logS2.sinrDb(attackMask),"omitnan");
    S6MeanSINRDb(caseIndex) = mean(logS6.sinrDb(attackMask),"omitnan");

    SINRAttackLossDb(caseIndex) = ...
        S1MeanSINRDb(caseIndex)-S2MeanSINRDb(caseIndex);
    SINRRecoveryDb(caseIndex) = ...
        S6MeanSINRDb(caseIndex)-S2MeanSINRDb(caseIndex);

    if SINRAttackLossDb(caseIndex)>1e-9
        SINRRecoveryPct(caseIndex) = ...
            100*SINRRecoveryDb(caseIndex)/SINRAttackLossDb(caseIndex);
    end

    S1MeanThroughputMbps(caseIndex) = ...
        mean(logS1.throughputMbps(attackMask),"omitnan");
    S2MeanThroughputMbps(caseIndex) = ...
        mean(logS2.throughputMbps(attackMask),"omitnan");
    S6MeanThroughputMbps(caseIndex) = ...
        mean(logS6.throughputMbps(attackMask),"omitnan");

    TPAttackLossMbps(caseIndex) = ...
        S1MeanThroughputMbps(caseIndex)-S2MeanThroughputMbps(caseIndex);
    TPRecoveryMbps(caseIndex) = ...
        S6MeanThroughputMbps(caseIndex)-S2MeanThroughputMbps(caseIndex);

    if TPAttackLossMbps(caseIndex)>1e-9
        TPRecoveryPct(caseIndex) = ...
            100*TPRecoveryMbps(caseIndex)/TPAttackLossMbps(caseIndex);
    end

    S2MeanCQI(caseIndex) = mean(logS2.cqi(attackMask),"omitnan");
    S6MeanCQI(caseIndex) = mean(logS6.cqi(attackMask),"omitnan");
    CQIRecovery(caseIndex) = S6MeanCQI(caseIndex)-S2MeanCQI(caseIndex);

    S2MeanBLER(caseIndex) = mean(logS2.bler(attackMask),"omitnan");
    S6MeanBLER(caseIndex) = mean(logS6.bler(attackMask),"omitnan");
    BLERReduction(caseIndex) = S2MeanBLER(caseIndex)-S6MeanBLER(caseIndex);

    %% --------------------------------------------------------------------
    % Safety / deployment metrics
    % ---------------------------------------------------------------------

    CommandAcceptancePct(caseIndex) = ...
        100*mean(logS6.commandAccepted(attackMask));
    FallbackPct(caseIndex) = ...
        100*mean(logS6.fallback(attackMask));
    AllRISAcceptablePct(caseIndex) = ...
        100*mean(logS6.allMaliciousRISAcceptable(attackMask));
    ValidationPassedPct(caseIndex) = ...
        100*mean(logS6.validationPassed(attackMask));

    deployedMask = attackMask & logS6.candidateApplied(:);
    if any(deployedMask)
        HarmfulDeploymentPct(caseIndex) = ...
            100*mean(logS6.sinrDb(deployedMask)<logS2.sinrDb(deployedMask));
    else
        HarmfulDeploymentPct(caseIndex) = 0;
    end

    %% --------------------------------------------------------------------
    % U-RIS suppression metrics
    % ---------------------------------------------------------------------

    MeanWorstURISGainDb(caseIndex) = ...
        mean(logS6.maximumMaliciousGainDb(attackMask),"omitnan");
    WorstAppliedURISGainDb(caseIndex) = ...
        max(logS6.maximumMaliciousGainDb(attackMask),[],"omitnan");

    % Minimum reduction across all M U-RISs on each active frame, then mean.
    perFrameMinimumReduction = ...
        min(logS6.perRISReductionDb(:,attackMask),[],1);
    MeanMinimumPerRISReductionDb(caseIndex) = ...
        mean(perFrameMinimumReduction,"omitnan");

    %% --------------------------------------------------------------------
    % Computational / control scalability
    % ---------------------------------------------------------------------

    MeanFeasibleCandidateCount(caseIndex) = ...
        mean(logS6.feasibleCandidateCount(attackMask),"omitnan");
    MeanShortlistCandidateCount(caseIndex) = ...
        mean(logS6.shortlistCandidateCount(attackMask),"omitnan");
    MeanProbesPerFrame(caseIndex) = ...
        mean(logS6.numberOfCSIRSProbes(attackMask),"omitnan");
    P95ControllerLatencyMs(caseIndex) = ...
        finitePercentileLocal(logS6.controlLatencyMs(attackMask),95);

    %% --------------------------------------------------------------------
    % Console summary
    % ---------------------------------------------------------------------

    fprintf("M = %d\n",M);
    fprintf("S2 throughput:              %.4f Mbps\n", ...
        S2MeanThroughputMbps(caseIndex));
    fprintf("RISDefender throughput:     %.4f Mbps\n", ...
        S6MeanThroughputMbps(caseIndex));
    fprintf("Throughput recovery:        %.2f%%\n", ...
        TPRecoveryPct(caseIndex));
    fprintf("S2 SINR:                    %.4f dB\n", ...
        S2MeanSINRDb(caseIndex));
    fprintf("RISDefender SINR:           %.4f dB\n", ...
        S6MeanSINRDb(caseIndex));
    fprintf("SINR recovery:              %.2f%%\n", ...
        SINRRecoveryPct(caseIndex));
    fprintf("All U-RIS acceptable:       %.2f%%\n", ...
        AllRISAcceptablePct(caseIndex));
    fprintf("Command acceptance:         %.2f%%\n", ...
        CommandAcceptancePct(caseIndex));
    fprintf("Fallback:                   %.2f%%\n", ...
        FallbackPct(caseIndex));
    fprintf("Harmful deployment:         %.2f%%\n", ...
        HarmfulDeploymentPct(caseIndex));
    fprintf("Mean feasible candidates:   %.2f\n", ...
        MeanFeasibleCandidateCount(caseIndex));
    fprintf("Mean probes/frame:          %.2f\n", ...
        MeanProbesPerFrame(caseIndex));
    fprintf("p95 controller latency:     %.4f ms\n", ...
        P95ControllerLatencyMs(caseIndex));
end

%% ========================================================================
% Final result table
% ========================================================================

rq4Table = table( ...
    MValues, ...
    S1MeanSINRDb,S2MeanSINRDb,S6MeanSINRDb, ...
    SINRAttackLossDb,SINRRecoveryDb,SINRRecoveryPct, ...
    S1MeanThroughputMbps,S2MeanThroughputMbps,S6MeanThroughputMbps, ...
    TPAttackLossMbps,TPRecoveryMbps,TPRecoveryPct, ...
    S2MeanCQI,S6MeanCQI,CQIRecovery, ...
    S2MeanBLER,S6MeanBLER,BLERReduction, ...
    CommandAcceptancePct,FallbackPct,AllRISAcceptablePct, ...
    ValidationPassedPct,HarmfulDeploymentPct, ...
    MeanWorstURISGainDb,WorstAppliedURISGainDb, ...
    MeanMinimumPerRISReductionDb, ...
    MeanFeasibleCandidateCount,MeanShortlistCandidateCount, ...
    MeanProbesPerFrame,P95ControllerLatencyMs, ...
    'VariableNames',{ ...
    'NumURIS', ...
    'S1MeanSINRDb','S2MeanSINRDb','RISDefenderMeanSINRDb', ...
    'SINRAttackLossDb','SINRRecoveryDb','SINRRecoveryPct', ...
    'S1MeanThroughputMbps','S2MeanThroughputMbps', ...
    'RISDefenderMeanThroughputMbps','TPAttackLossMbps', ...
    'TPRecoveryMbps','TPRecoveryPct', ...
    'S2MeanCQI','RISDefenderMeanCQI','CQIRecovery', ...
    'S2MeanBLER','RISDefenderMeanBLER','BLERReduction', ...
    'CommandAcceptancePct','FallbackPct','AllRISAcceptablePct', ...
    'ValidationPassedPct','HarmfulDeploymentPct', ...
    'MeanWorstURISGainDb','WorstAppliedURISGainDb', ...
    'MeanMinimumPerRISReductionDb', ...
    'MeanFeasibleCandidateCount','MeanShortlistCandidateCount', ...
    'MeanProbesPerFrame','P95ControllerLatencyMs'});

fprintf("\n\n");
fprintf("============================================================\n");
fprintf(" RQ4 MULTI-U-RIS SCALABILITY RESULTS\n");
fprintf("============================================================\n");
disp(rq4Table)

%% ========================================================================
% Paper-focused compact table
% ========================================================================

rq4PaperTable = table( ...
    MValues, ...
    S2MeanThroughputMbps,S6MeanThroughputMbps,TPRecoveryPct, ...
    S2MeanSINRDb,S6MeanSINRDb,SINRRecoveryPct, ...
    AllRISAcceptablePct,CommandAcceptancePct, ...
    MeanFeasibleCandidateCount,MeanProbesPerFrame, ...
    P95ControllerLatencyMs, ...
    'VariableNames',{ ...
    'NumURIS','S2TPMbps','RISDefenderTPMbps','TPRecoveryPct', ...
    'S2SINRDb','RISDefenderSINRDb','SINRRecoveryPct', ...
    'AllRISAcceptablePct','CommandAcceptancePct', ...
    'MeanFeasibleCandidates','MeanProbesPerFrame', ...
    'P95ControllerLatencyMs'});

disp(rq4PaperTable)

%% ========================================================================
% Save numerical outputs only
% ========================================================================

rootOutputFolder = fullfile( ...
    projectRoot,"results","RQ4_URIS_scalability");
if ~isfolder(rootOutputFolder)
    mkdir(rootOutputFolder);
end

writetable(rq4Table,fullfile(rootOutputFolder,"RQ4_URIS_scalability.csv"));
writetable(rq4PaperTable, ...
    fullfile(rootOutputFolder,"RQ4_URIS_scalability_paper_table.csv"));

save(fullfile(rootOutputFolder,"RQ4_URIS_scalability.mat"), ...
    "rq4Table","rq4PaperTable","resultsByM","geometryByM", ...
    "uRISCounts","attackMode","uRISPool","cfgBase");

fprintf("\nRQ4 results saved to:\n%s\n",rootOutputFolder);
fprintf("RQ4 scalability experiment completed successfully.\n");

%% ========================================================================
% Local helper
% ========================================================================

function value = finitePercentileLocal(x,p)
x = double(x(:));
x = x(isfinite(x));
if isempty(x)
    value = NaN;
    return
end
value = prctile(x,p);
end
