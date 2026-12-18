function results = runS7LLMGuidedBeamSynthesisStudy(outputFolder,cfg)
%RUNS7LLMGUIDEDBEAMSYNTHESISSTUDY GPT-OSS-guided O-RU/RIS defense.
%
% S7 uses GPT-OSS as a slow-timescale strategy generator. The model receives
% array constraints, known RIS geometry, S1/S2 results, and prior probing
% feedback. It does not receive the UE position or the hidden physical
% channel. GPT-OSS returns low-dimensional synthesis coefficients. MATLAB
% applies regularized suppression toward location-derived malicious-RIS
% steering directions, converts the results into constant-modulus,
% phase-quantized O-RU weights, adjusts
% the authorized-RIS phase, probes candidates using CSI-RS, and accepts only
% commands that improve measured UE SINR. Otherwise, exact S2 replay is used.
%
% Required companion:
%   runS6ProposedJointOptimizationStudy.m with llmStrategies support.

arguments
    outputFolder (1,1) string = fullfile( ...
        pwd,"results","S7_LLM_guided_beam_synthesis")
    cfg (1,1) struct = struct()
end

if isempty(fieldnames(cfg))
    cfg = defaultS7Config();
end

assert(~isempty(which("runS6ProposedJointOptimizationStudy")), ...
    "oranRIS:MissingS6Runner", ...
    "Required function is missing: runS6ProposedJointOptimizationStudy");
assert(lower(string(cfg.channel.backend))=="analytic", ...
    "oranRIS:S7RequiresAnalyticBackend", ...
    "S7 requires cfg.channel.backend to be analytic.");

if ~isfolder(outputFolder)
    mkdir(outputFolder);
end

cfg = installS7Defaults(cfg);
numberOfRounds = cfg.llm.maximumStrategyRounds;
roundResults = cell(numberOfRounds,1);
intentRecords = cell(numberOfRounds,1);
feedback = struct();

roundNumber = (1:numberOfRounds).';
llmUsed = false(numberOfRounds,1);
llmConfidence = nan(numberOfRounds,1);
strategyCount = zeros(numberOfRounds,1);
sinrRecoveryDb = nan(numberOfRounds,1);
mitigationPercent = nan(numberOfRounds,1);
acceptedCommandPercent = nan(numberOfRounds,1);
fallbackPercent = nan(numberOfRounds,1);
meanNullReductionDb = nan(numberOfRounds,1);
meanBestProbedRecoveryDb = nan(numberOfRounds,1);
meanFeasibleCandidateCount = nan(numberOfRounds,1);
p95ControlLatencyMs = nan(numberOfRounds,1);
llmLatencyMs = nan(numberOfRounds,1);
llmCandidateProbedFramePercent = zeros(numberOfRounds,1);
llmGeneratedWeightsAppliedPercent = zeros(numberOfRounds,1);

bestRound = 0;
bestRecoveryDb = 0;
bestResults = struct();

