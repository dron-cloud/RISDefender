function results = runS0NoRISBaseline(outputFolder,cfg)
%RUNS0NORISBASELINE Generate S0: direct link with no RIS.
%
% S0 disables the legitimate and untrusted RISs. At every frame, the O-RU
% selects the strongest of its B codebook beams using measured direct-link
% CSI. If CSI is unavailable, it holds the previous beam. Performance is
% evaluated on the true direct-link channel.

arguments
    outputFolder (1,1) string = fullfile(pwd,"results","S0_no_RIS")
    cfg (1,1) struct = struct()
end

if isempty(fieldnames(cfg))
    cfg = defaultConfig;
    cfg.channel.backend = "analytic";
    cfg.numFrames = 500;
    cfg.randomSeed = 31;
    cfg.position.oru = [0;0;12];
    cfg.position.ris = [20;8;6];
    cfg.position.ue = [38;4;1.5];
    cfg.position.activeUEIndex = 1;
end

% S0 configuration: neither RIS contributes to the received signal.
cfg.ris.amplitudeEfficiency = 0;
cfg.untrustedRIS.enabled = false;
cfg.attack.enabled = false;
cfg.network.sendRISPackets = false;
cfg.network.sendCSIPackets = false;

if ~isfolder(outputFolder)
    mkdir(outputFolder);
end

requiredFunctions = ["defaultConfig" "createDigitalTwin" ...
    "getTrueChannels" "mockMeasuredInputs" "evaluateAction"];
for k = 1:numel(requiredFunctions)
    assert(~isempty(which(requiredFunctions(k))), ...
        "oranRIS:MissingFunction", ...
        "Required function is missing: %s",requiredFunctions(k));
end

rng(cfg.randomSeed,"twister");
twin = createDigitalTwin(cfg);
numberOfFrames = cfg.numFrames;
numberOfBeams = cfg.oru.numBeams;
zeroRISCoefficients = complex(zeros(cfg.ris.numElements,1));

previousBeam = uint16(ceil(numberOfBeams/2));
previousKPM = [-120;-20;0;1;0;0];

log = struct;
log.frame = (1:numberOfFrames).';
log.beam = zeros(numberOfFrames,1);
log.csiValid = false(numberOfFrames,1);
log.rsrpDbm = nan(numberOfFrames,1);
log.sinrDb = nan(numberOfFrames,1);
log.cqi = nan(numberOfFrames,1);
log.bler = nan(numberOfFrames,1);
log.throughputMbps = nan(numberOfFrames,1);
log.receivedPowerW = nan(numberOfFrames,1);
log.controlLatencyMs = nan(numberOfFrames,1);
log.untrustedRISActive = false(numberOfFrames,1);
log.untrustedRISCount = zeros(numberOfFrames,1);

for frame = 1:numberOfFrames
    frameTimer = tic;
    channels = getTrueChannels(twin,cfg,frame);
    measured = mockMeasuredInputs(channels,previousKPM,cfg,frame);

    if measured.csiValid
        % measured.hd contains the direct-channel response of every
        % codebook beam. Maximum magnitude also maximizes direct-link SNR.
        [~,beamIndex] = max(abs(measured.hd(:)).^2);
        selectedBeam = uint16(beamIndex);
    else
        selectedBeam = previousBeam;
    end

    metrics = evaluateAction(channels,selectedBeam, ...
        zeroRISCoefficients,twin,cfg);
    latencyMs = 1000*toc(frameTimer);

    log.beam(frame) = double(selectedBeam);
    log.csiValid(frame) = logical(measured.csiValid);
    log.rsrpDbm(frame) = metrics.rsrpDbm;
    log.sinrDb(frame) = metrics.sinrDb;
    log.cqi(frame) = metrics.cqi;
    log.bler(frame) = metrics.bler;
    log.throughputMbps(frame) = metrics.throughputMbps;
    log.receivedPowerW(frame) = metrics.receivedPowerW;
    log.controlLatencyMs(frame) = latencyMs;

    previousKPM = [metrics.rsrpDbm;metrics.sinrDb;metrics.cqi; ...
        metrics.bler;metrics.throughputMbps;latencyMs];
    previousBeam = selectedBeam;
end

finiteSINR = log.sinrDb(isfinite(log.sinrDb));
finiteThroughput = log.throughputMbps(isfinite(log.throughputMbps));

