%% ========================================================================
% Frame-Level Performance Comparison
%
% Scenarios:
%   S0: No RIS
%   S1: Authorized RIS
%   S2: U-RIS attack without defense
%   S6: Full RISDefender
%
% This configuration matches the RQ2 destructive-attack experiment.
%
% Outputs:
%   1) SINR versus frame index
%   2) Throughput versus frame index
%   3) PDF and PNG figures
%   4) Consistency checks against RQ2 reference results
%% ========================================================================

clear functions
close all
clc
rehash toolboxcache

%% ========================================================================
% Project path
%% ========================================================================

projectRoot = ...
    "/Users/dron/Downloads/oran_ris_twin_gptoss_testbed";

addpath(genpath(fullfile(projectRoot,"matlab")));

%% ========================================================================
% Base configuration
%% ========================================================================

cfg = defaultConfig;

cfg.channel.backend = "analytic";

cfg.numFrames = 500;
cfg.randomSeed = 31;

if ~isfield(cfg,"output")
    cfg.output = struct();
end

cfg.output.enablePlots = false;

cfg.network.sendRISPackets = false;
cfg.network.sendCSIPackets = false;

%% ========================================================================
% Network geometry
% SAME geometry used in RQ2
%% ========================================================================

cfg.position.oru = [0;0;12];

cfg.position.ris = [20;8;6];

cfg.position.ue = [38;4;1.5];

%% ========================================================================
% O-RU / authorized-RIS hardware
%% ========================================================================

cfg.oru.phaseBits = 5;

cfg.ris.phaseBits = 2;

%% ========================================================================
% U-RIS configuration
% SAME configuration used in RQ2
%% ========================================================================

cfg.untrustedRIS.enabled = true;

cfg.untrustedRIS.controllerKnowsGeometry = true;

%% ------------------------------------------------------------------------
% True U-RIS positions
%% ------------------------------------------------------------------------

cfg.untrustedRIS.positions = [ ...
    28,  30; ...
    17, -15; ...
    10,   9];

%% ------------------------------------------------------------------------
% U-RIS orientations
%% ------------------------------------------------------------------------

cfg.untrustedRIS.orientationsDeg = [ ...
   -120,  70; ...
     25, -15; ...
     15,  10];

M = size(cfg.untrustedRIS.positions,2);

%% ------------------------------------------------------------------------
% U-RIS hardware
%% ------------------------------------------------------------------------

cfg.untrustedRIS.numElements = ...
    400 * ones(1,M);

cfg.untrustedRIS.amplitudeEfficiency = ...
    [0.80 0.75];

cfg.untrustedRIS.reflectionGainLinear = ...
    ones(1,M);

%% ------------------------------------------------------------------------
% Attack interval
%% ------------------------------------------------------------------------

cfg.untrustedRIS.startFrame = ...
    51 * ones(1,M);

cfg.untrustedRIS.stopFrame = ...
    450 * ones(1,M);

%% ------------------------------------------------------------------------
% Attack mode
%% ------------------------------------------------------------------------

attackMode = "destructive";

cfg.untrustedRIS.mode = ...
    repmat(attackMode,1,M);

%% ------------------------------------------------------------------------
% Attack finite phase resolution
%% ------------------------------------------------------------------------

if isfield(cfg.untrustedRIS,"phaseBits")
    cfg.untrustedRIS.phaseBits = 2;
end

%% ========================================================================
% RISDefender configuration
%% ========================================================================

cfg.defense.maximumAllowedMaliciousGainDb = -25;

cfg.defense.minimumPerRISReductionDb = 3;

cfg.defense.maximumDesiredLossDb = 2;

cfg.defense.maximumAuthorizedRISIlluminationLossDb = 2;

cfg.defense.minimumMeasuredRecoveryDb = 0.03;

cfg.defense.measurementNoiseStdDb = 0.02;

cfg.defense.numberOfSelectionRepetitions = 5;

cfg.defense.numberOfValidationRepetitions = 5;

cfg.defense.shortlistSize = 12;

cfg.defense.regularizationParameter = 1e-3;