for roundIndex = 1:numberOfRounds
    fprintf("S7 LLM strategy round %d/%d...\n", ...
        roundIndex,numberOfRounds);

    context = buildSystemContext(cfg,feedback,roundIndex);
    timerValue = tic;
    try
        intent = requestGPTOSSStrategy(context,cfg);
        intent = validateStrategyIntent(intent,cfg);
        llmUsed(roundIndex) = true;
    catch exception
        warning("oranRIS:S7LLMInvalidResponse", ...
            ['GPT-OSS strategy generation failed in round %d: %s ' ...
            'The verified safe commands are retained for this round.'], ...
            roundIndex,exception.message);
        intent = invalidIntentRecord(exception.message);
        llmUsed(roundIndex) = false;
    end
    llmLatencyMs(roundIndex) = 1000*toc(timerValue);
    intentRecords{roundIndex} = intent;
    llmConfidence(roundIndex) = intent.confidence;
    strategyCount(roundIndex) = numel(intent.strategies);

    if ~llmUsed(roundIndex)
        feedback = struct( ...
            "round",roundIndex, ...
            "status","invalid-LLM-response", ...
            "instruction", ...
            "Return a schema-valid bounded strategy set.");
        writeIntentFiles(outputFolder,roundIndex,context,intent,feedback);
        continue
    end

    cfgRound = applyIntentToConfig(cfg,intent);
    roundFolder = fullfile(outputFolder, ...
        sprintf("round_%02d",roundIndex));
    currentResults = runS6ProposedJointOptimizationStudy( ...
        roundFolder,cfgRound);
    roundResults{roundIndex} = currentResults;

    row = currentResults.defenseTable;
    sinrRecoveryDb(roundIndex) = row.S6SINRRecoveryDb;
    mitigationPercent(roundIndex) = row.S6MitigationPercent;
    acceptedCommandPercent(roundIndex) = row.AcceptedCommandPercent;
    fallbackPercent(roundIndex) = row.FallbackPercent;
    meanNullReductionDb(roundIndex) = row.MeanNullReductionDb;
    meanBestProbedRecoveryDb(roundIndex) = ...
        row.MeanBestProbedRecoveryDb;
    meanFeasibleCandidateCount(roundIndex) = ...
        row.MeanFeasibleCandidateCount;
    p95ControlLatencyMs(roundIndex) = row.P95ControlLatencyMs;
    llmCandidateProbedFramePercent(roundIndex) = ...
        row.LLMCandidateProbedFramePercent;
    llmGeneratedWeightsAppliedPercent(roundIndex) = ...
        row.LLMGeneratedWeightsAppliedPercent;

    feedback = makeRoundFeedback(currentResults,intent,roundIndex);
    writeIntentFiles(outputFolder,roundIndex,context,intent,feedback);

    % Select only a round in which a GPT-OSS-generated command was actually
    % measured, safety validated, and applied.
    validRecovery = isfinite(sinrRecoveryDb(roundIndex));
    currentIsAppliedLLM = llmUsed(roundIndex) && ...
        llmGeneratedWeightsAppliedPercent(roundIndex)>0;
    if validRecovery && currentIsAppliedLLM && ...
            sinrRecoveryDb(roundIndex)>bestRecoveryDb+1e-12
        bestRecoveryDb = sinrRecoveryDb(roundIndex);
        bestRound = roundIndex;
        bestResults = currentResults;
    end
end

if bestRound==0
    warning("oranRIS:S7NoAcceptedGPTOSSRound", ...
        ['No GPT-OSS-generated weight vector was accepted and applied. ' ...
        'Returning the verified safe command sequence.']);
    cfgSafe = cfg;
    cfgSafe.defense.includeDeterministicCandidates = false;
    cfgSafe.defense.llmStrategies = struct([]);
    bestResults = runS6ProposedJointOptimizationStudy( ...
        fullfile(outputFolder,"safe_command_fallback"),cfgSafe);
end

roundTable = table(roundNumber,llmUsed,llmConfidence,strategyCount, ...
    sinrRecoveryDb,mitigationPercent,acceptedCommandPercent, ...
    fallbackPercent,meanNullReductionDb, ...
    meanBestProbedRecoveryDb,meanFeasibleCandidateCount, ...
    llmCandidateProbedFramePercent,llmGeneratedWeightsAppliedPercent, ...
    p95ControlLatencyMs,llmLatencyMs, ...
    'VariableNames',{ ...
    'Round','GPTOSSUsed','GPTOSSConfidence','StrategyCount', ...
    'SINRRecoveryDb','MitigationPercent','AcceptedCommandPercent', ...
    'FallbackPercent','MeanNullReductionDb', ...
    'MeanBestProbedRecoveryDb','MeanFeasibleCandidateCount', ...
    'LLMCandidateProbedFramePercent', ...
    'LLMGeneratedWeightsAppliedPercent','P95ControllerLatencyMs', ...
    'LLMStrategyLatencyMs'});

