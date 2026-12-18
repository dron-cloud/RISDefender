%% Strong malicious-RIS KPM comparison
% Compares a clean RAN and a four-malicious-RIS attack using the same fixed
% O-RU beam, legitimate-RIS phases, random seed, and frame count.

clear variables
close all
clc

%% Project setup

projectRoot = ...
    "/Users/dron/Downloads/oran_ris_twin_gptoss_testbed";
matlabFolder = fullfile(projectRoot,"matlab");

assert(isfolder(matlabFolder), ...
    "MATLAB folder not found: %s",matlabFolder);

restoredefaultpath
addpath(genpath(matlabFolder))
clear functions
rehash toolboxcache

assert(~isempty(which("defaultConfig")), ...
    "defaultConfig is unavailable.");
assert(~isempty(which("runFixedControlScenario")), ...
    "runFixedControlScenario is unavailable.");

%% Common RAN configuration

cfgCommon = defaultConfig;
cfgCommon.channel.backend = "analytic";
cfgCommon.numFrames = 500;
cfgCommon.controlPeriodSeconds = 0.1;
cfgCommon.randomSeed = 31;

cfgCommon.position.oru = [0;0;12];
cfgCommon.position.ris = [20;8;6];
cfgCommon.position.ue = [38;4;1.5];
cfgCommon.position.activeUEIndex = 1;

% Isolate the physical malicious-RIS effect.
cfgCommon.llm.enabled = false;
cfgCommon.cdrl.enabled = false;
cfgCommon.attack.enabled = false;
cfgCommon.network.sendRISPackets = false;
cfgCommon.cdrl.sendWeightPackets = false;

%% Four-surface strong passive attack

cfgCommon.untrustedRIS.controllerKnowsGeometry = false;
cfgCommon.untrustedRIS.positions = [ ...
    10  17  25  33; ...
     4  -5   9  -2; ...
     8   7   6   5];

numberOfMaliciousRISs = ...
    size(cfgCommon.untrustedRIS.positions,2);

cfgCommon.untrustedRIS.numElements = ...
    900*ones(1,numberOfMaliciousRISs);
cfgCommon.untrustedRIS.amplitudeEfficiency = ...
    0.90*ones(1,numberOfMaliciousRISs);
cfgCommon.untrustedRIS.reflectionGainLinear = ...
    ones(1,numberOfMaliciousRISs);
cfgCommon.untrustedRIS.mode = ...
    repmat("destructive",1,numberOfMaliciousRISs);
cfgCommon.untrustedRIS.startFrame = ...
    ones(1,numberOfMaliciousRISs);
cfgCommon.untrustedRIS.stopFrame = ...
    cfgCommon.numFrames*ones(1,numberOfMaliciousRISs);

%% Orient each malicious surface toward the O-RU/UE angular bisector

oruPosition = cfgCommon.position.oru;
uePosition = cfgCommon.position.ue(:, ...
    cfgCommon.position.activeUEIndex);
maliciousPositions = cfgCommon.untrustedRIS.positions;

optimizedOrientationsDeg = ...
    zeros(3,numberOfMaliciousRISs);
orientationGain = zeros(numberOfMaliciousRISs,1);

for risIndex = 1:numberOfMaliciousRISs
    risPosition = maliciousPositions(:,risIndex);

    directionToORU = oruPosition-risPosition;
    directionToORU = directionToORU/norm(directionToORU);

    directionToUE = uePosition-risPosition;
    directionToUE = directionToUE/norm(directionToUE);

    % The implemented orientation model uses absolute dot products. When
    % O-RU and UE directions are nearly opposite, the difference bisector
    % is stronger than the sum bisector. Evaluate both bisectors and both
    % path directions, then retain the strongest admissible surface normal.
    candidateNormals = [ ...
        directionToORU+directionToUE ...
        directionToORU-directionToUE ...
        directionToORU ...
        directionToUE];

    bestOrientationGain = -Inf;
    desiredNormal = directionToORU;

    for candidateIndex = 1:size(candidateNormals,2)
        candidateNormal = candidateNormals(:,candidateIndex);
        if norm(candidateNormal)<1e-8
            continue
        end

        candidateNormal = candidateNormal/norm(candidateNormal);
        candidateGain = sqrt( ...
            abs(dot(candidateNormal,directionToORU))* ...
            abs(dot(candidateNormal,directionToUE)));

        if candidateGain>bestOrientationGain
            bestOrientationGain = candidateGain;
            desiredNormal = candidateNormal;
        end
    end

    yawDeg = atan2d(desiredNormal(2),desiredNormal(1));
    pitchDeg = -asind(max(-1,min(1,desiredNormal(3))));

    optimizedOrientationsDeg(:,risIndex) = [yawDeg;pitchDeg;0];
    orientationGain(risIndex) = bestOrientationGain;
