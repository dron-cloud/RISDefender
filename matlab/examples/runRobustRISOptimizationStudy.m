function results = runRobustRISOptimizationStudy(outputFolder,cfgCommon)
%RUNROBUSTRISOPTIMIZATIONSTUDY Run the complete S0-S8 RIS study.
%
% S0: no RIS
% S1: legitimate RIS, no malicious RIS
% S2: malicious RIS, no defense, exact S1 command replay
% S3: attacked channel with codebook adaptation
% S4: attacked channel with point-null optimization
% S5: attacked channel with robust sector-null optimization
% S6: direct GPT-OSS supervisory defense
% S7: proposed low-complexity robust joint optimization
% S8: oracle upper bound
%
% Required external scenario runners:
%   runReplayControlScenario
%   runPointNullDefenseScenario
%   runRobustSectorNullScenario
%   runRobustJointDefenseScenario
%   runOracleJointDefenseScenario

arguments
    outputFolder (1,1) string = fullfile( ...
        pwd,"results","robust_ris_optimization_study")
    cfgCommon (1,1) struct = struct()
end

if isempty(fieldnames(cfgCommon))
    cfgCommon = defaultStudyConfig();
else
    cfgCommon = validateStudyConfig(cfgCommon);
end

requiredFunctions = [ ...
    "runDigitalTwin"
    "runReplayControlScenario"
    "runPointNullDefenseScenario"
    "runRobustSectorNullScenario"
    "runLLMDefenseScenario"
    "runLowComplexityJointDefenseScenario"
    "runOracleJointDefenseScenario"];

for functionIndex = 1:numel(requiredFunctions)
    assert(~isempty(which(requiredFunctions(functionIndex))), ...
        "oranRIS:MissingStudyFunction", ...
        "Required function is missing: %s", ...
        requiredFunctions(functionIndex));
end

dataFolder = fullfile(outputFolder,"data");
tableFolder = fullfile(outputFolder,"tables");
figureFolder = fullfile(outputFolder,"figures");
folderList = [outputFolder dataFolder tableFolder figureFolder];

for folderIndex = 1:numel(folderList)
    if ~isfolder(folderList(folderIndex))
        mkdir(folderList(folderIndex));
    end
end

scenarioNames = [ ...
    "S0: No RIS"
    "S1: Legitimate RIS"
    "S2: Malicious RIS, no defense"
    "S3: Codebook adaptation"
    "S4: Point-null optimization"
    "S5: Robust sector-null optimization"
    "S6: Direct LLM defense"
    "S7: Proposed LC joint defense"
    "S8: Oracle upper bound"];

oldVisibility = get(groot,"defaultFigureVisible");
restoreVisibility = onCleanup(@()set( ...
    groot,"defaultFigureVisible",oldVisibility)); %#ok<NASGU>
set(groot,"defaultFigureVisible","off");

fprintf("Running S0: no RIS...\n");
cfgS0 = cfgCommon;
cfgS0.ris.amplitudeEfficiency = 0;
cfgS0.untrustedRIS.enabled = false;
logS0 = normalizeLog(runDigitalTwin(cfgS0));

fprintf("Running S1: legitimate RIS...\n");
cfgS1 = cfgCommon;
cfgS1.untrustedRIS.enabled = false;
logS1 = normalizeLog(runDigitalTwin(cfgS1));
validateCommandLog(logS1,cfgS1,"S1");

fprintf("Running S2: malicious RIS without defense...\n");
cfgS2 = attackedConfig(cfgS1);
logS2 = normalizeLog(runReplayControlScenario( ...
    cfgS2,uint16(logS1.beam(:)),logS1.phaseIndex));

assert(isequal(uint16(logS2.beam(:)),uint16(logS1.beam(:))), ...
    "oranRIS:ReplayBeamMismatch", ...
    "S2 did not replay the S1 beam sequence.");
