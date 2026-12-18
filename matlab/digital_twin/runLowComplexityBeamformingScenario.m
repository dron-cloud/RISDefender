function logData = runLowComplexityBeamformingScenario(cfg)
%RUNLOWCOMPLEXITYBEAMFORMINGSCENARIO
%
% S7: Low-Complexity Regularized Projection Beamforming
%
% Legitimate RIS : ON
% Malicious RIS  : ON
%
% O-RU:
%   1. Select conventional codebook beam toward UE.
%   2. Obtain estimated malicious-RIS directions.
%   3. Construct malicious-RIS steering matrix A.
%   4. Apply low-rank regularized projection:
%
%      w = wb - A * ((A^H A + mu I) \ (A^H wb))
%
%   5. Normalize w.
%
% Only a K x K linear system is solved, where K is the number
% of localized malicious RISs.
%
% For M = 64 and K = 2, the solve is only 2 x 2.
%
% No true malicious-RIS geometry is provided to the controller.

arguments
    cfg (1,1) struct
end

fprintf('\n');
fprintf('============================================================\n');
fprintf('S7: LOW-COMPLEXITY REGULARIZED BEAMFORMING\n');
fprintf('============================================================\n');

%% ============================================================
% Configuration
% ============================================================

cfg.ris.enabled = true;

cfg.untrustedRIS.enabled = true;

cfg.untrustedRIS.controllerKnowsGeometry = false;

if isfield(cfg,'llm')
    cfg.llm.enabled = false;
end

if isfield(cfg,'network')
    cfg.network.sendRISPackets = false;
end

assert(isfield(cfg,'localization'), ...
    'S7 requires cfg.localization.');

assert(cfg.localization.enabled, ...
    'S7 requires malicious-RIS localization.');

%% ============================================================
% Algorithm parameters
% ============================================================

% Regularization.
%
% Small mu:
%   stronger malicious-direction suppression.
%
% Large mu:
%   preserve more of the original codebook beam.

mu = 0.10;

if isfield(cfg,'lowComplexityBeamforming')

    if isfield( ...
            cfg.lowComplexityBeamforming, ...
            'regularization')

        mu = ...
            cfg.lowComplexityBeamforming.regularization;

    end

end

assert(mu > 0, ...
    'Regularization parameter must be positive.');

%% ============================================================
% Reproducibility
% ============================================================

if isfield(cfg,'randomSeed')
    rng(cfg.randomSeed,"twister");
end

%% ============================================================
% Digital twin
% ============================================================

twin = ...
    createDigitalTwin(cfg);

assert(isfield(twin,'beamWeights'), ...
    'twin.beamWeights is missing.');

beamWeights = ...
    complex(double(twin.beamWeights));

[M,numBeams] = ...
    size(beamWeights);

fprintf('O-RU elements           : %d\n',M);
fprintf('Codebook beams          : %d\n',numBeams);
fprintf('Regularization mu       : %.4f\n',mu);

%% ============================================================
% Localization
% ============================================================

localizationRecords = ...
    buildMaliciousRISLocalization(cfg);

K = ...
    numel(localizationRecords);

assert(K >= 1, ...
    'No malicious-RIS localization records available.');

fprintf('Localized malicious RIS : %d\n',K);

%% ============================================================
% Determine O-RU array geometry
% ============================================================

[numRows,numColumns] = ...
    inferURAConfiguration(M);

fprintf( ...
    'O-RU URA               : %d x %d\n', ...
    numRows, ...
    numColumns);

%% ============================================================
% Build steering matrix from ESTIMATED directions
% ============================================================

A = ...
    complex(zeros(M,K));

for k = 1:K

    azimuthDeg = ...
        double( ...
            localizationRecords(k). ...
            direction_estimate_deg(1));

    elevationDeg = ...
        double( ...
            localizationRecords(k). ...
            direction_estimate_deg(2));

    A(:,k) = ...
        buildURASteeringVector( ...
            numRows, ...
            numColumns, ...
            azimuthDeg, ...
            elevationDeg);

end

%% ============================================================
% Normalize malicious steering vectors
% ============================================================

for k = 1:K

    nrm = ...
        norm(A(:,k));

    if nrm > 0
        A(:,k) = A(:,k)/nrm;
    end

end

%% ============================================================
% Low-dimensional matrix
%
% G is only K x K.
% ============================================================

G = ...
    A' * A;

regularizedMatrix = ...
    G + mu*eye(K);