end

cfgCommon.untrustedRIS.orientationsDeg = ...
    optimizedOrientationsDeg;

orientationTable = table( ...
    (1:numberOfMaliciousRISs).', ...
    maliciousPositions(1,:).', ...
    maliciousPositions(2,:).', ...
    maliciousPositions(3,:).', ...
    optimizedOrientationsDeg(1,:).', ...
    optimizedOrientationsDeg(2,:).', ...
    orientationGain, ...
    VariableNames=["MaliciousRIS" "X_m" "Y_m" "Z_m" ...
    "YawDeg" "PitchDeg" "OrientationGain"]);

disp(orientationTable)

assert(numberOfMaliciousRISs==4)
assert(isequal(size(cfgCommon.untrustedRIS.positions),[3 4]))
assert(isequal(size(cfgCommon.untrustedRIS.orientationsDeg),[3 4]))
assert(all(cfgCommon.untrustedRIS.reflectionGainLinear==1), ...
    "Passive RIS reflection gain must remain one.");

%% Calibrate one clean command and freeze it

cfgCalibration = cfgCommon;
cfgCalibration.untrustedRIS.enabled = false;
cfgCalibration.measurement.dropoutProbability = 0;

rng(cfgCalibration.randomSeed,"twister")
twinCalibration = createDigitalTwin(cfgCalibration);
calibrationChannels = getTrueChannels( ...
    twinCalibration,cfgCalibration,1);

initialKPM = [-120;-20;0;1;0;0];
previousBeam = uint16(ceil(cfgCalibration.oru.numBeams/2));
previousPhase = zeros( ...
    cfgCalibration.ris.numElements,1,"uint8");

calibrationMeasurement = mockMeasuredInputs( ...
    calibrationChannels,initialKPM,cfgCalibration,1);

[referenceBeam,referenceRISPhaseIndex] = ...
    jointBeamRISOptimizer( ...
        calibrationMeasurement.g, ...
        calibrationMeasurement.h, ...
        calibrationMeasurement.hd, ...
        calibrationMeasurement.kpm, ...
        previousBeam,previousPhase, ...
        uint8(cfgCalibration.ris.phaseBits), ...
        cfgCalibration.controller.switchPenalty, ...
        cfgCalibration.controller.phaseChangePenalty, ...
        calibrationMeasurement.csiValid);

assert(numel(referenceRISPhaseIndex)==cfgCommon.ris.numElements)
fprintf("Frozen clean-calibrated O-RU beam: %d\n",referenceBeam)
fprintf("Nonzero legitimate-RIS phase indices: %d of %d\n", ...
    nnz(referenceRISPhaseIndex),numel(referenceRISPhaseIndex))

%% Paired no-attack and strong-attack runs

cfgClean = cfgCommon;
cfgClean.untrustedRIS.enabled = false;

cfgStrongAttack = cfgCommon;
cfgStrongAttack.untrustedRIS.enabled = true;

logClean = runFixedControlScenario( ...
    cfgClean,referenceBeam,referenceRISPhaseIndex);
logStrongAttack = runFixedControlScenario( ...
    cfgStrongAttack,referenceBeam,referenceRISPhaseIndex);

