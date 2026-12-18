%% Optimized malicious-RIS attack versus no attack

clear variables
close all
clc

projectRoot = ...
    "/Users/dron/Downloads/oran_ris_twin_gptoss_testbed";
addpath(genpath(fullfile(projectRoot,"matlab")))
clear functions
rehash toolboxcache

%% RAN and attack configuration

cfg = defaultConfig;
cfg.channel.backend = "analytic";
cfg.numFrames = 500;
cfg.controlPeriodSeconds = 0.1;
cfg.randomSeed = 31;

cfg.position.oru = [0;0;12];
cfg.position.ris = [20;8;6];
cfg.position.ue = [38;4;1.5];
cfg.position.activeUEIndex = 1;

cfg.llm.enabled = false;
cfg.cdrl.enabled = false;
cfg.attack.enabled = false;
cfg.network.sendRISPackets = false;

cfg.untrustedRIS.enabled = true;
cfg.untrustedRIS.controllerKnowsGeometry = false;
cfg.untrustedRIS.positions = [10 17 25 33;4 -5 9 -2;8 7 6 5];
cfg.untrustedRIS.numElements = [900 900 900 900];
cfg.untrustedRIS.amplitudeEfficiency = [0.9 0.9 0.9 0.9];
cfg.untrustedRIS.reflectionGainLinear = [1 1 1 1];
cfg.untrustedRIS.startFrame = [1 1 1 1];
cfg.untrustedRIS.stopFrame = cfg.numFrames*[1 1 1 1];
cfg.untrustedRIS.mode = repmat("worst-case-optimized",1,4);
cfg.untrustedRIS.attackPhaseBits = 4;
cfg.untrustedRIS.attackAmplitudeLevels = (0:0.1:1).';
cfg.untrustedRIS.attackCoordinateSweeps = 6;

%% Select physically strong orientations under the implemented model

positions = cfg.untrustedRIS.positions;
oruPosition = cfg.position.oru;
uePosition = cfg.position.ue(:,cfg.position.activeUEIndex);
numberOfSurfaces = size(positions,2);
orientations = zeros(3,numberOfSurfaces);
orientationGain = zeros(numberOfSurfaces,1);

for surfaceIndex = 1:numberOfSurfaces
    directionToORU = oruPosition-positions(:,surfaceIndex);
    directionToORU = directionToORU/norm(directionToORU);
    directionToUE = uePosition-positions(:,surfaceIndex);
    directionToUE = directionToUE/norm(directionToUE);

    candidates = [directionToORU+directionToUE ...
        directionToORU-directionToUE directionToORU directionToUE];
    bestGain = -Inf;
    bestNormal = directionToORU;
    for candidateIndex = 1:size(candidates,2)
        candidate = candidates(:,candidateIndex);
        if norm(candidate)<1e-8
            continue
        end
        candidate = candidate/norm(candidate);
        gain = sqrt(abs(dot(candidate,directionToORU))* ...
            abs(dot(candidate,directionToUE)));
        if gain>bestGain
            bestGain = gain;
            bestNormal = candidate;
        end
    end

    orientations(:,surfaceIndex) = [ ...
        atan2d(bestNormal(2),bestNormal(1)); ...
        -asind(max(-1,min(1,bestNormal(3))));0];
    orientationGain(surfaceIndex) = bestGain;
end
cfg.untrustedRIS.orientationsDeg = orientations;

disp(table((1:numberOfSurfaces).',positions.',orientations.', ...
    orientationGain,VariableNames=["RIS" "PositionM" ...
    "OrientationDeg" "OrientationGain"]))

%% Calibrate and freeze a clean command

cfgCalibration = cfg;
cfgCalibration.untrustedRIS.enabled = false;
cfgCalibration.measurement.dropoutProbability = 0;
rng(cfgCalibration.randomSeed,"twister")
twinCalibration = createDigitalTwin(cfgCalibration);
channelsCalibration = getTrueChannels(twinCalibration,cfgCalibration,1);
measurement = mockMeasuredInputs(channelsCalibration, ...
    [-120;-20;0;1;0;0],cfgCalibration,1);
previousBeam = uint16(ceil(cfg.oru.numBeams/2));
previousPhase = zeros(cfg.ris.numElements,1,"uint8");
[referenceBeam,referenceRISPhaseIndex] = jointBeamRISOptimizer( ...
    measurement.g,measurement.h,measurement.hd,measurement.kpm, ...
    previousBeam,previousPhase,uint8(cfg.ris.phaseBits), ...
    cfg.controller.switchPenalty,cfg.controller.phaseChangePenalty,true);

fprintf("Frozen beam: %d\n",referenceBeam)

%% Run paired physical evaluation

