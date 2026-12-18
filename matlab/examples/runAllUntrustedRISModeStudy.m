function results = runAllUntrustedRISModeStudy(outputFolder)
%RUNALLUNTRUSTEDRISMODESTUDY Compare every supported hidden-RIS phase mode.
% The experiment runs one clean baseline and four otherwise identical paired
% scenarios. In each attacked scenario, both hidden RISs use the same mode so
% that the effect of that mode can be isolated.

arguments
    outputFolder (1,1) string = fullfile(pwd,"results", ...
        "untrusted_ris_mode_study")
end

% Repair paths copied from Markdown or LaTeX, where underscores may have
% been escaped as \_. MATLAB paths must contain ordinary underscores.
outputFolder = replace(strtrim(outputFolder),"\_","_");

if strlength(outputFolder)==0
    error("oranRIS:EmptyOutputFolder", ...
        "outputFolder must not be empty.");
end

if ~isfolder(outputFolder)
    [folderCreated,message] = mkdir(outputFolder);
    if ~folderCreated
        error("oranRIS:OutputFolderCreationFailed", ...
            "Could not create output folder: %s\n%s", ...
            outputFolder,message);
    end
end

if ~isfolder(outputFolder)
    error("oranRIS:OutputFolderUnavailable", ...
        "Output folder is unavailable: %s",outputFolder);
end

cfgCommon = defaultConfig;
cfgCommon.channel.backend = "analytic";
cfgCommon.numFrames = 500;
cfgCommon.randomSeed = 31;
cfgCommon.network.sendRISPackets = false;

% Identical trusted deployment in every scenario.
cfgCommon.position.oru = [0;0;12];
cfgCommon.position.ris = [20;8;6];
cfgCommon.position.ue = [38;4;1.5];

% Identical two-surface hidden-RIS deployment in every mode scenario.
cfgCommon.untrustedRIS.controllerKnowsGeometry = false;
cfgCommon.untrustedRIS.positions = [28 30;17 -15;10 9];
cfgCommon.untrustedRIS.orientationsDeg = [-120 70;25 -15;15 10];
cfgCommon.untrustedRIS.numElements = [400 400];
cfgCommon.untrustedRIS.amplitudeEfficiency = [0.80 0.75];
cfgCommon.untrustedRIS.reflectionGainLinear = [1.0 1.0];
% Hidden RISs are inactive during frames 1-150, active during frames
% 151-350, and inactive again during frames 351-500.
cfgCommon.untrustedRIS.startFrame = [151 151];
cfgCommon.untrustedRIS.stopFrame = [350 350];

numSurfaces = size(cfgCommon.untrustedRIS.positions,2);
assert(numSurfaces>0,"At least one hidden RIS must be configured.")
assert(isequal(size(cfgCommon.untrustedRIS.orientationsDeg), ...
    [3 numSurfaces]), ...
    "untrustedRIS.orientationsDeg must be a 3-by-N matrix.")

perSurfaceFields = ["numElements" "amplitudeEfficiency" ...
    "reflectionGainLinear" "startFrame" "stopFrame"];
for fieldName = perSurfaceFields
    assert(numel(cfgCommon.untrustedRIS.(fieldName))==numSurfaces, ...
        "untrustedRIS.%s must contain one value per hidden RIS.",fieldName)
end

scenarioNames = ["Clear" "Destructive" "Random" "Coherent" "Passive"];
modeNames = ["" "destructive" "random" "coherent" "passive"];
numScenarios = numel(scenarioNames);
logs = cell(numScenarios,1);
configs = cell(numScenarios,1);

% runDigitalTwin creates its standard validation plot. Hide those intermediate
% figures because this function creates common comparison figures below.
oldVisibility = get(groot,"defaultFigureVisible");
restoreVisibility = onCleanup(@() ...
    set(groot,"defaultFigureVisible",oldVisibility)); %#ok<NASGU>
set(groot,"defaultFigureVisible","off")

for scenarioIndex = 1:numScenarios
    cfgScenario = cfgCommon;
    cfgScenario.untrustedRIS.enabled = scenarioIndex>1;
    if scenarioIndex>1
        cfgScenario.untrustedRIS.mode = ...
            repmat(modeNames(scenarioIndex),1,numSurfaces);
    end

    % runClosedLoop resets this same seed internally, producing paired channel,
    % noise, motion, and CSI realizations across the five scenarios.
    configs{scenarioIndex} = cfgScenario;
    figuresBeforeRun = findall(groot,"Type","figure");
    logs{scenarioIndex} = runDigitalTwin(cfgScenario);
    figuresAfterRun = findall(groot,"Type","figure");
    intermediateFigures = setdiff(figuresAfterRun,figuresBeforeRun);
    if ~isempty(intermediateFigures)
        close(intermediateFigures)
    end
end