assert(isequal(uint8(logS2.phaseIndex),uint8(logS1.phaseIndex)), ...
    "oranRIS:ReplayPhaseMismatch", ...
    "S2 did not replay the S1 RIS-phase sequence.");

fprintf("Running S3: codebook adaptation...\n");
cfgS3 = cfgS2;
logS3 = normalizeLog(runDigitalTwin(cfgS3));

fprintf("Running S4: point-null optimization...\n");
cfgS4 = cfgS2;
logS4 = normalizeLog(runPointNullDefenseScenario(cfgS4));

fprintf("Running S5: robust sector-null optimization...\n");
cfgS5 = cfgS2;
logS5 = normalizeLog(runRobustSectorNullScenario(cfgS5));

fprintf("Running S6: direct GPT-OSS defense...\n");
cfgS6 = configureLLMScenario(cfgS2);
logS6 = normalizeLog(runLLMDefenseScenario(cfgS6));

fprintf("Running S7: proposed low-complexity joint defense...\n");
cfgS7 = cfgS2;
logS7 = normalizeLog(runLowComplexityJointDefenseScenario(cfgS7));

fprintf("Running S8: oracle upper bound...\n");
cfgS8 = cfgS2;
logS8 = normalizeLog(runOracleJointDefenseScenario(cfgS8));

logs = {logS0;logS1;logS2;logS3;logS4;logS5;logS6;logS7;logS8};
configs = {cfgS0;cfgS1;cfgS2;cfgS3;cfgS4;cfgS5;cfgS6;cfgS7;cfgS8};

for scenarioIndex = 1:numel(logs)
    validateScenarioLog(logs{scenarioIndex},cfgCommon, ...
        scenarioNames(scenarioIndex));
end

attackMask = logical(logS2.untrustedRISActive(:));
assert(any(attackMask),"oranRIS:NoActiveAttack", ...
    "No malicious-RIS active frames were recorded in S2.");

summaryTable = buildSummaryTable(logs,scenarioNames);
effectTable = buildEffectTable(logS1,logS2,attackMask);
defenseTable = buildDefenseTable( ...
    logs,scenarioNames,attackMask, ...
    effectTable.AttackMeanSINRLossDb);

disp(summaryTable)
disp(effectTable)
disp(defenseTable)

writetable(summaryTable,fullfile( ...
    tableFolder,"scenario_summary.csv"));
writetable(effectTable,fullfile( ...
    tableFolder,"physical_effects.csv"));
writetable(defenseTable,fullfile( ...
    tableFolder,"defense_effectiveness.csv"));

save(fullfile(dataFolder,"scenario_logs.mat"), ...
    "logs","scenarioNames","-v7.3");
save(fullfile(dataFolder,"scenario_configs.mat"), ...
    "configs","cfgCommon","-v7.3");

set(groot,"defaultFigureVisible",oldVisibility);

scenarioColors = [ ...
    0.35 0.35 0.35
    0.18 0.64 0.35
    0.84 0.18 0.18
    0.93 0.55 0.13
    0.55 0.32 0.75
    0.10 0.65 0.72
    0.85 0.30 0.65
    0.12 0.38 0.85
    0.05 0.05 0.05];

performanceFigure = plotPerformanceSummary( ...
    summaryTable,scenarioColors);
saveFigureSet(performanceFigure,figureFolder, ...
    "scenario_performance");

timeSeriesFigure = plotSINRTimeSeries( ...
    logs,scenarioNames,scenarioColors,attackMask);
saveFigureSet(timeSeriesFigure,figureFolder, ...
    "paired_sinr_time_series");

cdfFigure = plotSINRCDF(logs,scenarioNames,scenarioColors);
saveFigureSet(cdfFigure,figureFolder,"sinr_cdf");

recoveryFigure = plotDefenseRecovery( ...
    defenseTable,scenarioColors(4:9,:));
saveFigureSet(recoveryFigure,figureFolder, ...
    "attack_and_recovery");

