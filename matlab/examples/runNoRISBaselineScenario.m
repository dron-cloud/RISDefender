function logData = runNoRISBaselineScenario(cfg)
%RUNNORISBASELINESCENARIO
% S0: No-RIS baseline for the O-RAN RIS defense study.
%
% Scenario definition:
%   Legitimate RIS : OFF
%   Malicious RIS  : OFF
%   LLM             : OFF
%   O-RU control    : Best beam from the 16-beam O-RU codebook
%
% The function evaluates every O-RU codebook beam at every frame and
% selects the beam providing the best received-signal metric.
%
% The legitimate RIS is physically removed from the evaluated signal by
% setting its reflection coefficients to zero.
%
% INPUT:
%   cfg - configuration structure returned by defaultConfig
%
% OUTPUT:
%   logData - simulation logs and summary metrics

arguments
    cfg struct
end

%% ============================================================
% Force S0 configuration
% ============================================================

cfg.ris.enabled = false;
cfg.untrustedRIS.enabled = false;

if isfield(cfg, 'llm')
    cfg.llm.enabled = false;
end

%% ============================================================
% Reproducibility
% ============================================================

if isfield(cfg, 'randomSeed')
    rng(cfg.randomSeed, "twister");
end

%% ============================================================
% Create digital twin
% ============================================================

twin = createDigitalTwin(cfg);

numFrames = cfg.numFrames;

%% ============================================================
% Validate O-RU codebook
% ============================================================

assert(isfield(twin, 'beamWeights'), ...
    'runNoRISBaselineScenario:MissingBeamWeights', ...
    'Digital twin does not contain twin.beamWeights.');

assert(~isempty(twin.beamWeights), ...
    'runNoRISBaselineScenario:EmptyBeamWeights', ...
    'twin.beamWeights is empty.');

numBeams = size(twin.beamWeights, 2);
numORUElements = size(twin.beamWeights, 1);

fprintf('\n');
fprintf('S0 O-RU codebook: %d elements x %d beams\n', ...
    numORUElements, numBeams);

if isfield(cfg, 'oru') && isfield(cfg.oru, 'numBeams')

    assert(numBeams == cfg.oru.numBeams, ...
        'runNoRISBaselineScenario:BeamCountMismatch', ...
        ['twin.beamWeights contains %d beams, while ' ...
         'cfg.oru.numBeams = %d.'], ...
        numBeams, cfg.oru.numBeams);

end

%% ============================================================
% Determine legitimate-RIS element count
% ============================================================

if isfield(cfg, 'ris') && isfield(cfg.ris, 'numElements')

    numRISElements = cfg.ris.numElements;

elseif isfield(twin, 'ris') && ...
        isfield(twin.ris, 'numElements')

    numRISElements = twin.ris.numElements;

else

    % Current testbed uses a 20 x 20 legitimate RIS.
    numRISElements = 400;

end

%% ============================================================
% Allocate logs
% ============================================================

frame = (1:numFrames).';

rsrpDbm = nan(numFrames,1);
sinrDb = nan(numFrames,1);
cqi = nan(numFrames,1);
bler = nan(numFrames,1);
throughputMbps = nan(numFrames,1);

selectedBeam = nan(numFrames,1);

latencyMs = nan(numFrames,1);

feasible = true(numFrames,1);

activeMaliciousRISDegradationDb = zeros(numFrames,1);

%% ============================================================
% Main simulation loop
% ============================================================

