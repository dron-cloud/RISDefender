function log = runUSRPClosedLoop(cfg)
%RUNUSRPCLOSEDLOOP Run OTA measurement with joint beam/RIS HIL control.
% The USRP measures a scalar link. In twin-calibrated mode this measurement
% calibrates the structured CSI tensors supplied by the selected twin backend.

if ~cfg.usrp.enabled
    error("oranRIS:USRPDisabled", ...
        "Set cfg.usrp.enabled=true before starting RF transmission.");
end
if string(cfg.usrp.csiMode)~="twin-calibrated"
    error("oranRIS:UnsupportedUSRPCSMode", ...
        "The implemented USRP CSI mode is twin-calibrated.");
end

validateUSRPConfiguration(cfg,true);
[waveform,reference] = createUSRPProbeWaveform(cfg);
twin = createDigitalTwin(cfg);
[~,activeUEIndex] = getActiveUEPosition(cfg);
radio = openUSRPRadio(cfg,waveform);
radioCleanup = onCleanup(@()closeUSRPRadio(radio)); %#ok<NASGU>

if cfg.network.sendRISPackets || cfg.usrp.sendBeamPackets
    controlSocket = udpport("datagram","IPV4");
else
    controlSocket = [];
end

numFrames = cfg.numFrames;
previousBeam = uint16(ceil(cfg.oru.numBeams/2));
previousPhase = zeros(cfg.ris.numElements,1,"uint8");
sequence = uint32(0);

log.frame = (1:numFrames).';
log.beam = zeros(numFrames,1);
log.rsrpDbm = nan(numFrames,1);
log.rxPowerDbfs = nan(numFrames,1);
log.sinrDb = -inf(numFrames,1);
log.cqi = zeros(numFrames,1);
log.bler = ones(numFrames,1);
log.throughputMbps = zeros(numFrames,1);
log.latencyMs = zeros(numFrames,1);
log.phaseChangeFraction = zeros(numFrames,1);
log.dropped = false(numFrames,1);
log.csiValid = false(numFrames,1);
log.attackDegradationDb = zeros(numFrames,1);
log.csiSource = repmat("USRP scalar + digital-twin structure",numFrames,1);

for frame = 1:numFrames
    loopTimer = tic;
    [rxSamples,dropped] = captureUSRPFrame(radio,cfg);
    ota = estimateUSRPMeasurement(rxSamples,reference,cfg,dropped);

    referenceChannels = getTrueChannels(twin,cfg,frame);
    measuredChannels = calibrateTwinCSI(referenceChannels,ota,previousBeam);
    kpm = [ota.rsrpDbm;ota.sinrDb;ota.cqi;ota.bler; ...
        ota.throughputMbps;0];

    [beamIndex,phaseIndex,~,~,diagnostics] = ...
        jointBeamRISOptimizer( ...
        measuredChannels.g,measuredChannels.h,measuredChannels.hd,kpm, ...
        previousBeam,previousPhase,uint8(cfg.ris.phaseBits), ...
        cfg.controller.switchPenalty,cfg.controller.phaseChangePenalty, ...
        ota.valid);

    sequence = sequence+1;
    if cfg.network.sendRISPackets
        risPacket = encodeRISCommand(sequence,beamIndex,phaseIndex,cfg);
        write(controlSocket,risPacket,"uint8", ...
            cfg.network.risHost,cfg.network.risPort);
    end
    if cfg.usrp.sendBeamPackets
        beamPacket = encodeBeamControl(sequence, ...
            activeUEIndex,beamIndex);
        write(controlSocket,beamPacket,"uint8", ...
            cfg.usrp.beamHost,cfg.usrp.beamPort);
    end

    latencyMs = 1000*toc(loopTimer);
    log.beam(frame) = double(beamIndex);
    log.rsrpDbm(frame) = ota.rsrpDbm;
    log.rxPowerDbfs(frame) = ota.rxPowerDbfs;
    log.sinrDb(frame) = ota.sinrDb;
    log.cqi(frame) = ota.cqi;
    log.bler(frame) = ota.bler;
    log.throughputMbps(frame) = ota.throughputMbps;
    log.latencyMs(frame) = latencyMs;
    log.phaseChangeFraction(frame) = diagnostics(4);
    log.dropped(frame) = ota.dropped;
    log.csiValid(frame) = ota.valid;

    baselineValues = log.sinrDb(1:min(frame,10));
    baseline = median(baselineValues,"omitmissing");
    if isfinite(baseline) && isfinite(ota.sinrDb)
        log.attackDegradationDb(frame) = max(0,baseline-ota.sinrDb);
    end

    fprintf(["USRP frame=%d UE=%d beam=%d Rx=%.2f dBFS " ...
        "RSRP=%.2f dBm SINR=%.2f dB CQI=%d BLER=%.3f " ...
        "throughput=%.3f Mbps latency=%.2f ms dropped=%d\n"], ...
        frame,activeUEIndex,beamIndex,ota.rxPowerDbfs, ...
        ota.rsrpDbm,ota.sinrDb,ota.cqi,ota.bler, ...
        ota.throughputMbps,latencyMs,ota.dropped);

    previousBeam = beamIndex;
    previousPhase = phaseIndex;
end

log.summary = table( ...
    mean(log.sinrDb(isfinite(log.sinrDb))), ...
    mean(log.throughputMbps), ...
    prctile(log.latencyMs,95), ...
    mean(log.csiValid),mean(log.dropped), ...
    VariableNames=["MeanSINRDb","MeanThroughputMbps", ...
    "LatencyP95Ms","CSIAvailability","DroppedFrameFraction"]);
disp(log.summary);
end

function channels = calibrateTwinCSI(referenceChannels,ota,beamIndex)
channels = referenceChannels;
if ~ota.valid
    channels.g(:) = complex(NaN);
    channels.h(:) = complex(NaN);
    channels.hd(:) = complex(NaN);
    return
end

referenceScalar = referenceChannels.hd(double(beamIndex));
if abs(referenceScalar)<realmin("double")
    referenceScalar = complex(realmin("double"));
end
alpha = ota.channel/referenceScalar;
rootAlpha = sqrt(alpha);
channels.g = referenceChannels.g.*rootAlpha;
channels.h = referenceChannels.h.*rootAlpha;
channels.hd = referenceChannels.hd.*alpha;
channels.metadata.csiSource = "USRP scalar + digital-twin structure";
end
