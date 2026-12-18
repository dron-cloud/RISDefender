function controller = startMockRISController(cfg)
%STARTMOCKRISCONTROLLER Start a validating UDP RIS-controller emulator.
%
% Supports RISC v1 and v2. Version 2 carries origin-KPM metadata used for
% receiver-side closed-loop latency measurement.

controller = udpport("datagram","IPV4", ...
    LocalHost="0.0.0.0",LocalPort=cfg.network.risPort);
state.cfg = cfg;
state.lastSequence = uint32(0);
state.lastCommand = [];
controller.UserData = state;
configureCallback(controller,"datagram",1,@receiveCommand);
fprintf("Mock RIS controller listening on UDP port %d.\n", ...
    cfg.network.risPort);
end

function receiveCommand(socket,~)
datagram = read(socket,1,"uint8");
try
    command = decodeRISCommand(datagram.Data,socket.UserData.cfg);
    if command.sequence<=socket.UserData.lastSequence
        warning("Rejected stale RIS sequence %u.",command.sequence);
        return
    end

    currentUs = nowUs();
    ageSeconds = double(currentUs-command.timestampUs)/1e6;
    if ageSeconds>socket.UserData.cfg.network.maxCommandAgeSeconds
        warning("Rejected stale RIS command with age %.3f seconds.",ageSeconds);
        return
    end

    if command.originKpmTimestampUs>0
        closedLoopLatencyMs = ...
            double(currentUs-command.originKpmTimestampUs)/1e3;
    else
        closedLoopLatencyMs = NaN;
    end

    command.appliedTimestampUs = currentUs;
    socket.UserData.lastSequence = command.sequence;
    socket.UserData.lastCommand = command;

    fprintf([ ...
        "RIS applied seq=%u originKPM=%u beam=%d elements=%d " + ...
        "closed_loop=%.3f ms.\n"], ...
        command.sequence,command.originKpmSequence,command.beamIndex, ...
        numel(command.phaseIndex),closedLoopLatencyMs);
catch exception
    warning("Rejected RIS command: %s",exception.message);
end
end

function value = nowUs()
value = uint64(posixtime(datetime("now","TimeZone","UTC"))*1e6);
end
