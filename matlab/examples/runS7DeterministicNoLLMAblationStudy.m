function results = runS7DeterministicNoLLMAblationStudy(outputFolder,cfg)
%RUNS7DETERMINISTICNOLLMABLATIONSTUDY Deterministic no-LLM ablation.
%
% Implements the deterministic per-RIS-validated beam-synthesis algorithm:
% fixed tradeoff configurations -> regularized directional suppression ->
% hardware projection/refinement -> per-RIS geometry screening -> Top-K
% CSI-RS selection -> separate serving-vs-candidate validation.
%
% Required companion:
%   runS6ProposedJointOptimizationStudy.m

arguments
    outputFolder (1,1) string = fullfile( ...
        pwd,"results","S7_no_LLM_ablation")
    cfg (1,1) struct = struct()
end

assert(~isempty(which("runS6ProposedJointOptimizationStudy")), ...
    "oranRIS:MissingS6Runner", ...
    "Required function is missing: runS6ProposedJointOptimizationStudy");

if isempty(fieldnames(cfg))
    cfg = defaultNoLLMConfig();
end
cfg = installNoLLMDefaults(cfg);
assert(lower(string(cfg.channel.backend))=="analytic", ...
    "oranRIS:NoLLMRequiresAnalyticBackend", ...
    'The no-LLM ablation requires cfg.channel.backend="analytic".');

if ~isfolder(outputFolder)
    mkdir(outputFolder);
end

% One predefined deterministic strategy set is used by the runtime xApp.
% There is no retrospective round selection.
strategies = buildDeterministicStrategySet(cfg);
cfgRun = cfg;
cfgRun.llm.enabled = false;
cfgRun.defense.includeDeterministicCandidates = false;
cfgRun.defense.deterministicStrategies = strategies;
if isfield(cfgRun.defense,"llmStrategies")
    cfgRun.defense = rmfield(cfgRun.defense,"llmStrategies");
end

currentResults = runS6ProposedJointOptimizationStudy(outputFolder,cfgRun);
logS1 = currentResults.logS1;
logS2 = currentResults.logS2;
logNoLLM = currentResults.logS6;
attackMask = logical(currentResults.attackMask(:));

summaryTable = currentResults.summaryTable;
summaryTable.scenarioID(3) = "S7-D";
summaryTable.scenario(3) = "Deterministic no-LLM ablation";
if ismember("controlMethod",string(summaryTable.Properties.VariableNames))
    summaryTable.controlMethod(3) = ...
        "Deterministic per-RIS-validated beam synthesis";
end

defenseTable = currentResults.defenseTable;
defenseTable.Properties.VariableNames = replaceNames( ...
    defenseTable.Properties.VariableNames,"S6","S7D");
defenseTable.LLMUsed = false;
defenseTable.DeterministicStrategyCount = numel(strategies);
if ismember("DeterministicCandidateProbedFramePercent", ...
        string(defenseTable.Properties.VariableNames))
    defenseTable.DeterministicCandidateProbedFramePercent = ...
        100*mean(logNoLLM.shortlistCandidateCount(attackMask)>0);
end
if ismember("DeterministicGeneratedWeightsAppliedPercent", ...
        string(defenseTable.Properties.VariableNames))
    defenseTable.DeterministicGeneratedWeightsAppliedPercent = ...
        100*mean(logNoLLM.commandAccepted(attackMask));
end

nullTable = currentResults.nullTable;
nullTable.Properties.VariableNames = replaceNames( ...
    nullTable.Properties.VariableNames,"S6","S7D");
pairedTable = currentResults.pairedTable;
pairedTable.Properties.VariableNames = replaceNames( ...
    pairedTable.Properties.VariableNames,"S6","S7D");
if ismember("DeterministicCandidateProbed", ...
        string(pairedTable.Properties.VariableNames))
    pairedTable.DeterministicCandidateProbed = ...
        attackMask & logNoLLM.shortlistCandidateCount>0;
end
if ismember("DeterministicGeneratedWeightsApplied", ...
        string(pairedTable.Properties.VariableNames))
    pairedTable.DeterministicGeneratedWeightsApplied = ...
        logNoLLM.commandAccepted;
end

enablePlots = true;
if isfield(cfgRun,"output") && isstruct(cfgRun.output) && ...
        isfield(cfgRun.output,"enablePlots")
    enablePlots = logical(cfgRun.output.enablePlots);
end

if enablePlots
    comparisonFigure = createNoLLMFigure( ...
        logS1,logS2,logNoLLM,attackMask,defenseTable);
    exportgraphics(comparisonFigure, ...
        fullfile(outputFolder,"S7_deterministic_no_LLM_ablation.png"), ...
        Resolution=300);
    exportgraphics(comparisonFigure, ...
        fullfile(outputFolder,"S7_deterministic_no_LLM_ablation.pdf"), ...
        ContentType="vector");
    savefig(comparisonFigure,fullfile(outputFolder, ...
        "S7_deterministic_no_LLM_ablation.fig"));
else
    comparisonFigure = [];
end