%% ============================================================
% Logging
% ============================================================

numFrames = ...
    cfg.numFrames;

frame = ...
    (1:numFrames).';

rsrpDbm = ...
    nan(numFrames,1);

sinrDb = ...
    nan(numFrames,1);

cqi = ...
    nan(numFrames,1);

bler = ...
    nan(numFrames,1);

throughputMbps = ...
    nan(numFrames,1);

selectedBeam = ...
    nan(numFrames,1);

latencyMs = ...
    nan(numFrames,1);

feasible = ...
    true(numFrames,1);

untrustedRISActive = ...
    false(numFrames,1);

untrustedRISDegradationDb = ...
    zeros(numFrames,1);

oruWeightsLog = ...
    cell(numFrames,1);

risCoeffLog = ...
    cell(numFrames,1);

nullDepthDb = ...
    nan(numFrames,K);

projectionCorrectionNorm = ...
    nan(numFrames,1);

%% ============================================================
% Main control loop
% ============================================================

for frameIndex = 1:numFrames

    frameTimer = tic;

    %% --------------------------------------------------------
    % Legitimate element-domain channels
    % ---------------------------------------------------------

    channels = ...
        buildAnalyticElementDomainChannels( ...
            twin, ...
            cfg, ...
            frameIndex);

    %% --------------------------------------------------------
    % Step 1:
    % Find best conventional O-RU codebook beam
    % ---------------------------------------------------------

    bestMetric = -Inf;

    bestBeam = NaN;

    bestRISCoeff = [];

    bestCodebookWeights = [];

    for beamIndex = 1:numBeams

        wb = ...
            beamWeights(:,beamIndex);

        wb = ...
            wb / max(norm(wb),eps);

        %% Legitimate RIS optimization

        risCoeffCandidate = ...
            optimizeLegitimateRISLC( ...
                channels, ...
                wb, ...
                cfg);

        %% Evaluate ordinary codebook candidate

        evaluationCandidate = ...
            evaluateWeightedAction( ...
                channels, ...
                wb, ...
                risCoeffCandidate, ...
                twin, ...
                cfg);

        metric = ...
            extractLCSelectionMetric( ...
                evaluationCandidate);

        if metric > bestMetric

            bestMetric = metric;

            bestBeam = beamIndex;

            bestCodebookWeights = wb;

            bestRISCoeff = ...
                risCoeffCandidate;

        end

    end

    assert(~isempty(bestCodebookWeights), ...
        'No valid codebook beam at frame %d.', ...
        frameIndex);

    %% --------------------------------------------------------
    % Step 2:
    % Low-complexity regularized projection
    %
    % q     = A^H wb
    %
    % alpha = (A^H A + mu I)^(-1) q
    %
    % w     = wb - A alpha
    %
    % IMPORTANT:
    % MATLAB backslash is used. No explicit inverse.
    % ---------------------------------------------------------

    q = ...
        A' * bestCodebookWeights;

    alpha = ...
        regularizedMatrix \ q;

    correction = ...
        A * alpha;

    wLC = ...
        bestCodebookWeights - correction;

    projectionCorrectionNorm(frameIndex) = ...
        norm(correction);

    %% --------------------------------------------------------
    % Safety fallback
    % ---------------------------------------------------------

    if any(~isfinite(wLC)) || ...
            norm(wLC) < 1e-10

        wLC = ...
            bestCodebookWeights;

    end

    wLC = ...
        wLC / max(norm(wLC),eps);

    %% --------------------------------------------------------
    % Step 3:
    % Re-optimize legitimate RIS for corrected O-RU weights
    % ---------------------------------------------------------

    risCoeff = ...
        optimizeLegitimateRISLC( ...
            channels, ...
            wLC, ...
            cfg);

    %% --------------------------------------------------------
    % Step 4:
    % Evaluate legitimate link before malicious RIS
    % ---------------------------------------------------------

    evaluationClean = ...
        evaluateWeightedAction( ...
            channels, ...
            wLC, ...
            risCoeff, ...
            twin, ...
            cfg);

    %% --------------------------------------------------------
    % Step 5:
    % Apply physical malicious RIS
    %
    % IMPORTANT:
    % applyUntrustedRIS sees the true physical malicious RIS.
    % The controller itself used only localization estimates.
    % ---------------------------------------------------------

    evaluationAttacked = ...
        applyUntrustedRIS( ...
            evaluationClean, ...
            channels, ...
            wLC, ...
            twin, ...
            cfg, ...
            frameIndex);

    %% --------------------------------------------------------
    % Select attacked evaluation
    % ---------------------------------------------------------

    evaluation = ...
        evaluationAttacked;

    %% --------------------------------------------------------
    % KPI extraction
    % ---------------------------------------------------------

    rsrpDbm(frameIndex) = ...
        getLCMetric( ...
            evaluation, ...
            {'rsrpDbm','RSRPDbm'}, ...
            NaN);

    sinrDb(frameIndex) = ...
        getLCMetric( ...
            evaluation, ...
            {'sinrDb','SINRDb'}, ...
            NaN);

    cqi(frameIndex) = ...
        getLCMetric( ...
            evaluation, ...
            {'cqi','CQI'}, ...
            NaN);

    bler(frameIndex) = ...
        getLCMetric( ...
            evaluation, ...
            {'bler','BLER'}, ...
            NaN);

    throughputMbps(frameIndex) = ...
        getLCMetric( ...
            evaluation, ...
            { ...
            'throughputMbps', ...
            'ThroughputMbps'}, ...
            NaN);

    %% --------------------------------------------------------
    % Feasibility
    % ---------------------------------------------------------

    if isfield(evaluation,'feasible')

        feasible(frameIndex) = ...
            logical(evaluation.feasible);

    elseif isfield(evaluation,'isFeasible')

        feasible(frameIndex) = ...
            logical(evaluation.isFeasible);

    end

    %% --------------------------------------------------------
    % Malicious-RIS activity
    % ---------------------------------------------------------

    if isfield( ...
            evaluation, ...
            'untrustedRISActive')

        untrustedRISActive(frameIndex) = ...
            logical( ...
                evaluation.untrustedRISActive);

    else

        startFrame = ...
            min( ...
                cfg.untrustedRIS.startFrame);

        stopFrame = ...
            max( ...
                cfg.untrustedRIS.stopFrame);

        untrustedRISActive(frameIndex) = ...
            frameIndex >= startFrame && ...
            frameIndex <= stopFrame;

    end

    %% --------------------------------------------------------
    % Malicious-RIS degradation
    % ---------------------------------------------------------

    if isfield( ...
            evaluation, ...
            'untrustedRISDegradationDb')

        untrustedRISDegradationDb(frameIndex) = ...
            double( ...
                evaluation. ...
                untrustedRISDegradationDb);

    elseif isfield( ...
            evaluation, ...
            'maliciousRISDegradationDb')

        untrustedRISDegradationDb(frameIndex) = ...
            double( ...
                evaluation. ...
                maliciousRISDegradationDb);

    else

        cleanSINR = ...
            getLCMetric( ...
                evaluationClean, ...
                {'sinrDb','SINRDb'}, ...
                NaN);

        attackedSINR = ...
            sinrDb(frameIndex);

        if isfinite(cleanSINR) && ...
                isfinite(attackedSINR)

            untrustedRISDegradationDb(frameIndex) = ...
                cleanSINR - attackedSINR;

        end

    end

    %% --------------------------------------------------------
    % Suppression toward estimated malicious RIS directions
    % ---------------------------------------------------------

    for k = 1:K

        before = ...
            abs( ...
                A(:,k)' * ...
                bestCodebookWeights)^2;

        after = ...
            abs( ...
                A(:,k)' * ...
                wLC)^2;

        nullDepthDb(frameIndex,k) = ...
            10*log10( ...
                max(before,eps) / ...
                max(after,eps));

    end

    %% --------------------------------------------------------
    % Logs
    % ---------------------------------------------------------

    selectedBeam(frameIndex) = ...
        bestBeam;

    oruWeightsLog{frameIndex} = ...
        wLC;

    risCoeffLog{frameIndex} = ...
        risCoeff;

    latencyMs(frameIndex) = ...
        1e3*toc(frameTimer);

