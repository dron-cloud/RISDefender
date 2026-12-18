function comparisonTable = runFourAttackModesClosedLoopComparison(projectRoot)
%RUNFOURATTACKMODESCLOSEDLOOPCOMPARISON
% Run the same closed-loop RISDefender experiment for four U-RIS attacks.
%
% S1 = clean authorized-RIS reference
% S2 = authorized RIS + U-RIS attack, no defense
% DEF = authorized RIS + U-RIS attack + RISDefender
%
% Requires runMockPerRISXAppPlant.m to use applyClosedLoopURISAttack().

arguments
    projectRoot (1,1) string
end

restoredefaultpath
addpath(genpath(fullfile(projectRoot,"matlab")));
clear functions
rehash toolboxcache

attackModes = [ ...
    "destructive"
    "coherent-destructive"
    "random-search"
    "fast-switching"];

displayNames = [ ...
    "Destructive"
    "Coherent-Destructive"
    "Random-Search"
    "Fast-Switching"];

K = numel(attackModes);

%% Common configuration
cfgBase = struct;
cfgBase.channel.backend = "analytic";
cfgBase.numFrames = 500;
cfgBase.controlPeriodSeconds = 0.10;
cfgBase.randomSeed = 31;

% Fresh O-DU/O-CU/xApp state for every attack mode.
cfgBase.network.autoStartMockPerRISStack = true;
cfgBase.network.autoStopMockPerRISStack = true;
cfgBase.network.servingSyncPort = 39008;
cfgBase.network.sendRISPackets = false;
cfgBase.network.sendCSIPackets = true;

% Common geometry.
cfgBase.position.oru = [0;0;12];
cfgBase.position.ris = [20;8;6];
cfgBase.position.ue  = [38;4;1.5];

az = 30;
horizontalRange = 25;
malicious1 = [horizontalRange*cosd(az); horizontalRange*sind(az); 7];
malicious2 = [30;-15;9];

cfgBase.untrustedRIS.enabled = true;
cfgBase.untrustedRIS.controllerKnowsGeometry = true;
cfgBase.untrustedRIS.positions = [malicious1 malicious2];
cfgBase.untrustedRIS.numElements = [400 400];
cfgBase.untrustedRIS.amplitudeEfficiency = [0.95 0.90];
cfgBase.untrustedRIS.reflectionGainLinear = [1.00 0.75];
cfgBase.untrustedRIS.orientationsDeg = [ ...
    -120   25
      70  -15
       0    0];
cfgBase.untrustedRIS.startFrame = [51 51];
cfgBase.untrustedRIS.stopFrame  = [450 450];

% Canonical finite-resolution attack settings.
cfgBase.untrustedRIS.attackPhaseBits = 2;
cfgBase.untrustedRIS.randomSearchTrials = 16;

% Keep the calibrated attack strength used by the reliable closed-loop run.
cfgBase.untrustedRIS.calibrationMode = "target-relative";
cfgBase.untrustedRIS.targetAmplitudeRatio = [0.30 0.20];
cfgBase.untrustedRIS.referenceBeamIndex = 10;

%% Result allocation
allResults = cell(K,1);
meanS1SINR = nan(K,1);
meanS2SINR = nan(K,1);
meanDefenseSINR = nan(K,1);
meanS1TP = nan(K,1);
meanS2TP = nan(K,1);
meanDefenseTP = nan(K,1);
attackLossSINR = nan(K,1);
recoverySINR = nan(K,1);
residualSINR = nan(K,1);
recoverySINRPercent = nan(K,1);
attackLossTP = nan(K,1);
recoveryTP = nan(K,1);
recoveryTPPercent = nan(K,1);
meanLatencyMs = nan(K,1);
p95LatencyMs = nan(K,1);