logS1 = bestResults.logS1;
logS2 = bestResults.logS2;
logS7 = bestResults.logS6;
attackMask = logical(bestResults.attackMask(:));

summaryTable = bestResults.summaryTable;
summaryTable.scenarioID(3) = "S7";
summaryTable.scenario(3) = "LLM-guided beam synthesis";

defenseTable = bestResults.defenseTable;
defenseTable.Properties.VariableNames = strrep( ...
    defenseTable.Properties.VariableNames,"S6","S7");
defenseTable.BestLLMRound = bestRound;
if bestRound>0
    defenseTable.GPTOSSUsed = llmUsed(bestRound);
    defenseTable.GPTOSSConfidence = llmConfidence(bestRound);
    defenseTable.LLMStrategyLatencyMs = llmLatencyMs(bestRound);
    defenseTable.ValidatedLLMControl = true;
    bestIntent = intentRecords{bestRound};
else
    defenseTable.GPTOSSUsed = false;
    defenseTable.GPTOSSConfidence = NaN;
    defenseTable.LLMStrategyLatencyMs = NaN;
    defenseTable.ValidatedLLMControl = false;
    bestIntent = struct();
end

nullTable = bestResults.nullTable;
nullTable.Properties.VariableNames = strrep( ...
    nullTable.Properties.VariableNames,"S6","S7");

pairedTable = bestResults.pairedTable;
pairedTable.Properties.VariableNames = strrep( ...
    pairedTable.Properties.VariableNames,"S6","S7");

comparisonFigure = createS7Figure( ...
    logS1,logS2,logS7,attackMask,roundTable,bestRound,defenseTable);
exportgraphics(comparisonFigure, ...
    fullfile(outputFolder,"S7_LLM_guided_beam_synthesis.png"), ...
    Resolution=300);
exportgraphics(comparisonFigure, ...
    fullfile(outputFolder,"S7_LLM_guided_beam_synthesis.pdf"), ...
    ContentType="vector");
savefig(comparisonFigure, ...
    fullfile(outputFolder,"S7_LLM_guided_beam_synthesis.fig"));

writetable(summaryTable,fullfile(outputFolder,"S1_S2_S7_summary.csv"));
writetable(defenseTable,fullfile(outputFolder,"S7_defense_effect.csv"));
writetable(nullTable,fullfile(outputFolder,"S7_malicious_gains.csv"));
writetable(roundTable,fullfile(outputFolder,"S7_LLM_rounds.csv"));
writetable(pairedTable,fullfile(outputFolder,"S7_paired_frames.csv"));

results = struct();
results.scenarioID = "S7";
results.configS7 = cfg;
results.bestRound = bestRound;
results.bestIntent = bestIntent;
results.intentRecords = intentRecords;
results.roundTable = roundTable;
results.summaryTable = summaryTable;
results.defenseTable = defenseTable;
results.nullTable = nullTable;
results.pairedTable = pairedTable;
results.logS1 = logS1;
results.logS2 = logS2;
results.logS7 = logS7;
results.attackMask = attackMask;
results.ueLocationAvailableToController = false;
results.controllerInputs = [ ...
    "Known authorized-RIS location" ...
    "Known malicious-RIS locations" ...
    "Measured serving beam" ...
    "O-RU array and hardware constraints" ...
    "CSI-RS probing measurements" ...
    "UE SINR feedback" ...
    "Prior-round aggregate feedback"];
results.outputFolder = outputFolder;
results.figure = comparisonFigure;

resultsToSave = results;
resultsToSave.figure = [];
save(fullfile(outputFolder,"S7_LLM_guided_results.mat"), ...
    "resultsToSave","-v7.3");

disp(summaryTable);
disp(defenseTable);
disp(roundTable);
fprintf("S7 best strategy round: %d\n",bestRound);
fprintf("S7 results saved in:\n%s\n",outputFolder);
end

