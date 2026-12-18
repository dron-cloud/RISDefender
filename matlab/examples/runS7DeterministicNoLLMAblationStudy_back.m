function results = runS7DeterministicNoLLMAblationStudy(outputFolder,cfg)
%RUNS7DETERMINISTICNOLLMABLATIONSTUDY Matched no-LLM S7 ablation.
%
% This experiment preserves the S7 numerical beam-synthesis, hardware
% projection, coordinate-ascent refinement, geometric feasibility checks,
% CSI-RS probing, UE-SINR acceptance, and safe-command fallback. The only
% removed component is GPT-OSS. A fixed deterministic coefficient schedule
% supplies codebookAnchorWeight, authorizedRISWeight, and nullStrength.
%
% Required companion:
%   runS6ProposedJointOptimizationStudy.m
%
% Example:
%   cfgNoLLM = defaultConfig;
%   cfgNoLLM.channel.backend = "analytic";
%   resultsNoLLM = runS7DeterministicNoLLMAblationStudy( ...
%       fullfile(projectRoot,"results","S7_no_LLM_ablation"),cfgNoLLM);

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

numberOfRounds = cfg.ablation.numberOfRounds;
strategiesPerRound = cfg.ablation.strategiesPerRound;
strategySchedule = buildDeterministicStrategySchedule( ...
    numberOfRounds,strategiesPerRound,cfg);

roundResults = cell(numberOfRounds,1);
roundStrategies = cell(numberOfRounds,1);
roundNumber = (1:numberOfRounds).';
strategyCount = zeros(numberOfRounds,1);
sinrRecoveryDb = nan(numberOfRounds,1);
mitigationPercent = nan(numberOfRounds,1);
acceptedCommandPercent = nan(numberOfRounds,1);
fallbackPercent = nan(numberOfRounds,1);
meanNullReductionDb = nan(numberOfRounds,1);
meanEffectiveMinimumNullReductionDb = nan(numberOfRounds,1);
meanBestProbedRecoveryDb = nan(numberOfRounds,1);
meanFeasibleCandidateCount = nan(numberOfRounds,1);
meanShortlistCandidateCount = nan(numberOfRounds,1);
p95ControlLatencyMs = nan(numberOfRounds,1);
roundRuntimeSeconds = nan(numberOfRounds,1);

bestRound = 0;
bestRecoveryDb = 0;
bestResults = struct();

for roundIndex = 1:numberOfRounds
    fprintf("No-LLM deterministic round %d/%d...\n", ...
        roundIndex,numberOfRounds);

    strategies = strategySchedule{roundIndex};
    roundStrategies{roundIndex} = strategies;
    strategyCount(roundIndex) = numel(strategies);

    cfgRound = cfg;
    cfgRound.llm.enabled = false;
    cfgRound.defense.includeDeterministicCandidates = false;

    % runS6 treats entries in this field as externally supplied strategy
    % coefficients. In this ablation they are deterministic, not LLM output.
    cfgRound.defense.llmStrategies = strategies;

    roundFolder = fullfile(outputFolder, ...
        sprintf("round_%02d",roundIndex));
    timerValue = tic;
    currentResults = runS6ProposedJointOptimizationStudy( ...
        roundFolder,cfgRound);
    roundRuntimeSeconds(roundIndex) = toc(timerValue);
    roundResults{roundIndex} = currentResults;

    row = currentResults.defenseTable;
    sinrRecoveryDb(roundIndex) = row.S6SINRRecoveryDb;
    mitigationPercent(roundIndex) = row.S6MitigationPercent;
    acceptedCommandPercent(roundIndex) = row.AcceptedCommandPercent;
    fallbackPercent(roundIndex) = row.FallbackPercent;
    meanNullReductionDb(roundIndex) = row.MeanNullReductionDb;
    meanEffectiveMinimumNullReductionDb(roundIndex) = ...
        row.MeanEffectiveMinimumNullReductionDb;
    meanBestProbedRecoveryDb(roundIndex) = ...
        row.MeanBestProbedRecoveryDb;
    meanFeasibleCandidateCount(roundIndex) = ...
        row.MeanFeasibleCandidateCount;
    meanShortlistCandidateCount(roundIndex) = ...
        row.MeanShortlistCandidateCount;
    p95ControlLatencyMs(roundIndex) = row.P95ControlLatencyMs;

    writeRoundStrategyFile( ...
        outputFolder,roundIndex,strategies,currentResults);

    if isfinite(sinrRecoveryDb(roundIndex)) && ...
            sinrRecoveryDb(roundIndex)>bestRecoveryDb+1e-12
        bestRecoveryDb = sinrRecoveryDb(roundIndex);
        bestRound = roundIndex;
        bestResults = currentResults;
    end
end

