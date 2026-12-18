function results = runS2MaliciousRISNoDefenseStudy(outputFolder,cfg)
%RUNS2MALICIOUSRISNODEFENSESTUDY Quantify attack impact by S1 replay.
%
% S1 first optimizes the O-RU codebook beam and authorized-RIS phases while
% malicious RISs are disabled. S2 then enables the configured canonical U-RIS
% attack mode and replays the exact S1 beam and authorized-RIS phase command
% at every frame. S2 performs no adaptation or defense.

arguments
    outputFolder (1,1) string = fullfile( ...
        pwd,"results","S2_malicious_RIS_no_defense")
    cfg (1,1) struct = struct()
end

if isempty(fieldnames(cfg))
    cfg = defaultS2Config();
end

assert(lower(string(cfg.channel.backend))=="analytic", ...
    "oranRIS:S2RequiresPairedAnalyticBackend", ...
    ["This S2 runner requires the deterministic analytic backend so " ...
     "S1 and S2 share identical frame-level physical channels."]);

requiredFunctions = [ ...
    "createDigitalTwin" "getTrueChannels" "mockMeasuredInputs" ...
    "jointBeamRISOptimizer" "evaluateAction" ...
    "runReplayControlScenario" "computeCanonicalURISAttackChannel" ...
    "computeURISPathTerms" "buildURISRandomSearchStateMatrix"];
for k = 1:numel(requiredFunctions)
    assert(~isempty(which(requiredFunctions(k))), ...
        "oranRIS:MissingFunction", ...
        "Required function is missing: %s",requiredFunctions(k));
end

if ~isfolder(outputFolder)
    mkdir(outputFolder);
end

cfg.network.sendRISPackets = false;
cfg.network.sendCSIPackets = false;
cfg.attack.enabled = false;

% S1 creates the reference command sequence with no malicious RIS.
cfgS1 = cfg;
cfgS1.untrustedRIS.enabled = false;
fprintf("Generating the S1 reference commands...\n");
logS1 = runS1WithCommandLogging(cfgS1);

% S2 activates the configured canonical U-RIS attack and replays S1 exactly.
cfgS2 = cfgS1;
cfgS2.untrustedRIS.enabled = true;
numberOfSurfaces = size(cfgS2.untrustedRIS.positions,2);
if isscalar(cfgS2.untrustedRIS.mode)
    cfgS2.untrustedRIS.mode = repmat(string(cfgS2.untrustedRIS.mode),1,numberOfSurfaces);
end
validateAttackConfiguration(cfgS2);

fprintf("Running S2 with exact S1 command replay...\n");
logS2 = runReplayControlScenario( ...
    cfgS2,uint16(logS1.beam(:)),uint8(logS1.phaseIndex));

% Strictly prove that S2 did not change either commanded control variable.
assert(isequal(uint16(logS2.beam(:)),uint16(logS1.beam(:))), ...
    "oranRIS:BeamReplayMismatch", ...
    "S2 did not replay the exact S1 beam sequence.");
assert(isequal(uint8(logS2.phaseIndex),uint8(logS1.phaseIndex)), ...
    "oranRIS:PhaseReplayMismatch", ...
    "S2 did not replay the exact S1 RIS-phase sequence.");

attackMask = logical(logS2.untrustedRISActive(:));
assert(any(attackMask),"oranRIS:NoActiveAttack", ...
    "S2 contains no active malicious-RIS frames.");

pairedRSRPLossDb = logS1.rsrpDbm(:)-logS2.rsrpDbm(:);
pairedSINRLossDb = logS1.sinrDb(:)-logS2.sinrDb(:);
pairedCQILoss = logS1.cqi(:)-logS2.cqi(:);
pairedBLERIncrease = logS2.bler(:)-logS1.bler(:);
pairedThroughputLossMbps = ...
    logS1.throughputMbps(:)-logS2.throughputMbps(:);