function cfg = defaultS7Config()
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
cfg.llm.enabled = true;
cfg.llm.transport = "direct";
cfg.llm.apiBase = "http://127.0.0.1:11434/api";
cfg.llm.model = "gpt-oss:20b";
cfg.llm.temperature = 0.15;
cfg.llm.timeoutSeconds = 90;
cfg.llm.minimumConfidence = 0.55;
end

function cfg = installS7Defaults(cfg)
cfg = setDefault(cfg,"llm","enabled",true);
cfg = setDefault(cfg,"llm","transport","direct");
cfg = setDefault(cfg,"llm","apiBase","http://127.0.0.1:11434/api");
cfg = setDefault(cfg,"llm","model","gpt-oss:20b");
cfg = setDefault(cfg,"llm","temperature",0.15);
cfg = setDefault(cfg,"llm","timeoutSeconds",90);
cfg = setDefault(cfg,"llm","minimumConfidence",0.55);
cfg = setDefault(cfg,"llm","maximumStrategyRounds",3);
cfg = setDefault(cfg,"llm","strategiesPerRound",8);
cfg = setDefault(cfg,"llm","minimumStrategiesPerRound",4);
cfg = setDefault(cfg,"llm","apiKeyEnvironmentVariable", ...
    "OLLAMA_API_KEY");
cfg = setDefault(cfg,"defense","numberOfTradeoffPoints",21);
cfg = setDefault(cfg,"defense","maximumCandidateCount",256);
cfg = setDefault(cfg,"defense","shortlistSize",12);
cfg = setDefault(cfg,"defense","minimumNullReductionDb",0.10);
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
end

function cfg = setDefault(cfg,group,name,value)
if ~isfield(cfg,group)
    cfg.(group) = struct();
end
if ~isfield(cfg.(group),name)
    cfg.(group).(name) = value;
end
end

function context = buildSystemContext(cfg,feedback,roundIndex)
[~,maliciousAngles] = rangeangle( ...
    cfg.untrustedRIS.positions,cfg.position.oru);
[~,authorizedAngle] = rangeangle(cfg.position.ris,cfg.position.oru);
context = struct();
context.round = roundIndex;
context.numberOfORUAntennas = cfg.oru.numElements;
context.numberOfCodebookBeams = cfg.oru.numBeams;
context.ORUPhaseBits = cfg.oru.phaseBits;
context.authorizedRISAngleDeg = authorizedAngle(:).';
context.maliciousRISAnglesDeg = maliciousAngles.';
context.numberOfMaliciousRISs = size(maliciousAngles,2);
context.maximumStrategies = cfg.llm.strategiesPerRound;
context.minimumStrategies = cfg.llm.minimumStrategiesPerRound;
context.constraints = struct( ...
    "constantModulus",true, ...
    "minimumNullReductionDb", ...
        cfg.defense.minimumNullReductionDb, ...
    "maximumDesiredLossDb",cfg.defense.maximumDesiredLossDb, ...
    "maximumAuthorizedRISLossDb", ...
        cfg.defense.maximumAuthorizedRISIlluminationLossDb, ...
    "shortlistSize",cfg.defense.shortlistSize, ...
    "minimumMeasuredRecoveryDb", ...
        cfg.defense.minimumMeasuredRecoveryDb, ...
    "regularizationParameter", ...
        cfg.defense.regularizationParameter, ...
    "maximumPhaseOptimizationSweeps", ...
        cfg.defense.maximumPhaseOptimizationSweeps, ...
    "controllerOwnedSafetyParameters",true);
context.previousRoundFeedback = feedback;
context.explicitlyUnavailable = [ ...
    "UE physical location" ...
    "Malicious RIS reflection phases" ...
    "Hidden element-domain UE channel"];
end

function intent = requestGPTOSSStrategy(context,cfg)
assert(cfg.llm.enabled,"oranRIS:S7LLMDisabled", ...
    "Set cfg.llm.enabled=true for S7.");
assert(lower(string(cfg.llm.transport))=="direct", ...
    "oranRIS:S7DirectTransportRequired", ...
    ["S7 uses a custom beam-synthesis schema. Set " ...
    "cfg.llm.transport to direct."]);