if bestRound==0
    warning("oranRIS:NoLLMNoAcceptedRound", ...
        ['No deterministic candidate produced positive aggregate recovery. ' ...
        'The verified safe-command result is returned.']);
    [bestRound,bestResults] = selectFallbackRound( ...
        roundResults,sinrRecoveryDb);
end

roundTable = table(roundNumber,strategyCount,sinrRecoveryDb, ...
    mitigationPercent,acceptedCommandPercent,fallbackPercent, ...
    meanNullReductionDb,meanEffectiveMinimumNullReductionDb, ...
    meanBestProbedRecoveryDb,meanFeasibleCandidateCount, ...
    meanShortlistCandidateCount,p95ControlLatencyMs, ...
    roundRuntimeSeconds, ...
    'VariableNames',{ ...
    'Round','StrategyCount','SINRRecoveryDb','MitigationPercent', ...
    'AcceptedCommandPercent','FallbackPercent', ...
    'MeanNullReductionDb','MeanEffectiveMinimumNullReductionDb', ...
    'MeanBestProbedRecoveryDb','MeanFeasibleCandidateCount', ...
    'MeanShortlistCandidateCount','P95ControllerLatencyMs', ...
    'RoundRuntimeSeconds'});

logS1 = bestResults.logS1;
logS2 = bestResults.logS2;
logNoLLM = relabelNoLLMLog(bestResults.logS6);
attackMask = logical(bestResults.attackMask(:));

summaryTable = bestResults.summaryTable;
summaryTable.scenarioID(3) = "S7-D";
summaryTable.scenario(3) = "Deterministic no-LLM ablation";
if ismember("controlMethod",string(summaryTable.Properties.VariableNames))
    summaryTable.controlMethod(3) = ...
        "Fixed coefficient grid plus numerical beam optimization";
end

defenseTable = bestResults.defenseTable;
defenseTable.Properties.VariableNames = replaceNames( ...
    defenseTable.Properties.VariableNames,"S6","S7D");
defenseTable.BestDeterministicRound = bestRound;
defenseTable.LLMUsed = false;
defenseTable.DeterministicStrategyCount = ...
    strategyCount(max(bestRound,1));
defenseTable.MatchedSearchRounds = numberOfRounds;

nullTable = bestResults.nullTable;
nullTable.Properties.VariableNames = replaceNames( ...
    nullTable.Properties.VariableNames,"S6","S7D");

pairedTable = bestResults.pairedTable;
pairedTable.Properties.VariableNames = replaceNames( ...
    pairedTable.Properties.VariableNames,"S6","S7D");

comparisonFigure = createNoLLMFigure( ...
    logS1,logS2,logNoLLM,attackMask,roundTable,bestRound,defenseTable);

exportgraphics(comparisonFigure, ...
    fullfile(outputFolder,"S7_deterministic_no_LLM_ablation.png"), ...
    Resolution=300);
exportgraphics(comparisonFigure, ...
    fullfile(outputFolder,"S7_deterministic_no_LLM_ablation.pdf"), ...
    ContentType="vector");
savefig(comparisonFigure,fullfile(outputFolder, ...
    "S7_deterministic_no_LLM_ablation.fig"));

writetable(summaryTable,fullfile(outputFolder, ...
    "S1_S2_S7D_summary.csv"));
writetable(defenseTable,fullfile(outputFolder, ...
    "S7D_defense_effect.csv"));
writetable(nullTable,fullfile(outputFolder, ...
    "S7D_malicious_gains.csv"));
writetable(nullTable,fullfile(outputFolder, ...
    "S7D_per_RIS_validation.csv"));
writetable(roundTable,fullfile(outputFolder, ...
    "S7D_deterministic_rounds.csv"));
writetable(pairedTable,fullfile(outputFolder, ...
    "S7D_paired_frames.csv"));

results = struct();
results.scenarioID = "S7-D";
results.config = cfg;
results.LLMUsed = false;
results.strategySource = "fixed-deterministic-schedule";
results.bestRound = bestRound;
results.strategySchedule = strategySchedule;
results.roundResults = roundResults;
results.roundTable = roundTable;
results.summaryTable = summaryTable;
results.defenseTable = defenseTable;
results.nullTable = nullTable;
results.perRISResultsTable = nullTable;
results.maximumAllowedMaliciousGainDb = ...
    cfg.defense.maximumAllowedMaliciousGainDb;
results.minimumPerRISReductionDb = ...
    cfg.defense.minimumPerRISReductionDb;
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
resultsToSave.roundResults = stripRoundFigures(roundResults);
save(fullfile(outputFolder,"S7_deterministic_no_LLM_results.mat"), ...
    "resultsToSave","-v7.3");

