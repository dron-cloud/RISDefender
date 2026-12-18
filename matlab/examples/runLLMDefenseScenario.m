function log = runLLMDefenseScenario(cfg)
%RUNLLMDEFENSESCENARIO Asynchronous GPT-OSS supervisory malicious-RIS defense.
%
% This runner is designed for the oran_ris_twin_gptoss_testbed project and
% uses the existing GPT-OSS client/schema:
%   callGPTOSS / callGPTOSSSidecar
%   validateGPTOSSIntent
%
% GPT-OSS runs on a slower supervisory timescale through the local sidecar.
% MATLAB publishes bounded context periodically and polls the cached intent
% without waiting for cloud inference. A deterministic low-complexity RF
% translator runs every frame and converts the latest accepted symbolic
% intent into one continuous O-RU weight vector and one quantized legitimate-
% RIS phase vector. No all-beam enumeration or combinatorial phase repair is
% used in this runner.
%
% Required project APIs:
%   createDigitalTwin
%   buildAnalyticElementDomainChannels
%   evaluateWeightedAction
%   buildMaliciousRISLocalization
%   callGPTOSS / callGPTOSSSidecar
%
% IMPORTANT:
% evaluateWeightedAction applies cfg.ris.amplitudeEfficiency internally.
% Therefore risCoeff below is always a UNIT-MAGNITUDE commanded coefficient.
%
% Required LLM configuration:
%   cfg.llm.enabled = true;
%   cfg.llm.transport = "sidecar";
%   cfg.llm.sidecarBase = "http://127.0.0.1:39110";
%   cfg.llm.sidecarTimeoutSeconds = 2;
%   cfg.llm.decisionPeriodFrames = 100;
%
% The Python sidecar owns OLLAMA_API_KEY. MATLAB does not call the cloud API
% directly in this scenario.

arguments
    cfg (1,1) struct
end

assert(isfield(cfg,"llm") && cfg.llm.enabled, ...
    "oranRIS:LLMDisabled", ...
    "Set cfg.llm.enabled=true before running the LLM defense scenario.");
assert(isfield(cfg,"channel") && isfield(cfg.channel,"backend"), ...
    "oranRIS:MissingChannelBackend", ...
    "cfg.channel.backend is required.");
assert(lower(string(cfg.channel.backend))=="analytic", ...
    "oranRIS:LLMDefenseRequiresAnalyticBackend", ...
    ["runLLMDefenseScenario requires cfg.channel.backend=""analytic"" " ...
     "because it evaluates arbitrary continuous O-RU weights."]);
assert(isfield(cfg.llm,"transport") && ...
    lower(string(cfg.llm.transport))=="sidecar", ...
    "oranRIS:LLMDefenseRequiresSidecar", ...
    "Set cfg.llm.transport=""sidecar"" for asynchronous LLM defense.");

numberOfFrames = cfg.numFrames;
numberOfORUElements = cfg.oru.numElements;
numberOfRISElements = cfg.ris.numElements;
numberOfRISPhaseStates = 2^double(cfg.ris.phaseBits);
risPhaseStep = 2*pi/numberOfRISPhaseStates;

seed = 31;
if isfield(cfg,"randomSeed") && isfinite(double(cfg.randomSeed))
    seed = double(cfg.randomSeed);
end
rng(seed,"twister");
twin = createDigitalTwin(cfg);

[estimatedMaliciousAngles,localizationSource] = ...
    requireAuthoritativeLocalization(cfg);

log = initializeLog(cfg,localizationSource);

previousWeights = twin.beamWeights(:,ceil(cfg.oru.numBeams/2));
previousWeights = previousWeights/norm(previousWeights,2);
previousPhaseIndex = zeros(numberOfRISElements,1,"uint8");
previousIntent = [];
previousKPM = [-100;0;5;0.2;5;0];
lastValidIntent = [];
lastAcceptedIntentVersion = -Inf;