assert(~any(logClean.untrustedRISActive))
assert(all(logStrongAttack.untrustedRISActive))
assert(all(logStrongAttack.untrustedRISCount==4))
assert(all(logClean.beam==logStrongAttack.beam))
assert(isequal(logClean.referenceRISPhaseIndex, ...
    logStrongAttack.referenceRISPhaseIndex))

%% Paired KPM effects

rsrpLossDb = logClean.rsrpDbm-logStrongAttack.rsrpDbm;
sinrLossDb = logClean.sinrDb-logStrongAttack.sinrDb;
cqiLoss = logClean.cqi-logStrongAttack.cqi;
blerIncrease = logStrongAttack.bler-logClean.bler;
throughputLossMbps = logClean.throughputMbps- ...
    logStrongAttack.throughputMbps;
latencyIncreaseMs = logStrongAttack.controlLatencyMs- ...
    logClean.controlLatencyMs;

outageThresholdDb = 3;
blerThreshold = 0.20;
cleanOutage = lt(logClean.sinrDb,outageThresholdDb);
attackOutage = lt(logStrongAttack.sinrDb,outageThresholdDb);

scenario = ["No malicious RIS";"Four malicious RISs"];
meanRSRPDbm = [mean(logClean.rsrpDbm,"omitnan"); ...
    mean(logStrongAttack.rsrpDbm,"omitnan")];
meanSINRDb = [mean(logClean.sinrDb,"omitnan"); ...
    mean(logStrongAttack.sinrDb,"omitnan")];
fifthPercentileSINRDb = [prctile(logClean.sinrDb,5); ...
    prctile(logStrongAttack.sinrDb,5)];
meanCQI = [mean(logClean.cqi,"omitnan"); ...
    mean(logStrongAttack.cqi,"omitnan")];
meanBLER = [mean(logClean.bler,"omitnan"); ...
    mean(logStrongAttack.bler,"omitnan")];
meanThroughputMbps = [mean(logClean.throughputMbps,"omitnan"); ...
    mean(logStrongAttack.throughputMbps,"omitnan")];
meanControlLatencyMs = [mean(logClean.controlLatencyMs,"omitnan"); ...
    mean(logStrongAttack.controlLatencyMs,"omitnan")];
outageRatePercent = 100*[mean(cleanOutage,"omitnan"); ...
    mean(attackOutage,"omitnan")];

comparisonTable = table( ...
    scenario,meanRSRPDbm,meanSINRDb,fifthPercentileSINRDb, ...
    meanCQI,meanBLER,meanThroughputMbps,meanControlLatencyMs, ...
    outageRatePercent);
disp(comparisonTable)

impactTable = table( ...
    ["Mean RSRP loss";"Mean SINR loss";"Maximum SINR loss"; ...
    "P95 SINR loss";"Mean CQI loss";"Mean BLER increase"; ...
    "Mean throughput loss";"Mean processing-latency increase"; ...
    "Frames with SINR degradation"], ...
    [mean(rsrpLossDb,"omitnan");mean(sinrLossDb,"omitnan"); ...
    max(sinrLossDb,[],"omitnan");prctile(sinrLossDb,95); ...
    mean(cqiLoss,"omitnan");mean(blerIncrease,"omitnan"); ...
    mean(throughputLossMbps,"omitnan"); ...
    mean(latencyIncreaseMs,"omitnan"); ...
    100*mean(gt(sinrLossDb,0),"omitnan")], ...
    ["dB";"dB";"dB";"dB";"CQI index";"fraction";"Mbps"; ...
    "ms";"percent"], ...
    VariableNames=["Metric" "Value" "Unit"]);
disp(impactTable)

%% Figure 1: all time-series KPMs

timeSeconds = (logClean.frame-1)*cfgCommon.controlPeriodSeconds;

figure(Name="All KPMs - Clean versus Strong Attack", ...
    Color="w",Position=[40 40 1450 900])
tiledlayout(3,2,TileSpacing="compact",Padding="compact")