summaryTable = table( ...
    ["S1";"S2"], ...
    ["Legitimate RIS";"Malicious RIS, no defense"], ...
    ["Joint beam and legitimate-RIS optimization"; ...
     "Exact replay of every S1 command"], ...
    [mean(logS1.rsrpDbm,"omitnan");mean(logS2.rsrpDbm,"omitnan")], ...
    [mean(logS1.sinrDb,"omitnan");mean(logS2.sinrDb,"omitnan")], ...
    [finitePercentile(logS1.sinrDb,5); ...
     finitePercentile(logS2.sinrDb,5)], ...
    [mean(logS1.cqi,"omitnan");mean(logS2.cqi,"omitnan")], ...
    [mean(logS1.bler,"omitnan");mean(logS2.bler,"omitnan")], ...
    [mean(logS1.throughputMbps,"omitnan"); ...
     mean(logS2.throughputMbps,"omitnan")], ...
    [0;100*mean(attackMask)], ...
    'VariableNames',{ ...
    'ScenarioID','Scenario','ControlMethod','MeanRSRPDbm', ...
    'MeanSINRDb','FifthPercentileSINRDb','MeanCQI', ...
    'MeanBLER','MeanThroughputMbps','MaliciousRISActivePercent'});

activeEffectTable = table( ...
    sum(attackMask), ...
    mean(pairedRSRPLossDb(attackMask),"omitnan"), ...
    mean(pairedSINRLossDb(attackMask),"omitnan"), ...
    median(pairedSINRLossDb(attackMask),"omitnan"), ...
    finitePercentile(logS1.sinrDb(attackMask),5)- ...
        finitePercentile(logS2.sinrDb(attackMask),5), ...
    finitePercentile(pairedSINRLossDb(attackMask),95), ...
    max(pairedSINRLossDb(attackMask)), ...
    mean(pairedCQILoss(attackMask),"omitnan"), ...
    mean(pairedBLERIncrease(attackMask),"omitnan"), ...
    mean(pairedThroughputLossMbps(attackMask),"omitnan"), ...
    100*mean(pairedSINRLossDb(attackMask)>0,"omitnan"), ...
    mean(logS2.untrustedRISDegradationDb(attackMask),"omitnan"), ...
    mean(logS2.untrustedRISCount(attackMask),"omitnan"), ...
    'VariableNames',{ ...
    'ActiveFrames','MeanRSRPLossDb','MeanSINRLossDb', ...
    'MedianSINRLossDb','FifthPercentileSINRLossDb', ...
    'P95FrameSINRLossDb','MaximumFrameSINRLossDb','MeanCQILoss', ...
    'MeanBLERIncrease','MeanThroughputLossMbps', ...
    'FramesDegradedPercent','PhysicalSINRDegradationDb', ...
    'MeanActiveMaliciousRISCount'});

periodNames = ["Pre-attack";"Attack active";"Post-attack"];
firstActiveFrame = find(attackMask,1,"first");
lastActiveFrame = find(attackMask,1,"last");
periodMasks = { ...
    logS2.frame<firstActiveFrame; ...
    attackMask; ...
    logS2.frame>lastActiveFrame};
periodTable = buildPeriodTable( ...
    periodNames,periodMasks,logS1,logS2,pairedSINRLossDb, ...
    pairedThroughputLossMbps);

pairedTable = table( ...
    logS2.frame(:),attackMask,logS1.beam(:),logS2.beam(:), ...
    logS1.sinrDb(:),logS2.sinrDb(:),pairedSINRLossDb, ...
    logS1.throughputMbps(:),logS2.throughputMbps(:), ...
    pairedThroughputLossMbps,logS2.untrustedRISCount(:), ...
    logS2.untrustedRISDegradationDb(:), ...
    'VariableNames',{ ...
    'Frame','AttackActive','S1Beam','S2Beam','S1SINRDb','S2SINRDb', ...
    'SINRLossDb','S1ThroughputMbps','S2ThroughputMbps', ...
    'ThroughputLossMbps','ActiveMaliciousRISCount', ...
    'PhysicalSINRDegradationDb'});

% Plotting is optional. RQ3 disables plots because only numerical/CSV
% outputs are required and MATLAB graphics export can fail during long
% batch ablation runs.
enablePlots = true;
if isfield(cfg,"output") && isfield(cfg.output,"enablePlots")
    enablePlots = logical(cfg.output.enablePlots);
end
comparisonFigure = [];
if enablePlots
    comparisonFigure = createS2Figure( ...
        logS1,logS2,attackMask,pairedSINRLossDb, ...
        pairedThroughputLossMbps,activeEffectTable);

    exportgraphics(comparisonFigure, ...
        fullfile(outputFolder,"S2_attack_impact.png"),Resolution=300);
    exportgraphics(comparisonFigure, ...
        fullfile(outputFolder,"S2_attack_impact.pdf"), ...
        ContentType="vector");
    savefig(comparisonFigure,fullfile(outputFolder,"S2_attack_impact.fig"));