disp(summaryTable);
disp(defenseTable);
disp(nullTable);
disp(roundTable);
fprintf("Best deterministic round: %d\n",bestRound);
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
cfg = setDefault(cfg,"ablation","numberOfRounds",3);
cfg = setDefault(cfg,"ablation","strategiesPerRound",8);
cfg = setDefault(cfg,"ablation","minimumAnchorWeight",0.55);
cfg = setDefault(cfg,"ablation","maximumAuthorizedRISWeight",1.0);
cfg = setDefault(cfg,"ablation","minimumNullStrength",0.20);
cfg = setDefault(cfg,"ablation","maximumNullStrength",1.0);
cfg = setDefault(cfg,"defense","numberOfTradeoffPoints",21);
cfg = setDefault(cfg,"defense","maximumCandidateCount",256);
cfg = setDefault(cfg,"defense","shortlistSize",12);
cfg = setDefault(cfg,"defense","minimumNullReductionDb",0.10);
cfg = setDefault(cfg,"defense", ...
    "maximumAllowedMaliciousGainDb",-25.0);
cfg = setDefault(cfg,"defense", ...
    "minimumPerRISReductionDb",3.0);
cfg = setDefault(cfg,"defense","maximumDesiredLossDb",2.0);
cfg = setDefault(cfg,"defense", ...
    "maximumAuthorizedRISIlluminationLossDb",2.0);
cfg = setDefault(cfg,"defense","nullPenaltyWeight",0.50);
cfg = setDefault(cfg,"defense","authorizedRISWeight",0.75);
cfg = setDefault(cfg,"defense","minimumMeasuredRecoveryDb",0.03);
cfg = setDefault(cfg,"defense","measurementNoiseStdDb",0.02);
cfg = setDefault(cfg,"defense","numberOfProbeRepetitions",5);
cfg = setDefault(cfg,"defense","regularizationParameter",1e-3);
cfg = setDefault(cfg,"defense","includeDeterministicCandidates",false);
cfg = setDefault(cfg,"defense","maximumPhaseOptimizationSweeps",4);
cfg = setDefault(cfg,"defense","minimumFeasibleCandidateCount",4);

assert(cfg.ablation.numberOfRounds>=1 && ...
    mod(cfg.ablation.numberOfRounds,1)==0);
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

function schedule = buildDeterministicStrategySchedule( ...
        numberOfRounds,strategiesPerRound,cfg)
% Fixed lattice, not random sampling. Later rounds progressively emphasize
% malicious-direction suppression while retaining diverse desired-link and
% authorized-RIS weights within every round.

schedule = cell(numberOfRounds,1);
anchorMinimum = cfg.ablation.minimumAnchorWeight;
authorizedMaximum = cfg.ablation.maximumAuthorizedRISWeight;
nullMinimum = cfg.ablation.minimumNullStrength;
nullMaximum = cfg.ablation.maximumNullStrength;

anchorLevels = linspace(1,anchorMinimum,strategiesPerRound);
authorizedLevels = linspace(0,authorizedMaximum,strategiesPerRound);
if strategiesPerRound==1
    permutation = 1;
else
    permutation = mod((0:strategiesPerRound-1)*3, ...
        strategiesPerRound)+1;
    if numel(unique(permutation))<strategiesPerRound
        permutation = strategiesPerRound:-1:1;
    end
end

for roundIndex = 1:numberOfRounds
    if numberOfRounds==1
        roundFraction = 0.5;
    else
        roundFraction = (roundIndex-1)/(numberOfRounds-1);
    end
    nullCenter = nullMinimum+ ...
        roundFraction*(nullMaximum-nullMinimum);
    nullHalfWidth = 0.15*(nullMaximum-nullMinimum);
    nullLevels = linspace( ...
        max(nullMinimum,nullCenter-nullHalfWidth), ...
        min(nullMaximum,nullCenter+nullHalfWidth), ...
        strategiesPerRound);

    strategies = repmat(struct( ...
        "codebookAnchorWeight",1.0, ...
        "authorizedRISWeight",0.0, ...
        "nullStrength",0.0),strategiesPerRound,1);

    for strategyIndex = 1:strategiesPerRound
        strategies(strategyIndex).codebookAnchorWeight = ...
            anchorLevels(strategyIndex);
        strategies(strategyIndex).authorizedRISWeight = ...
            authorizedLevels(permutation(strategyIndex));
        strategies(strategyIndex).nullStrength = ...
            nullLevels(strategyIndex);
    end
    schedule{roundIndex} = strategies;
end
end

function log = relabelNoLLMLog(log)
if isfield(log,"candidateSource")
    selected = log.candidateSource=="LLM-generated" | ...
        contains(log.candidateSource,"LLM");
    log.candidateSource(selected) = "deterministic-grid";
end
if isfield(log,"safetyStatus")
    selected = contains(log.safetyStatus,"LLM");
    log.safetyStatus(selected) = "deterministic-candidate-CSI-RS-validated";