cfg.defense.maximumPhaseOptimizationSweeps = 4;

cfg.defense.scoreSuppressionWeight = 0.50;

cfg.defense.scoreAuthorizedRISWeight = 0.75;

cfg.defense.scoreCommandCostWeight = 0.04;

%% ========================================================================
% Deterministic candidate strategies
%% ========================================================================

cfg.ablation.strategiesPerRound = 8;

cfg.ablation.minimumAnchorWeight = 0.55;

cfg.ablation.maximumAuthorizedRISWeight = 1.0;

cfg.ablation.minimumNullStrength = 0.20;

cfg.ablation.maximumNullStrength = 1.0;

%% ========================================================================
% Full RISDefender
% Disable all RQ3 ablations
%% ========================================================================

if ~isfield(cfg,"rq3")
    cfg.rq3 = struct();
end

cfg.rq3.geometryOnlySelection = false;

cfg.rq3.disableCoordinateRefinement = false;

cfg.rq3.disableAuthorizedRISPreservation = false;

cfg.rq3.disablePerRISValidation = false;

cfg.rq3.disableIndependentValidation = false;

cfg.rq3.disableFallback = false;

%% ========================================================================
% Validate configuration
%% ========================================================================

assert(isequal(size(cfg.untrustedRIS.positions),[3 M]), ...
    "U-RIS positions must be 3-by-M.");

assert(isequal(size(cfg.untrustedRIS.orientationsDeg),[3 M]), ...
    "U-RIS orientations must be 3-by-M.");

assert(numel(cfg.untrustedRIS.numElements)==M);

assert(numel(cfg.untrustedRIS.amplitudeEfficiency)==M);

assert(numel(cfg.untrustedRIS.reflectionGainLinear)==M);

assert(numel(cfg.untrustedRIS.mode)==M);

assert(numel(cfg.untrustedRIS.startFrame)==M);

assert(numel(cfg.untrustedRIS.stopFrame)==M);

%% ========================================================================
% Output folders
%% ========================================================================

outputRoot = ...
    fullfile( ...
        projectRoot, ...
        "results", ...
        "FrameComparison_RQ2");

if ~isfolder(outputRoot)
    mkdir(outputRoot);
end

s0Folder = ...
    fullfile(outputRoot,"S0_NoRIS");

s126Folder = ...
    fullfile(outputRoot,"S1_S2_S6");

if ~isfolder(s0Folder)
    mkdir(s0Folder);
end

if ~isfolder(s126Folder)
    mkdir(s126Folder);
end

%% ========================================================================
% S0: No RIS
%% ========================================================================

fprintf("\n");
fprintf("============================================================\n");
fprintf(" Running S0: No RIS\n");
fprintf("============================================================\n");

rng(cfg.randomSeed,"twister");

s0Result = ...
    runS0NoRISReferenceStudy( ...
        s0Folder, ...
        cfg);

%% ------------------------------------------------------------------------
% Resolve S0 log
%% ------------------------------------------------------------------------

if isstruct(s0Result) && isfield(s0Result,"logS0")

    logS0 = s0Result.logS0;

elseif isstruct(s0Result) && isfield(s0Result,"log")

    logS0 = s0Result.log;

else

    logS0 = s0Result;

end

assert(isfield(logS0,"sinrDb"), ...
    "Could not find S0 SINR log.");

assert(isfield(logS0,"throughputMbps"), ...
    "Could not find S0 throughput log.");

%% ========================================================================
% S1 / S2 / S6
%% ========================================================================

fprintf("\n");
fprintf("============================================================\n");
fprintf(" Running S1 / S2 / S6\n");
fprintf("============================================================\n");

rng(cfg.randomSeed,"twister");

results = ...
    runS7DeterministicNoLLMAblationStudy( ...
        s126Folder, ...
        cfg);

assert(isfield(results,"logS1"));
assert(isfield(results,"logS2"));
assert(isfield(results,"logNoLLM"));

logS1 = results.logS1;
logS2 = results.logS2;
logS6 = results.logNoLLM;

%% ========================================================================
% Frame index
%% ========================================================================