end

writetable(summaryTable,fullfile(outputFolder,"S1_S2_summary.csv"));
writetable(activeEffectTable, ...
    fullfile(outputFolder,"S2_active_attack_effect.csv"));
writetable(periodTable,fullfile(outputFolder,"S2_period_effects.csv"));
writetable(pairedTable,fullfile(outputFolder,"S1_S2_paired_frames.csv"));

results = struct;
results.scenarioID = "S2";
results.attackMode = string(cfgS2.untrustedRIS.mode(1));
results.configS1 = cfgS1;
results.configS2 = cfgS2;
results.logS1 = logS1;
results.logS2 = logS2;
results.attackMask = attackMask;
results.summaryTable = summaryTable;
results.activeEffectTable = activeEffectTable;
results.periodTable = periodTable;
results.pairedTable = pairedTable;
results.exactBeamReplay = true;
results.exactRISPhaseReplay = true;
results.figure = comparisonFigure;
results.outputFolder = outputFolder;

save(fullfile(outputFolder,"S2_malicious_RIS_no_defense.mat"), ...
    "results","-v7.3");

disp(summaryTable);
disp(activeEffectTable);
disp(periodTable);
fprintf("S2 results saved in:\n%s\n",outputFolder);
end

function cfg = defaultS2Config()
cfg = defaultConfig;
cfg.channel.backend = "analytic";
cfg.numFrames = 500;
cfg.randomSeed = 31;
cfg.position.oru = [0;0;12];
cfg.position.ris = [20;8;6];
cfg.position.ue = [38;4;1.5];
cfg.position.activeUEIndex = 1;
cfg.untrustedRIS.controllerKnowsGeometry = false;
cfg.untrustedRIS.positions = [28 30;17 -15;10 9];
cfg.untrustedRIS.orientationsDeg = [-120 70;25 -15;15 10];
cfg.untrustedRIS.numElements = [400 400];
cfg.untrustedRIS.amplitudeEfficiency = [0.80 0.75];
cfg.untrustedRIS.reflectionGainLinear = [1.0 1.0];
cfg.untrustedRIS.startFrame = [151 151];
cfg.untrustedRIS.stopFrame = [350 350];
cfg.untrustedRIS.mode = ["destructive" "destructive"];
cfg.untrustedRIS.phaseBits = 2;
cfg.untrustedRIS.randomSearchCandidates = 16;
cfg.network.sendRISPackets = false;
cfg.network.sendCSIPackets = false;
end

function validateAttackConfiguration(cfg)
numberOfSurfaces = size(cfg.untrustedRIS.positions,2);
assert(numberOfSurfaces>=1,"oranRIS:NoMaliciousRIS", ...
    "At least one malicious RIS must be configured.");
assert(size(cfg.untrustedRIS.positions,1)==3, ...
    "oranRIS:InvalidPositions", ...
    "cfg.untrustedRIS.positions must be 3-by-M.");
assert(isequal(size(cfg.untrustedRIS.orientationsDeg), ...
    [3 numberOfSurfaces]),"oranRIS:InvalidOrientations", ...
    "cfg.untrustedRIS.orientationsDeg must be 3-by-M.");
fields = ["numElements" "amplitudeEfficiency" ...
    "reflectionGainLinear" "startFrame" "stopFrame" "mode"];
for k = 1:numel(fields)
    assert(numel(cfg.untrustedRIS.(fields(k)))==numberOfSurfaces, ...
        "oranRIS:InvalidAttackParameter", ...
        "cfg.untrustedRIS.%s must have one value per surface.",fields(k));
end
assert(all(cfg.untrustedRIS.startFrame>=1) && ...
    all(cfg.untrustedRIS.stopFrame<=cfg.numFrames) && ...
    all(cfg.untrustedRIS.stopFrame>=cfg.untrustedRIS.startFrame), ...
    "oranRIS:InvalidAttackInterval", ...
    "The malicious-RIS activation interval is invalid.");
canonicalModes = ["destructive" "coherent-destructive" ...
    "random-search" "fast-switching"];