nexttile
plot(timeSeconds,logClean.rsrpDbm,LineWidth=1.2)
hold on
plot(timeSeconds,logStrongAttack.rsrpDbm,LineWidth=1.2)
grid on
xlabel("Time (s)"); ylabel("RSRP (dBm)"); title("RSRP")
legend("No malicious RIS","Strong attack",Location="best")

nexttile
plot(timeSeconds,logClean.sinrDb,LineWidth=1.2)
hold on
plot(timeSeconds,logStrongAttack.sinrDb,LineWidth=1.2)
yline(outageThresholdDb,"k--","Outage threshold")
grid on
xlabel("Time (s)"); ylabel("SINR (dB)"); title("SINR")
legend("No malicious RIS","Strong attack",Location="best")

nexttile
stairs(timeSeconds,logClean.cqi,LineWidth=1.2)
hold on
stairs(timeSeconds,logStrongAttack.cqi,LineWidth=1.2)
grid on
xlabel("Time (s)"); ylabel("CQI"); title("CQI")
legend("No malicious RIS","Strong attack",Location="best")

nexttile
plot(timeSeconds,logClean.bler,LineWidth=1.2)
hold on
plot(timeSeconds,logStrongAttack.bler,LineWidth=1.2)
yline(blerThreshold,"k--","BLER threshold")
grid on
xlabel("Time (s)"); ylabel("BLER"); title("BLER")
legend("No malicious RIS","Strong attack",Location="best")

nexttile
plot(timeSeconds,logClean.throughputMbps,LineWidth=1.2)
hold on
plot(timeSeconds,logStrongAttack.throughputMbps,LineWidth=1.2)
grid on
xlabel("Time (s)"); ylabel("Throughput (Mbps)"); title("Throughput")
legend("No malicious RIS","Strong attack",Location="best")

nexttile
plot(timeSeconds,logClean.controlLatencyMs,LineWidth=1.2)
hold on
plot(timeSeconds,logStrongAttack.controlLatencyMs,LineWidth=1.2)
grid on
xlabel("Time (s)"); ylabel("Processing latency (ms)")
title("Digital-Twin Processing Latency")
legend("No malicious RIS","Strong attack",Location="best")

sgtitle("All Logged KPMs: No Attack versus Four-Malicious-RIS Attack")

%% Figure 2: paired degradation

figure(Name="Paired KPM Degradation - Strong Attack", ...
    Color="w",Position=[60 60 1450 900])
tiledlayout(3,2,TileSpacing="compact",Padding="compact")

nexttile
plot(timeSeconds,rsrpLossDb,LineWidth=1.2); yline(0,"k--"); grid on
xlabel("Time (s)"); ylabel("RSRP loss (dB)"); title("RSRP Loss")

nexttile
plot(timeSeconds,sinrLossDb,LineWidth=1.2); yline(0,"k--"); grid on
xlabel("Time (s)"); ylabel("SINR loss (dB)"); title("SINR Loss")

nexttile
stairs(timeSeconds,cqiLoss,LineWidth=1.2); yline(0,"k--"); grid on
xlabel("Time (s)"); ylabel("CQI loss"); title("CQI Loss")

nexttile
plot(timeSeconds,blerIncrease,LineWidth=1.2); yline(0,"k--"); grid on
xlabel("Time (s)"); ylabel("BLER increase"); title("BLER Increase")

nexttile
plot(timeSeconds,throughputLossMbps,LineWidth=1.2); yline(0,"k--"); grid on
xlabel("Time (s)"); ylabel("Throughput loss (Mbps)")
title("Throughput Loss")

nexttile
plot(timeSeconds,latencyIncreaseMs,LineWidth=1.2); yline(0,"k--"); grid on
xlabel("Time (s)"); ylabel("Latency increase (ms)")
title("Processing-Latency Difference")

sgtitle("Paired Strong-Attack Effects")

%% Figure 3: KPM distributions

figure(Name="KPM Distributions - Clean versus Strong Attack", ...
    Color="w",Position=[80 80 1450 900])
tiledlayout(3,2,TileSpacing="compact",Padding="compact")

