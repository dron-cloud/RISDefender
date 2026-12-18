function log = runMeasuredHardwareClosedLoop(cfg,provider)
%RUNMEASUREDHARDWARECLOSEDLOOP Hardware loop without digital-twin CSI oracle.
% provider additionally requires readKPM() and applyControl(beam,phase).

if ~isfield(provider,"readKPM") || ~isa(provider.readKPM,'function_handle') || ...
        ~isfield(provider,"applyControl") || ...
        ~isa(provider.applyControl,'function_handle')
    error("oranRIS:InvalidHardwareProvider", ...
        "provider requires readKPM and applyControl function handles.");
end

previousBeam = uint16(ceil(cfg.oru.numBeams/2));
previousPhase = zeros(cfg.ris.numElements,1,"uint8");
ueId = uint32(1);
log.frame = (1:cfg.numFrames).';
log.beam = zeros(cfg.numFrames,1);
log.rsrpDbm = nan(cfg.numFrames,1);
log.sinrDb = nan(cfg.numFrames,1);
log.cqi = nan(cfg.numFrames,1);
log.bler = nan(cfg.numFrames,1);
log.throughputMbps = nan(cfg.numFrames,1);
log.controlLatencyMs = nan(cfg.numFrames,1);
log.commandAcknowledged = false(cfg.numFrames,1);

for frame=1:cfg.numFrames
    frameTimer=tic;
    measured = measurePhysicalCSI(cfg,provider,uint32(frame),ueId);
    kpmReport = provider.readKPM();
    kpm = [kpmReport.rsrpDbm;kpmReport.sinrDb;kpmReport.cqi; ...
        kpmReport.bler;kpmReport.throughputMbps;kpmReport.latencyMs];
    [beam,phase] = jointBeamRISOptimizer(measured.g,measured.h,measured.hd, ...
        kpm,previousBeam,previousPhase,uint8(cfg.ris.phaseBits), ...
        cfg.controller.switchPenalty,cfg.controller.phaseChangePenalty, ...
        measured.csiValid);
    acknowledged = logical(provider.applyControl(beam,phase));
    if ~acknowledged
        error("oranRIS:ControlNotApplied", ...
            "Frame %d control was not acknowledged; state was not advanced.",frame);
    end
    latency=1000*toc(frameTimer);
    log.beam(frame)=double(beam);
    log.rsrpDbm(frame)=kpmReport.rsrpDbm;
    log.sinrDb(frame)=kpmReport.sinrDb;
    log.cqi(frame)=kpmReport.cqi;
    log.bler(frame)=kpmReport.bler;
    log.throughputMbps(frame)=kpmReport.throughputMbps;
    log.controlLatencyMs(frame)=latency;
    log.commandAcknowledged(frame)=acknowledged;
    previousBeam=beam; previousPhase=phase;
end
end
