function results = runS0NoRISReferenceStudy(outputFolder,cfg)
%RUNS0NORISREFERENCESTUDY Generate the clean no-RIS reference for RQ2.
%
% S0 disables all U-RISs and applies no authorized-RIS reflection. At each
% frame, the O-RU selects the best codebook beam from the measured direct
% channel only. This implements the paper's "No RIS / best O-RU codebook
% beam" reference without using authorized-RIS or U-RIS assistance.
%
% The function returns a frame-level log with the same principal KPM fields
% used by the S1/S2/S6 comparison so that S0 can be averaged over exactly the
% same frame interval (51--450) as the attack-active RQ2 measurements.

arguments
    outputFolder (1,1) string = fullfile(pwd,"results","S0_no_RIS")
    cfg (1,1) struct = struct()
end

if isempty(fieldnames(cfg))
    cfg = defaultConfig;
end

assert(lower(string(cfg.channel.backend))=="analytic", ...
    "oranRIS:S0RequiresAnalyticBackend", ...
    "S0 requires cfg.channel.backend to be analytic for paired RQ2 comparison.");

requiredFunctions = [ ...
    "createDigitalTwin" "getTrueChannels" "mockMeasuredInputs" ...
    "evaluateAction"];
for k = 1:numel(requiredFunctions)
    assert(~isempty(which(requiredFunctions(k))), ...
        "oranRIS:MissingFunction", ...
        "Required function is missing: %s",requiredFunctions(k));
end

if ~isfolder(outputFolder)
    mkdir(outputFolder);
end

% S0 contains neither an authorized-RIS contribution nor any U-RIS attack.
cfgS0 = cfg;
cfgS0.attack.enabled = false;
cfgS0.untrustedRIS.enabled = false;
cfgS0.network.sendRISPackets = false;
cfgS0.network.sendCSIPackets = false;

rng(cfgS0.randomSeed,"twister");
twin = createDigitalTwin(cfgS0);

numberOfFrames = cfgS0.numFrames;
numberOfRISElements = cfgS0.ris.numElements;
numberOfORUElements = cfgS0.oru.numElements;
zeroRISCoeff = complex(zeros(numberOfRISElements,1));

previousBeam = uint16(ceil(cfgS0.oru.numBeams/2));
previousKPM = [-120;-20;0;1;0;0];

log = struct;
log.frame = (1:numberOfFrames).';
log.beam = zeros(numberOfFrames,1);
log.oruWeights = complex(zeros(numberOfORUElements,numberOfFrames));
log.phaseIndex = zeros(numberOfRISElements,numberOfFrames,"uint8");
log.risCoeff = complex(zeros(numberOfRISElements,numberOfFrames));
log.rsrpDbm = nan(numberOfFrames,1);
log.sinrDb = nan(numberOfFrames,1);
log.cqi = nan(numberOfFrames,1);
log.bler = nan(numberOfFrames,1);
log.throughputMbps = nan(numberOfFrames,1);
log.receivedPowerW = nan(numberOfFrames,1);
log.latencyMs = nan(numberOfFrames,1);
log.controlLatencyMs = nan(numberOfFrames,1);
log.csiValid = false(numberOfFrames,1);
log.untrustedRISActive = false(numberOfFrames,1);
log.untrustedRISCount = zeros(numberOfFrames,1);
log.untrustedRISDegradationDb = zeros(numberOfFrames,1);

for frame = 1:numberOfFrames
    frameTimer = tic;

    channels = getTrueChannels(twin,cfgS0,frame);
    measured = mockMeasuredInputs(channels,previousKPM,cfgS0,frame);

    % Best O-RU codebook beam using only the measured direct channel.
    % If CSI is unavailable, retain the previous serving beam.
    if measured.csiValid && ~isempty(measured.hd)
        directMetric = abs(measured.hd(:)).^2;
        [~,bestBeam] = max(directMetric);
        beamIndex = uint16(bestBeam);
    else
        beamIndex = previousBeam;
    end

    % Authorized RIS is physically inactive in S0: all reflection
    % coefficients are zero. U-RISs are disabled in cfgS0 above.
    metrics = evaluateAction( ...
        channels,beamIndex,zeroRISCoeff,twin,cfgS0);

    latencyMs = 1000*toc(frameTimer);
    normalizedWeights = twin.beamWeights(:,double(beamIndex));
    normalizedWeights = normalizedWeights/norm(normalizedWeights);

    log.beam(frame) = double(beamIndex);
    log.oruWeights(:,frame) = normalizedWeights;
    log.risCoeff(:,frame) = zeroRISCoeff;
    log.rsrpDbm(frame) = metrics.rsrpDbm;
    log.sinrDb(frame) = metrics.sinrDb;
    log.cqi(frame) = metrics.cqi;
    log.bler(frame) = metrics.bler;
    log.throughputMbps(frame) = metrics.throughputMbps;
    if isfield(metrics,"receivedPowerW")
        log.receivedPowerW(frame) = metrics.receivedPowerW;
    end
    log.latencyMs(frame) = latencyMs;
    log.controlLatencyMs(frame) = latencyMs;
    log.csiValid(frame) = logical(measured.csiValid);

    previousKPM = [metrics.rsrpDbm;metrics.sinrDb;metrics.cqi; ...
        metrics.bler;metrics.throughputMbps;latencyMs];
    previousBeam = beamIndex;
end

log.beamCodebook = twin.beamWeights;

summaryTable = table( ...
    "S0", ...
    "No RIS", ...
    "Best direct-link O-RU codebook beam", ...
    mean(log.rsrpDbm,"omitnan"), ...
    mean(log.sinrDb,"omitnan"), ...
    finitePercentile(log.sinrDb,5), ...
    mean(log.cqi,"omitnan"), ...
    mean(log.bler,"omitnan"), ...
    mean(log.throughputMbps,"omitnan"), ...
    'VariableNames',{ ...
    'ScenarioID','Scenario','ControlMethod','MeanRSRPDbm', ...
    'MeanSINRDb','FifthPercentileSINRDb','MeanCQI', ...
    'MeanBLER','MeanThroughputMbps'});

writetable(summaryTable,fullfile(outputFolder,"S0_summary.csv"));
save(fullfile(outputFolder,"S0_no_RIS.mat"), ...
    "log","summaryTable","cfgS0","-v7.3");

results = struct;
results.scenarioID = "S0";
results.configS0 = cfgS0;
results.logS0 = log;
results.summaryTable = summaryTable;
results.outputFolder = outputFolder;

disp(summaryTable);
fprintf("S0 no-RIS results saved in:\n%s\n",outputFolder);
end

function value = finitePercentile(data,percent)
data = double(data(:));
data = data(isfinite(data));
if isempty(data)
    value = NaN;
else
    value = prctile(data,percent);
end
end
