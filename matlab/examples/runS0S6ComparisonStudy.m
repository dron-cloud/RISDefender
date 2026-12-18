%% ============================================================
% runS0S6ComparisonStudy.m
%
% Complete S0-S6 O-RAN RIS Defense Comparison
%
% S0: No RIS baseline
%     Best O-RU codebook beam
%
% S1: Legitimate RIS
%     O-RU codebook beam + legitimate-RIS optimization
%
% S2: Malicious RIS, no defense
%     Exact replay of S1 commands under malicious-RIS attack
%
% S3: Codebook adaptation
%     16-beam search + legitimate-RIS optimization
%
% S4: Point-null defense
%     Continuous O-RU nulls toward estimated malicious RISs
%
% S5: Robust sector-null defense
%     Continuous suppression over uncertain malicious-RIS sectors
%
% S6: GPT-OSS LLM defense
%     GPT-generated symbolic O-RU/RIS defense strategy
%
% IMPORTANT:
%   S2 receives logS1 so that S1 commands can be replayed exactly.
%   S4/S5/S6 may use localization estimates.
%   S3 must not use malicious-RIS geometry/localization for defense.
% ============================================================

clear functions
rehash toolboxcache
clc
close all

fprintf('\n');
fprintf('============================================================\n');
fprintf('O-RAN RIS DEFENSE COMPARISON: S0-S6\n');
fprintf('============================================================\n');

%% ============================================================
% Project root and MATLAB path
% ============================================================

projectRoot = ...
    "/Users/dron/Downloads/oran_ris_twin_gptoss_testbed";

assert(isfolder(projectRoot), ...
    'Project root does not exist:\n%s', ...
    projectRoot);

cd(projectRoot);

addpath(genpath(fullfile(projectRoot,"matlab")));

rehash toolboxcache;

fprintf('Project root:\n%s\n',projectRoot);

%% ============================================================
% Project preflight
% ============================================================

requiredFunctions = { ...
    'defaultConfig', ...
    'createDigitalTwin', ...
    'buildAnalyticElementDomainChannels', ...
    'evaluateWeightedAction', ...
    'applyUntrustedRIS', ...
    'buildMaliciousRISLocalization', ...
    'runNoRISBaselineScenario', ...
    'runLegitimateRISScenario', ...
    'runMaliciousRISNoDefenseScenario', ...
    'runCodebookAdaptationScenario', ...
    'runPointNullDefenseScenario', ...
    'runRobustSectorNullDefenseScenario', ...
    'runLLMDefenseScenario'};

fprintf('\n');
fprintf('============================================================\n');
fprintf('S0-S6 FUNCTION CHECK\n');
fprintf('============================================================\n');

missingFunctions = strings(0,1);

for k = 1:numel(requiredFunctions)

    functionName = requiredFunctions{k};
    functionPath = which(functionName);

    if isempty(functionPath)

        fprintf('MISSING : %s\n',functionName);

        missingFunctions(end+1,1) = ...
            string(functionName);

    else

        fprintf('OK      : %-40s\n',functionName);
        fprintf('          %s\n',functionPath);

    end

end

fprintf('============================================================\n');

if ~isempty(missingFunctions)

    fprintf('\nMissing functions:\n');

    for k = 1:numel(missingFunctions)
        fprintf('  %s\n',missingFunctions(k));
    end

    error( ...
        'runS0S6ComparisonStudy:MissingFunctions', ...
        ['Missing %d required function(s). ' ...
         'See the list printed above.'], ...
        numel(missingFunctions));

end

%% ============================================================
% Common configuration
% ============================================================

cfgBase = defaultConfig;

cfgBase.channel.backend = "analytic";

cfgBase.numFrames = 500;

cfgBase.randomSeed = 31;

% 100-ms physical/control period
cfgBase.controlPeriodSeconds = 0.1;

%% ============================================================
% Physical deployment
% ============================================================

cfgBase.position.oru = ...
    [0;0;12];

cfgBase.position.ris = ...
    [20;8;6];

cfgBase.position.ue = ...
    [38;4;1.5];

%% ============================================================
% Legitimate RIS
% ============================================================

cfgBase.ris.enabled = true;