results = struct;
results.summaryTable = summaryTable;
results.effectTable = effectTable;
results.defenseTable = defenseTable;
results.scenarioNames = scenarioNames;
results.logs = logs;
results.configs = configs;
results.attackMask = attackMask;
results.outputFolder = outputFolder;
results.dataFolder = dataFolder;
results.tableFolder = tableFolder;
results.figureFolder = figureFolder;
results.figures = struct( ...
    "performance",performanceFigure, ...
    "sinrTimeSeries",timeSeriesFigure, ...
    "sinrCDF",cdfFigure, ...
    "defenseRecovery",recoveryFigure);

save(fullfile(dataFolder,"study_results.mat"), ...
    "results","-v7.3");

fprintf("Results saved in:\n%s\n",outputFolder);
end

function cfg = defaultStudyConfig
cfg = defaultConfig;
cfg.channel.backend = "analytic";
cfg.numFrames = 500;
cfg.randomSeed = 31;
cfg.network.sendRISPackets = false;
cfg.network.sendCSIPackets = false;
cfg.position.oru = [0;0;12];
cfg.position.ris = [20;8;6];
cfg.position.ue = [38;4;1.5];
cfg.position.activeUEIndex = 1;
cfg.untrustedRIS.controllerKnowsGeometry = false;
cfg.untrustedRIS.positions = [28 30;17 -15;10 9];
cfg.untrustedRIS.orientationsDeg = [ ...
    -120 70;25 -15;15 10];
cfg.untrustedRIS.numElements = [400 400];
cfg.untrustedRIS.amplitudeEfficiency = [0.80 0.75];
cfg.untrustedRIS.reflectionGainLinear = [1.0 1.0];
cfg.untrustedRIS.startFrame = [151 151];
cfg.untrustedRIS.stopFrame = [350 350];
cfg.untrustedRIS.mode = ["destructive" "destructive"];
cfg = validateStudyConfig(cfg);
end

function cfg = configureLLMScenario(cfg)
%CONFIGURELLMSCENARIO Configure S6 without exposing hidden simulator truth.
% The study must supply explicit localization estimates. If none are present,
% create one deterministic simulated localization measurement ONCE here.
% This represents the output of an external localization subsystem and is
% then treated as authoritative by both GPT-OSS and the RF translator.

if ~isfield(cfg,"localization")
    error("oranRIS:MissingLocalizationConfig", ...
        "defaultConfig must define cfg.localization.");
end

if ~cfg.localization.enabled || ...
        isempty(cfg.localization.maliciousRISPositionEstimateM)
    rng(double(cfg.randomSeed)+1709,"twister");
    truePositions = double(cfg.untrustedRIS.positions);
    positionError = [ ...
        1.0*randn(1,size(truePositions,2)); ...
        1.0*randn(1,size(truePositions,2)); ...
        0.5*randn(1,size(truePositions,2))];
    cfg.localization.enabled = true;
    cfg.localization.maliciousRISPositionEstimateM = ...
        truePositions+positionError;
    cfg.localization.positionCovarianceM2 = repmat( ...
        diag([1.0 1.0 0.25]),1,1,size(truePositions,2));
    cfg.localization.confidence = ...
        0.90*ones(1,size(truePositions,2));
    cfg.localization.timestampUtc = ...
        string(datetime("now","TimeZone","UTC"));
end

cfg.localization.allowDigitalTwinOracle = false;
cfg.untrustedRIS.controllerKnowsGeometry = false;

cfg.llm.enabled = true;
cfg.llm.transport = "sidecar";
cfg.llm.sidecarBase = "http://127.0.0.1:39110";
cfg.llm.sidecarTimeoutSeconds = 2;
cfg.llm.decisionPeriodFrames = 200;
cfg.llm.minimumConfidence = 0.60;
cfg.llm.enforceWallClockPeriod = true;
cfg.llm.fallbackOnAPIError = true;
cfg.llm.rejectConstraintViolations = true;
cfg.llm.rejectBelowMinimumSINR = true;
cfg.llm.holdLastSafeCommand = true;
cfg.controlPeriodSeconds = 0.1;
end