numFrames = cfg.numFrames;

frame = (1:numFrames).';

%% ========================================================================
% Extract SINR
%% ========================================================================

s0SINR = logS0.sinrDb(:);

s1SINR = logS1.sinrDb(:);

s2SINR = logS2.sinrDb(:);

s6SINR = logS6.sinrDb(:);

%% ========================================================================
% Extract throughput
%% ========================================================================

s0TP = logS0.throughputMbps(:);

s1TP = logS1.throughputMbps(:);

s2TP = logS2.throughputMbps(:);

s6TP = logS6.throughputMbps(:);

%% ========================================================================
% Validate lengths
%% ========================================================================

assert(numel(s0SINR)==numFrames);
assert(numel(s1SINR)==numFrames);
assert(numel(s2SINR)==numFrames);
assert(numel(s6SINR)==numFrames);

assert(numel(s0TP)==numFrames);
assert(numel(s1TP)==numFrames);
assert(numel(s2TP)==numFrames);
assert(numel(s6TP)==numFrames);

%% ========================================================================
% Attack mask
%% ========================================================================

attackStart = 51;

attackStop = 450;

attackMask = ...
    frame >= attackStart & ...
    frame <= attackStop;

assert(sum(attackMask)==400, ...
    "Expected exactly 400 attack-active frames.");

%% ========================================================================
% Attack-active means
%% ========================================================================

meanS0SINR = ...
    mean(s0SINR(attackMask),"omitnan");

meanS1SINR = ...
    mean(s1SINR(attackMask),"omitnan");

meanS2SINR = ...
    mean(s2SINR(attackMask),"omitnan");

meanS6SINR = ...
    mean(s6SINR(attackMask),"omitnan");

meanS0TP = ...
    mean(s0TP(attackMask),"omitnan");

meanS1TP = ...
    mean(s1TP(attackMask),"omitnan");

meanS2TP = ...
    mean(s2TP(attackMask),"omitnan");

meanS6TP = ...
    mean(s6TP(attackMask),"omitnan");

%% ========================================================================
% Print results
%% ========================================================================

fprintf("\n");
fprintf("============================================================\n");
fprintf(" ATTACK-ACTIVE FRAME AVERAGES\n");
fprintf("============================================================\n");

fprintf( ...
    "S0: SINR %.3f dB, TP %.3f Mbps\n", ...
    meanS0SINR, ...
    meanS0TP);

fprintf( ...
    "S1: SINR %.3f dB, TP %.3f Mbps\n", ...
    meanS1SINR, ...
    meanS1TP);

fprintf( ...
    "S2: SINR %.3f dB, TP %.3f Mbps\n", ...
    meanS2SINR, ...
    meanS2TP);

fprintf( ...
    "S6: SINR %.3f dB, TP %.3f Mbps\n", ...
    meanS6SINR, ...
    meanS6TP);

%% ========================================================================
% Expected RQ2 values
%% ========================================================================

expectedS0SINR = 13.088;
expectedS0TP   = 42.951;

expectedS1SINR = 15.431;
expectedS1TP   = 50.733;

expectedS2SINR = 14.720;
expectedS2TP   = 48.362;

expectedS6SINR = 15.214;
expectedS6TP   = 50.011;

fprintf("\n");
fprintf("============================================================\n");
fprintf(" RQ2 CONSISTENCY CHECK\n");
fprintf("============================================================\n");

fprintf( ...
    "S0 SINR: measured %.3f, expected %.3f\n", ...
    meanS0SINR,expectedS0SINR);

fprintf( ...
    "S0 TP:   measured %.3f, expected %.3f\n", ...
    meanS0TP,expectedS0TP);

fprintf( ...
    "S1 SINR: measured %.3f, expected %.3f\n", ...
    meanS1SINR,expectedS1SINR);

fprintf( ...
    "S1 TP:   measured %.3f, expected %.3f\n", ...
    meanS1TP,expectedS1TP);

fprintf( ...
    "S2 SINR: measured %.3f, expected %.3f\n", ...
    meanS2SINR,expectedS2SINR);

