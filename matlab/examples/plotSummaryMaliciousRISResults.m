function results = plotSummaryMaliciousRISResults( ...
    outputFolder,logClean,logAttack,cfgClean,cfgAttack)
%PLOTSUMMARYMALICIOUSRISRESULTS Plot clean-versus-attacked KPI summaries.
%
% This function intentionally requires the actual paired experiment logs and
% configurations. It does not contain embedded or illustrative KPI values.
%
% Example:
%   results = plotSummaryMaliciousRISResults(outputFolder, ...
%       logExperiment1,logExperiment2,cfgExperiment1,cfgExperiment2);

if nargin<1 || strlength(string(outputFolder))==0
    outputFolder = fullfile(pwd,"results", ...
        "malicious_ris_summary");
end

if nargin<5
    error("oranRIS:MissingPairedExperimentData", ...
        "Provide outputFolder, logClean, logAttack, cfgClean, and " + ...
        "cfgAttack. Embedded summary values are no longer used.");
end

outputFolder = string(outputFolder);

if ~isfolder(outputFolder)
    mkdir(outputFolder);
end

validatePairedConfigurations(cfgClean,cfgAttack);
validateKPMLog(logClean,"logClean");
validateKPMLog(logAttack,"logAttack");

numFrames = min( ...
    numel(logClean.sinrDb), ...
    numel(logAttack.sinrDb));

if numFrames<1
    error("oranRIS:EmptyPairedLogs", ...
        "The paired logs contain no common frames.");
end

frames = (1:numFrames).';

scenarioNames = [
    "No malicious RIS"
    "Malicious RIS"
];

meanRSRPDbm = [
    mean(logClean.rsrpDbm(frames),"omitnan")
    mean(logAttack.rsrpDbm(frames),"omitnan")
];

meanSINRDb = [
    mean(logClean.sinrDb(frames),"omitnan")
    mean(logAttack.sinrDb(frames),"omitnan")
];

fifthPercentileSINRDb = [
    finitePercentile(logClean.sinrDb(frames),5)
    finitePercentile(logAttack.sinrDb(frames),5)
];

meanCQI = [
    mean(logClean.cqi(frames),"omitnan")
    mean(logAttack.cqi(frames),"omitnan")
];

meanBLER = [
    mean(logClean.bler(frames),"omitnan")
    mean(logAttack.bler(frames),"omitnan")
];

meanThroughputMbps = [
    mean(logClean.throughputMbps(frames),"omitnan")
    mean(logAttack.throughputMbps(frames),"omitnan")
];

meanLegitimateRISGainDb = [
    meanOptionalField(logClean,frames, ...
        ["legitimateRISGainDb","risGainDb"])
    meanOptionalField(logAttack,frames, ...
        ["legitimateRISGainDb","risGainDb"])
];

meanMaliciousRISDegradationDb = [
    meanOptionalField(logClean,frames, ...
        ["untrustedRISDegradationDb", ...
         "maliciousRISDegradationDb"],0)
    meanOptionalField(logAttack,frames, ...
        ["untrustedRISDegradationDb", ...
         "maliciousRISDegradationDb"],NaN)
];

maliciousRISActivePercent = [
    activePercent(logClean,frames,false)
    activePercent(logAttack,frames,true)
];

summaryTable = table( ...
    scenarioNames, ...
    meanRSRPDbm, ...
    meanSINRDb, ...
    fifthPercentileSINRDb, ...
    meanCQI, ...
    meanBLER, ...
    meanThroughputMbps, ...
    meanLegitimateRISGainDb, ...
    meanMaliciousRISDegradationDb, ...
    maliciousRISActivePercent);

disp(summaryTable)

scenario = categorical( ...
    scenarioNames,scenarioNames,Ordinal=true);

cleanColor = [0.18 0.55 0.34];
attackColor = [0.82 0.22 0.22];
barColors = [cleanColor;attackColor];

%% Main KPM comparison

kpmFigure = figure( ...
    Name="Clean and Malicious-RIS KPM Comparison", ...
    Color="white", ...
    Position=[100 100 1250 720]);

tiledlayout(2,3, ...
    TileSpacing="compact", ...
    Padding="compact");

nexttile
drawKPIBar(scenario,meanRSRPDbm,barColors, ...
    "Mean RSRP (dBm)","%.2f");

nexttile
drawKPIBar(scenario,meanSINRDb,barColors, ...
    "Mean SINR (dB)","%.2f");

nexttile
drawKPIBar(scenario,fifthPercentileSINRDb, ...
    barColors,"5th-Percentile SINR (dB)","%.2f");

nexttile
drawKPIBar(scenario,meanCQI,barColors, ...
    "Mean CQI","%.3f");

nexttile
drawKPIBar(scenario,meanBLER,barColors, ...
    "Mean BLER","%.3f");
ylim([0 max(meanBLER)*1.25])

nexttile
drawKPIBar(scenario,meanThroughputMbps, ...
    barColors,"Mean Throughput (Mbps)","%.2f");

