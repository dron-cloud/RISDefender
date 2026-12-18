function runMockE2KPMSource(cfg)
%RUNMOCKE2KPMSOURCE Transmit changing mock UE KPM reports over UDP.

socket = udpport("datagram","IPV4");
ueId = uint32(1);
verbose = ~isfield(cfg.network,"verbose") || cfg.network.verbose;
for sequence = 1:cfg.numFrames
    t = (sequence-1)*cfg.controlPeriodSeconds;
    sinrDb = 8+3*sin(2*pi*0.1*t)+0.5*randn;
    rsrpDbm = -88+0.5*sin(2*pi*0.05*t)+randn;
    cqi = max(0,min(15,round((sinrDb+6)/2)));
    bler = min(1,max(0,0.5*exp(-0.18*(sinrDb+3))));
    throughputMbps = cfg.bandwidthHz*log2(1+db2pow(sinrDb))/1e6;
    latencyMs = 4+rand;
    kpm = [rsrpDbm;sinrDb;cqi;bler;throughputMbps;latencyMs];
    packet = encodeMockKPM(uint32(sequence),ueId,kpm,true);
    write(socket,packet,"uint8",cfg.network.kpmHost,cfg.network.kpmPort);
    if verbose
        messageFormat = "KPM sent seq=%d UE=%d destination=%s:%d " + ...
            "RSRP=%.2f dBm SINR=%.2f dB CQI=%d BLER=%.3f " + ...
            "throughput=%.2f Mbps latency=%.2f ms\n";
        fprintf(messageFormat, ...
            sequence,ueId,cfg.network.kpmHost,cfg.network.kpmPort, ...
            rsrpDbm,sinrDb,cqi,bler,throughputMbps,latencyMs);
    end
    pause(cfg.controlPeriodSeconds);
end
if verbose
    fprintf("Mock KPM source completed: %d report(s) sent.\n",cfg.numFrames);
end
end