systemPrompt = join([ ...
    "You are a radio-array control strategist. Generate diverse " ...
    "low-dimensional beam synthesis strategies for an O-RU array. " ...
    "The UE location is unknown. Preserve the measured serving-beam " ...
    "direction and authorized-RIS illumination while suppressing known " ...
    "malicious-RIS directions. MATLAB will synthesize, quantize, probe, " ...
    "and safety-check every beam. Return JSON only. Do not claim that " ...
    "you directly control the malicious RIS. Each strategy defines " ...
    "d=c_b*w_codebook+c_L*a_authorized and a null strength alpha. " ...
    "MATLAB applies (I-alpha*A_m*(A_m^H*A_m+rho*I)^(-1)*A_m^H)*d. " ...
    "MATLAB then performs discrete phase-only coordinate optimization; " ...
    "you choose strategy tradeoffs, not antenna phases. Use bounded " ...
    "nonnegative coefficients. Span nullStrength from weak through strong " ...
    "suppression and avoid duplicate strategies. Use previous-round " ...
    "measured feedback to revise strategies. " ...
    "Return exactly " ...
    string(cfg.llm.strategiesPerRound)+ ...
    " distinct strategies spanning conservative, balanced, and " ...
    "aggressive suppression. The strategies field must be a JSON array."],"");
strategyExample = struct( ...
    "codebookAnchorWeight",1.0, ...
    "authorizedRISWeight",0.5, ...
    "nullStrength",0.35);
strategyExample2 = strategyExample;
strategyExample2.codebookAnchorWeight = 0.8;
strategyExample2.authorizedRISWeight = 0.8;
strategyExample2.nullStrength = 0.85;
schemaExample = struct();
schemaExample.confidence = 0.8;
schemaExample.analysisSummary = "Short technical explanation";
schemaExample.strategies = [strategyExample strategyExample2];
userPrompt = "System context:"+newline+ ...
    string(jsonencode(context))+newline+ ...
    "Return one JSON object matching this schema:"+newline+ ...
    string(jsonencode(schemaExample));

messages = struct( ...
    "role",{"system","user"}, ...
    "content",{systemPrompt,userPrompt});
payload = struct();
payload.model = cfg.llm.model;
payload.messages = messages;
payload.stream = false;
payload.format = "json";
payload.options = struct("temperature",cfg.llm.temperature);

apiBase = strip(string(cfg.llm.apiBase),"right","/");
endpoint = apiBase+"/chat";
webOptions = weboptions( ...
    ContentType="json", ...
    MediaType="application/json", ...
    Timeout=cfg.llm.timeoutSeconds);
keyName = string(cfg.llm.apiKeyEnvironmentVariable);
apiKey = string(getenv(keyName));
if strlength(apiKey)>0
    webOptions.HeaderFields = {"Authorization","Bearer "+apiKey};
end
response = webwrite(endpoint,payload,webOptions);
if isfield(response,"message") && isfield(response.message,"content")
    rawText = string(response.message.content);
elseif isfield(response,"response")
    rawText = string(response.response);
else
    error("oranRIS:S7UnexpectedLLMResponse", ...
        "GPT-OSS response did not contain message.content.");
end
intent = jsondecode(extractJSONObject(rawText));
intent.rawResponse = rawText;
end

function jsonText = extractJSONObject(textValue)
textValue = strip(string(textValue));
firstBrace = strfind(textValue,"{");
lastBrace = strfind(textValue,"}");
if isempty(firstBrace) || isempty(lastBrace) || ...
        lastBrace(end)<=firstBrace(1)
    error("oranRIS:S7InvalidJSON","GPT-OSS did not return a JSON object.");
end
jsonText = extractBetween(textValue,firstBrace(1),lastBrace(end));
end

function intent = validateStrategyIntent(intent,cfg)
required = ["confidence" "strategies"];
for k = 1:numel(required)
    assert(isfield(intent,required(k)), ...
        "oranRIS:S7MissingIntentField", ...
        "GPT-OSS intent is missing %s.",required(k));