title(tiledlayoutHandle(kpmFigure), ...
    "RAN Performance With and Without a Malicious RIS", ...
    FontWeight="bold");

kpmPNG = fullfile(outputFolder, ...
    "clean_vs_malicious_ris_kpms.png");

kpmPDF = fullfile(outputFolder, ...
    "clean_vs_malicious_ris_kpms.pdf");

exportgraphics(kpmFigure,kpmPNG,Resolution=300);
exportgraphics(kpmFigure,kpmPDF,ContentType="vector");

savefig(kpmFigure,fullfile(outputFolder, ...
    "clean_vs_malicious_ris_kpms.fig"));

%% Attack-impact plot

impactMetric = categorical([
    "RSRP loss"
    "Mean SINR loss"
    "5th-percentile SINR loss"
    "CQI loss"
    "BLER increase"
    "Throughput loss"
]);

impactMetric = reordercats(impactMetric,string(impactMetric));

impactValue = [
    meanRSRPDbm(1)-meanRSRPDbm(2)
    meanSINRDb(1)-meanSINRDb(2)
    fifthPercentileSINRDb(1)-fifthPercentileSINRDb(2)
    meanCQI(1)-meanCQI(2)
    meanBLER(2)-meanBLER(1)
    meanThroughputMbps(1)-meanThroughputMbps(2)
];

impactUnit = [
    "dB"
    "dB"
    "dB"
    "CQI index"
    "fraction"
    "Mbps"
];

impactTable = table( ...
    string(impactMetric),impactValue,impactUnit, ...
    VariableNames=["Metric","AttackImpact","Unit"]);

disp(impactTable)

impactFigure = figure( ...
    Name="Malicious-RIS Impact", ...
    Color="white", ...
    Position=[150 150 1050 500]);

barHandle = bar(impactMetric,impactValue, ...
    FaceColor=[0.75 0.18 0.18]);

grid on
ylabel("Clean value - attacked value")
title("Measured Malicious-RIS Performance Impact")
xtickangle(20)

for index = 1:numel(impactValue)
    text(index,impactValue(index), ...
        sprintf("%.3f",impactValue(index)), ...
        HorizontalAlignment="center", ...
        VerticalAlignment="bottom", ...
        FontWeight="bold");
end

impactPNG = fullfile(outputFolder, ...
    "malicious_ris_attack_impact.png");

impactPDF = fullfile(outputFolder, ...
    "malicious_ris_attack_impact.pdf");

exportgraphics(impactFigure,impactPNG,Resolution=300);
exportgraphics(impactFigure,impactPDF, ...
    ContentType="vector");

savefig(impactFigure,fullfile(outputFolder, ...
    "malicious_ris_attack_impact.fig"));

%% RIS-specific measurements

risFigure = figure( ...
    Name="RIS Measurements", ...
    Color="white", ...
    Position=[200 200 1000 430]);

tiledlayout(1,3, ...
    TileSpacing="compact", ...
    Padding="compact");

nexttile
drawKPIBar(scenario,meanLegitimateRISGainDb, ...
    barColors,"Legitimate-RIS Gain (dB)","%.3f");

nexttile
drawKPIBar(scenario,meanMaliciousRISDegradationDb, ...
    barColors,"Malicious-RIS Degradation (dB)","%.3f");

nexttile
drawKPIBar(scenario,maliciousRISActivePercent, ...
    barColors,"Malicious-RIS Active (%)","%.1f");
ylim([0 110])

exportgraphics(risFigure, ...
    fullfile(outputFolder,"ris_specific_metrics.png"), ...
    Resolution=300);

savefig(risFigure,fullfile(outputFolder, ...
    "ris_specific_metrics.fig"));

%% Return results

results = struct;
results.summaryTable = summaryTable;
results.impactTable = impactTable;
results.kpmFigure = kpmFigure;
results.impactFigure = impactFigure;
results.risFigure = risFigure;
results.outputFolder = outputFolder;
results.kpmPNG = kpmPNG;
results.impactPNG = impactPNG;
results.cfgClean = cfgClean;
results.cfgAttack = cfgAttack;
results.logClean = logClean;
results.logAttack = logAttack;
results.numPairedFrames = numFrames;

fprintf("\nPlots saved in:\n%s\n",outputFolder);

end


function drawKPIBar(categories,values,colors, ...
    axisLabel,valueFormat)

barHandle = bar(categories,values, ...
    FaceColor="flat");

barHandle.CData = colors;

grid on
ylabel(axisLabel)
title(axisLabel)
xtickangle(12)

finiteValues = values(isfinite(values));

if isempty(finiteValues)
    ylim([0 1])
    text(1.5,0.5,"Not recorded", ...
        HorizontalAlignment="center", ...
        FontAngle="italic", ...
        Color=[0.4 0.4 0.4]);
    return
end

valueRange = max(finiteValues)-min(finiteValues);

if valueRange<eps
    valueRange = max(abs(finiteValues))*0.1+1;