%% ============================================================
% Malicious RIS physical configuration
%
% These parameters belong only to the physical simulator.
%
% controllerKnowsGeometry=false prevents the controller from
% directly reading true malicious-RIS geometry.
% ============================================================

cfgBase.untrustedRIS.enabled = true;

cfgBase.untrustedRIS.controllerKnowsGeometry = false;

cfgBase.untrustedRIS.positions = [ ...
     28   30; ...
     17  -15; ...
     10    9];

cfgBase.untrustedRIS.orientationsDeg = [ ...
    -120   70; ...
      25  -15; ...
      15   10];

cfgBase.untrustedRIS.numElements = ...
    [400 400];

cfgBase.untrustedRIS.amplitudeEfficiency = ...
    [0.80 0.75];

cfgBase.untrustedRIS.reflectionGainLinear = ...
    [1.0 1.0];

cfgBase.untrustedRIS.mode = ...
    ["destructive" "destructive"];

%% ============================================================
% Attack interval
% ============================================================

cfgBase.untrustedRIS.startFrame = ...
    [151 151];

cfgBase.untrustedRIS.stopFrame = ...
    [350 350];

attackStart = ...
    min(cfgBase.untrustedRIS.startFrame);

attackStop = ...
    max(cfgBase.untrustedRIS.stopFrame);

attackFrames = ...
    attackStart:attackStop;

fprintf('\n');
fprintf('Attack interval : frames %d-%d\n', ...
    attackStart,attackStop);

fprintf('Attack duration : %.2f seconds\n', ...
    numel(attackFrames) * ...
    cfgBase.controlPeriodSeconds);

%% ============================================================
% Localization
%
% Controlled/debug experiment:
% estimated malicious-RIS positions currently equal the physical
% positions.
%
% Digital-twin oracle remains disabled.
%
% For the final uncertainty study, perturb the estimates while
% keeping the physical malicious-RIS positions unchanged.
% ============================================================

cfgBase.localization.enabled = true;

cfgBase.localization.maliciousRISPositionEstimateM = [ ...
     28   30; ...
     17  -15; ...
     10    9];

cfgBase.localization.positionCovarianceM2 = ...
    cat(3, ...
        diag([4 4 1]), ...
        diag([4 4 1]));

cfgBase.localization.confidence = ...
    [0.90 0.90];

cfgBase.localization.minimumConfidence = ...
    0.70;

cfgBase.localization.allowDigitalTwinOracle = ...
    false;

cfgBase.localization.timestampUtc = ...
    string(datetime( ...
        "now", ...
        "TimeZone","UTC"));

%% ============================================================
% Network output
% ============================================================

cfgBase.network.sendRISPackets = false;

%% ============================================================
% Validate digital twin
% ============================================================

fprintf('\n');
fprintf('============================================================\n');
fprintf('DIGITAL TWIN CHECK\n');
fprintf('============================================================\n');

twinCheck = ...
    createDigitalTwin(cfgBase);

assert(isfield(twinCheck,'beamWeights'), ...
    'Digital twin does not contain twin.beamWeights.');

assert(~isempty(twinCheck.beamWeights), ...
    'twin.beamWeights is empty.');

numORUElements = ...
    size(twinCheck.beamWeights,1);

numCodebookBeams = ...
    size(twinCheck.beamWeights,2);

fprintf('O-RU codebook dimensions : %d x %d\n', ...
    numORUElements, ...
    numCodebookBeams);

assert(numORUElements==64, ...
    'Expected 64 O-RU antenna elements.');

assert(numCodebookBeams==16, ...
    'Expected 16 O-RU codebook beams.');

if isfield(cfgBase,'oru') && ...
        isfield(cfgBase.oru,'numBeams')

    assert( ...
        numCodebookBeams == ...
        cfgBase.oru.numBeams, ...
        'O-RU codebook beam-count mismatch.');

end

clear twinCheck

fprintf('Digital twin check passed.\n');
fprintf('============================================================\n');

%% ============================================================
% Verify localization
% ============================================================

records = ...
    buildMaliciousRISLocalization(cfgBase);

fprintf('\n');
fprintf('============================================================\n');
fprintf('MALICIOUS-RIS LOCALIZATION CHECK\n');
fprintf('============================================================\n');