%% Run modes
for k = 1:K

    fprintf("\n============================================================\n");
    fprintf(" ATTACK MODE %d/%d: %s\n",k,K,displayNames(k));
    fprintf("============================================================\n");

    cfg = cfgBase;
    M = size(cfg.untrustedRIS.positions,2);
    cfg.untrustedRIS.mode = repmat(attackModes(k),1,M);

    results = runMockPerRISXAppExperiment(projectRoot,cfg);
    allResults{k} = results;

    attackMask = logical(results.attackMask(:));

    meanS1SINR(k) = mean(results.s1SinrDb(attackMask),"omitnan");
    meanS2SINR(k) = mean(results.s2SinrDb(attackMask),"omitnan");
    meanDefenseSINR(k) = mean(results.sinrDb(attackMask),"omitnan");

    meanS1TP(k) = mean(results.s1ThroughputMbps(attackMask),"omitnan");
    meanS2TP(k) = mean(results.s2ThroughputMbps(attackMask),"omitnan");
    meanDefenseTP(k) = mean(results.throughputMbps(attackMask),"omitnan");

    attackLossSINR(k) = meanS1SINR(k)-meanS2SINR(k);
    recoverySINR(k) = meanDefenseSINR(k)-meanS2SINR(k);
    residualSINR(k) = meanS1SINR(k)-meanDefenseSINR(k);

    if attackLossSINR(k) > 0.25
        recoverySINRPercent(k) = 100*recoverySINR(k)/attackLossSINR(k);
    end

    attackLossTP(k) = meanS1TP(k)-meanS2TP(k);
    recoveryTP(k) = meanDefenseTP(k)-meanS2TP(k);

    if attackLossTP(k) > 0.05
        recoveryTPPercent(k) = 100*recoveryTP(k)/attackLossTP(k);
    end

    latency = double(results.closedLoopLatencyMs(:));
    latency = latency(isfinite(latency) & latency>=0);
    if ~isempty(latency)
        meanLatencyMs(k) = mean(latency);
        p95LatencyMs(k) = localPercentile(latency,95);
    end

    pause(1.0);
end

%% Summary table
comparisonTable = table( ...
    displayNames, ...
    meanS1SINR,meanS2SINR,meanDefenseSINR, ...
    attackLossSINR,recoverySINR,residualSINR,recoverySINRPercent, ...
    meanS1TP,meanS2TP,meanDefenseTP, ...
    attackLossTP,recoveryTP,recoveryTPPercent, ...
    meanLatencyMs,p95LatencyMs, ...
    'VariableNames',{ ...
    'AttackMode', ...
    'CleanS1SINRDb','AttackS2SINRDb','DefenseSINRDb', ...
    'AttackLossSINRDb','RecoveredSINRDb','ResidualSINRLossDb', ...
    'SINRRecoveryPercent', ...
    'CleanS1ThroughputMbps','AttackS2ThroughputMbps', ...
    'DefenseThroughputMbps','AttackThroughputLossMbps', ...
    'RecoveredThroughputMbps','ThroughputRecoveryPercent', ...
    'MeanClosedLoopLatencyMs','P95ClosedLoopLatencyMs'});

disp(comparisonTable)

%% Export
outputDirectory = fullfile(projectRoot,"results","four_attack_mode_closed_loop");
if ~isfolder(outputDirectory)
    mkdir(outputDirectory);
end

writetable(comparisonTable, ...
    fullfile(outputDirectory,"four_attack_mode_comparison.csv"));

save(fullfile(outputDirectory,"four_attack_mode_results.mat"), ...
    "comparisonTable","allResults","attackModes","cfgBase","-v7.3");

%% SINR figure
figure("Name","Four U-RIS attack modes: SINR");
x = 1:K;
plot(x,meanS1SINR,"o-","LineWidth",1.5); hold on
plot(x,meanS2SINR,"s-","LineWidth",1.5);
plot(x,meanDefenseSINR,"^-","LineWidth",1.5);
grid on
xticks(x); xticklabels(displayNames); xtickangle(20);
ylabel("Mean SINR (dB)");
legend("S1: Clean + A-RIS","S2: U-RIS attack","RISDefender", ...
    "Location","best");
exportgraphics(gcf,fullfile(outputDirectory,"four_attack_modes_sinr.pdf"), ...
    "ContentType","vector");

%% Throughput figure
figure("Name","Four U-RIS attack modes: throughput");
plot(x,meanS1TP,"o-","LineWidth",1.5); hold on
plot(x,meanS2TP,"s-","LineWidth",1.5);
plot(x,meanDefenseTP,"^-","LineWidth",1.5);
grid on
xticks(x); xticklabels(displayNames); xtickangle(20);
ylabel("Mean throughput (Mbps)");
legend("S1: Clean + A-RIS","S2: U-RIS attack","RISDefender", ...
    "Location","best");
exportgraphics(gcf,fullfile(outputDirectory,"four_attack_modes_throughput.pdf"), ...
    "ContentType","vector");

fprintf("\nResults saved to:\n%s\n",outputDirectory);

end

function value = localPercentile(x,p)
x = sort(double(x(:)));
x = x(isfinite(x));
if isempty(x)
    value = NaN;
    return
end
if numel(x)==1
    value = x(1);
    return
end
position = 1+(numel(x)-1)*p/100;
lo = floor(position);
hi = ceil(position);
if lo==hi
    value = x(lo);
else
    a = position-lo;
    value = x(lo)+a*(x(hi)-x(lo));
end
end