writetable(summaryTable,fullfile(outputFolder,"S1_S2_S7D_summary.csv"));
writetable(defenseTable,fullfile(outputFolder,"S7D_defense_effect.csv"));
writetable(nullTable,fullfile(outputFolder,"S7D_malicious_gains.csv"));
writetable(nullTable,fullfile(outputFolder,"S7D_per_RIS_validation.csv"));
writetable(pairedTable,fullfile(outputFolder,"S7D_paired_frames.csv"));
writeStrategyFile(outputFolder,strategies,defenseTable);

results = struct();
results.scenarioID = "S7-D";
results.config = cfgRun;
results.LLMUsed = false;
results.strategySource = "fixed-deterministic-set";
results.strategies = strategies;
results.summaryTable = summaryTable;
results.defenseTable = defenseTable;
results.nullTable = nullTable;
results.perRISResultsTable = nullTable;
results.maximumAllowedMaliciousGainDb = ...
    cfgRun.defense.maximumAllowedMaliciousGainDb;
results.minimumPerRISReductionDb = ...
    cfgRun.defense.minimumPerRISReductionDb;
results.pairedTable = pairedTable;
results.logS1 = logS1;
results.logS2 = logS2;
results.logNoLLM = logNoLLM;
results.attackMask = attackMask;
results.ueLocationAvailableToController = false;
results.outputFolder = outputFolder;
results.figure = comparisonFigure;

resultsToSave = results;
resultsToSave.figure = [];
save(fullfile(outputFolder,"S7_deterministic_no_LLM_results.mat"), ...
    "resultsToSave","-v7.3");

disp(summaryTable);
disp(defenseTable);
disp(nullTable);
fprintf("Deterministic strategies: %d\n",numel(strategies));
fprintf("No-LLM results saved in:\n%s\n",outputFolder);
end

function cfg = defaultNoLLMConfig()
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

function cfg = installNoLLMDefaults(cfg)
cfg = setDefault(cfg,"llm","enabled",false);
cfg = setDefault(cfg,"ablation","strategiesPerRound",12);
cfg = setDefault(cfg,"ablation","minimumAnchorWeight",0.55);
cfg = setDefault(cfg,"ablation","maximumAuthorizedRISWeight",1.0);
cfg = setDefault(cfg,"ablation","minimumNullStrength",0.20);
cfg = setDefault(cfg,"ablation","maximumNullStrength",1.0);
cfg = setDefault(cfg,"defense","maximumCandidateCount",256);
cfg = setDefault(cfg,"defense","shortlistSize",12);
cfg = setDefault(cfg,"defense", ...
    "maximumAllowedMaliciousGainDb",-25.0);
cfg = setDefault(cfg,"defense","minimumPerRISReductionDb",3.0);
cfg = setDefault(cfg,"defense","maximumDesiredLossDb",2.0);
cfg = setDefault(cfg,"defense", ...
    "maximumAuthorizedRISIlluminationLossDb",2.0);
cfg = setDefault(cfg,"defense","scoreSuppressionWeight",0.50);
cfg = setDefault(cfg,"defense","scoreAuthorizedRISWeight",0.75);
cfg = setDefault(cfg,"defense","scoreCommandCostWeight",0.04);
cfg = setDefault(cfg,"defense","minimumMeasuredRecoveryDb",0.03);
cfg = setDefault(cfg,"defense","measurementNoiseStdDb",0.02);
cfg = setDefault(cfg,"defense","numberOfSelectionRepetitions",5);
cfg = setDefault(cfg,"defense","numberOfValidationRepetitions",5);
cfg = setDefault(cfg,"defense","regularizationParameter",1e-3);
cfg = setDefault(cfg,"defense","includeDeterministicCandidates",false);
cfg = setDefault(cfg,"defense","maximumPhaseOptimizationSweeps",4);

assert(cfg.ablation.strategiesPerRound>=1 && ...
    mod(cfg.ablation.strategiesPerRound,1)==0);
assert(cfg.ablation.minimumAnchorWeight>=0 && ...
    cfg.ablation.minimumAnchorWeight<=1);
assert(cfg.ablation.maximumAuthorizedRISWeight>=0);
assert(cfg.ablation.minimumNullStrength>=0 && ...
    cfg.ablation.minimumNullStrength<=1);
assert(cfg.ablation.maximumNullStrength>= ...
    cfg.ablation.minimumNullStrength && ...
    cfg.ablation.maximumNullStrength<=1);
end

function cfg = setDefault(cfg,group,name,value)
if ~isfield(cfg,group)
    cfg.(group) = struct();
end
if ~isfield(cfg.(group),name)
    cfg.(group).(name) = value;
end
end

function strategies = buildDeterministicStrategySet(cfg)
%BUILDDETERMINISTICSTRATEGYSET Fixed, reproducible coefficient lattice.
numberOfStrategies = cfg.ablation.strategiesPerRound;
anchorLevels = linspace(1,cfg.ablation.minimumAnchorWeight,numberOfStrategies);
authorizedLevels = linspace(0, ...
    cfg.ablation.maximumAuthorizedRISWeight,numberOfStrategies);
nullLevels = linspace(cfg.ablation.minimumNullStrength, ...
    cfg.ablation.maximumNullStrength,numberOfStrategies);