function cfg = validateStudyConfig(cfg)
requiredTopLevel = [ ...
    "numFrames" "randomSeed" "ris" "oru" ...
    "untrustedRIS" "network"];
for fieldIndex = 1:numel(requiredTopLevel)
    assert(isfield(cfg,requiredTopLevel(fieldIndex)), ...
        "oranRIS:InvalidStudyConfig", ...
        "Configuration is missing cfg.%s.", ...
        requiredTopLevel(fieldIndex));
end
numberOfSurfaces = size(cfg.untrustedRIS.positions,2);
assert(numberOfSurfaces>=1,"oranRIS:NoMaliciousRIS", ...
    "At least one malicious RIS is required.");
assert(size(cfg.untrustedRIS.positions,1)==3, ...
    "oranRIS:InvalidMaliciousPositions", ...
    "cfg.untrustedRIS.positions must be 3-by-M.");
assert(isequal(size(cfg.untrustedRIS.orientationsDeg), ...
    [3 numberOfSurfaces]), ...
    "oranRIS:InvalidMaliciousOrientations", ...
    "cfg.untrustedRIS.orientationsDeg must be 3-by-M.");
vectorFields = [ ...
    "numElements" "amplitudeEfficiency" ...
    "reflectionGainLinear" "startFrame" "stopFrame"];
for fieldIndex = 1:numel(vectorFields)
    fieldName = vectorFields(fieldIndex);
    assert(isfield(cfg.untrustedRIS,fieldName), ...
        "oranRIS:InvalidStudyConfig", ...
        "Configuration is missing cfg.untrustedRIS.%s.",fieldName);
    assert(numel(cfg.untrustedRIS.(fieldName))==numberOfSurfaces, ...
        "oranRIS:InvalidMaliciousParameterSize", ...
        "cfg.untrustedRIS.%s must contain one value per surface.", ...
        fieldName);
end
assert(all(cfg.untrustedRIS.startFrame>=1) && ...
    all(cfg.untrustedRIS.stopFrame<=cfg.numFrames) && ...
    all(cfg.untrustedRIS.stopFrame>=cfg.untrustedRIS.startFrame), ...
    "oranRIS:InvalidAttackInterval", ...
    "Invalid malicious-RIS activation interval.");
end

function cfg = attackedConfig(cfg)
cfg.untrustedRIS.enabled = true;
numberOfSurfaces = size(cfg.untrustedRIS.positions,2);
cfg.untrustedRIS.mode = repmat( ...
    "destructive",1,numberOfSurfaces);
end

function log = normalizeLog(log)
if ~isfield(log,"latencyMs") && isfield(log,"controlLatencyMs")
    log.latencyMs = log.controlLatencyMs;
end
if ~isfield(log,"directSinrDb") && isfield(log,"directSINRDb")
    log.directSinrDb = log.directSINRDb;
end
if ~isfield(log,"sinrImprovementDb") && ...
        isfield(log,"legitimateRISGainDb")
    log.sinrImprovementDb = log.legitimateRISGainDb;
end
end

function validateCommandLog(log,cfg,label)
requiredFields = ["beam" "phaseIndex" "risCoeff" "oruWeights"];
for fieldIndex = 1:numel(requiredFields)
    assert(isfield(log,requiredFields(fieldIndex)), ...
        "oranRIS:MissingCommandLog", ...
        "%s is missing log.%s.",label,requiredFields(fieldIndex));
end
assert(isequal(size(log.phaseIndex), ...
    [cfg.ris.numElements cfg.numFrames]), ...
    "oranRIS:InvalidPhaseLog", ...
    "%s phaseIndex must be N_L-by-numFrames.",label);
assert(isequal(size(log.oruWeights), ...
    [cfg.oru.numElements cfg.numFrames]), ...
    "oranRIS:InvalidWeightLog", ...
    "%s oruWeights must be N_O-by-numFrames.",label);