end
if isfield(log,"llmStrategyIndex")
    log.deterministicStrategyIndex = log.llmStrategyIndex;
end
if isfield(log,"llmCandidateProbed")
    log.deterministicCandidateProbed = log.llmCandidateProbed;
end
if isfield(log,"llmGeneratedWeightsApplied")
    log.deterministicWeightsApplied = log.llmGeneratedWeightsApplied;
end
end

function names = replaceNames(names,oldText,newText)
% Table.Properties.VariableNames requires a nonempty 1-by-N string array
% or cell array of character vectors. Force a row string array because
% cellstr can preserve an N-by-1 shape for some table implementations.
names = reshape(string(names),1,[]);
names = replace(names,string(oldText),string(newText));
names = replace(names,"LLM","Deterministic");
assert(all(~ismissing(names) & strlength(names)>0), ...
    "oranRIS:InvalidRenamedTableVariable", ...
    "A renamed table variable is empty or missing.");
names = matlab.lang.makeUniqueStrings(names);
end

function [bestRound,bestResults] = selectFallbackRound( ...
        roundResults,recovery)
valid = find(~cellfun(@isempty,roundResults));
assert(~isempty(valid),"oranRIS:NoLLMNoCompletedRound", ...
    "No deterministic round completed successfully.");
finiteRecovery = recovery(valid);
finiteRecovery(~isfinite(finiteRecovery)) = -Inf;
[~,localIndex] = max(finiteRecovery);
bestRound = valid(localIndex);
bestResults = roundResults{bestRound};
end

function writeRoundStrategyFile( ...
        outputFolder,roundIndex,strategies,currentResults)
record = struct();
record.round = roundIndex;
record.source = "fixed-deterministic-schedule";
record.LLMUsed = false;
record.strategies = strategies;
record.defenseMetrics = table2struct(currentResults.defenseTable);
filePath = fullfile(outputFolder, ...
    sprintf("S7D_round_%02d_strategies.json",roundIndex));
fileID = fopen(filePath,"w");
assert(fileID>=0,"oranRIS:NoLLMStrategyWriteFailed", ...
    "Could not write %s.",filePath);
cleanupObject = onCleanup(@() fclose(fileID)); %#ok<NASGU>
fprintf(fileID,"%s",jsonencode(record,PrettyPrint=true));
end

function stripped = stripRoundFigures(roundResults)
stripped = roundResults;
for index = 1:numel(stripped)
    if isempty(stripped{index})
        continue
    end
    if isfield(stripped{index},"figure")
        stripped{index}.figure = [];
    end
end
end

function fig = createNoLLMFigure( ...
        logS1,logS2,logNoLLM,attackMask,roundTable,bestRound,defenseTable)
fig = figure(Name="Deterministic No-LLM Ablation", ...
    Color="white",Position=[100 100 1450 780]);
layout = tiledlayout(fig,2,2, ...
    TileSpacing="compact",Padding="compact");
title(layout, ...
    "Deterministic no-LLM beam synthesis with safety validation", ...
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
    DisplayName="S7-D no LLM");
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
title(ax2,"Recovery over exact S2 replay");

ax3 = nexttile(layout);
hold(ax3,"on");
plot(ax3,roundTable.Round,roundTable.SINRRecoveryDb, ...
    "o-",LineWidth=1.4,DisplayName="SINR recovery");
plot(ax3,roundTable.Round,roundTable.MeanNullReductionDb, ...
    "s-",LineWidth=1.4,DisplayName="Null reduction");
xline(ax3,bestRound,"k--",DisplayName="Selected round");
hold(ax3,"off");
grid(ax3,"on");
xlabel(ax3,"Deterministic strategy round");
ylabel(ax3,"dB");
title(ax3,"Matched deterministic search");
legend(ax3,Location="best");

ax4 = nexttile(layout);
axis(ax4,"off");
text(ax4,0.02,0.86,sprintf( ...
    "Selected deterministic round: %d",bestRound),FontSize=13);
text(ax4,0.02,0.68,sprintf("Recovery: %.3f dB", ...
    defenseTable.S7DSINRRecoveryDb),FontSize=13);
text(ax4,0.02,0.50,sprintf("Mitigation: %.2f%%", ...
    defenseTable.S7DMitigationPercent),FontSize=13);
text(ax4,0.02,0.32,sprintf("Accepted commands: %.2f%%", ...
    defenseTable.AcceptedCommandPercent),FontSize=13);
text(ax4,0.02,0.14,"LLM calls: 0",FontSize=13);
title(ax4,"No-LLM result");

for axesHandle = [ax1 ax2 ax3]
    axesHandle.Toolbar.Visible = "off";
end

if ~any(attackMask)
    warning("oranRIS:NoLLMNoAttackFrames", ...
        "The configured experiment contains no attack-active frames.");
end
end