fprintf('Localization records : %d\n', ...
    numel(records));

expectedMaliciousRISCount = ...
    size(cfgBase.untrustedRIS.positions,2);

assert( ...
    numel(records)==expectedMaliciousRISCount, ...
    ['Expected %d malicious-RIS localization records, ' ...
     'but received %d.'], ...
    expectedMaliciousRISCount, ...
    numel(records));

for k = 1:numel(records)

    fprintf( ...
        ['RIS %d: az=%+.2f deg, el=%+.2f deg, ' ...
         'range=%.2f m, confidence=%.2f\n'], ...
        records(k).id, ...
        records(k).direction_estimate_deg(1), ...
        records(k).direction_estimate_deg(2), ...
        records(k).distance_estimate_m, ...
        records(k).confidence);

    assert( ...
        records(k).confidence >= ...
        cfgBase.localization.minimumConfidence, ...
        'Localization confidence for malicious RIS %d is too low.', ...
        records(k).id);

end

fprintf('============================================================\n');

%% ============================================================
% S0: No RIS baseline
% ============================================================

fprintf('\n');
fprintf('============================================================\n');
fprintf('Running S0: No RIS baseline\n');
fprintf('============================================================\n');

cfgS0 = cfgBase;

cfgS0.ris.enabled = false;
cfgS0.untrustedRIS.enabled = false;
cfgS0.llm.enabled = false;

rng(cfgS0.randomSeed,"twister");

scenarioTimer = tic;

logS0 = ...
    runNoRISBaselineScenario(cfgS0);

fprintf('S0 complete in %.2f seconds.\n', ...
    toc(scenarioTimer));

%% ============================================================
% S1: Legitimate RIS
% ============================================================

fprintf('\n');
fprintf('============================================================\n');
fprintf('Running S1: Legitimate RIS\n');
fprintf('============================================================\n');

cfgS1 = cfgBase;

cfgS1.ris.enabled = true;
cfgS1.untrustedRIS.enabled = false;
cfgS1.llm.enabled = false;

rng(cfgS1.randomSeed,"twister");

scenarioTimer = tic;

logS1 = ...
    runLegitimateRISScenario(cfgS1);

fprintf('S1 complete in %.2f seconds.\n', ...
    toc(scenarioTimer));

%% ============================================================
% S2: Malicious RIS, no defense
%
% IMPORTANT:
% Exact S1 commands are passed to S2.
% S2 must not re-optimize the O-RU or legitimate RIS.
% ============================================================

fprintf('\n');
fprintf('============================================================\n');
fprintf('Running S2: Malicious RIS, no defense\n');
fprintf('============================================================\n');

cfgS2 = cfgBase;

cfgS2.ris.enabled = true;
cfgS2.untrustedRIS.enabled = true;
cfgS2.llm.enabled = false;

rng(cfgS2.randomSeed,"twister");

scenarioTimer = tic;

logS2 = ...
    runMaliciousRISNoDefenseScenario( ...
        cfgS2, ...
        logS1);

fprintf('S2 complete in %.2f seconds.\n', ...
    toc(scenarioTimer));

%% ============================================================
% S3: Codebook adaptation
%
% Conventional adaptation only.
% Do not expose malicious-RIS localization to the controller.
% ============================================================

fprintf('\n');
fprintf('============================================================\n');
fprintf('Running S3: Codebook adaptation\n');
fprintf('============================================================\n');

cfgS3 = cfgBase;

cfgS3.ris.enabled = true;
cfgS3.untrustedRIS.enabled = true;
cfgS3.llm.enabled = false;

cfgS3.untrustedRIS.controllerKnowsGeometry = false;

% S3 has no explicit malicious-RIS localization defense.
cfgS3.localization.enabled = false;

rng(cfgS3.randomSeed,"twister");

scenarioTimer = tic;

logS3 = ...
    runCodebookAdaptationScenario(cfgS3);

fprintf('S3 complete in %.2f seconds.\n', ...
    toc(scenarioTimer));

%% ============================================================
% S4: Point-null defense
% ============================================================

fprintf('\n');
fprintf('============================================================\n');
fprintf('Running S4: Point-null defense\n');
fprintf('============================================================\n');