end

function validateScenarioLog(log,cfg,label)
requiredFields = [ ...
    "rsrpDbm" "sinrDb" "cqi" "bler" ...
    "throughputMbps" "latencyMs"];
for fieldIndex = 1:numel(requiredFields)
    fieldName = requiredFields(fieldIndex);
    assert(isfield(log,fieldName), ...
        "oranRIS:MissingScenarioField", ...
        "%s is missing log.%s.",label,fieldName);
    assert(numel(log.(fieldName))==cfg.numFrames, ...
        "oranRIS:InvalidScenarioLength", ...
        "%s log.%s has an incorrect frame count.",label,fieldName);
end
end

function summaryTable = buildSummaryTable(logs,scenarioNames)
numberOfScenarios = numel(logs);
meanRSRPDbm = nan(numberOfScenarios,1);
meanSINRDb = nan(numberOfScenarios,1);
medianSINRDb = nan(numberOfScenarios,1);
fifthPercentileSINRDb = nan(numberOfScenarios,1);
meanCQI = nan(numberOfScenarios,1);
meanBLER = nan(numberOfScenarios,1);
meanThroughputMbps = nan(numberOfScenarios,1);
fifthPercentileThroughputMbps = nan(numberOfScenarios,1);
p95LatencyMs = nan(numberOfScenarios,1);
for scenarioIndex = 1:numberOfScenarios
    log = logs{scenarioIndex};
    meanRSRPDbm(scenarioIndex) = mean(log.rsrpDbm,"omitnan");
    meanSINRDb(scenarioIndex) = mean(log.sinrDb,"omitnan");
    medianSINRDb(scenarioIndex) = median(log.sinrDb,"omitnan");
    fifthPercentileSINRDb(scenarioIndex) = ...
        finitePercentile(log.sinrDb,5);
    meanCQI(scenarioIndex) = mean(log.cqi,"omitnan");
    meanBLER(scenarioIndex) = mean(log.bler,"omitnan");
    meanThroughputMbps(scenarioIndex) = ...
        mean(log.throughputMbps,"omitnan");
    fifthPercentileThroughputMbps(scenarioIndex) = ...
        finitePercentile(log.throughputMbps,5);
    p95LatencyMs(scenarioIndex) = ...
        finitePercentile(log.latencyMs,95);
end
summaryTable = table( ...
    scenarioNames,meanRSRPDbm,meanSINRDb,medianSINRDb, ...
    fifthPercentileSINRDb,meanCQI,meanBLER, ...
    meanThroughputMbps,fifthPercentileThroughputMbps, ...
    p95LatencyMs);
end

function effectTable = buildEffectTable(logS1,logS2,attackMask)
assert(isfield(logS1,"sinrImprovementDb"), ...
    "oranRIS:MissingRISGain", ...
    "S1 does not contain sinrImprovementDb.");
assert(isfield(logS2,"untrustedRISDegradationDb"), ...
    "oranRIS:MissingPhysicalDegradation", ...
    "S2 does not contain untrustedRISDegradationDb.");
legitimateRISGainDb = mean( ...
    logS1.sinrImprovementDb,"omitnan");
fifthPercentileLegitimateRISGainDb = ...
    finitePercentile(logS1.sinrImprovementDb,5);
pairedSINRLossDb = ...
    logS1.sinrDb(attackMask)-logS2.sinrDb(attackMask);
attackMeanSINRLossDb = mean(pairedSINRLossDb,"omitnan");
attackMedianSINRLossDb = median(pairedSINRLossDb,"omitnan");
attackFifthPercentileSINRLossDb = ...
    finitePercentile(logS1.sinrDb(attackMask),5)- ...
    finitePercentile(logS2.sinrDb(attackMask),5);
attackThroughputLossMbps = mean( ...
    logS1.throughputMbps(attackMask)- ...
    logS2.throughputMbps(attackMask),"omitnan");
