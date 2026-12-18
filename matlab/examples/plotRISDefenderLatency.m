function latencyResults = plotRISDefenderLatency(projectRoot,perRisCsv,matlabResultFile)
%PLOTRISDEFENDERLATENCY Analyze RISDefender processing and closed-loop latency.
%
% The two reported quantities are:
%   1) algorithmLatencyMs: time spent inside defense.on_measurement().
%   2) closedLoopLatencyMs: KPM timestamp at the MATLAB PHY source to the
%      instant when both matching OWGT and RISC commands have been applied
%      by the MATLAB plant.
%
% Only paired command completions whose origin KPM falls inside the
% attack-active interval are used for the main paper statistics.

if nargin<1 || strlength(string(projectRoot))==0
    projectRoot = fileparts(fileparts(fileparts(mfilename("fullpath"))));
end
if nargin<2 || strlength(string(perRisCsv))==0
    perRisCsv = fullfile(projectRoot,"results","mock_S7D_nearRT_RIC", ...
        "per_ris_xapp.csv");
end
if nargin<3 || strlength(string(matlabResultFile))==0
    matlabResultFile = fullfile(projectRoot,"results", ...
        "mock_per_ris_stack_logs","matlab_results.mat");
end

assert(isfile(perRisCsv),"Missing xApp CSV: %s",perRisCsv);
assert(isfile(matlabResultFile),"Missing MATLAB result file: %s",matlabResultFile);

xapp = readtable(perRisCsv,TextType="string");
loaded = load(matlabResultFile,"results");
assert(isfield(loaded,"results"),"MATLAB result file does not contain results.");
plant = loaded.results;

requiredXapp = ["sequence","algorithm_latency_ms","xapp_latency_ms"];
for name = requiredXapp
    assert(ismember(name,string(xapp.Properties.VariableNames)), ...
        "xApp CSV is missing column %s. Rebuild and rerun the updated xApp.",name);
end

requiredPlant = ["closedLoopLatencyMs","originKpmSequence","attackMask"];
for name = requiredPlant
    assert(isfield(plant,name), ...
        "MATLAB results are missing results.%s. Rerun the updated plant.",name);
end

loopAll = double(plant.closedLoopLatencyMs(:));
originAll = double(plant.originKpmSequence(:));
validLoop = isfinite(loopAll) & loopAll>=0 & originAll>=1;

origin = originAll(validLoop);
closedLoop = loopAll(validLoop);

% Keep commands generated from attack-active KPMs.
insideRange = origin<=numel(plant.attackMask);
origin = origin(insideRange);
closedLoop = closedLoop(insideRange);
attackOrigin = false(size(origin));
attackOrigin(:) = logical(plant.attackMask(origin));
origin = origin(attackOrigin);
closedLoop = closedLoop(attackOrigin);

assert(~isempty(origin), ...
    "No attack-active closed-loop latency samples were found.");

algorithm = nan(size(origin));
xappControl = nan(size(origin));
state = strings(size(origin));
action = strings(size(origin));

xappSequence = double(xapp.sequence);
for k = 1:numel(origin)
    row = find(xappSequence==origin(k),1,"last");
    if isempty(row)
        continue
    end
    algorithm(k) = double(xapp.algorithm_latency_ms(row));
    xappControl(k) = double(xapp.xapp_latency_ms(row));
    if ismember("state",string(xapp.Properties.VariableNames))
        state(k) = string(xapp.state(row));
    end
    if ismember("action",string(xapp.Properties.VariableNames))
        action(k) = string(xapp.action(row));
    end
end

paired = isfinite(algorithm) & isfinite(closedLoop);
origin = origin(paired);
algorithm = algorithm(paired);
xappControl = xappControl(paired);
closedLoop = closedLoop(paired);
state = state(paired);
action = action(paired);

assert(~isempty(algorithm), ...
    "No closed-loop samples could be paired with xApp algorithm latency.");

metric = ["RISDefender processing";"xApp processing + send";"Closed-loop"];
values = {algorithm;xappControl;closedLoop};
meanMs = zeros(3,1);
medianMs = zeros(3,1);
p95Ms = zeros(3,1);
p99Ms = zeros(3,1);
maxMs = zeros(3,1);
numberOfSamples = zeros(3,1);

for k = 1:3
    v = values{k};
    v = v(isfinite(v));
    numberOfSamples(k) = numel(v);
    meanMs(k) = mean(v);
    medianMs(k) = median(v);
    p95Ms(k) = prctile(v,95);
    p99Ms(k) = prctile(v,99);
    maxMs(k) = max(v);
end

summaryTable = table(metric,numberOfSamples,meanMs,medianMs,p95Ms,p99Ms,maxMs, ...
    VariableNames=["Metric","Samples","MeanMs","MedianMs","P95Ms","P99Ms","MaxMs"]);

disp(summaryTable)

sampleTable = table(origin,algorithm,xappControl,closedLoop,state,action, ...
    VariableNames=["OriginKpmSequence","AlgorithmLatencyMs", ...
    "XappLatencyMs","ClosedLoopLatencyMs","State","Action"]);

outputFolder = fullfile(projectRoot,"results","RISDefender_latency");
if ~isfolder(outputFolder), mkdir(outputFolder); end
writetable(summaryTable,fullfile(outputFolder,"latency_summary.csv"));
writetable(sampleTable,fullfile(outputFolder,"latency_samples.csv"));

% -------------------------------------------------------------------------
% MobiSys-style CDF figure. Closed-loop latency is typically much larger
% than algorithm latency because it also includes the implemented control
% period and the complete software transport/actuation path.
% -------------------------------------------------------------------------
fig = figure(Color="w",Units="inches",Position=[0.5 0.5 3.45 2.55], ...
    Name="RISDefender Latency CDF");
ax = axes(fig);
hold(ax,"on");

[fAlg,xAlg] = ecdf(algorithm);
[fLoop,xLoop] = ecdf(closedLoop);
plot(ax,xAlg,fAlg,LineWidth=1.8,LineStyle="-");
plot(ax,xLoop,fLoop,LineWidth=1.8,LineStyle="--");

grid(ax,"on");
ax.GridAlpha = 0.15;
ax.Box = "on";
ax.FontName = "Times New Roman";
ax.FontSize = 8.5;
ax.LineWidth = 0.8;
ax.TickDir = "out";

xlabel(ax,"Latency (ms)");
ylabel(ax,"Empirical CDF");
legend(ax,["RISDefender processing","Closed-loop"], ...
    Location="southeast",Box="off",FontSize=7.5);

exportgraphics(fig,fullfile(outputFolder,"RISDefender_latency_cdf.pdf"), ...
    ContentType="vector");
exportgraphics(fig,fullfile(outputFolder,"RISDefender_latency_cdf.png"), ...
    Resolution=600);

latencyResults = struct;
latencyResults.summaryTable = summaryTable;
latencyResults.sampleTable = sampleTable;
latencyResults.figure = fig;
latencyResults.outputFolder = outputFolder;
end