end

%% ============================================================
% Summary statistics
% ============================================================

meanRSRPDbm = ...
    safeLCMean(rsrpDbm);

meanSINRDb = ...
    safeLCMean(sinrDb);

fifthPercentileSINRDb = ...
    safeLCPercentile( ...
        sinrDb, ...
        5);

meanCQI = ...
    safeLCMean(cqi);

meanBLER = ...
    safeLCMean(bler);

meanThroughputMbps = ...
    safeLCMean(throughputMbps);

activeDegradation = ...
    untrustedRISDegradationDb( ...
        untrustedRISActive);

meanActiveMaliciousRISDegradationDb = ...
    safeLCMean(activeDegradation);

feasibilityRate = ...
    safeLCMean(double(feasible));

latencyP95Ms = ...
    safeLCPercentile( ...
        latencyMs, ...
        95);

meanNullDepthDb = ...
    safeLCMean( ...
        nullDepthDb(:));

meanProjectionCorrectionNorm = ...
    safeLCMean( ...
        projectionCorrectionNorm);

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
    meanNullDepthDb, ...
    meanProjectionCorrectionNorm, ...
    'VariableNames',{ ...
        'MeanRSRPDbm', ...
        'MeanSINRDb', ...
        'FifthPercentileSINRDb', ...
        'MeanCQI', ...
        'MeanBLER', ...
        'MeanThroughputMbps', ...
        'MeanActiveMaliciousRISDegradationDb', ...
        'FeasibilityRate', ...
        'LatencyP95Ms', ...
        'MeanNullDepthDb', ...
        'MeanProjectionCorrectionNorm'});