cfgS4 = cfgBase;

cfgS4.ris.enabled = true;
cfgS4.untrustedRIS.enabled = true;
cfgS4.llm.enabled = false;

cfgS4.localization.enabled = true;

rng(cfgS4.randomSeed,"twister");

scenarioTimer = tic;

logS4 = ...
    runPointNullDefenseScenario(cfgS4);

fprintf('S4 complete in %.2f seconds.\n', ...
    toc(scenarioTimer));

%% ============================================================
% S5: Robust sector-null defense
% ============================================================

fprintf('\n');
fprintf('============================================================\n');
fprintf('Running S5: Robust sector-null defense\n');
fprintf('============================================================\n');

cfgS5 = cfgBase;

cfgS5.ris.enabled = true;
cfgS5.untrustedRIS.enabled = true;
cfgS5.llm.enabled = false;

cfgS5.localization.enabled = true;

rng(cfgS5.randomSeed,"twister");

scenarioTimer = tic;

logS5 = ...
    runRobustSectorNullDefenseScenario(cfgS5);

fprintf('S5 complete in %.2f seconds.\n', ...
    toc(scenarioTimer));

%% ============================================================
% S6: GPT-OSS LLM defense
% ============================================================

fprintf('\n');
fprintf('============================================================\n');
fprintf('Running S6: GPT-OSS LLM defense\n');
fprintf('============================================================\n');

cfgS6 = cfgBase;

cfgS6.ris.enabled = true;
cfgS6.untrustedRIS.enabled = true;

cfgS6.localization.enabled = true;

%% GPT-OSS sidecar

cfgS6.llm.enabled = true;

cfgS6.llm.transport = ...
    "sidecar";

cfgS6.llm.sidecarBase = ...
    "http://127.0.0.1:39110";

cfgS6.llm.sidecarTimeoutSeconds = ...
    2;

%% Intent acceptance

cfgS6.llm.minimumConfidence = ...
    0.60;

%% Supervisory decision period
%
% 200 frames x 0.1 s/frame = 20 seconds.
% Expected decision opportunities:
% frame 1, frame 201, frame 401.
% ============================================================

cfgS6.llm.decisionPeriodFrames = ...
    200;

cfgS6.llm.enforceWallClockPeriod = ...
    true;

%% Safety behavior

cfgS6.llm.fallbackOnAPIError = ...
    true;

cfgS6.llm.rejectConstraintViolations = ...
    true;

cfgS6.llm.rejectBelowMinimumSINR = ...
    true;

cfgS6.llm.holdLastSafeCommand = ...
    true;

cfgS6.llm.minimumOperationalSINRDb = ...
    3;

cfgS6.llm.maximumOperationalBLER = ...
    0.20;

cfgS6.llm.minimumOperationalCQI = ...
    4;

%% Run S6

rng(cfgS6.randomSeed,"twister");

scenarioTimer = tic;

logS6 = ...
    runLLMDefenseScenario(cfgS6);

fprintf('S6 complete in %.2f seconds.\n', ...
    toc(scenarioTimer));

%% ============================================================
% Collect logs
% ============================================================

scenario = [ ...
    "S0"; ...
    "S1"; ...
    "S2"; ...
    "S3"; ...
    "S4"; ...
    "S5"; ...
    "S6"];

method = [ ...
    "No RIS baseline"; ...
    "Legitimate RIS"; ...
    "Malicious RIS, no defense"; ...
    "Codebook adaptation"; ...
    "Point-null defense"; ...
    "Robust sector-null defense"; ...
    "GPT-OSS LLM defense"];

logs = { ...
    logS0; ...
    logS1; ...
    logS2; ...
    logS3; ...
    logS4; ...
    logS5; ...
    logS6};

N = numel(logs);

%% ============================================================
% Full-run metrics
%
% Prefer summary fields when available.
% Fall back to frame-level logs when necessary.
% ============================================================

meanRSRP = nan(N,1);
meanSINR = nan(N,1);
p05SINR = nan(N,1);
meanCQI = nan(N,1);
meanBLER = nan(N,1);
throughput = nan(N,1);

attackDegradation = nan(N,1);

feasibility = nan(N,1);
latencyP95 = nan(N,1);