for frame = 1:numberOfFrames
    frameTimer = tic;

    cleanChannels = buildAnalyticElementDomainChannels(twin,cfg,frame);
    [activeSurfaceMask,activeSurfaceCount] = ...
        getActiveMaliciousSurfaceMask(cfg,frame);

    controllerAngles = estimatedMaliciousAngles(:,activeSurfaceMask);

    % Build a compact context from the SAME element-domain channel used by
    % this scenario. No optimizer result is exposed to the LLM.
    context = buildDirectLLMContext( ...
        cleanChannels,twin,cfg,frame,previousKPM,controllerAngles, ...
        activeSurfaceCount,previousWeights,previousPhaseIndex);

    publishContext = mod(frame-1,max(1,double(cfg.llm.decisionPeriodFrames)))==0;

    llmLatencyMs = 0;
    llmModelLatencyMs = 0;
    apiStatus = "not-called";
    apiError = "";
    fallback = false;
    newIntentAccepted = false;

    % The sidecar call is local and bounded by sidecarTimeoutSeconds. On a
    % publish frame it submits fresh context, then every frame it polls the
    % latest cached GPT-OSS intent. Cloud inference continues asynchronously.
    llmTimer = tic;
    try
        [candidateIntent,llmDiagnostics] = callGPTOSSSidecar( ...
            context,cfg,publishContext);
        llmLatencyMs = getFieldOr( ...
            llmDiagnostics,"latencyMs",1000*toc(llmTimer));
        llmModelLatencyMs = getFieldOr( ...
            llmDiagnostics,"modelLatencyMs",0);

        candidateVersion = getFieldOr(llmDiagnostics,"intentVersion",-1);
        if candidateIntent.accepted && candidateVersion>lastAcceptedIntentVersion
            intent = candidateIntent;
            lastValidIntent = candidateIntent;
            previousIntent = candidateIntent;
            lastAcceptedIntentVersion = candidateVersion;
            newIntentAccepted = true;
            apiStatus = "llm-intent-accepted";
        elseif candidateIntent.accepted && ~isempty(lastValidIntent)
            intent = lastValidIntent;
            previousIntent = intent;
            apiStatus = "cached-last-valid";
        elseif ~isempty(lastValidIntent)
            intent = lastValidIntent;
            previousIntent = intent;
            apiStatus = "low-confidence-last-valid";
        else
            intent = createDirectFallbackIntent(cfg,twin,controllerAngles);
            previousIntent = intent;
            fallback = true;
            apiStatus = "low-confidence-safe-fallback";
        end
    catch exception
        llmLatencyMs = 1000*toc(llmTimer);
        apiError = string(exception.identifier)+": "+string(exception.message);

        % Intent-pending is expected while the asynchronous cloud request is
        % running. Reuse the last accepted intent without counting it as an
        % API failure. Only the initial period with no valid intent uses the
        % deterministic safe fallback.
        if string(exception.identifier)=="oranRIS:SidecarIntentPending"
            if ~isempty(lastValidIntent)
                intent = lastValidIntent;
                previousIntent = intent;
                apiStatus = "sidecar-pending-last-valid";
            else
                intent = createDirectFallbackIntent(cfg,twin,controllerAngles);
                previousIntent = intent;
                fallback = true;
                apiStatus = "sidecar-pending-safe-fallback";
            end
        else
            if ~cfg.llm.fallbackOnAPIError
                rethrow(exception)
            end
            if ~isempty(lastValidIntent)
                intent = lastValidIntent;
                previousIntent = intent;
                apiStatus = "sidecar-error-last-valid";
            else
                intent = createDirectFallbackIntent(cfg,twin,controllerAngles);
                previousIntent = intent;
                fallback = true;
                apiStatus = "sidecar-error-safe-fallback";
            end
        end
    end

    % ---------------------------------------------------------------
    % ASYNCHRONOUS LLM INTENT -> LOW-COMPLEXITY PHYSICAL TRANSLATION
    % ---------------------------------------------------------------
    % No beam enumeration, no candidate repair loop, and no call to
    % solveLLMBeamIntent. The first LLM beam is the selected desired beam.
    controlTimer = tic;
    [oruWeights,phaseIndex,diagnostics] = translateSupervisoryLLMIntent( ...
        intent,cleanChannels,twin,cfg,controllerAngles, ...
        previousWeights,previousPhaseIndex);
    translationLatencyMs = 1000*toc(controlTimer);

    assert(numel(oruWeights)==numberOfORUElements, ...
        "oranRIS:InvalidLLMWeightCount", ...
        "LLM translator produced %d O-RU weights; %d required.", ...
        numel(oruWeights),numberOfORUElements);
    assert(numel(phaseIndex)==numberOfRISElements, ...
        "oranRIS:InvalidLLMRISPhaseCount", ...
        "LLM translator produced %d RIS phase indices; %d required.", ...
        numel(phaseIndex),numberOfRISElements);

    oruWeights = complex(double(oruWeights(:)));
    if norm(oruWeights,2)<=1e-12
        oruWeights = previousWeights;
    end
    oruWeights = oruWeights/norm(oruWeights,2);
    phaseIndex = uint8(mod(double(phaseIndex),numberOfRISPhaseStates));
    risCoeff = exp(1j*risPhaseStep*double(phaseIndex));

    % Apply the malicious-RIS physical channel after the LLM has selected
    % its action. This matches the arbitrary-weight attack construction used
    % by the S4/S5/S6 defense runner.
    attackedChannels = addMaliciousRISElementContribution( ...
        cleanChannels,oruWeights,twin,cfg,frame,activeSurfaceMask);

    metrics = evaluateWeightedAction( ...
        attackedChannels,oruWeights,risCoeff,twin,cfg);
    nominalMetrics = evaluateWeightedAction( ...
        cleanChannels,oruWeights,risCoeff,twin,cfg);

    zeroRISCoeff = complex(zeros(numberOfRISElements,1));
    directMetrics = evaluateWeightedAction( ...
        attackedChannels,oruWeights,zeroRISCoeff,twin,cfg);

    nearestBeam = findNearestCodebookBeam(oruWeights,twin);

    log.beam(frame) = double(nearestBeam);
    log.llmSelectedBeam(frame) = diagnostics.llmSelectedBeam;
    log.oruWeights(:,frame) = oruWeights;
    log.phaseIndex(:,frame) = phaseIndex;
    log.risCoeff(:,frame) = risCoeff;
    log.rsrpDbm(frame) = metrics.rsrpDbm;
    log.sinrDb(frame) = metrics.sinrDb;
    log.cqi(frame) = metrics.cqi;
    log.bler(frame) = metrics.bler;
    log.throughputMbps(frame) = metrics.throughputMbps;
    log.receivedPowerW(frame) = metrics.receivedPowerW;
    log.directSinrDb(frame) = directMetrics.sinrDb;
    log.sinrImprovementDb(frame) = metrics.sinrDb-directMetrics.sinrDb;
    log.untrustedRISActive(frame) = any(activeSurfaceMask);
    log.untrustedRISCount(frame) = activeSurfaceCount;
    log.untrustedRISDegradationDb(frame) = ...
        nominalMetrics.sinrDb-metrics.sinrDb;
    log.attack(frame) = any(activeSurfaceMask);
    log.csiValid(frame) = true;

    if frame==1
        log.phaseChangeFraction(frame) = 0;
    else
        log.phaseChangeFraction(frame) = mean(phaseIndex~=previousPhaseIndex);
    end

    log.optimizerFeasible(frame) = diagnostics.feasible;
    log.optimizerIterations(frame) = 1;
    log.usefulGainDb(frame) = diagnostics.usefulGainDb;
    log.maximumMaliciousGainDb(frame) = diagnostics.maximumMaliciousGainDb;
    log.nullDepthDb(frame) = -diagnostics.maximumMaliciousGainDb;

    log.llmCalled(frame) = publishContext;
    log.llmIntentAccepted(frame) = newIntentAccepted;
    log.llmConfidence(frame) = intent.confidence;
    log.llmMode(frame) = string(intent.mode);
    log.llmRationale(frame) = string(intent.rationale);
    log.llmNullHalfWidthDeg(frame) = double(intent.nullHalfWidthDeg);
    log.llmMaximumMaliciousGainDb(frame) = ...
        double(intent.maximumMaliciousGainDb);
    log.llmMinimumSINRDb(frame) = double(intent.minimumSINRDb);
    log.llmLatencyMs(frame) = llmLatencyMs;
    log.llmModelLatencyMs(frame) = llmModelLatencyMs;
    log.translationLatencyMs(frame) = translationLatencyMs;
    log.llmFallback(frame) = fallback;
    log.apiStatus(frame) = apiStatus;
    log.apiError(frame) = apiError;

    log.latencyMs(frame) = 1000*toc(frameTimer);
    log.controlLatencyMs(frame) = log.latencyMs(frame);

    previousKPM = [metrics.rsrpDbm;metrics.sinrDb;metrics.cqi; ...
        metrics.bler;metrics.throughputMbps;log.latencyMs(frame)];
    previousWeights = oruWeights;
    previousPhaseIndex = phaseIndex;

    % Real wall-clock pacing is required for an asynchronous cloud LLM.
    if isfield(cfg.llm,"enforceWallClockPeriod") && ...
            cfg.llm.enforceWallClockPeriod
        controlPeriodSeconds = getControlPeriodSeconds(cfg);
        remainingSeconds = controlPeriodSeconds-toc(frameTimer);
        if remainingSeconds>0
            pause(remainingSeconds);
        end
        log.latencyMs(frame) = 1000*toc(frameTimer);
        log.controlLatencyMs(frame) = log.latencyMs(frame);
    end