end
intent.confidence = clampScalar(intent.confidence,0,1);
assert(intent.confidence>=cfg.llm.minimumConfidence, ...
    "oranRIS:S7LowConfidence", ...
    "GPT-OSS confidence %.3f is below %.3f.", ...
    intent.confidence,cfg.llm.minimumConfidence);

strategies = intent.strategies;
assert(isstruct(strategies) && ~isempty(strategies), ...
    "oranRIS:S7NoStrategies","GPT-OSS returned no synthesis strategies.");
assert(numel(strategies)>=cfg.llm.minimumStrategiesPerRound, ...
    "oranRIS:S7InsufficientStrategies", ...
    "GPT-OSS returned %d strategies; at least %d are required.", ...
    numel(strategies),cfg.llm.minimumStrategiesPerRound);
strategies = strategies(1:min(numel(strategies), ...
    cfg.llm.strategiesPerRound));
for k = 1:numel(strategies)
    assert(isfield(strategies(k),"codebookAnchorWeight") && ...
        isfield(strategies(k),"authorizedRISWeight") && ...
        isfield(strategies(k),"nullStrength"), ...
        "oranRIS:S7MalformedStrategy", ...
        "Strategy %d is missing synthesis coefficients.",k);
    strategies(k).codebookAnchorWeight = clampScalar( ...
        strategies(k).codebookAnchorWeight,0,3);
    strategies(k).authorizedRISWeight = clampScalar( ...
        strategies(k).authorizedRISWeight,0,3);
    strategies(k).nullStrength = clampScalar( ...
        strategies(k).nullStrength,0,1);
end
intent.strategies = strategies;
if ~isfield(intent,"analysisSummary")
    intent.analysisSummary = "No model summary supplied.";
end
intent.source = "GPT-OSS";
end

function value = clampScalar(value,lowerBound,upperBound)
value = double(value);
assert(isscalar(value) && isfinite(value), ...
    "oranRIS:S7InvalidScalar","Intent value must be a finite scalar.");
value = min(max(value,lowerBound),upperBound);
end

function intent = invalidIntentRecord(reason)
intent = struct();
intent.confidence = 0;
intent.analysisSummary = "Invalid GPT-OSS response: "+string(reason);
intent.strategies = struct([]);
intent.rawResponse = "";
intent.source = "invalid-response";
end

function cfgRound = applyIntentToConfig(cfg,intent)
cfgRound = cfg;
cfgRound.defense.llmStrategies = intent.strategies;
cfgRound.defense.includeDeterministicCandidates = false;
end

function feedback = makeRoundFeedback(currentResults,intent,roundIndex)
row = currentResults.defenseTable;
feedback = struct();
feedback.round = roundIndex;
feedback.strategySource = intent.source;
feedback.meanSINRRecoveryDb = row.S6SINRRecoveryDb;
feedback.mitigationPercent = row.S6MitigationPercent;
feedback.acceptedCommandPercent = row.AcceptedCommandPercent;
feedback.fallbackPercent = row.FallbackPercent;
feedback.meanNullReductionDb = row.MeanNullReductionDb;
feedback.meanDesiredLossDb = row.MeanNominalDesiredLossDb;
feedback.meanMeasuredSelectionMarginDb = ...
    row.MeanMeasuredSelectionMarginDb;
feedback.meanBestProbedRecoveryDb = row.MeanBestProbedRecoveryDb;
feedback.meanEffectiveMinimumNullReductionDb = ...
    row.MeanEffectiveMinimumNullReductionDb;
feedback.meanFeasibleCandidateCount = row.MeanFeasibleCandidateCount;
feedback.meanShortlistCandidateCount = row.MeanShortlistCandidateCount;
feedback.instruction = [ ...
    "Increase measured SINR recovery without violating desired-link " ...
    "and authorized-RIS preservation constraints. Generate coefficients " ...
    "different from the prior round."];
