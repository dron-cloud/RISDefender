function runMockORANMeasuredSource(cfg)
%RUNMOCKORANMEASUREDSOURCE Send paired CSI2 and KPM1 reports to the mock RAN.
% This is a software-in-the-loop source. Real deployments replace it with
% the O-DU/PHY measurement provider while preserving the packet contract.

rng(cfg.randomSeed,"twister");
twin = createDigitalTwin(cfg);
socket = udpport("datagram","IPV4");
previousKPM = [-120;-20;0;1;0;0];
previousBeam = uint16(ceil(cfg.oru.numBeams/2));
previousPhase = zeros(cfg.ris.numElements,1,"uint8");
ueId = uint32(1);

for frame = 1:cfg.numFrames
    channels = getTrueChannels(twin,cfg,frame);
    measured = mockMeasuredInputs(channels,previousKPM,cfg,frame);
    [beam,phase,risCoeff] = jointBeamRISOptimizer( ...
        measured.g,measured.h,measured.hd,measured.kpm,previousBeam, ...
        previousPhase,uint8(cfg.ris.phaseBits),cfg.controller.switchPenalty, ...
        cfg.controller.phaseChangePenalty,measured.csiValid);
    metrics = evaluateAction(channels,beam,risCoeff,twin,cfg);
    kpm = [metrics.rsrpDbm;metrics.sinrDb;metrics.cqi;metrics.bler; ...
        metrics.throughputMbps;0];

    csiPacket = encodeMeasuredCSI(uint32(frame),ueId,measured,cfg);
    write(socket,csiPacket,"uint8",cfg.network.csiHost,cfg.network.csiPort);
    kpmPacket = encodeMockKPM(uint32(frame),ueId,kpm,measured.csiValid);
    write(socket,kpmPacket,"uint8",cfg.network.oruToODUHost, ...
        cfg.network.oruToODUPort);

    fprintf("Paired measurement seq=%d beam=%d CSI=%d bytes KPM=%d bytes.\n", ...
        frame,beam,numel(csiPacket),numel(kpmPacket));
    previousKPM = kpm;
    previousBeam = beam;
    previousPhase = phase;
    pause(cfg.controlPeriodSeconds);
end
end