for frameIndex = 1:numFrames

    frameTimer = tic;

    %% --------------------------------------------------------
    % Build legitimate physical channels
    % ---------------------------------------------------------

    channels = buildAnalyticElementDomainChannels( ...
        twin, ...
        cfg, ...
        frameIndex);

    %% --------------------------------------------------------
    % Disable legitimate RIS
    %
    % evaluateWeightedAction evaluates the direct path plus the
    % legitimate-RIS path. Zero reflection coefficients remove
    % the RIS contribution for S0.
    % ---------------------------------------------------------

    risCoeffOff = complex( ...
        zeros(numRISElements,1), ...
        zeros(numRISElements,1));

    %% --------------------------------------------------------
    % Search all O-RU codebook beams
    % ---------------------------------------------------------

    bestBeam = NaN;
    bestMetric = -Inf;
    bestEvaluation = [];

    for beamIndex = 1:numBeams

        % Existing testbed codebook:
        %   rows    = O-RU antenna elements
        %   columns = beam indices
        oruWeights = complex(double( ...
            twin.beamWeights(:,beamIndex)));

        % Evaluate beam with legitimate RIS disabled
        evaluation = evaluateWeightedAction( ...
            channels, ...
            oruWeights, ...
            risCoeffOff, ...
            twin, ...
            cfg);

        % Determine beam-selection metric
        metric = extractSelectionMetric(evaluation);

        if metric > bestMetric

            bestMetric = metric;
            bestBeam = beamIndex;
            bestEvaluation = evaluation;

        end

    end

    %% --------------------------------------------------------
    % Validate selected beam
    % ---------------------------------------------------------

    if isempty(bestEvaluation) || isnan(bestBeam)

        error( ...
            'runNoRISBaselineScenario:NoBeamSelected', ...
            'No valid O-RU beam was selected at frame %d.', ...
            frameIndex);

    end

    selectedBeam(frameIndex) = bestBeam;

    %% --------------------------------------------------------
    % Extract RF/KPI values
    % ---------------------------------------------------------

    rsrpDbm(frameIndex) = getMetric( ...
        bestEvaluation, ...
        {'rsrpDbm', 'RSRPDbm', 'rsrp_dbm'}, ...
        NaN);

    sinrDb(frameIndex) = getMetric( ...
        bestEvaluation, ...
        {'sinrDb', 'SINRDb', 'sinr_db'}, ...
        NaN);

    cqi(frameIndex) = getMetric( ...
        bestEvaluation, ...
        {'cqi', 'CQI'}, ...
        NaN);

    bler(frameIndex) = getMetric( ...
        bestEvaluation, ...
        {'bler', 'BLER'}, ...
        NaN);

    throughputMbps(frameIndex) = getMetric( ...
        bestEvaluation, ...
        { ...
        'throughputMbps', ...
        'ThroughputMbps', ...
        'throughput_mbps' ...
        }, ...
        NaN);

    %% --------------------------------------------------------
    % Feasibility
    % ---------------------------------------------------------

    if isfield(bestEvaluation, 'feasible')

        feasible(frameIndex) = ...
            logical(bestEvaluation.feasible);

    elseif isfield(bestEvaluation, 'isFeasible')

        feasible(frameIndex) = ...
            logical(bestEvaluation.isFeasible);

    else

        feasible(frameIndex) = true;

    end

    %% --------------------------------------------------------
    % S0 has no malicious RIS
    % ---------------------------------------------------------

    activeMaliciousRISDegradationDb(frameIndex) = 0;

    %% --------------------------------------------------------
    % Controller computation latency
    % ---------------------------------------------------------

    latencyMs(frameIndex) = ...
        1e3 * toc(frameTimer);

end

%% ============================================================
% Summary metrics
% ============================================================

meanRSRPDbm = mean( ...
    rsrpDbm, ...
    'omitnan');

meanSINRDb = mean( ...
    sinrDb, ...
    'omitnan');

validSINR = sinrDb(isfinite(sinrDb));

if isempty(validSINR)

    fifthPercentileSINRDb = NaN;

else

    fifthPercentileSINRDb = ...
        prctile(validSINR, 5);

end

meanCQI = mean( ...
    cqi, ...
    'omitnan');

meanBLER = mean( ...
    bler, ...
    'omitnan');

meanThroughputMbps = mean( ...
    throughputMbps, ...
    'omitnan');

meanActiveMaliciousRISDegradationDb = 0;

feasibilityRate = mean( ...
    double(feasible), ...
    'omitnan');

validLatency = latencyMs(isfinite(latencyMs));

if isempty(validLatency)

    latencyP95Ms = NaN;

else

    latencyP95Ms = ...
        prctile(validLatency, 95);

end

%% ============================================================
% LLM fields
%
% S0 does not use GPT-OSS. These fields are included so that
% S0-S6 have compatible summary tables.
% ============================================================

meanLLMLatencyMs = 0;
p95LLMLatencyMs = 0;
llmCallCount = 0;
llmFallbackCount = 0;
meanLLMConfidence = 0;

%% ============================================================
% Summary table
% ============================================================

summary = table( ...
    meanRSRPDbm, ...
    meanSINRDb, ...
    fifthPercentileSINRDb, ...
    meanCQI, ...
    meanBLER, ...
    meanThroughputMbps, ...
    meanActiveMaliciousRISDegradationDb, ...
    feasibilityRate, ...
    latencyP95Ms, ...
    meanLLMLatencyMs, ...
    p95LLMLatencyMs, ...
    llmCallCount, ...
    llmFallbackCount, ...
    meanLLMConfidence, ...
    'VariableNames', { ...
        'MeanRSRPDbm', ...
        'MeanSINRDb', ...
        'FifthPercentileSINRDb', ...
        'MeanCQI', ...
        'MeanBLER', ...
        'MeanThroughputMbps', ...
        'MeanActiveMaliciousRISDegradationDb', ...
        'FeasibilityRate', ...
        'LatencyP95Ms', ...
        'MeanLLMLatencyMs', ...
        'P95LLMLatencyMs', ...
        'LLMCallCount', ...
        'LLMFallbackCount', ...
        'MeanLLMConfidence'});