set(groot,"defaultFigureVisible",oldVisibility)

attackStartFrame = min(cfgCommon.untrustedRIS.startFrame);
attackStopFrame = max(cfgCommon.untrustedRIS.stopFrame);
evaluationFrames = attackStartFrame:attackStopFrame;

assert(~isempty(evaluationFrames), ...
    "The attack evaluation window is empty.")
assert(evaluationFrames(1)>=1 && ...
    evaluationFrames(end)<=cfgCommon.numFrames, ...
    "The attack evaluation window is outside the simulation.")

meanRSRPDbm = cellfun(@(x) mean( ...
    x.rsrpDbm(evaluationFrames),"omitnan"),logs);
meanSINRDb = cellfun(@(x) mean( ...
    x.sinrDb(evaluationFrames),"omitnan"),logs);
fifthPercentileSINRDb = cellfun(@(x) ...
    calculateFinitePercentile(x.sinrDb(evaluationFrames),5),logs);
meanCQI = cellfun(@(x) mean( ...
    x.cqi(evaluationFrames),"omitnan"),logs);
meanBLER = cellfun(@(x) mean( ...
    x.bler(evaluationFrames),"omitnan"),logs);
meanThroughputMbps = cellfun(@(x) mean( ...
    x.throughputMbps(evaluationFrames),"omitnan"),logs);

summaryTable = table(scenarioNames.',modeNames.',meanRSRPDbm,meanSINRDb, ...
    fifthPercentileSINRDb,meanCQI,meanBLER,meanThroughputMbps, ...
    VariableNames=["Scenario" "Mode" "MeanRSRPDbm" "MeanSINRDb" ...
    "FifthPercentileSINRDb" "MeanCQI" "MeanBLER" ...
    "MeanThroughputMbps"]);

% Positive values mean harmful degradation. Negative values mean improvement.
rsrpLossDb = meanRSRPDbm(1)-meanRSRPDbm;
meanSINRLossDb = meanSINRDb(1)-meanSINRDb;
fifthPercentileSINRLossDb = ...
    fifthPercentileSINRDb(1)-fifthPercentileSINRDb;
cqiLoss = meanCQI(1)-meanCQI;
blerIncrease = meanBLER-meanBLER(1);
throughputLossMbps = meanThroughputMbps(1)-meanThroughputMbps;

physicalSINRDegradationDb = zeros(numScenarios,1);
for scenarioIndex = 2:numScenarios
    physicalSINRDegradationDb(scenarioIndex) = mean( ...
        logs{scenarioIndex}.untrustedRISDegradationDb(evaluationFrames), ...
        "omitnan");
end

effectTable = table(scenarioNames.',rsrpLossDb,meanSINRLossDb, ...
    fifthPercentileSINRLossDb,cqiLoss,blerIncrease,throughputLossMbps, ...
    physicalSINRDegradationDb, ...
    VariableNames=["Scenario" "RSRPLossDb" "MeanSINRLossDb" ...
    "FifthPercentileSINRLossDb" "CQILoss" "BLERIncrease" ...
    "ThroughputLossMbps" "PhysicalSINRDegradationDb"]);

scenarioColors = [ ...
    0.45 0.45 0.45; ... % clear: gray
    0.84 0.18 0.18; ... % destructive: red
    0.93 0.55 0.13; ... % random: orange
    0.18 0.64 0.35; ... % coherent: green
    0.20 0.45 0.88];    % passive: blue

metricValues = {meanRSRPDbm;meanSINRDb;fifthPercentileSINRDb; ...
    meanCQI;meanBLER;meanThroughputMbps};
metricNames = ["Mean RSRP (dBm)" "Mean SINR (dB)" ...
    "5th-percentile SINR (dB)" "Mean CQI" "Mean BLER" ...
    "Mean throughput (Mbps)"];

performanceFigure = figure(Name="Untrusted-RIS Mode Performance", ...
    Color="white",Visible="on",Position=[100 100 1450 760]);
performanceLayout = tiledlayout(performanceFigure,2,3, ...
    TileSpacing="compact",Padding="compact");
title(performanceLayout,sprintf( ...
    "Performance during attack window: frames %d-%d", ...
    attackStartFrame,attackStopFrame), ...
    FontSize=16,FontWeight="bold")

labels = categorical(scenarioNames);
labels = reordercats(labels,scenarioNames);
for metricIndex = 1:numel(metricValues)
    axesHandle = nexttile(performanceLayout);
    barHandle = bar(axesHandle,labels,metricValues{metricIndex}, ...
        FaceColor="flat",EdgeColor=[0.25 0.25 0.25]);
    barHandle.CData = scenarioColors;
    grid(axesHandle,"on")
    ylabel(axesHandle,metricNames(metricIndex))
    title(axesHandle,metricNames(metricIndex),FontWeight="bold")
    xtickangle(axesHandle,18)
    toolbarHandle = axtoolbar(axesHandle);
    toolbarHandle.Visible = "off";