result = runWorstCaseMaliciousRISScenario( ...
    cfg,referenceBeam,referenceRISPhaseIndex);

fprintf("\nMean SINR loss: %.3f dB\n",mean(result.sinrLossDb))
fprintf("P95 SINR loss: %.3f dB\n",prctile(result.sinrLossDb,95))
fprintf("Maximum SINR loss: %.3f dB\n",max(result.sinrLossDb))
fprintf("Mean BLER increase: %.4f\n",mean(result.blerIncrease))
fprintf("Mean throughput loss: %.3f Mbps\n", ...
    mean(result.throughputLossMbps))

%% Plot all KPMs

timeSeconds = (result.frame-1)*cfg.controlPeriodSeconds;
figure(Name="Worst-Case Malicious RIS - All KPMs", ...
    Color="w",Position=[40 40 1450 900])
tiledlayout(3,2,TileSpacing="compact",Padding="compact")

cleanSeries = {result.clean.rsrpDbm,result.clean.sinrDb, ...
    result.clean.cqi,result.clean.bler,result.clean.throughputMbps, ...
    result.clean.controlLatencyMs};
attackSeries = {result.attack.rsrpDbm,result.attack.sinrDb, ...
    result.attack.cqi,result.attack.bler,result.attack.throughputMbps, ...
    result.attack.controlLatencyMs};
yLabels = ["RSRP (dBm)" "SINR (dB)" "CQI" "BLER" ...
    "Throughput (Mbps)" "Processing latency (ms)"];
titles = ["RSRP" "SINR" "CQI" "BLER" "Throughput" ...
    "Attack-optimization latency"];

for metricIndex = 1:6
    nexttile
    plot(timeSeconds,cleanSeries{metricIndex},LineWidth=1.2)
    hold on
    plot(timeSeconds,attackSeries{metricIndex},LineWidth=1.2)
    grid on
    xlabel("Time (s)")
    ylabel(yLabels(metricIndex))
    title(titles(metricIndex))
    legend("No malicious RIS","Optimized attack",Location="best")
end
sgtitle("No Attack versus Optimized Malicious-RIS Attack")

%% Plot paired degradation

figure(Name="Worst-Case Malicious RIS - Paired Effects", ...
    Color="w",Position=[60 60 1450 900])
tiledlayout(3,2,TileSpacing="compact",Padding="compact")
pairedSeries = {result.rsrpLossDb,result.sinrLossDb,result.cqiLoss, ...
    result.blerIncrease,result.throughputLossMbps, ...
    result.attackMagnitudeRatioDb};
pairedLabels = ["RSRP loss (dB)" "SINR loss (dB)" "CQI loss" ...
    "BLER increase" "Throughput loss (Mbps)" ...
    "Malicious/clean magnitude (dB)"];
pairedTitles = ["RSRP Loss" "SINR Loss" "CQI Loss" ...
    "BLER Increase" "Throughput Loss" "Attack-Channel Strength"];

for metricIndex = 1:6
    nexttile
    plot(timeSeconds,pairedSeries{metricIndex},LineWidth=1.2)
    yline(0,"k--")
    grid on
    xlabel("Time (s)")
    ylabel(pairedLabels(metricIndex))
    title(pairedTitles(metricIndex))
end
sgtitle("Paired Effects of the Optimized Malicious-RIS Attack")

%% Plot distributions

figure(Name="Worst-Case Malicious RIS - KPM Distributions", ...
    Color="w",Position=[80 80 1450 900])
tiledlayout(3,2,TileSpacing="compact",Padding="compact")
for metricIndex = 1:6
    nexttile
    histogram(cleanSeries{metricIndex},30, ...
        Normalization="probability",FaceAlpha=0.55)
    hold on
    histogram(attackSeries{metricIndex},30, ...
        Normalization="probability",FaceAlpha=0.55)
    grid on
    xlabel(yLabels(metricIndex))
    ylabel("Probability")
    title(titles(metricIndex))
    legend("No malicious RIS","Optimized attack",Location="best")
end
sgtitle("Clean and Optimized-Attack KPM Distributions")

%% Export

resultsFolder = fullfile(projectRoot,"results","worst_case_malicious_ris");
if ~isfolder(resultsFolder)
    mkdir(resultsFolder)
end
figures = findall(groot,Type="figure");
for figureIndex = 1:numel(figures)
    figureName = regexprep(string(figures(figureIndex).Name), ...
        "[^a-zA-Z0-9_-]","_");
    exportgraphics(figures(figureIndex), ...
        fullfile(resultsFolder,figureName+".png"),Resolution=300)
    savefig(figures(figureIndex), ...
        fullfile(resultsFolder,figureName+".fig"))
end
fprintf("Saved results in:\n%s\n",resultsFolder)