fprintf( ...
    "S2 TP:   measured %.3f, expected %.3f\n", ...
    meanS2TP,expectedS2TP);

fprintf( ...
    "S6 SINR: measured %.3f, expected %.3f\n", ...
    meanS6SINR,expectedS6SINR);

fprintf( ...
    "S6 TP:   measured %.3f, expected %.3f\n", ...
    meanS6TP,expectedS6TP);

%% ========================================================================
% Soft validation
%
% Use warnings rather than hard assertions so the plot is still generated
% if small implementation/runtime differences exist.
%% ========================================================================

if abs(meanS0TP-expectedS0TP) > 0.15
    warning("S0 throughput differs from RQ2 reference.");
end

if abs(meanS1TP-expectedS1TP) > 0.15
    warning("S1 throughput differs from RQ2 reference.");
end

if abs(meanS2TP-expectedS2TP) > 0.20
    warning("S2 throughput differs from RQ2 destructive reference.");
end

if abs(meanS6TP-expectedS6TP) > 0.20
    warning("S6 throughput differs from RQ2 RISDefender reference.");
end

if abs(meanS0SINR-expectedS0SINR) > 0.08
    warning("S0 SINR differs from RQ2 reference.");
end

if abs(meanS1SINR-expectedS1SINR) > 0.08
    warning("S1 SINR differs from RQ2 reference.");
end

if abs(meanS2SINR-expectedS2SINR) > 0.10
    warning("S2 SINR differs from RQ2 destructive reference.");
end

if abs(meanS6SINR-expectedS6SINR) > 0.10
    warning("S6 SINR differs from RQ2 RISDefender reference.");
end

%% ========================================================================
% Plot smoothing
%
% 1 = exact frame-level traces
% 5 = 5-frame moving average
%% ========================================================================

smoothWindow = 1;

if smoothWindow > 1

    s0SINRPlot = movmean( ...
        s0SINR, ...
        smoothWindow, ...
        "omitnan");

    s1SINRPlot = movmean( ...
        s1SINR, ...
        smoothWindow, ...
        "omitnan");

    s2SINRPlot = movmean( ...
        s2SINR, ...
        smoothWindow, ...
        "omitnan");

    s6SINRPlot = movmean( ...
        s6SINR, ...
        smoothWindow, ...
        "omitnan");

    s0TPPlot = movmean( ...
        s0TP, ...
        smoothWindow, ...
        "omitnan");

    s1TPPlot = movmean( ...
        s1TP, ...
        smoothWindow, ...
        "omitnan");

    s2TPPlot = movmean( ...
        s2TP, ...
        smoothWindow, ...
        "omitnan");

    s6TPPlot = movmean( ...
        s6TP, ...
        smoothWindow, ...
        "omitnan");

else

    s0SINRPlot = s0SINR;

    s1SINRPlot = s1SINR;

    s2SINRPlot = s2SINR;

    s6SINRPlot = s6SINR;

    s0TPPlot = s0TP;

    s1TPPlot = s1TP;

    s2TPPlot = s2TP;

    s6TPPlot = s6TP;

end

%% ========================================================================
% Figure
%% ========================================================================

fig = figure( ...
    "Color","w", ...
    "Position",[100 80 950 650]);

tl = tiledlayout( ...
    fig, ...
    2,1, ...
    "TileSpacing","compact", ...
    "Padding","compact");

%% ========================================================================
% Panel (a): SINR
%% ========================================================================

ax1 = nexttile(tl,1);

hold(ax1,"on");

allSINR = [ ...
    s0SINRPlot; ...
    s1SINRPlot; ...
    s2SINRPlot; ...
    s6SINRPlot];

sinrMin = min(allSINR,[],"omitnan");

sinrMax = max(allSINR,[],"omitnan");

sinrPad = ...
    0.08 * max( ...
        sinrMax-sinrMin, ...
        1);

sinrLimits = [ ...
    sinrMin-sinrPad, ...
    sinrMax+sinrPad];

%% ------------------------------------------------------------------------
% Attack-region shading
%% ------------------------------------------------------------------------