summaryTable = table( ...
    "S0", ...
    "No RIS", ...
    "Measured best O-RU codebook beam", ...
    mean(log.rsrpDbm,"omitnan"), ...
    mean(log.sinrDb,"omitnan"), ...
    median(log.sinrDb,"omitnan"), ...
    prctile(finiteSINR,5), ...
    mean(log.cqi,"omitnan"), ...
    mean(log.bler,"omitnan"), ...
    mean(log.throughputMbps,"omitnan"), ...
    prctile(finiteThroughput,5), ...
    prctile(log.controlLatencyMs(isfinite(log.controlLatencyMs)),95), ...
    mean(log.csiValid), ...
    numel(unique(log.beam)), ...
    'VariableNames',{ ...
    'ScenarioID','Scenario','ControlMethod','MeanRSRPDbm', ...
    'MeanSINRDb','MedianSINRDb','FifthPercentileSINRDb', ...
    'MeanCQI','MeanBLER','MeanThroughputMbps', ...
    'FifthPercentileThroughputMbps','P95ControlLatencyMs', ...
    'CSIAvailability','NumberOfUsedBeams'});

beamIDs = (1:numberOfBeams).';
beamUseCount = accumarray(log.beam,1,[numberOfBeams 1]);
beamUsePercent = 100*beamUseCount/numberOfFrames;
beamUsageTable = table(beamIDs,beamUseCount,beamUsePercent, ...
    'VariableNames',{'BeamIndex','FrameCount','FramePercent'});

performanceFigure = figure(Name="S0 No-RIS Direct-Link Baseline", ...
    Color="white",Position=[100 100 1400 760]);
layout = tiledlayout(performanceFigure,2,2, ...
    TileSpacing="compact",Padding="compact");
title(layout,"S0: No RIS, direct-link baseline", ...
    FontSize=16,FontWeight="bold");

ax1 = nexttile(layout);
plot(ax1,log.frame,log.sinrDb,Color=[0.10 0.35 0.75],LineWidth=1.2);
grid(ax1,"on");
xlabel(ax1,"Frame");
ylabel(ax1,"SINR (dB)");
title(ax1,"Direct-link SINR");

ax2 = nexttile(layout);
plot(ax2,log.frame,log.throughputMbps, ...
    Color=[0.15 0.60 0.32],LineWidth=1.2);
grid(ax2,"on");
xlabel(ax2,"Frame");
ylabel(ax2,"Throughput (Mbps)");
title(ax2,"Direct-link throughput");

ax3 = nexttile(layout);
bar(ax3,beamIDs,beamUsePercent,FaceColor=[0.30 0.45 0.75]);
grid(ax3,"on");
xlabel(ax3,"Codebook beam index");
ylabel(ax3,"Selected frames (%)");
title(ax3,"O-RU beam usage");
xticks(ax3,beamIDs);

ax4 = nexttile(layout);
[cdfY,cdfX] = ecdf(finiteSINR);
plot(ax4,cdfX,cdfY,Color=[0.75 0.20 0.20],LineWidth=1.5);
grid(ax4,"on");
xlabel(ax4,"SINR (dB)");
ylabel(ax4,"Empirical CDF");
title(ax4,"SINR distribution");

exportgraphics(performanceFigure, ...
    fullfile(outputFolder,"S0_no_RIS_results.png"),Resolution=300);
exportgraphics(performanceFigure, ...
    fullfile(outputFolder,"S0_no_RIS_results.pdf"),ContentType="vector");
savefig(performanceFigure,fullfile(outputFolder,"S0_no_RIS_results.fig"));

writetable(summaryTable,fullfile(outputFolder,"S0_summary.csv"));
writetable(beamUsageTable,fullfile(outputFolder,"S0_beam_usage.csv"));

results = struct;
results.scenarioID = "S0";
results.config = cfg;
results.log = log;
results.summaryTable = summaryTable;
results.beamUsageTable = beamUsageTable;
results.figure = performanceFigure;
results.outputFolder = outputFolder;

save(fullfile(outputFolder,"S0_no_RIS_results.mat"), ...
    "results","-v7.3");

disp(summaryTable);
disp(beamUsageTable);
fprintf("S0 results saved in:\n%s\n",outputFolder);
end