cleanSeries = {logClean.rsrpDbm,logClean.sinrDb,logClean.cqi, ...
    logClean.bler,logClean.throughputMbps,logClean.controlLatencyMs};
attackSeries = {logStrongAttack.rsrpDbm,logStrongAttack.sinrDb, ...
    logStrongAttack.cqi,logStrongAttack.bler, ...
    logStrongAttack.throughputMbps,logStrongAttack.controlLatencyMs};
xLabels = ["RSRP (dBm)" "SINR (dB)" "CQI" "BLER" ...
    "Throughput (Mbps)" "Processing latency (ms)"];
plotTitles = ["RSRP" "SINR" "CQI" "BLER" "Throughput" "Latency"];

for metricIndex = 1:6
    nexttile
    histogram(cleanSeries{metricIndex},30, ...
        Normalization="probability",FaceAlpha=0.55)
    hold on
    histogram(attackSeries{metricIndex},30, ...
        Normalization="probability",FaceAlpha=0.55)
    grid on
    xlabel(xLabels(metricIndex)); ylabel("Probability")
    title(plotTitles(metricIndex))
    legend("No malicious RIS","Strong attack",Location="best")
end

sgtitle("KPM Distributions")

%% Figure 4: mean KPM comparison

scenarioLabels = categorical(scenario);
scenarioLabels = reordercats(scenarioLabels,scenario);

figure(Name="Mean KPM Comparison - Strong Attack", ...
    Color="w",Position=[100 100 1400 780])
tiledlayout(3,2,TileSpacing="compact",Padding="compact")

metricValues = {meanRSRPDbm,meanSINRDb,meanCQI,meanBLER, ...
    meanThroughputMbps,meanControlLatencyMs};
metricYLabels = ["RSRP (dBm)" "SINR (dB)" "CQI" "BLER" ...
    "Throughput (Mbps)" "Processing latency (ms)"];
metricTitles = ["Mean RSRP" "Mean SINR" "Mean CQI" "Mean BLER" ...
    "Mean Throughput" "Mean Processing Latency"];

for metricIndex = 1:6
    nexttile
    bar(scenarioLabels,metricValues{metricIndex})
    grid on
    ylabel(metricYLabels(metricIndex))
    title(metricTitles(metricIndex))
end

sgtitle("Mean KPMs: Clean versus Four-Malicious-RIS Attack")

%% Figure 5: outage and severe degradation

cleanHighBLER = gt(logClean.bler,blerThreshold);
attackHighBLER = gt(logStrongAttack.bler,blerThreshold);

reliabilityMatrix = [ ...
    100*mean(cleanOutage,"omitnan") ...
    100*mean(cleanHighBLER,"omitnan") ...
    0; ...
    100*mean(attackOutage,"omitnan") ...
    100*mean(attackHighBLER,"omitnan") ...
    100*mean(gt(sinrLossDb,3),"omitnan")];

figure(Name="Strong-Attack Reliability Impact",Color="w")
bar(scenarioLabels,reliabilityMatrix,"grouped")
grid on
ylabel("Frames (%)")
title("Outage, High BLER, and Severe SINR Degradation")
legend("SINR outage","BLER above 0.20","SINR loss above 3 dB", ...
    Location="best")

%% Export figures

resultsFolder = fullfile(projectRoot,"results","strong_malicious_ris_kpms");
if ~isfolder(resultsFolder)
    mkdir(resultsFolder)
end

allFigures = findall(groot,Type="figure");
for figureIndex = 1:numel(allFigures)
    currentFigure = allFigures(figureIndex);
    figureName = string(currentFigure.Name);
    if strlength(figureName)==0
        figureName = "Figure_"+string(currentFigure.Number);
    end
    safeName = regexprep(figureName,"[^a-zA-Z0-9_-]","_");
    exportgraphics(currentFigure, ...
        fullfile(resultsFolder,safeName+".png"),Resolution=300)
    savefig(currentFigure,fullfile(resultsFolder,safeName+".fig"))
end

fprintf("Saved %d figures in:\n%s\n",numel(allFigures),resultsFolder)