patch( ...
    ax1, ...
    [attackStart attackStop attackStop attackStart], ...
    [ ...
        sinrLimits(1), ...
        sinrLimits(1), ...
        sinrLimits(2), ...
        sinrLimits(2)], ...
    [0.90 0.90 0.90], ...
    "FaceAlpha",0.35, ...
    "EdgeColor","none", ...
    "HandleVisibility","off");

%% ------------------------------------------------------------------------
% Curves
%% ------------------------------------------------------------------------

plot( ...
    ax1, ...
    frame, ...
    s0SINRPlot, ...
    "-", ...
    "LineWidth",1.25, ...
    "DisplayName","S0: No RIS");

plot( ...
    ax1, ...
    frame, ...
    s1SINRPlot, ...
    "-", ...
    "LineWidth",1.45, ...
    "DisplayName","S1: Authorized RIS");

plot( ...
    ax1, ...
    frame, ...
    s2SINRPlot, ...
    "--", ...
    "LineWidth",1.55, ...
    "DisplayName","S2: U-RIS attack");

plot( ...
    ax1, ...
    frame, ...
    s6SINRPlot, ...
    "-", ...
    "LineWidth",1.85, ...
    "DisplayName","S6: RISDefender");

%% ------------------------------------------------------------------------
% Attack boundaries
%% ------------------------------------------------------------------------

xline( ...
    ax1, ...
    attackStart, ...
    ":", ...
    "Attack starts", ...
    "LineWidth",1.0, ...
    "LabelVerticalAlignment","bottom", ...
    "HandleVisibility","off");

xline( ...
    ax1, ...
    attackStop, ...
    ":", ...
    "Attack ends", ...
    "LineWidth",1.0, ...
    "LabelVerticalAlignment","bottom", ...
    "HandleVisibility","off");

%% ------------------------------------------------------------------------
% Axes
%% ------------------------------------------------------------------------

ylabel(ax1,"SINR (dB)");

xlim(ax1,[1 numFrames]);

ylim(ax1,sinrLimits);

grid(ax1,"on");

box(ax1,"on");

title(ax1,"(a) SINR");

set( ...
    ax1, ...
    "FontName","Times New Roman", ...
    "FontSize",10.5, ...
    "LineWidth",0.8, ...
    "Layer","top");

legend( ...
    ax1, ...
    "Location","southoutside", ...
    "Orientation","horizontal", ...
    "NumColumns",4);

%% ========================================================================
% Panel (b): Throughput
%% ========================================================================

ax2 = nexttile(tl,2);

hold(ax2,"on");

allTP = [ ...
    s0TPPlot; ...
    s1TPPlot; ...
    s2TPPlot; ...
    s6TPPlot];

tpMin = min(allTP,[],"omitnan");

tpMax = max(allTP,[],"omitnan");

tpPad = ...
    0.08 * max( ...
        tpMax-tpMin, ...
        1);

tpLimits = [ ...
    tpMin-tpPad, ...
    tpMax+tpPad];

%% ------------------------------------------------------------------------
% Attack region
%% ------------------------------------------------------------------------

patch( ...
    ax2, ...
    [attackStart attackStop attackStop attackStart], ...
    [ ...
        tpLimits(1), ...
        tpLimits(1), ...
        tpLimits(2), ...
        tpLimits(2)], ...
    [0.90 0.90 0.90], ...
    "FaceAlpha",0.35, ...
    "EdgeColor","none", ...
    "HandleVisibility","off");

%% ------------------------------------------------------------------------
% Curves
%% ------------------------------------------------------------------------

plot( ...
    ax2, ...
    frame, ...
    s0TPPlot, ...
    "-", ...
    "LineWidth",1.25, ...
    "DisplayName","S0: No RIS");

plot( ...
    ax2, ...
    frame, ...
    s1TPPlot, ...
    "-", ...
    "LineWidth",1.45, ...
    "DisplayName","S1: Authorized RIS");

plot( ...
    ax2, ...
    frame, ...
    s2TPPlot, ...
    "--", ...
    "LineWidth",1.55, ...
    "DisplayName","S2: U-RIS attack");