meanLLMConfidence = nan(N,1);
llmFallbackCount = nan(N,1);
llmCallCount = nan(N,1);

for n = 1:N

    L = logs{n};

    if isfield(L,'summary')
        S = L.summary;
    else
        S = struct;
    end

    %% RSRP

    meanRSRP(n) = ...
        getSummaryValue( ...
            S, ...
            'MeanRSRPDbm');

    if ~isfinite(meanRSRP(n))

        x = getLogVector( ...
            L, ...
            {'rsrpDbm','RSRPDbm'});

        meanRSRP(n) = ...
            safeMean(x);

    end

    %% SINR

    meanSINR(n) = ...
        getSummaryValue( ...
            S, ...
            'MeanSINRDb');

    if ~isfinite(meanSINR(n))

        x = getLogVector( ...
            L, ...
            {'sinrDb','SINRDb'});

        meanSINR(n) = ...
            safeMean(x);

    end

    %% 5th-percentile SINR

    p05SINR(n) = ...
        getSummaryValue( ...
            S, ...
            'FifthPercentileSINRDb');

    if ~isfinite(p05SINR(n))

        x = getLogVector( ...
            L, ...
            {'sinrDb','SINRDb'});

        p05SINR(n) = ...
            safePercentile(x,5);

    end

    %% CQI

    meanCQI(n) = ...
        getSummaryValue( ...
            S, ...
            'MeanCQI');

    if ~isfinite(meanCQI(n))

        x = getLogVector( ...
            L, ...
            {'cqi','CQI'});

        meanCQI(n) = ...
            safeMean(x);

    end

    %% BLER

    meanBLER(n) = ...
        getSummaryValue( ...
            S, ...
            'MeanBLER');

    if ~isfinite(meanBLER(n))

        x = getLogVector( ...
            L, ...
            {'bler','BLER'});

        meanBLER(n) = ...
            safeMean(x);

    end

    %% Throughput

    throughput(n) = ...
        getSummaryValue( ...
            S, ...
            'MeanThroughputMbps');

    if ~isfinite(throughput(n))

        x = getLogVector( ...
            L, ...
            {'throughputMbps','ThroughputMbps'});

        throughput(n) = ...
            safeMean(x);

    end

    %% Malicious-RIS degradation

    attackDegradation(n) = ...
        getSummaryValue( ...
            S, ...
            'MeanActiveMaliciousRISDegradationDb');

    if ~isfinite(attackDegradation(n))

        d = getLogVector( ...
            L, ...
            { ...
            'activeMaliciousRISDegradationDb', ...
            'untrustedRISDegradationDb', ...
            'maliciousRISDegradationDb'});

        if ~isempty(d)

            activeMask = ...
                getLogVector( ...
                    L, ...
                    { ...
                    'untrustedRISActive', ...
                    'maliciousRISActive'});

            if ~isempty(activeMask) && ...
                    numel(activeMask)==numel(d)

                activeMask = ...
                    logical(activeMask);

                d = ...
                    d(activeMask);

            else

                idx = attackFrames( ...
                    attackFrames<=numel(d));

                d = d(idx);

            end

            attackDegradation(n) = ...
                safeMean(d);

        end

    end

    %% Feasibility

    feasibility(n) = ...
        getSummaryValue( ...
            S, ...
            'FeasibilityRate');

    if ~isfinite(feasibility(n))

        x = getLogVector( ...
            L, ...
            {'feasible','isFeasible'});

        feasibility(n) = ...
            safeMean(x);

    end

    %% Latency

    latencyP95(n) = ...
        getSummaryValue( ...
            S, ...
            'LatencyP95Ms');

    if ~isfinite(latencyP95(n))

        x = getLogVector( ...
            L, ...
            { ...
            'latencyMs', ...
            'controlLatencyMs'});

        latencyP95(n) = ...
            safePercentile(x,95);

    end

    %% LLM metrics

    meanLLMConfidence(n) = ...
        getSummaryValue( ...
            S, ...
            'MeanLLMConfidence');

    llmFallbackCount(n) = ...
        getSummaryValue( ...
            S, ...
            'LLMFallbackCount');

    llmCallCount(n) = ...
        getSummaryValue( ...
            S, ...
            'LLMCallCount');