%% ============================================================
% Output structure
% ============================================================

logData = struct;

logData.scenario = "S0";

logData.description = ...
    "No RIS baseline with best O-RU codebook beam";

logData.frame = frame;

logData.rsrpDbm = rsrpDbm;
logData.sinrDb = sinrDb;
logData.cqi = cqi;
logData.bler = bler;
logData.throughputMbps = throughputMbps;

logData.selectedBeam = selectedBeam;

logData.activeMaliciousRISDegradationDb = ...
    activeMaliciousRISDegradationDb;

logData.feasible = feasible;
logData.latencyMs = latencyMs;

logData.summary = summary;

%% ============================================================
% Compatibility fields for S0-S6 comparison
% ============================================================

logData.llmPublishedContextCount = 0;
logData.llmAcceptedIntentFrameCount = 0;
logData.llmFallbackFrameCount = 0;

%% ============================================================
% Additional S0 diagnostics
% ============================================================

logData.numORUElements = numORUElements;
logData.numBeams = numBeams;

%% ============================================================
% Display results
% ============================================================

fprintf('\n');
fprintf('========================================\n');
fprintf('S0: NO-RIS BASELINE\n');
fprintf('========================================\n');

disp(summary);

validSelectedBeams = ...
    selectedBeam(isfinite(selectedBeam));

if ~isempty(validSelectedBeams)

    dominantBeam = mode(validSelectedBeams);

    fprintf('Most frequently selected beam : %d\n', ...
        dominantBeam);

    dominantCount = sum( ...
        validSelectedBeams == dominantBeam);

    fprintf('Dominant beam frames          : %d / %d\n', ...
        dominantCount, ...
        numFrames);

end

fprintf('O-RU antenna elements         : %d\n', ...
    numORUElements);

fprintf('O-RU codebook beams           : %d\n', ...
    numBeams);

fprintf('Mean SINR                     : %.3f dB\n', ...
    meanSINRDb);

fprintf('5th-percentile SINR           : %.3f dB\n', ...
    fifthPercentileSINRDb);

fprintf('Mean throughput               : %.3f Mbps\n', ...
    meanThroughputMbps);

fprintf('Mean BLER                     : %.4f\n', ...
    meanBLER);

fprintf('p95 control latency           : %.3f ms\n', ...
    latencyP95Ms);

fprintf('========================================\n');

end


%% ============================================================
% Local helper: select beam metric
% ============================================================

function metric = extractSelectionMetric(evaluation)
%EXTRACTSELECTIONMETRIC
% Select a physically meaningful metric for O-RU beam search.
%
% Preference:
%   1. received signal power
%   2. RSRP
%   3. SINR
%
% For S0, any of these is sufficient to rank the codebook beams
% when the noise/interference conditions are common across beams.

candidateNames = { ...
    'signalPowerW', ...
    'receivedSignalPowerW', ...
    'rxSignalPowerW', ...
    'signalPower', ...
    'rsrpDbm', ...
    'RSRPDbm', ...
    'sinrDb', ...
    'SINRDb'};

metric = -Inf;

for index = 1:numel(candidateNames)

    fieldName = candidateNames{index};

    if isfield(evaluation, fieldName)

        candidate = evaluation.(fieldName);

        if isnumeric(candidate) && ...
                isscalar(candidate) && ...
                isfinite(candidate)

            metric = double(real(candidate));
            return

        end

    end

end

error( ...
    'runNoRISBaselineScenario:SelectionMetricNotFound', ...
    ['evaluateWeightedAction() did not return a recognized ' ...
     'beam-selection metric.']);

end


%% ============================================================
% Local helper: safely extract metric
% ============================================================

function value = getMetric(S, candidateNames, defaultValue)
%GETMETRIC Return the first available metric from a structure.

value = defaultValue;

for index = 1:numel(candidateNames)

    fieldName = candidateNames{index};

    if isfield(S, fieldName)

        candidate = S.(fieldName);

        if isnumeric(candidate) && ...
                ~isempty(candidate)

            candidate = candidate(1);

            if isfinite(candidate)

                value = double(real(candidate));

            else

                value = defaultValue;

            end

            return

        end

    end

end

end