if numberOfStrategies==1
    permutation = 1;
else
    permutation = numberOfStrategies:-1:1;
end
strategies = repmat(struct( ...
    "codebookAnchorWeight",1.0, ...
    "authorizedRISWeight",0.0, ...
    "nullStrength",0.0),numberOfStrategies,1);
for k = 1:numberOfStrategies
    strategies(k).codebookAnchorWeight = anchorLevels(k);
    strategies(k).authorizedRISWeight = authorizedLevels(permutation(k));
    strategies(k).nullStrength = nullLevels(k);
end
end

function writeStrategyFile(outputFolder,strategies,defenseTable)
record = struct();
record.source = "fixed-deterministic-set";
record.LLMUsed = false;
record.strategies = strategies;
record.defenseMetrics = table2struct(defenseTable);
filePath = fullfile(outputFolder,"S7D_deterministic_strategies.json");
fileID = fopen(filePath,"w");
assert(fileID>=0,"oranRIS:StrategyFileOpenFailed", ...
    "Could not open deterministic strategy file for writing.");
cleanup = onCleanup(@() fclose(fileID)); %#ok<NASGU>
fwrite(fileID,jsonencode(record,PrettyPrint=true),"char");
end

function names = replaceNames(names,oldText,newText)
names = reshape(string(names),1,[]);
names = replace(names,string(oldText),string(newText));
names = replace(names,"LLM","Deterministic");
assert(all(~ismissing(names) & strlength(names)>0), ...
    "oranRIS:InvalidRenamedTableVariable", ...
    "A renamed table variable is empty or missing.");
names = matlab.lang.makeUniqueStrings(names);
end

function fig = createNoLLMFigure( ...
        logS1,logS2,logNoLLM,attackMask,defenseTable)
fig = figure(Name="Deterministic No-LLM Ablation", ...
    Color="white",Position=[100 100 1450 780]);
layout = tiledlayout(fig,2,2, ...
    TileSpacing="compact",Padding="compact");
title(layout, ...
    "Deterministic per-RIS-validated beam synthesis", ...
    FontSize=16,FontWeight="bold");

ax1 = nexttile(layout);
hold(ax1,"on");
plot(ax1,logS1.frame,logS1.sinrDb, ...
    Color=[0.10 0.55 0.28],LineWidth=1.1, ...
    DisplayName="S1 legitimate RIS");
plot(ax1,logS2.frame,logS2.sinrDb, ...
    Color=[0.84 0.18 0.18],LineWidth=1.1, ...
    DisplayName="S2 no defense");
plot(ax1,logNoLLM.frame,logNoLLM.sinrDb, ...
    Color=[0.45 0.20 0.75],LineWidth=1.3, ...
    DisplayName="S7-D deterministic");
hold(ax1,"off");
grid(ax1,"on");
xlabel(ax1,"Frame");
ylabel(ax1,"SINR (dB)");
title(ax1,"Paired physical-channel SINR");
legend(ax1,Location="best");

ax2 = nexttile(layout);
recovery = logNoLLM.sinrDb(:)-logS2.sinrDb(:);
plot(ax2,logNoLLM.frame,recovery, ...
    Color=[0.45 0.20 0.75],LineWidth=1.1);
yline(ax2,0,"k-");
grid(ax2,"on");
xlabel(ax2,"Frame");
ylabel(ax2,"SINR recovery (dB)");
title(ax2,"Recovery over S2 serving-command replay");

ax3 = nexttile(layout);
hold(ax3,"on");
plot(ax3,logNoLLM.frame,logNoLLM.feasibleCandidateCount, ...
    LineWidth=1.1,DisplayName="Feasible");
plot(ax3,logNoLLM.frame,logNoLLM.shortlistCandidateCount, ...
    LineWidth=1.1,DisplayName="Shortlisted");
hold(ax3,"off");
grid(ax3,"on");
xlabel(ax3,"Frame");
ylabel(ax3,"Candidate count");
title(ax3,"Geometry screening and Top-K shortlist");
legend(ax3,Location="best");

ax4 = nexttile(layout);
axis(ax4,"off");
text(ax4,0.02,0.82,sprintf("Recovery: %.3f dB", ...
    defenseTable.S7DSINRRecoveryDb),FontSize=13);
text(ax4,0.02,0.62,sprintf("Mitigation: %.2f%%%%", ...
    defenseTable.S7DMitigationPercent),FontSize=13);
text(ax4,0.02,0.42,sprintf("Accepted commands: %.2f%%%%", ...
    defenseTable.AcceptedCommandPercent),FontSize=13);
text(ax4,0.02,0.22,sprintf("Fallback: %.2f%%%%", ...
    defenseTable.FallbackPercent),FontSize=13);
text(ax4,0.02,0.06,"LLM calls: 0",FontSize=13);
title(ax4,"No-LLM result");

for axesHandle = [ax1 ax2 ax3]
    axesHandle.Toolbar.Visible = "off";
end

if ~any(attackMask)
    warning("oranRIS:NoLLMNoAttackFrames", ...
        "The configured experiment contains no attack-active frames.");
end
end