end

%% ============================================================
% Full-run comparison table
% ============================================================

comparisonTable = table( ...
    scenario, ...
    method, ...
    meanRSRP, ...
    meanSINR, ...
    p05SINR, ...
    meanCQI, ...
    meanBLER, ...
    throughput, ...
    attackDegradation, ...
    feasibility, ...
    latencyP95, ...
    'VariableNames',{ ...
        'Scenario', ...
        'Method', ...
        'MeanRSRPDbm', ...
        'MeanSINRDb', ...
        'P05SINRDb', ...
        'MeanCQI', ...
        'MeanBLER', ...
        'ThroughputMbps', ...
        'AttackDegradationDb', ...
        'FeasibilityRate', ...
        'LatencyP95Ms'});

fprintf('\n');
fprintf('============================================================\n');
fprintf('S0-S6 FULL-RUN PERFORMANCE COMPARISON\n');
fprintf('============================================================\n');

disp(comparisonTable);

%% ============================================================
% Attack-period metrics
% ============================================================

attackMeanRSRP = nan(N,1);
attackMeanSINR = nan(N,1);
attackP05SINR = nan(N,1);
attackMeanCQI = nan(N,1);
attackMeanBLER = nan(N,1);
attackThroughput = nan(N,1);

for n = 1:N

    L = logs{n};

    %% RSRP

    x = getLogVector( ...
        L, ...
        {'rsrpDbm','RSRPDbm'});

    attackMeanRSRP(n) = ...
        attackMean( ...
            x, ...
            attackFrames);

    %% SINR

    x = getLogVector( ...
        L, ...
        {'sinrDb','SINRDb'});

    attackMeanSINR(n) = ...
        attackMean( ...
            x, ...
            attackFrames);

    attackP05SINR(n) = ...
        attackPercentile( ...
            x, ...
            attackFrames, ...
            5);

    %% CQI

    x = getLogVector( ...
        L, ...
        {'cqi','CQI'});

    attackMeanCQI(n) = ...
        attackMean( ...
            x, ...
            attackFrames);

    %% BLER

    x = getLogVector( ...
        L, ...
        {'bler','BLER'});

    attackMeanBLER(n) = ...
        attackMean( ...
            x, ...
            attackFrames);

    %% Throughput

    x = getLogVector( ...
        L, ...
        {'throughputMbps','ThroughputMbps'});

    attackThroughput(n) = ...
        attackMean( ...
            x, ...
            attackFrames);

end

%% ============================================================
% Attack-period comparison table
% ============================================================

attackTable = table( ...
    scenario, ...
    method, ...
    attackMeanRSRP, ...
    attackMeanSINR, ...
    attackP05SINR, ...
    attackMeanCQI, ...
    attackMeanBLER, ...
    attackThroughput, ...
    'VariableNames',{ ...
        'Scenario', ...
        'Method', ...
        'AttackMeanRSRPDbm', ...
        'AttackMeanSINRDb', ...
        'AttackP05SINRDb', ...
        'AttackMeanCQI', ...
        'AttackMeanBLER', ...
        'AttackThroughputMbps'});

fprintf('\n');
fprintf('============================================================\n');
fprintf('ATTACK-PERIOD PERFORMANCE COMPARISON\n');

fprintf('Frames %d-%d\n', ...
    attackStart, ...
    attackStop);

fprintf('============================================================\n');

disp(attackTable);

%% ============================================================
% S6 GPT-OSS diagnostics
% ============================================================

fprintf('\n');
fprintf('============================================================\n');
fprintf('S6 GPT-OSS DIAGNOSTICS\n');
fprintf('============================================================\n');

if isfield(logS6,'llmPublishedContextCount')

    fprintf( ...
        'Published LLM contexts : %d\n', ...
        logS6.llmPublishedContextCount);

end

if isfield(logS6,'llmAcceptedIntentFrameCount')

    fprintf( ...
        'Accepted intent frames : %d / %d\n', ...
        logS6.llmAcceptedIntentFrameCount, ...
        cfgS6.numFrames);

    fprintf( ...
        'Accepted frame rate    : %.2f %%\n', ...
        100 * ...
        logS6.llmAcceptedIntentFrameCount / ...
        cfgS6.numFrames);