attackBLERIncrease = mean( ...
    logS2.bler(attackMask)-logS1.bler(attackMask),"omitnan");
physicalSINRDegradationDb = mean( ...
    logS2.untrustedRISDegradationDb(attackMask),"omitnan");
effectTable = table( ...
    legitimateRISGainDb, ...
    fifthPercentileLegitimateRISGainDb, ...
    attackMeanSINRLossDb,attackMedianSINRLossDb, ...
    attackFifthPercentileSINRLossDb, ...
    attackThroughputLossMbps,attackBLERIncrease, ...
    physicalSINRDegradationDb);
end

function defenseTable = buildDefenseTable( ...
        logs,scenarioNames,attackMask,attackLossDb)
indices = (4:9).';
numberOfMethods = numel(indices);
sinrRecoveryDb = nan(numberOfMethods,1);
residualSINRLossDb = nan(numberOfMethods,1);
throughputRecoveryMbps = nan(numberOfMethods,1);
for methodIndex = 1:numberOfMethods
    log = logs{indices(methodIndex)};
    sinrRecoveryDb(methodIndex) = mean( ...
        log.sinrDb(attackMask)-logs{3}.sinrDb(attackMask), ...
        "omitnan");
    residualSINRLossDb(methodIndex) = mean( ...
        logs{2}.sinrDb(attackMask)-log.sinrDb(attackMask), ...
        "omitnan");
    throughputRecoveryMbps(methodIndex) = mean( ...
        log.throughputMbps(attackMask)- ...
        logs{3}.throughputMbps(attackMask),"omitnan");
end
minimumReportableAttackDb = 0.05;
if attackLossDb>minimumReportableAttackDb
    mitigationPercent = 100*sinrRecoveryDb/attackLossDb;
else
    mitigationPercent = nan(numberOfMethods,1);
    warning("oranRIS:SmallAttackLoss", ...
        ["Mean active-frame attack loss is only %.4f dB. " ...
         "Mitigation percentages are not reliable."],attackLossDb);
end
defenseTable = table( ...
    scenarioNames(indices),sinrRecoveryDb,residualSINRLossDb, ...
    mitigationPercent,throughputRecoveryMbps, ...
    VariableNames=[ ...
        "Scenario" "SINRRecoveryDb" "ResidualSINRLossDb" ...
        "MitigationPercent" "ThroughputRecoveryMbps"]);
end

function value = finitePercentile(x,percentile)
x = double(x(:));
x = x(isfinite(x));
if isempty(x)
    value = NaN;
else
    value = prctile(x,percentile);
end
end

function fig = plotPerformanceSummary(summaryTable,colors)
fig = figure(Name="Robust RIS Optimization Study", ...
    Color="white",Position=[100 100 1500 780]);
layout = tiledlayout(fig,2,3, ...
    TileSpacing="compact",Padding="compact");
title(layout,"Performance across RIS and defense scenarios", ...
    FontSize=16,FontWeight="bold");
values = { ...
    summaryTable.meanRSRPDbm
    summaryTable.meanSINRDb
    summaryTable.fifthPercentileSINRDb
    summaryTable.meanCQI
    summaryTable.meanBLER
    summaryTable.meanThroughputMbps};
names = [ ...
    "Mean RSRP (dBm)"
    "Mean SINR (dB)"
    "5th-percentile SINR (dB)"
    "Mean CQI"
    "Mean BLER"
    "Mean throughput (Mbps)"];
labels = categorical("S"+(0:8),"S"+(0:8),Ordinal=true);
for metricIndex = 1:numel(values)
    ax = nexttile(layout);
    b = bar(ax,labels,values{metricIndex}, ...
        FaceColor="flat",EdgeColor=[0.25 0.25 0.25], ...
        LineWidth=0.7);
    b.CData = colors;
    formatAxes(ax);
    ylabel(ax,names(metricIndex));
    title(ax,names(metricIndex),FontWeight="bold");