plot( ...
    ax2, ...
    frame, ...
    s6TPPlot, ...
    "-", ...
    "LineWidth",1.85, ...
    "DisplayName","S6: RISDefender");

xline( ...
    ax2, ...
    attackStart, ...
    ":", ...
    "LineWidth",1.0, ...
    "HandleVisibility","off");

xline( ...
    ax2, ...
    attackStop, ...
    ":", ...
    "LineWidth",1.0, ...
    "HandleVisibility","off");

xlabel(ax2,"Frame index");

ylabel(ax2,"Throughput (Mbps)");

xlim(ax2,[1 numFrames]);

ylim(ax2,tpLimits);

grid(ax2,"on");

box(ax2,"on");

title(ax2,"(b) Throughput");

set( ...
    ax2, ...
    "FontName","Times New Roman", ...
    "FontSize",10.5, ...
    "LineWidth",0.8, ...
    "Layer","top");

%% ========================================================================
% Export figure
%% ========================================================================

pdfFile = ...
    fullfile( ...
        outputRoot, ...
        "RISDefender_RQ2_frame_comparison.pdf");

pngFile = ...
    fullfile( ...
        outputRoot, ...
        "RISDefender_RQ2_frame_comparison.png");

exportgraphics( ...
    fig, ...
    pdfFile, ...
    "ContentType","vector");

exportgraphics( ...
    fig, ...
    pngFile, ...
    "Resolution",600);

fprintf("\n");
fprintf("============================================================\n");
fprintf(" FIGURE SAVED\n");
fprintf("============================================================\n");

fprintf("%s\n",pdfFile);

fprintf("%s\n",pngFile);

%% ========================================================================
% Save frame-level data
%% ========================================================================

frameTable = table( ...
    frame, ...
    s0SINR, ...
    s1SINR, ...
    s2SINR, ...
    s6SINR, ...
    s0TP, ...
    s1TP, ...
    s2TP, ...
    s6TP, ...
    'VariableNames',{ ...
        'Frame', ...
        'S0SINRDb', ...
        'S1SINRDb', ...
        'S2SINRDb', ...
        'S6SINRDb', ...
        'S0TPMbps', ...
        'S1TPMbps', ...
        'S2TPMbps', ...
        'S6TPMbps'});

writetable( ...
    frameTable, ...
    fullfile( ...
        outputRoot, ...
        "RISDefender_RQ2_frame_comparison.csv"));

save( ...
    fullfile( ...
        outputRoot, ...
        "RISDefender_RQ2_frame_comparison.mat"), ...
    "frameTable", ...
    "cfg", ...
    "logS0", ...
    "logS1", ...
    "logS2", ...
    "logS6", ...
    "results", ...
    "-v7.3");

fprintf("\nFrame-level data saved.\n");

%% ========================================================================
% Final attack impact / recovery summary
%% ========================================================================

tpAttackLoss = ...
    meanS1TP - ...
    meanS2TP;

tpRecovery = ...
    meanS6TP - ...
    meanS2TP;

sinrAttackLoss = ...
    meanS1SINR - ...
    meanS2SINR;

sinrRecovery = ...
    meanS6SINR - ...
    meanS2SINR;

fprintf("\n");
fprintf("============================================================\n");
fprintf(" ATTACK / DEFENSE SUMMARY\n");
fprintf("============================================================\n");

fprintf( ...
    "Attack TP loss:      %.3f Mbps\n", ...
    tpAttackLoss);

fprintf( ...
    "RISDefender TP gain: %.3f Mbps\n", ...
    tpRecovery);

fprintf( ...
    "Attack SINR loss:    %.3f dB\n", ...
    sinrAttackLoss);

fprintf( ...
    "RISDefender SINR gain: %.3f dB\n", ...
    sinrRecovery);

if tpAttackLoss > 0

    fprintf( ...
        "TP recovery:        %.2f %%\n", ...
        100*tpRecovery/tpAttackLoss);

end

if sinrAttackLoss > 0

    fprintf( ...
        "SINR recovery:      %.2f %%\n", ...
        100*sinrRecovery/sinrAttackLoss);

end