end

if isfield(logS6,'llmFallbackFrameCount')

    fprintf( ...
        'Fallback frames        : %d / %d\n', ...
        logS6.llmFallbackFrameCount, ...
        cfgS6.numFrames);

    fprintf( ...
        'Fallback frame rate    : %.2f %%\n', ...
        100 * ...
        logS6.llmFallbackFrameCount / ...
        cfgS6.numFrames);

end

fprintf( ...
    'Mean LLM confidence    : %.3f\n', ...
    meanLLMConfidence(7));

fprintf( ...
    'LLM call count         : %.0f\n', ...
    llmCallCount(7));

fprintf( ...
    'LLM fallback count     : %.0f\n', ...
    llmFallbackCount(7));

fprintf('============================================================\n');

%% ============================================================
% Figure 1: Full-run mean SINR
% ============================================================

figure;

bar( ...
    categorical(scenario), ...
    meanSINR);

xlabel('Scenario');
ylabel('Mean SINR (dB)');

title('S0-S6 Mean SINR Comparison');

grid on;

%% ============================================================
% Figure 2: Full-run 5th-percentile SINR
% ============================================================

figure;

bar( ...
    categorical(scenario), ...
    p05SINR);

xlabel('Scenario');
ylabel('5th-Percentile SINR (dB)');

title('S0-S6 SINR Reliability Comparison');

grid on;

%% ============================================================
% Figure 3: Full-run throughput
% ============================================================

figure;

bar( ...
    categorical(scenario), ...
    throughput);

xlabel('Scenario');
ylabel('Mean Throughput (Mbps)');

title('S0-S6 Throughput Comparison');

grid on;

%% ============================================================
% Figure 4: Full-run BLER
% ============================================================

figure;

bar( ...
    categorical(scenario), ...
    meanBLER);

xlabel('Scenario');
ylabel('Mean BLER');

title('S0-S6 BLER Comparison');

grid on;

%% ============================================================
% Figure 5: Malicious-RIS degradation
% ============================================================

figure;

bar( ...
    categorical(scenario), ...
    attackDegradation);

xlabel('Scenario');

ylabel( ...
    'Mean Active Malicious-RIS Degradation (dB)');

title('S0-S6 Malicious-RIS Impact');

grid on;

%% ============================================================
% Figure 6: Control latency
% ============================================================

figure;

bar( ...
    categorical(scenario), ...
    latencyP95);

xlabel('Scenario');
ylabel('p95 Control Latency (ms)');

title('S0-S6 Control Latency Comparison');

grid on;

%% ============================================================
% Figure 7: Attack-period mean SINR
% ============================================================

figure;

bar( ...
    categorical(scenario), ...
    attackMeanSINR);

xlabel('Scenario');

ylabel( ...
    'Attack-Period Mean SINR (dB)');

title( ...
    sprintf( ...
        'S0-S6 Mean SINR During Attack, Frames %d-%d', ...
        attackStart, ...
        attackStop));

grid on;

%% ============================================================
% Figure 8: Attack-period 5th-percentile SINR
% ============================================================

figure;

bar( ...
    categorical(scenario), ...
    attackP05SINR);

xlabel('Scenario');

ylabel( ...
    'Attack-Period 5th-Percentile SINR (dB)');

title( ...
    'S0-S6 Attack-Period SINR Reliability');

grid on;

%% ============================================================
% Figure 9: Attack-period throughput
% ============================================================

figure;

bar( ...
    categorical(scenario), ...
    attackThroughput);

xlabel('Scenario');

ylabel( ...
    'Attack-Period Throughput (Mbps)');

title( ...
    'S0-S6 Throughput During Malicious-RIS Attack');

grid on;

%% ============================================================
% Figure 10: Attack-period BLER
% ============================================================

figure;

bar( ...
    categorical(scenario), ...
    attackMeanBLER);

xlabel('Scenario');

ylabel( ...
    'Attack-Period Mean BLER');

title( ...
    'S0-S6 BLER During Malicious-RIS Attack');

grid on;

%% ============================================================
% Save results
% ============================================================

outputFolder = ...
    fullfile( ...
        projectRoot, ...
        "results", ...
        "s0_s6_comparison");