end

padding = 0.15*valueRange;

ylim([min(finiteValues)-padding max(finiteValues)+padding]);

for index = 1:numel(values)
    if ~isfinite(values(index))
        continue
    end

    if values(index)>=0
        verticalAlignment = "bottom";
    else
        verticalAlignment = "top";
    end

    text(index,values(index), ...
        sprintf(valueFormat,values(index)), ...
        HorizontalAlignment="center", ...
        VerticalAlignment=verticalAlignment, ...
        FontWeight="bold");
end

end


function layout = tiledlayoutHandle(figureHandle)
layout = findobj(figureHandle,Type="tiledlayout");

if isempty(layout)
    error("oranRIS:MissingTiledLayout", ...
        "The figure does not contain a tiled layout.");
end

layout = layout(1);
end


function validateKPMLog(logData,argumentName)
requiredFields = [ ...
    "rsrpDbm", ...
    "sinrDb", ...
    "cqi", ...
    "bler", ...
    "throughputMbps"];

for index = 1:numel(requiredFields)
    if ~isfield(logData,requiredFields(index))
        error("oranRIS:MissingKPMField", ...
            "%s is missing field '%s'.", ...
            argumentName,requiredFields(index));
    end
end
end


function validatePairedConfigurations(cfgClean,cfgAttack)
if ~isfield(cfgClean,"untrustedRIS") || ...
        ~isfield(cfgAttack,"untrustedRIS")
    error("oranRIS:MissingUntrustedRISConfiguration", ...
        "Both configurations must contain cfg.untrustedRIS.");
end

if logical(cfgClean.untrustedRIS.enabled)
    error("oranRIS:CleanRISMustBeDisabled", ...
        "cfgClean.untrustedRIS.enabled must be false.");
end

if ~logical(cfgAttack.untrustedRIS.enabled)
    error("oranRIS:AttackRISMustBeEnabled", ...
        "cfgAttack.untrustedRIS.enabled must be true.");
end

if isfield(cfgClean,"randomSeed") && isfield(cfgAttack,"randomSeed") && ...
        cfgClean.randomSeed~=cfgAttack.randomSeed
    error("oranRIS:RandomSeedMismatch", ...
        "Clean and attack configurations must use the same random seed.");
end

if isfield(cfgClean,"numFrames") && isfield(cfgAttack,"numFrames") && ...
        cfgClean.numFrames~=cfgAttack.numFrames
    error("oranRIS:FrameCountMismatch", ...
        "Clean and attack configurations must use the same frame count.");
end

if isfield(cfgClean,"position") && isfield(cfgAttack,"position") && ...
        ~isequaln(cfgClean.position,cfgAttack.position)
    error("oranRIS:DeploymentMismatch", ...
        "O-RU, legitimate-RIS, and UE deployment must match.");
end

requiredAttackFields = [ ...
    "positions", ...
    "orientationsDeg", ...
    "numElements", ...
    "amplitudeEfficiency", ...
    "reflectionGainLinear", ...
    "mode", ...
    "startFrame", ...
    "stopFrame"];

for index = 1:numel(requiredAttackFields)
    if ~isfield(cfgAttack.untrustedRIS,requiredAttackFields(index))
        error("oranRIS:IncompleteAttackConfiguration", ...
            "cfgAttack.untrustedRIS is missing field '%s'.", ...
            requiredAttackFields(index));
    end
end

numRIS = size(cfgAttack.untrustedRIS.positions,2);
if numRIS<1 || size(cfgAttack.untrustedRIS.positions,1)~=3
    error("oranRIS:InvalidMaliciousRISPositions", ...
        "Malicious-RIS positions must be a nonempty 3-by-N matrix.");
end

if size(cfgAttack.untrustedRIS.orientationsDeg,1)~=3 || ...
        size(cfgAttack.untrustedRIS.orientationsDeg,2)~=numRIS
    error("oranRIS:InvalidMaliciousRISOrientations", ...
        "Malicious-RIS orientations must be a 3-by-N matrix.");
end
end


function value = finitePercentile(samples,percentile)
samples = double(samples(:));
samples = samples(isfinite(samples));

if isempty(samples)
    value = NaN;
else
    value = prctile(samples,percentile);
end
end


function value = meanOptionalField(logData,frames,candidates,defaultValue)
if nargin<4
    defaultValue = NaN;
end

value = defaultValue;

for index = 1:numel(candidates)
    fieldName = candidates(index);
    if isfield(logData,fieldName)
        samples = logData.(fieldName);
        value = mean(samples(frames),"omitnan");
        return
    end
end
end


function value = activePercent(logData,frames,configurationDefault)
candidates = [ ...
    "untrustedRISActive", ...
    "maliciousRISActive"];

for index = 1:numel(candidates)
    fieldName = candidates(index);
    if isfield(logData,fieldName)
        samples = logical(logData.(fieldName));
        value = 100*mean(samples(frames));
        return
    end
end

value = 100*double(configurationDefault);
end