%% ============================================================
% Output
% ============================================================

logData = struct;

logData.scenario = ...
    "S7";

logData.description = ...
    "Low-complexity regularized projection beamforming";

logData.frame = ...
    frame;

logData.rsrpDbm = ...
    rsrpDbm;

logData.sinrDb = ...
    sinrDb;

logData.cqi = ...
    cqi;

logData.bler = ...
    bler;

logData.throughputMbps = ...
    throughputMbps;

logData.selectedBeam = ...
    selectedBeam;

logData.oruWeights = ...
    oruWeightsLog;

logData.risCoeff = ...
    risCoeffLog;

logData.untrustedRISActive = ...
    untrustedRISActive;

logData.untrustedRISDegradationDb = ...
    untrustedRISDegradationDb;

logData.nullDepthDb = ...
    nullDepthDb;

logData.projectionCorrectionNorm = ...
    projectionCorrectionNorm;

logData.feasible = ...
    feasible;

logData.latencyMs = ...
    latencyMs;

logData.regularization = ...
    mu;

logData.localizationRecords = ...
    localizationRecords;

logData.summary = ...
    summary;

logData.llmPublishedContextCount = 0;
logData.llmAcceptedIntentFrameCount = 0;
logData.llmFallbackFrameCount = 0;

%% ============================================================
% Print results
% ============================================================

fprintf('\n');
fprintf('============================================================\n');
fprintf('S7 RESULTS\n');
fprintf('============================================================\n');

disp(summary);

fprintf( ...
    'Regularization mu        : %.4f\n', ...
    mu);

fprintf( ...
    'Mean null depth          : %.3f dB\n', ...
    meanNullDepthDb);

fprintf( ...
    'Mean correction norm     : %.4f\n', ...
    meanProjectionCorrectionNorm);

fprintf( ...
    'p95 control latency      : %.3f ms\n', ...
    latencyP95Ms);

fprintf('============================================================\n');

end


%% ============================================================
% Legitimate-RIS optimization
% ============================================================

function risCoeff = optimizeLegitimateRISLC( ...
        channels, ...
        oruWeights, ...
        cfg)

hDirect = ...
    getLCChannelField( ...
        channels, ...
        { ...
        'oruToUEElementChannel', ...
        'direct', ...
        'hDirect'});

hORURIS = ...
    getLCChannelField( ...
        channels, ...
        { ...
        'oruToRISElementChannels', ...
        'oruToRIS', ...
        'hORURIS'});

hRISUE = ...
    getLCChannelField( ...
        channels, ...
        { ...
        'h', ...
        'risToUE', ...
        'hRISUE'});

%% Direct field

hDirect = ...
    hDirect(:);

if numel(hDirect) == numel(oruWeights)

    directField = ...
        hDirect' * oruWeights(:);

else

    error( ...
        ['Direct O-RU-to-UE channel dimension ' ...
         'does not match O-RU weights.']);

end

%% Incident field on RIS

if size(hORURIS,2) == numel(oruWeights)

    incident = ...
        hORURIS * oruWeights(:);

elseif size(hORURIS,1) == numel(oruWeights)

    incident = ...
        hORURIS.' * oruWeights(:);

else

    error( ...
        ['Unexpected O-RU-to-RIS channel ' ...
         'dimensions.']);

end

hRISUE = ...
    hRISUE(:);

assert( ...
    numel(hRISUE)==numel(incident), ...
    'RIS-to-UE channel dimension mismatch.');