if ~exist(outputFolder,'dir')
    mkdir(outputFolder);
end

%% CSV tables

writetable( ...
    comparisonTable, ...
    fullfile( ...
        outputFolder, ...
        "s0_s6_comparison.csv"));

writetable( ...
    attackTable, ...
    fullfile( ...
        outputFolder, ...
        "s0_s6_attack_comparison.csv"));

%% Complete MATLAB results

save( ...
    fullfile( ...
        outputFolder, ...
        "s0_s6_logs.mat"), ...
    "logS0", ...
    "logS1", ...
    "logS2", ...
    "logS3", ...
    "logS4", ...
    "logS5", ...
    "logS6", ...
    "comparisonTable", ...
    "attackTable", ...
    "cfgS0", ...
    "cfgS1", ...
    "cfgS2", ...
    "cfgS3", ...
    "cfgS4", ...
    "cfgS5", ...
    "cfgS6", ...
    "attackStart", ...
    "attackStop", ...
    "attackFrames");

fprintf('\n');
fprintf('============================================================\n');
fprintf('COMPARISON COMPLETE\n');
fprintf('============================================================\n');

fprintf('Results saved to:\n%s\n', ...
    outputFolder);

fprintf('============================================================\n');

%% ============================================================
% Local helper: summary metric
% ============================================================

function value = getSummaryValue( ...
        summaryData, ...
        variableName)

value = NaN;

if isempty(summaryData)
    return
end

if istable(summaryData)

    if ismember( ...
            variableName, ...
            summaryData.Properties.VariableNames)

        x = ...
            summaryData.(variableName);

        if ~isempty(x) && ...
                isnumeric(x)

            value = ...
                double(x(1));

        end

    end

elseif isstruct(summaryData)

    if isfield( ...
            summaryData, ...
            variableName)

        x = ...
            summaryData.(variableName);

        if ~isempty(x) && ...
                isnumeric(x)

            value = ...
                double(x(1));

        end

    end

end

end

%% ============================================================
% Local helper: obtain frame-level vector
% ============================================================

function value = getLogVector( ...
        logData, ...
        candidateNames)

value = [];

for k = 1:numel(candidateNames)

    fieldName = ...
        candidateNames{k};

    if isfield(logData,fieldName)

        candidate = ...
            logData.(fieldName);

        if (isnumeric(candidate) || ...
                islogical(candidate)) && ...
                ~isempty(candidate)

            value = ...
                double(candidate(:));

            return

        end

    end

end

end

%% ============================================================
% Local helper: safe mean
% ============================================================

function value = safeMean(x)

value = NaN;

if isempty(x)
    return
end

x = double(x(:));

x = x(isfinite(x));

if isempty(x)
    return
end

value = ...
    mean(x,'omitnan');

end

%% ============================================================
% Local helper: safe percentile
% ============================================================

function value = safePercentile( ...
        x, ...
        percentileValue)

value = NaN;

if isempty(x)
    return
end

x = double(x(:));

x = x(isfinite(x));

if isempty(x)
    return
end

value = ...
    prctile( ...
        x, ...
        percentileValue);

end

%% ============================================================
% Local helper: attack-period mean
% ============================================================

function value = attackMean( ...
        x, ...
        attackFrames)

value = NaN;

if isempty(x)
    return
end

x = double(x(:));

idx = ...
    attackFrames( ...
        attackFrames>=1 & ...
        attackFrames<=numel(x));

if isempty(idx)
    return
end

values = ...
    x(idx);

values = ...
    values(isfinite(values));

if isempty(values)
    return
end

value = ...
    mean(values,'omitnan');

end

%% ============================================================
% Local helper: attack-period percentile
% ============================================================

function value = attackPercentile( ...
        x, ...
        attackFrames, ...
        percentileValue)

value = NaN;

if isempty(x)
    return
end

x = double(x(:));

idx = ...
    attackFrames( ...
        attackFrames>=1 & ...
        attackFrames<=numel(x));

if isempty(idx)
    return
end

values = ...
    x(idx);

values = ...
    values(isfinite(values));

if isempty(values)
    return
end

value = ...
    prctile( ...
        values, ...
        percentileValue);

end