end
end

function fig = plotSINRTimeSeries( ...
        logs,scenarioNames,colors,attackMask)
fig = figure(Name="Paired SINR Time Series", ...
    Color="white",Position=[120 120 1300 650]);
ax = axes(fig);
hold(ax,"on");
indices = [2 3 5 6 7 8 9];
for index = indices
    plot(ax,logs{index}.frame,logs{index}.sinrDb, ...
        Color=colors(index,:),LineWidth=1.25, ...
        DisplayName=scenarioNames(index));
end
activeFrames = find(attackMask);
if ~isempty(activeFrames)
    left = activeFrames(1);
    right = activeFrames(end);
    limits = ylim(ax);
    patch(ax,[left right right left], ...
        [limits(1) limits(1) limits(2) limits(2)], ...
        [0.84 0.18 0.18],FaceAlpha=0.08, ...
        EdgeColor="none",HandleVisibility="off");
    uistack(findobj(ax,"Type","line"),"top");
end
formatAxes(ax);
xlabel(ax,"Frame");
ylabel(ax,"SINR (dB)");
title(ax,"SINR during malicious-RIS activity",FontWeight="bold");
legend(ax,Location="best");
hold(ax,"off");
end

function fig = plotSINRCDF(logs,scenarioNames,colors)
fig = figure(Name="SINR Empirical CDF", ...
    Color="white",Position=[140 140 1100 650]);
ax = axes(fig);
hold(ax,"on");
for scenarioIndex = 2:9
    x = logs{scenarioIndex}.sinrDb(:);
    x = x(isfinite(x));
    [f,cdfX] = ecdf(x);
    lineStyle = "-";
    if scenarioIndex==9
        lineStyle = "--";
    end
    plot(ax,cdfX,f,Color=colors(scenarioIndex,:), ...
        LineStyle=lineStyle,LineWidth=1.7, ...
        DisplayName=scenarioNames(scenarioIndex));
end
formatAxes(ax);
xlabel(ax,"SINR (dB)");
ylabel(ax,"Empirical CDF");
title(ax,"SINR distribution",FontWeight="bold");
legend(ax,Location="eastoutside");
hold(ax,"off");
end

function fig = plotDefenseRecovery(defenseTable,colors)
fig = figure(Name="Attack and Defense Recovery", ...
    Color="white",Position=[160 160 1200 620]);
layout = tiledlayout(fig,1,2, ...
    TileSpacing="compact",Padding="compact");
labels = categorical("S"+(3:8),"S"+(3:8),Ordinal=true);
ax1 = nexttile(layout);
b1 = bar(ax1,labels,defenseTable.SINRRecoveryDb, ...
    FaceColor="flat",EdgeColor=[0.25 0.25 0.25]);
b1.CData = colors;
yline(ax1,0,"k-");
formatAxes(ax1);
ylabel(ax1,"SINR recovery (dB)");
title(ax1,"Recovery relative to S2",FontWeight="bold");
ax2 = nexttile(layout);
b2 = bar(ax2,labels,defenseTable.ResidualSINRLossDb, ...
    FaceColor="flat",EdgeColor=[0.25 0.25 0.25]);
b2.CData = colors;
yline(ax2,0,"k-");
formatAxes(ax2);
ylabel(ax2,"Residual SINR loss (dB)");
title(ax2,"Residual loss relative to S1",FontWeight="bold");
end

function formatAxes(ax)
grid(ax,"on");
ax.GridAlpha = 0.18;
ax.FontSize = 11;
try
    ax.Toolbar.Visible = "off";
catch
end
end

function saveFigureSet(fig,folder,baseName)
exportgraphics(fig,fullfile(folder,baseName+".png"), ...
    Resolution=300);
exportgraphics(fig,fullfile(folder,baseName+".pdf"), ...
    ContentType="vector");
savefig(fig,fullfile(folder,baseName+".fig"));
end