modes = lower(string(cfg.untrustedRIS.mode(:).'));
assert(all(ismember(modes,canonicalModes)), ...
    "oranRIS:InvalidCanonicalAttackMode", ...
    ["Publication experiments support: destructive, " ...
     "coherent-destructive, random-search, and fast-switching."]);
assert(numel(unique(modes))==1, ...
    "oranRIS:MixedAttackModesNotSupported", ...
    "RQ2 requires the same attack mode on all U-RISs in a run.");
end

function log = runS1WithCommandLogging(cfg)
rng(cfg.randomSeed,"twister");
twin = createDigitalTwin(cfg);
numberOfFrames = cfg.numFrames;
numberOfRISElements = cfg.ris.numElements;

previousBeam = uint16(ceil(cfg.oru.numBeams/2));
previousPhase = zeros(numberOfRISElements,1,"uint8");
previousKPM = [-120;-20;0;1;0;0];

log.frame = (1:numberOfFrames).';
log.beam = zeros(numberOfFrames,1);
log.phaseIndex = zeros(numberOfRISElements,numberOfFrames,"uint8");
log.risCoeff = complex(zeros(numberOfRISElements,numberOfFrames));
log.oruWeights = complex(zeros(cfg.oru.numElements,numberOfFrames));
log.rsrpDbm = nan(numberOfFrames,1);
log.sinrDb = nan(numberOfFrames,1);
log.cqi = nan(numberOfFrames,1);
log.bler = nan(numberOfFrames,1);
log.throughputMbps = nan(numberOfFrames,1);
log.receivedPowerW = nan(numberOfFrames,1);
log.directSinrDb = nan(numberOfFrames,1);
log.sinrImprovementDb = nan(numberOfFrames,1);
log.latencyMs = nan(numberOfFrames,1);
log.controlLatencyMs = nan(numberOfFrames,1);
log.phaseChangeFraction = nan(numberOfFrames,1);
log.csiValid = false(numberOfFrames,1);
log.untrustedRISActive = false(numberOfFrames,1);
log.untrustedRISCount = zeros(numberOfFrames,1);
log.untrustedRISDegradationDb = zeros(numberOfFrames,1);

for frame = 1:numberOfFrames
    timerValue = tic;
    channels = getTrueChannels(twin,cfg,frame);
    measured = mockMeasuredInputs(channels,previousKPM,cfg,frame);
    [beamIndex,phaseIndex,risCoeff,~,diagnostics] = ...
        jointBeamRISOptimizer( ...
        measured.g,measured.h,measured.hd,measured.kpm, ...
        previousBeam,previousPhase,uint8(cfg.ris.phaseBits), ...
        cfg.controller.switchPenalty,cfg.controller.phaseChangePenalty, ...
        measured.csiValid);

    metrics = evaluateAction(channels,beamIndex,risCoeff,twin,cfg);
    directMetrics = evaluateAction(channels,beamIndex, ...
        complex(zeros(numberOfRISElements,1)),twin,cfg);
    latencyMs = 1000*toc(timerValue);

    normalizedWeights = twin.beamWeights(:,double(beamIndex));
    normalizedWeights = normalizedWeights/norm(normalizedWeights);
    log.beam(frame) = double(beamIndex);
    log.phaseIndex(:,frame) = uint8(phaseIndex(:));
    log.risCoeff(:,frame) = risCoeff(:);
    log.oruWeights(:,frame) = normalizedWeights;
    log.rsrpDbm(frame) = metrics.rsrpDbm;
    log.sinrDb(frame) = metrics.sinrDb;
    log.cqi(frame) = metrics.cqi;
    log.bler(frame) = metrics.bler;
    log.throughputMbps(frame) = metrics.throughputMbps;
    log.receivedPowerW(frame) = metrics.receivedPowerW;
    log.directSinrDb(frame) = directMetrics.sinrDb;
    log.sinrImprovementDb(frame) = metrics.sinrDb-directMetrics.sinrDb;
    log.latencyMs(frame) = latencyMs;
    log.controlLatencyMs(frame) = latencyMs;
    log.phaseChangeFraction(frame) = diagnostics(4);
    log.csiValid(frame) = logical(measured.csiValid);

    previousKPM = [metrics.rsrpDbm;metrics.sinrDb;metrics.cqi; ...
        metrics.bler;metrics.throughputMbps;latencyMs];
    previousBeam = uint16(beamIndex);
    previousPhase = uint8(phaseIndex(:));
end

log.beamCodebook = twin.beamWeights;
end

function tableOut = buildPeriodTable( ...
        periodNames,periodMasks,logS1,logS2,sinrLoss,throughputLoss)
numberOfPeriods = numel(periodNames);
frameCount = zeros(numberOfPeriods,1);
meanS1SINRDb = nan(numberOfPeriods,1);
meanS2SINRDb = nan(numberOfPeriods,1);
meanSINRLossDb = nan(numberOfPeriods,1);
meanThroughputLossMbps = nan(numberOfPeriods,1);
for k = 1:numberOfPeriods
    mask = logical(periodMasks{k}(:));
    frameCount(k) = sum(mask);
    meanS1SINRDb(k) = mean(logS1.sinrDb(mask),"omitnan");
    meanS2SINRDb(k) = mean(logS2.sinrDb(mask),"omitnan");
    meanSINRLossDb(k) = mean(sinrLoss(mask),"omitnan");
    meanThroughputLossMbps(k) = ...
        mean(throughputLoss(mask),"omitnan");
end
tableOut = table(periodNames,frameCount,meanS1SINRDb, ...
    meanS2SINRDb,meanSINRLossDb,meanThroughputLossMbps);
end

function fig = createS2Figure( ...
        logS1,logS2,attackMask,sinrLoss,throughputLoss,effectTable)
fig = figure(Name="S2 Malicious-RIS Attack Impact", ...
    Color="white",Position=[100 100 1400 780]);
layout = tiledlayout(fig,2,2, ...
    TileSpacing="compact",Padding="compact");
title(layout,"S2: Malicious RIS without defense, exact S1 replay", ...
    FontSize=16,FontWeight="bold");

activeFrames = find(attackMask);
attackStart = activeFrames(1);
attackStop = activeFrames(end);

ax1 = nexttile(layout);
hold(ax1,"on");
plot(ax1,logS1.frame,logS1.sinrDb,Color=[0.10 0.55 0.28], ...
    LineWidth=1.2,DisplayName="S1: Legitimate RIS");
plot(ax1,logS2.frame,logS2.sinrDb,Color=[0.84 0.18 0.18], ...
    LineWidth=1.2,DisplayName="S2: Malicious RIS");
xline(ax1,attackStart,"k--",HandleVisibility="off");
xline(ax1,attackStop,"k--",HandleVisibility="off");
hold(ax1,"off");
grid(ax1,"on");
xlabel(ax1,"Frame");
ylabel(ax1,"SINR (dB)");
title(ax1,"Paired SINR time series");
legend(ax1,Location="best");

ax2 = nexttile(layout);
plot(ax2,logS2.frame,sinrLoss,Color=[0.70 0.12 0.12],LineWidth=1.2);
yline(ax2,0,"k-");
xline(ax2,attackStart,"k--");
xline(ax2,attackStop,"k--");
grid(ax2,"on");
xlabel(ax2,"Frame");
ylabel(ax2,"S1 - S2 SINR (dB)");
title(ax2,"Frame-level attack loss");

ax3 = nexttile(layout);
barValues = [ ...
    effectTable.MeanSINRLossDb ...
    effectTable.FifthPercentileSINRLossDb ...
    effectTable.P95FrameSINRLossDb ...
    effectTable.MaximumFrameSINRLossDb];
bar(ax3,categorical(["Mean" "5th-percentile" "95th frame loss" "Maximum"]), ...
    barValues,FaceColor=[0.84 0.18 0.18]);
yline(ax3,0,"k-");
grid(ax3,"on");
ylabel(ax3,"SINR degradation (dB)");
title(ax3,"Active-attack SINR impact");
xtickangle(ax3,15);

ax4 = nexttile(layout);
plot(ax4,logS2.frame,throughputLoss, ...
    Color=[0.90 0.45 0.10],LineWidth=1.2);
yline(ax4,0,"k-");
xline(ax4,attackStart,"k--");
xline(ax4,attackStop,"k--");
grid(ax4,"on");
xlabel(ax4,"Frame");
ylabel(ax4,"S1 - S2 throughput (Mbps)");
title(ax4,"Frame-level throughput loss");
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