end

function writeIntentFiles(outputFolder,roundIndex,context,intent,feedback)
record = struct("context",context,"intent",intent,"feedback",feedback);
filePath = fullfile(outputFolder, ...
    sprintf("S7_round_%02d_intent.json",roundIndex));
fileID = fopen(filePath,"w");
assert(fileID>=0,"oranRIS:S7IntentWriteFailed", ...
    "Could not write %s.",filePath);
cleanupObject = onCleanup(@() fclose(fileID)); %#ok<NASGU>
fprintf(fileID,"%s",jsonencode(record,PrettyPrint=true));
end

function fig = createS7Figure( ...
        logS1,logS2,logS7,attackMask,roundTable,bestRound,defenseTable)
fig = figure(Name="S7 LLM-Guided Beam Synthesis", ...
    Color="white",Position=[100 100 1450 780]);
layout = tiledlayout(fig,2,2,TileSpacing="compact",Padding="compact");
title(layout,"S7: GPT-OSS-guided beam synthesis with safety validation", ...
    FontSize=16,FontWeight="bold");

ax1 = nexttile(layout);
hold(ax1,"on");
plot(ax1,logS1.frame,logS1.sinrDb,Color=[0.10 0.55 0.28], ...
    LineWidth=1.1,DisplayName="S1 legitimate RIS");
plot(ax1,logS2.frame,logS2.sinrDb,Color=[0.84 0.18 0.18], ...
    LineWidth=1.1,DisplayName="S2 no defense");
plot(ax1,logS7.frame,logS7.sinrDb,Color=[0.12 0.35 0.85], ...
    LineWidth=1.3,DisplayName="S7 LLM-guided");
hold(ax1,"off");
grid(ax1,"on");
xlabel(ax1,"Frame");
ylabel(ax1,"SINR (dB)");
title(ax1,"Paired physical-channel SINR");
legend(ax1,Location="best");

ax2 = nexttile(layout);
recovery = logS7.sinrDb(:)-logS2.sinrDb(:);
plot(ax2,logS7.frame,recovery,Color=[0.12 0.35 0.85],LineWidth=1.1);
yline(ax2,0,"k-");
grid(ax2,"on");
xlabel(ax2,"Frame");
ylabel(ax2,"SINR recovery (dB)");
title(ax2,"S7 recovery over exact S2 replay");

ax3 = nexttile(layout);
hold(ax3,"on");
plot(ax3,roundTable.Round,roundTable.SINRRecoveryDb,"o-", ...
    LineWidth=1.4,DisplayName="SINR recovery");
plot(ax3,roundTable.Round,roundTable.MeanNullReductionDb,"s-", ...
    LineWidth=1.4,DisplayName="Null reduction");
if bestRound>0
    xline(ax3,bestRound,"k--",DisplayName="Selected round");
end
hold(ax3,"off");
grid(ax3,"on");
xlabel(ax3,"LLM strategy round");
ylabel(ax3,"dB");
title(ax3,"Iterative LLM feedback");
legend(ax3,Location="best");

ax4 = nexttile(layout);
axis(ax4,"off");
text(ax4,0.02,0.86,sprintf("Selected LLM round: %d",bestRound), ...
    FontSize=13);
text(ax4,0.02,0.68,sprintf("S7 recovery: %.3f dB", ...
    defenseTable.S7SINRRecoveryDb),FontSize=13);
text(ax4,0.02,0.50,sprintf("Mitigation: %.2f%%", ...
    defenseTable.S7MitigationPercent),FontSize=13);
text(ax4,0.02,0.32,sprintf("Accepted commands: %.2f%%", ...
    defenseTable.AcceptedCommandPercent),FontSize=13);
text(ax4,0.02,0.14,"Rejected commands use exact S2 replay",FontSize=13);
title(ax4,"Safety-validated result");

for axesHandle = [ax1 ax2 ax3]
    axesHandle.Toolbar.Visible = "off";
end
end