end

effectValues = {rsrpLossDb;meanSINRLossDb; ...
    fifthPercentileSINRLossDb;cqiLoss;blerIncrease;throughputLossMbps};
effectNames = ["RSRP loss (dB)" "Mean SINR loss (dB)" ...
    "5th-percentile SINR loss (dB)" "CQI loss" "BLER increase" ...
    "Throughput loss (Mbps)"];
effectLabels = categorical(scenarioNames(2:end));
effectLabels = reordercats(effectLabels,scenarioNames(2:end));

effectFigure = figure(Name="Untrusted-RIS Mode Effects", ...
    Color="white",Visible="on",Position=[120 120 1450 760]);
effectLayout = tiledlayout(effectFigure,2,3, ...
    TileSpacing="compact",Padding="compact");
title(effectLayout,sprintf( ...
    "Effect relative to paired clean baseline: frames %d-%d", ...
    attackStartFrame,attackStopFrame), ...
    FontSize=16,FontWeight="bold")

for metricIndex = 1:numel(effectValues)
    axesHandle = nexttile(effectLayout);
    barHandle = bar(axesHandle,effectLabels,effectValues{metricIndex}(2:end), ...
        FaceColor="flat",EdgeColor=[0.25 0.25 0.25]);
    barHandle.CData = scenarioColors(2:end,:);
    yline(axesHandle,0,"k-")
    grid(axesHandle,"on")
    ylabel(axesHandle,effectNames(metricIndex))
    title(axesHandle,effectNames(metricIndex),FontWeight="bold")
    xtickangle(axesHandle,18)
    toolbarHandle = axtoolbar(axesHandle);
    toolbarHandle.Visible = "off";
end

exportgraphics(performanceFigure,fullfile(outputFolder, ...
    "all_untrusted_ris_modes_performance.png"),Resolution=300)
exportgraphics(performanceFigure,fullfile(outputFolder, ...
    "all_untrusted_ris_modes_performance.pdf"),ContentType="vector")
savefig(performanceFigure,fullfile(outputFolder, ...
    "all_untrusted_ris_modes_performance.fig"))

exportgraphics(effectFigure,fullfile(outputFolder, ...
    "all_untrusted_ris_modes_effects.png"),Resolution=300)
exportgraphics(effectFigure,fullfile(outputFolder, ...
    "all_untrusted_ris_modes_effects.pdf"),ContentType="vector")
savefig(effectFigure,fullfile(outputFolder, ...
    "all_untrusted_ris_modes_effects.fig"))

results = struct;
results.summaryTable = summaryTable;
results.effectTable = effectTable;
results.scenarioNames = scenarioNames;
results.modeNames = modeNames;
results.configs = configs;
results.logs = logs;
results.outputFolder = outputFolder;
results.studyType = "Adaptive closed-loop comparison";
results.attackStartFrame = attackStartFrame;
results.attackStopFrame = attackStopFrame;
results.evaluationFrames = evaluationFrames;

results.files = struct( ...
    "performancePNG",fullfile(outputFolder, ...
        "all_untrusted_ris_modes_performance.png"), ...
    "performancePDF",fullfile(outputFolder, ...
        "all_untrusted_ris_modes_performance.pdf"), ...
    "performanceFIG",fullfile(outputFolder, ...
        "all_untrusted_ris_modes_performance.fig"), ...
    "effectsPNG",fullfile(outputFolder, ...
        "all_untrusted_ris_modes_effects.png"), ...
    "effectsPDF",fullfile(outputFolder, ...
        "all_untrusted_ris_modes_effects.pdf"), ...
    "effectsFIG",fullfile(outputFolder, ...
        "all_untrusted_ris_modes_effects.fig"), ...
    "summaryCSV",fullfile(outputFolder, ...
        "all_untrusted_ris_mode_summary.csv"), ...
    "effectsCSV",fullfile(outputFolder, ...
        "all_untrusted_ris_mode_effects.csv"), ...
    "resultsMAT",fullfile(outputFolder, ...
        "all_untrusted_ris_mode_results.mat"));

save(fullfile(outputFolder,"all_untrusted_ris_mode_results.mat"), ...
    "results")
writetable(summaryTable,fullfile(outputFolder, ...
    "all_untrusted_ris_mode_summary.csv"))
writetable(effectTable,fullfile(outputFolder, ...
    "all_untrusted_ris_mode_effects.csv"))

disp(summaryTable)
disp(effectTable)
fprintf("Results saved in:\n%s\n",outputFolder)
end

function percentileValue = calculateFinitePercentile(values,percentile)
values = values(isfinite(values));
if isempty(values)
    percentileValue = NaN;
else
    percentileValue = prctile(values,percentile);
end
end