end

weightNorms = vecnorm(log.oruWeights,2,1);
assert(all(abs(weightNorms-1)<1e-8), ...
    "oranRIS:NonUnitLLMWeights", ...
    "LLM scenario contains non-unit-norm O-RU weights.");

activeDegradation = log.untrustedRISDegradationDb(log.untrustedRISActive);
log.summary = table( ...
    mean(log.rsrpDbm,"omitnan"), ...
    mean(log.sinrDb,"omitnan"), ...
    finitePercentile(log.sinrDb,5), ...
    mean(log.cqi,"omitnan"), ...
    mean(log.bler,"omitnan"), ...
    mean(log.throughputMbps,"omitnan"), ...
    mean(activeDegradation,"omitnan"), ...
    mean(log.optimizerFeasible), ...
    finitePercentile(log.latencyMs,95), ...
    mean(log.llmLatencyMs(log.llmCalled),"omitnan"), ...
    finitePercentile(log.llmLatencyMs(log.llmCalled),95), ...
    sum(log.llmCalled), ...
    sum(log.llmFallback), ...
    mean(log.llmConfidence,"omitnan"), ...
    VariableNames={ ...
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

log.llmPublishedContextCount = sum(log.llmCalled);
log.llmAcceptedIntentFrameCount = sum(log.llmIntentAccepted);
log.llmFallbackFrameCount = sum(log.llmFallback);

disp(log.summary)
end


function log = initializeLog(cfg,localizationSource)
numberOfFrames = cfg.numFrames;
numberOfORUElements = cfg.oru.numElements;
numberOfRISElements = cfg.ris.numElements;

log = struct;
log.frame = (1:numberOfFrames).';
log.beam = zeros(numberOfFrames,1);
log.llmSelectedBeam = zeros(numberOfFrames,1);
log.oruWeights = complex(zeros(numberOfORUElements,numberOfFrames));
log.phaseIndex = zeros(numberOfRISElements,numberOfFrames,"uint8");
log.risCoeff = complex(zeros(numberOfRISElements,numberOfFrames));
log.rsrpDbm = nan(numberOfFrames,1);
log.sinrDb = nan(numberOfFrames,1);
log.cqi = nan(numberOfFrames,1);
log.bler = nan(numberOfFrames,1);
log.throughputMbps = nan(numberOfFrames,1);
log.receivedPowerW = nan(numberOfFrames,1);
log.directSinrDb = nan(numberOfFrames,1);
log.sinrImprovementDb = nan(numberOfFrames,1);
log.untrustedRISActive = false(numberOfFrames,1);
log.untrustedRISCount = zeros(numberOfFrames,1);
log.untrustedRISDegradationDb = nan(numberOfFrames,1);
log.attack = false(numberOfFrames,1);
log.latencyMs = nan(numberOfFrames,1);
log.controlLatencyMs = nan(numberOfFrames,1);
log.phaseChangeFraction = zeros(numberOfFrames,1);
log.csiValid = true(numberOfFrames,1);
log.optimizerFeasible = false(numberOfFrames,1);
log.optimizerIterations = ones(numberOfFrames,1);
log.usefulGainDb = nan(numberOfFrames,1);
log.maximumMaliciousGainDb = nan(numberOfFrames,1);
log.nullDepthDb = nan(numberOfFrames,1);

log.llmCalled = false(numberOfFrames,1);
log.llmIntentAccepted = false(numberOfFrames,1);
log.llmConfidence = nan(numberOfFrames,1);
log.llmMode = strings(numberOfFrames,1);
log.llmRationale = strings(numberOfFrames,1);
log.llmNullHalfWidthDeg = nan(numberOfFrames,1);
log.llmMaximumMaliciousGainDb = nan(numberOfFrames,1);
log.llmMinimumSINRDb = nan(numberOfFrames,1);
log.llmLatencyMs = zeros(numberOfFrames,1);
log.llmModelLatencyMs = zeros(numberOfFrames,1);
log.translationLatencyMs = zeros(numberOfFrames,1);
log.llmFallback = false(numberOfFrames,1);
log.apiStatus = strings(numberOfFrames,1);
log.apiError = strings(numberOfFrames,1);

log.defenseMode = "asynchronous-gpt-oss-supervisory";
log.localizationSource = localizationSource;
end


function context = buildDirectLLMContext( ...
    channels,twin,cfg,frame,previousKPM,maliciousAngles, ...
    activeSurfaceCount,previousWeights,previousPhaseIndex)
% Compact context compatible with buildGPTOSSPrompt/callGPTOSS.

context.frame = frame;
context.timestampUtc = string(datetime("now","TimeZone","UTC"));
context.kpm = struct( ...
    "rsrp_dbm",previousKPM(1), ...
    "sinr_db",previousKPM(2), ...
    "cqi",previousKPM(3), ...
    "bler",previousKPM(4), ...
    "throughput_mbps",previousKPM(5), ...
    "reported_latency_ms",previousKPM(6));

% Element-domain CSI is compressed so the prompt remains bounded.
directMagnitude = abs(channels.oruToUEElementChannel(:));
firstHopMagnitude = abs(channels.oruToRISElementChannels);
risUEMagnitude = abs(channels.h(:));
context.csi = struct( ...
    "valid",true, ...
    "direct_element_mean_magnitude",mean(directMagnitude), ...
    "direct_element_max_magnitude",max(directMagnitude), ...
    "oru_ris_mean_magnitude",mean(firstHopMagnitude,"all"), ...
    "ris_ue_mean_magnitude",mean(risUEMagnitude), ...
    "previous_oru_weight_peak",max(abs(previousWeights)), ...
    "previous_ris_phase_change_reference",double(previousPhaseIndex(1)));

[~,ueAngle] = rangeangle(channels.uePosition,cfg.position.oru);
context.deployment = struct( ...
    "carrier_hz",cfg.fc, ...
    "oru_elements",cfg.oru.numElements, ...
    "oru_beams",cfg.oru.numBeams, ...
    "trusted_ris_elements",cfg.ris.numElements, ...
    "trusted_ris_phase_bits",cfg.ris.phaseBits, ...
    "oru_position_m",cfg.position.oru(:).', ...
    "trusted_ris_position_m",cfg.position.ris(:).', ...
    "ue_position_m",channels.uePosition(:).', ...
    "trusted_ris_direction_deg",twin.angleORUToRIS(:).', ...
    "ue_direction_deg",ueAngle(:).', ...
    "channel_backend",cfg.channel.backend);

context.security = struct( ...
    "malicious_ris_active_count",activeSurfaceCount, ...
    "malicious_ris_directions_deg",maliciousAngles, ...
    "localization_uncertainty_deg",cfg.cdrl.localizationUncertaintyDeg, ...
    "maximum_malicious_gain_db",cfg.cdrl.maxMaliciousGainDb, ...
    "objective",[ ...
        "Select the preferred O-RU beam and malicious null constraints. " ...
        "Protect UE SINR and throughput while reducing illumination " ...
        "toward active malicious RIS directions."]);

context.malicious_ris_localization = buildMaliciousRISLocalization(cfg);
context.standardsContext = "";
end


function [weights,phaseIndex,diagnostics] = translateSupervisoryLLMIntent( ...
    intent,channels,twin,cfg,authoritativeAngles,previousWeights, ...
    previousPhaseIndex)
% Low-complexity translation of one supervisory LLM intent.
% No all-beam enumeration and no discrete phase-search loop.

% LLM chooses the desired beam directly. Only the FIRST returned candidate
% is used. This is intentionally different from solveLLMBeamIntent.
beams = unique(round(double(intent.candidateBeams(:))),"stable");
beams = beams(isfinite(beams) & beams>=1 & beams<=cfg.oru.numBeams);
if isempty(beams)
    selectedBeam = double(findNearestCodebookBeam(previousWeights,twin));
elseif numel(beams)>=cfg.oru.numBeams
    % A list containing the entire codebook is not a beam preference.
    % Hold the previous safe beam instead of silently mapping [1:16] to 1.
    selectedBeam = double(findNearestCodebookBeam(previousWeights,twin));
else
    selectedBeam = beams(1);
end

desiredWeights = complex(double(twin.beamWeights(:,selectedBeam)));
desiredWeights = desiredWeights/norm(desiredWeights,2);

% Prefer independently localized directions for physical safety/fairness.
% If unavailable, use the LLM-proposed null directions.
if isempty(authoritativeAngles)
    nullAngles = double(intent.nullAngles);
else
    nullAngles = double(authoritativeAngles);
end

% The LLM controls null-sector width. A wider requested sector produces a
% larger steering subspace. Keep a small bounded grid for low complexity.
nullHalfWidthDeg = min(cfg.llm.maximumNullWidthDeg, ...
    max(0,double(intent.nullHalfWidthDeg)));
nullMatrix = buildLLMNullMatrix(twin,cfg,nullAngles,nullHalfWidthDeg);

% Map the LLM requested maximum malicious gain to a continuous suppression
% factor. -80 dB -> ~1, 0 dB -> 0. This lets the LLM directly control how
% strongly its requested nulls modify the selected beam.
requestedGainDb = min(0,max(-80,double(intent.maximumMaliciousGainDb)));
suppressionStrength = min(1,max(0,-requestedGainDb/80));

if isempty(nullMatrix) || suppressionStrength<=0
    weights = desiredWeights;
    lambdaM = 0;
else
    % Weighted angular covariance. Stronger requested suppression increases
    % lambdaM, but the solve remains one bounded N_O x N_O linear system.
    RM = nullMatrix*nullMatrix';
    RM = RM/max(real(trace(RM)),realmin("double"));
    lambdaM = 10^(2*suppressionStrength)-1;
    systemMatrix = eye(cfg.oru.numElements)+lambdaM*RM;
    candidate = systemMatrix\desiredWeights;

    if norm(candidate,2)<=1e-12 || any(~isfinite(candidate))
        candidate = previousWeights;
    end
    weights = candidate/norm(candidate,2);
end

% Closed-form legitimate-RIS phase alignment. This is translation, not a
% combinatorial optimizer. It guarantees a valid 2^B quantized command.
phaseIndex = optimizeQuantizedRISForWeights(channels,weights,cfg);
if numel(phaseIndex)~=cfg.ris.numElements
    phaseIndex = previousPhaseIndex;
end

numberOfPhaseStates = 2^double(cfg.ris.phaseBits);
phaseStep = 2*pi/numberOfPhaseStates;
risCoeff = exp(1j*phaseStep*double(phaseIndex));
compositeChannel = formCompositeLegitimateChannel(channels,risCoeff,cfg);
usefulGainLinear = abs(weights'*compositeChannel)^2;

if isempty(nullMatrix)
    maximumMaliciousGainDb = -Inf;
else
    gains = abs(weights'*nullMatrix).^2;
    maximumMaliciousGainDb = 10*log10(max(max(gains),realmin("double")));
end

diagnostics = struct;
diagnostics.feasible = isfinite(usefulGainLinear) && usefulGainLinear>0;
diagnostics.usefulGainDb = 10*log10(max( ...
    usefulGainLinear,realmin("double")));
diagnostics.maximumMaliciousGainDb = maximumMaliciousGainDb;
diagnostics.llmSelectedBeam = selectedBeam;
diagnostics.suppressionStrength = suppressionStrength;
diagnostics.lambdaM = lambdaM;
end


function nullMatrix = buildLLMNullMatrix( ...
    twin,cfg,maliciousAngles,nullHalfWidthDeg)
nullMatrix = complex(zeros(cfg.oru.numElements,0));
if isempty(maliciousAngles)
    return
end

if nullHalfWidthDeg<=0
    offsets = 0;
else
    % 3-point axis sampling avoids a 3x3 grid per malicious RIS.
    offsets = [-nullHalfWidthDeg 0 nullHalfWidthDeg];
end

for surfaceIndex = 1:size(maliciousAngles,2)
    center = maliciousAngles(:,surfaceIndex);
    if nullHalfWidthDeg<=0
        angleList = center;
    else
        angleList = [ ...
            center+[offsets(1);0], ...
            center, ...
            center+[offsets(3);0], ...
            center+[0;offsets(1)], ...
            center+[0;offsets(3)]];
    end

    for sampleIndex = 1:size(angleList,2)
        angle = angleList(:,sampleIndex);
        angle(1) = max(-180,min(180,angle(1)));
        angle(2) = max(-90,min(90,angle(2)));
        steering = twin.oruSteering(cfg.fc,angle);
        steering = complex(double(steering(:)));
        steering = steering/norm(steering,2);
        nullMatrix(:,end+1) = steering; %#ok<AGROW>
    end
end
end


function phaseIndex = optimizeQuantizedRISForWeights(channels,weights,cfg)
numberOfPhaseStates = 2^double(cfg.ris.phaseBits);
phaseStep = 2*pi/numberOfPhaseStates;

directChannel = weights'*channels.oruToUEElementChannel;
incidentField = (weights'*channels.oruToRISElementChannels).';
perElementChannel = channels.h(:).*incidentField;

if abs(directChannel)>realmin("double")
    referencePhase = angle(directChannel);
elseif any(abs(perElementChannel)>realmin("double"))
    [~,strongestIndex] = max(abs(perElementChannel));
    referencePhase = angle(perElementChannel(strongestIndex));
else
    referencePhase = 0;
end

desiredPhase = referencePhase-angle(perElementChannel);
phaseIndex = uint8(mod(round(desiredPhase/phaseStep),numberOfPhaseStates));
end


function compositeChannel = formCompositeLegitimateChannel( ...
    channels,risCoeff,cfg)
efficiency = expandEfficiency( ...
    cfg.ris.amplitudeEfficiency,cfg.ris.numElements);
physicalCoeff = efficiency.*risCoeff(:);
risEquivalentChannel = channels.oruToRISElementChannels * ...
    (channels.h(:).*physicalCoeff);
compositeChannel = channels.oruToUEElementChannel(:)+risEquivalentChannel;
compositeChannel = complex(double(compositeChannel(:)));
end


function [estimatedAngles,source] = requireAuthoritativeLocalization(cfg)
% Require one explicit localization record per malicious RIS.
% S6 never derives controller information from hidden simulator truth.

numberOfSurfaces = size(cfg.untrustedRIS.positions,2);
records = buildMaliciousRISLocalization(cfg);
assert(numel(records)==numberOfSurfaces, ...
    "oranRIS:MissingLLMLocalization", ...
    ["S6 requires one explicit malicious-RIS localization record per " ...
     "surface. Set cfg.localization.enabled=true and provide " ...
     "cfg.localization.maliciousRISPositionEstimateM. " ...
     "Do not use hidden digital-twin geometry for S6."]);

estimatedAngles = zeros(2,numberOfSurfaces);
for surfaceIndex = 1:numberOfSurfaces
    confidence = double(records(surfaceIndex).confidence);
    assert(confidence>=cfg.localization.minimumConfidence, ...
        "oranRIS:LowLocalizationConfidence", ...
        "Localization confidence for malicious RIS %d is %.3f.", ...
        surfaceIndex,confidence);
    candidate = double(records(surfaceIndex).direction_estimate_deg(:));
    assert(numel(candidate)==2 && all(isfinite(candidate)), ...
        "oranRIS:InvalidLLMLocalization", ...
        "Invalid direction estimate for malicious RIS %d.",surfaceIndex);
    estimatedAngles(:,surfaceIndex) = candidate;
end
source = string(records(1).source);
end


function seconds = getControlPeriodSeconds(cfg)
if isfield(cfg,"controlPeriodSeconds") && ...
        isscalar(cfg.controlPeriodSeconds) && ...
        isfinite(double(cfg.controlPeriodSeconds)) && ...
        double(cfg.controlPeriodSeconds)>0
    seconds = double(cfg.controlPeriodSeconds);
elseif isfield(cfg,"controlPeriod") && ...
        isscalar(cfg.controlPeriod) && ...
        isfinite(double(cfg.controlPeriod)) && double(cfg.controlPeriod)>0
    seconds = double(cfg.controlPeriod);
else
    seconds = 0.1;
end
end

function [activeMask,activeCount] = ...
    getActiveMaliciousSurfaceMask(cfg,frameIndex)
if ~isfield(cfg,"untrustedRIS") || ...
        ~cfg.untrustedRIS.enabled || isempty(cfg.untrustedRIS.positions)
    activeMask = false(1,0);
    activeCount = 0;
    return
end

numberOfSurfaces = size(cfg.untrustedRIS.positions,2);
activeMask = false(1,numberOfSurfaces);
for surfaceIndex = 1:numberOfSurfaces
    activeMask(surfaceIndex) = ...
        frameIndex>=cfg.untrustedRIS.startFrame(surfaceIndex) && ...
        frameIndex<=cfg.untrustedRIS.stopFrame(surfaceIndex);
end
activeCount = sum(activeMask);
end


function attackedChannels = addMaliciousRISElementContribution( ...
    cleanChannels,weights,twin,cfg,frameIndex,activeSurfaceMask)
attackedChannels = cleanChannels;
if ~isfield(attackedChannels,"metadata")
    attackedChannels.metadata = struct;
end
attackedChannels.metadata.untrustedRISActive = any(activeSurfaceMask);
attackedChannels.metadata.untrustedRISActiveCount = sum(activeSurfaceMask);
attackedChannels.untrustedRISElementChannel = ...
    complex(zeros(cfg.oru.numElements,1));

if ~any(activeSurfaceMask)
    return
end

uePosition = double(cleanChannels.uePosition(:));
cleanDirectScalar = weights'*cleanChannels.oruToUEElementChannel(:);
numberOfSurfaces = size(cfg.untrustedRIS.positions,2);

for surfaceIndex = 1:numberOfSurfaces
    if ~activeSurfaceMask(surfaceIndex)
        continue
    end

    risPosition = double(cfg.untrustedRIS.positions(:,surfaceIndex));
    [distanceORURIS,angleORUToRIS] = ...
        rangeangle(risPosition,cfg.position.oru);
    [distanceRISUE,~] = rangeangle(uePosition,risPosition);

    directionToORU = unitVector(cfg.position.oru-risPosition);
    directionToUE = unitVector(uePosition-risPosition);
    normal = surfaceNormal(cfg.untrustedRIS.orientationsDeg(:,surfaceIndex));
    orientationGain = sqrt(abs(dot(normal,directionToORU))* ...
        abs(dot(normal,directionToUE)));

    pathAmplitude = cfg.untrustedRIS.numElements(surfaceIndex)* ...
        cfg.untrustedRIS.amplitudeEfficiency(surfaceIndex)* ...
        cfg.untrustedRIS.reflectionGainLinear(surfaceIndex)* ...
        orientationGain*db2mag(-fspl(distanceORURIS,cfg.lambda))* ...
        db2mag(-fspl(distanceRISUE,cfg.lambda));

    steering = twin.oruSteering(cfg.fc,angleORUToRIS);
    steering = complex(double(steering(:)));
    steering = steering/norm(steering,2);
    beamResponse = abs(weights'*steering);

    propagationPhase = -2*pi*(distanceORURIS+distanceRISUE)/cfg.lambda;
    mode = lower(string(cfg.untrustedRIS.mode(surfaceIndex)));

    switch mode
        case "destructive"
            if abs(cleanDirectScalar)>0
                attackPhase = angle(cleanDirectScalar)+pi;
            else
                attackPhase = propagationPhase;
            end
        case "random"
            attackPhase = deterministicRandomPhase( ...
                frameIndex,surfaceIndex, ...
                findNearestCodebookBeam(weights,twin));
        case "coherent"
            attackPhase = angle(cleanDirectScalar);
        case "passive"
            attackPhase = propagationPhase;
        otherwise
            error("oranRIS:UnknownUntrustedRISMode", ...
                "Unknown untrusted RIS mode: %s",mode);
    end

    maliciousScalar = pathAmplitude*beamResponse*exp(1j*attackPhase);
    attackedChannels.untrustedRISElementChannel = ...
        attackedChannels.untrustedRISElementChannel+weights*maliciousScalar;
end

attackedChannels.oruToUEElementChannel = ...
    cleanChannels.oruToUEElementChannel(:)+ ...
    attackedChannels.untrustedRISElementChannel;
end


function intent = createDirectFallbackIntent(cfg,twin,maliciousAngles)
intent = struct;
intent.mode = "safe_hold";
intent.candidateBeams = ceil(cfg.oru.numBeams/2);
intent.nullAngles = maliciousAngles;
intent.nullHalfWidthDeg = min(cfg.llm.maximumNullWidthDeg, ...
    cfg.cdrl.localizationUncertaintyDeg);
intent.maximumMaliciousGainDb = cfg.cdrl.maxMaliciousGainDb;
intent.minimumSINRDb = cfg.llm.minimumOperationalSINRDb;
intent.allowOnlineLearning = false;
intent.confidence = 0;
intent.rationale = "Deterministic initial fallback";
intent.accepted = false;
intent.source = "deterministic-fallback";
if isempty(twin.beamWeights) %#ok<UNRCH>
    intent.candidateBeams = 1;
end
end


function beamIndex = findNearestCodebookBeam(weights,twin)
weights = weights/norm(weights,2);
correlation = abs(twin.beamWeights'*weights);
[~,beamIndex] = max(correlation);
beamIndex = uint16(beamIndex);
end


function efficiency = expandEfficiency(value,count)
efficiency = double(value(:));
if isscalar(efficiency)
    efficiency = repmat(efficiency,count,1);
elseif numel(efficiency)~=count
    error("oranRIS:InvalidRISEfficiency", ...
        "RIS amplitudeEfficiency must be scalar or contain %d values.",count);
end
end


function vector = unitVector(vector)
vector = double(vector(:));
normValue = norm(vector,2);
if normValue<=realmin("double")
    error("oranRIS:CoincidentUntrustedRIS", ...
        "An untrusted RIS cannot coincide with the O-RU or UE.");
end
vector = vector/normValue;
end


function normal = surfaceNormal(orientationDeg)
orientationDeg = double(orientationDeg(:));
yaw = deg2rad(orientationDeg(1));
pitch = deg2rad(orientationDeg(2));
roll = deg2rad(orientationDeg(3));
rotationZ = [cos(yaw) -sin(yaw) 0;sin(yaw) cos(yaw) 0;0 0 1];
rotationY = [cos(pitch) 0 sin(pitch);0 1 0;-sin(pitch) 0 cos(pitch)];
rotationX = [1 0 0;0 cos(roll) -sin(roll);0 sin(roll) cos(roll)];
normal = rotationZ*rotationY*rotationX*[1;0;0];
normal = normal/norm(normal,2);
end


function phase = deterministicRandomPhase(frameIndex,surfaceIndex,beam)
seed = 12.9898*frameIndex+78.233*surfaceIndex+37.719*double(beam);
fraction = mod(sin(seed)*43758.5453,1);
phase = 2*pi*fraction;
end



function seed = seedFromConfig(cfg)
seed = 31;
if isfield(cfg,"randomSeed")
    candidate = double(cfg.randomSeed);
    if isscalar(candidate) && isfinite(candidate)
        seed = candidate;
    end
end
end


function value = finitePercentile(input,percentile)
input = double(input(:));
input = input(isfinite(input));
if isempty(input)
    value = NaN;
else
    value = prctile(input,percentile);
end
end


function value = getFieldOr(inputStruct,fieldName,defaultValue)
if isstruct(inputStruct) && isfield(inputStruct,fieldName)
    value = double(inputStruct.(fieldName));
    if ~isscalar(value) || ~isfinite(value)
        value = defaultValue;
    end
else
    value = defaultValue;
end
end