cascaded = ...
    hRISUE .* incident;

%% Align reflected path with direct field

if abs(directField) > eps

    targetPhase = ...
        angle(directField);

else

    targetPhase = 0;

end

phaseCommand = ...
    targetPhase - angle(cascaded);

%% Quantization

phaseBits = 2;

if isfield(cfg,'ris') && ...
        isfield(cfg.ris,'phaseBits')

    phaseBits = ...
        cfg.ris.phaseBits;

end

numLevels = ...
    2^phaseBits;

phaseStep = ...
    2*pi/numLevels;

phaseCommand = ...
    phaseStep * ...
    round(phaseCommand/phaseStep);

risCoeff = ...
    exp(1j*phaseCommand);

risCoeff = ...
    risCoeff(:);

end


%% ============================================================
% URA steering vector
% ============================================================

function a = buildURASteeringVector( ...
        numRows, ...
        numColumns, ...
        azimuthDeg, ...
        elevationDeg)

% Half-wavelength element spacing.
%
% Coordinates:
%   x direction -> columns
%   y direction -> rows
%
% Direction cosines

az = ...
    deg2rad(azimuthDeg);

el = ...
    deg2rad(elevationDeg);

ux = ...
    cos(el)*cos(az);

uy = ...
    cos(el)*sin(az);

[rowIndex,columnIndex] = ...
    ndgrid( ...
        0:numRows-1, ...
        0:numColumns-1);

phase = ...
    pi * ( ...
        columnIndex*ux + ...
        rowIndex*uy);

a = ...
    exp(1j*phase);

a = ...
    a(:);

a = ...
    a/max(norm(a),eps);

end


%% ============================================================
% Infer URA dimensions
% ============================================================

function [numRows,numColumns] = ...
        inferURAConfiguration(M)

rootM = ...
    round(sqrt(M));

if rootM^2 == M

    numRows = rootM;
    numColumns = rootM;

    return

end

numRows = ...
    floor(sqrt(M));

while numRows > 1

    if mod(M,numRows)==0

        numColumns = ...
            M/numRows;

        return

    end

    numRows = ...
        numRows-1;

end

numRows = 1;
numColumns = M;

end


%% ============================================================
% Channel-field helper
% ============================================================

function value = getLCChannelField( ...
        channels, ...
        names)

for k = 1:numel(names)

    if isfield( ...
            channels, ...
            names{k})

        value = ...
            channels.(names{k});

        return

    end

end

error( ...
    'runLowComplexityBeamformingScenario:MissingChannel', ...
    'Required channel field is missing.');

end


%% ============================================================
% Selection metric
% ============================================================

function metric = ...
        extractLCSelectionMetric(evaluation)

names = { ...
    'signalPowerW', ...
    'receivedSignalPowerW', ...
    'rxSignalPowerW', ...
    'signalPower', ...
    'rsrpDbm', ...
    'RSRPDbm', ...
    'sinrDb', ...
    'SINRDb'};

for k = 1:numel(names)

    if isfield(evaluation,names{k})

        x = ...
            evaluation.(names{k});

        if isnumeric(x) && ...
                isscalar(x) && ...
                isfinite(x)

            metric = ...
                double(real(x));

            return

        end

    end

end

error( ...
    'No valid beam-selection metric was found.');

end


%% ============================================================
% KPI helper
% ============================================================

function value = getLCMetric( ...
        S, ...
        names, ...
        defaultValue)

value = ...
    defaultValue;

for k = 1:numel(names)

    if isfield(S,names{k})

        x = ...
            S.(names{k});

        if isnumeric(x) && ...
                ~isempty(x)

            x = x(1);

            if isfinite(x)

                value = ...
                    double(real(x));

            end

            return

        end

    end

end

end


%% ============================================================
% Safe mean
% ============================================================

function value = safeLCMean(x)

value = NaN;

if isempty(x)
    return
end

x = ...
    double(x(:));

x = ...
    x(isfinite(x));

if isempty(x)
    return
end

value = ...
    mean(x,'omitnan');

end


%% ============================================================
% Safe percentile
% ============================================================

function value = safeLCPercentile( ...
        x, ...
        percentileValue)

value = NaN;

if isempty(x)
    return
end

x = ...
    double(x(:));

x = ...
    x(isfinite(x));

if isempty(x)
    return
end

value = ...
    prctile( ...
        x, ...
        percentileValue);

end