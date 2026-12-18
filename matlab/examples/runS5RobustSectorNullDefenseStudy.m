function results = runS5RobustSectorNullDefenseStudy(outputFolder,cfg)
%RUNS5ROBUSTSECTORNULLDEFENSESTUDY Robust angular-sector null defense.
%
% S5 uses exact malicious-RIS center locations and suppresses a rectangular
% azimuth/elevation guard sector around each direction. The sector accounts
% for array calibration, finite phase resolution, beam squint, and small
% geometry changes. It reuses the baseline-anchored 64-element engine from
% runS4PointNullDefenseStudy.

arguments
    outputFolder (1,1) string = fullfile( ...
        pwd,"results","S5_robust_sector_null_defense")
    cfg (1,1) struct = struct()
end

if isempty(fieldnames(cfg))
    cfg = defaultS5Config();
end

assert(~isempty(which("runS4PointNullDefenseStudy")), ...
    "oranRIS:MissingS4Engine", ...
    "Required function is missing: runS4PointNullDefenseStudy");

% Exact center locations are known. The guard sector models implementation
% uncertainty rather than malicious-location uncertainty.
cfg.defense.sectorHalfWidthDeg = 3;
cfg.defense.sectorGridStepDeg = 1;

results = runS4PointNullDefenseStudy(outputFolder,cfg);

results.scenarioID = "S5";
results.configS5 = results.configS4;
results.logS5 = results.logS4;

results.summaryTable.scenarioID(3) = "S5";
results.summaryTable.scenario(3) = "Robust sector-null defense";

oldDefenseNames = string(results.defenseTable.Properties.VariableNames);
newDefenseNames = replace(oldDefenseNames,"S4","S5");
results.defenseTable = renamevars( ...
    results.defenseTable,oldDefenseNames,newDefenseNames);

if ismember("S4PointNullGainDb", ...
        string(results.nullTable.Properties.VariableNames))
    results.nullTable = renamevars(results.nullTable, ...
        "S4PointNullGainDb","S5SectorCenterGainDb");
end

results.sectorHalfWidthDeg = cfg.defense.sectorHalfWidthDeg;
results.sectorGridStepDeg = cfg.defense.sectorGridStepDeg;
results.sectorPointCount = ...
    size(results.logS5.sectorSteeringMatrix,2);
results.outputFolder = outputFolder;

if isgraphics(results.figure)
    results.figure.Name = "S5 Robust Sector-Null Defense";
    exportgraphics(results.figure, ...
        fullfile(outputFolder,"S5_robust_sector_null_defense.png"), ...
        Resolution=300);
    exportgraphics(results.figure, ...
        fullfile(outputFolder,"S5_robust_sector_null_defense.pdf"), ...
        ContentType="vector");
    savefig(results.figure,fullfile(outputFolder, ...
        "S5_robust_sector_null_defense.fig"));
end

writetable(results.summaryTable, ...
    fullfile(outputFolder,"S1_S2_S5_summary.csv"));
writetable(results.defenseTable, ...
    fullfile(outputFolder,"S5_defense_effect.csv"));
writetable(results.nullTable, ...
    fullfile(outputFolder,"S5_sector_centers.csv"));
writetable(results.pairedTable, ...
    fullfile(outputFolder,"S5_paired_frames.csv"));

save(fullfile(outputFolder,"S5_robust_sector_null_results.mat"), ...
    "results","-v7.3");

disp(results.summaryTable);
disp(results.defenseTable);
disp(results.nullTable);
fprintf("S5 results saved in:\n%s\n",outputFolder);
end

function cfg = defaultS5Config()
cfg = defaultConfig;
cfg.channel.backend = "analytic";
cfg.numFrames = 500;
cfg.randomSeed = 31;
cfg.position.oru = [0;0;12];
cfg.position.ris = [20;8;6];
cfg.position.ue = [38;4;1.5];
cfg.position.activeUEIndex = 1;
cfg.untrustedRIS.controllerKnowsGeometry = true;
cfg.untrustedRIS.positions = [25 30;10 -4;7 7];
cfg.untrustedRIS.orientationsDeg = [-105 80;15 -10;5 5];
cfg.untrustedRIS.numElements = [400 400];
cfg.untrustedRIS.amplitudeEfficiency = [0.80 0.80];
cfg.untrustedRIS.reflectionGainLinear = [1.0 1.0];
cfg.untrustedRIS.mode = ["destructive" "destructive"];
cfg.untrustedRIS.startFrame = [151 151];
cfg.untrustedRIS.stopFrame = [350 350];
cfg.network.sendRISPackets = false;
cfg.network.sendCSIPackets = false;
end
