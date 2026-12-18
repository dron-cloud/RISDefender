function controller = startMockORUWeightController(cfg)
%STARTMOCKORUWEIGHTCONTROLLER Validate quantized O-RU weight commands.
%
% Supports OWGT v1 and v2. Version 2 carries the originating KPM timestamp
% so the receiver can report command-side closed-loop latency.

controller = udpport("datagram","IPV4", ...
    LocalHost=cfg.cdrl.weightHost,LocalPort=cfg.cdrl.weightPort);
configureCallback(controller,"datagram",1,@(~,~)receiveCommand());
fprintf("Mock O-RU weight controller listening on %s:%d.\n", ...
    cfg.cdrl.weightHost,cfg.cdrl.weightPort);

    function receiveCommand()
        while controller.NumDatagramsAvailable>0
            datagram = read(controller,1,"uint8");
            packet = uint8(datagram.Data(:).');

            try
                command = decodeOWGT(packet,cfg);
            catch exception
                warning("oranRIS:InvalidORUWeightPacket","%s",exception.message);
                continue
            end

            appliedTimestampUs = nowUs();
            if command.originKpmTimestampUs>0
                closedLoopLatencyMs = double( ...
                    appliedTimestampUs-command.originKpmTimestampUs)/1e3;
            else
                closedLoopLatencyMs = NaN;
            end

            fprintf([ ...
                "O-RU weights applied seq=%u originKPM=%u elements=%d " + ...
                "phase_states=%d unique_states=%d closed_loop=%.3f ms.\n"], ...
                command.sequence,command.originKpmSequence, ...
                numel(command.phaseIndex),2^command.phaseBits, ...
                numel(unique(command.phaseIndex)),closedLoopLatencyMs);
        end
    end
end

function command = decodeOWGT(packet,cfg)
packet = uint8(packet(:).');
assert(numel(packet)>=24,"OWGT packet is too short.");
assert(isequal(char(packet(1:4)),'OWGT'),"Invalid OWGT magic.");

version = double(packet(5));
assert(version==1 || version==2,"Unsupported OWGT version %d.",version);

command.version = version;
command.phaseBits = double(packet(6));
count = double(readU16(packet(7:8)));
assert(count==cfg.oru.numElements,"OWGT element-count mismatch.");
command.sequence = readU32(packet(9:12));
command.timestampUs = readU64(packet(13:20));

if version==1
    command.originKpmSequence = uint32(0);
    command.originKpmTimestampUs = uint64(0);
    phaseStart = 21;
else
    command.originKpmSequence = readU32(packet(21:24));
    command.originKpmTimestampUs = readU64(packet(25:32));
    phaseStart = 33;
end

expectedLength = (phaseStart-1)+count+4;
assert(numel(packet)==expectedLength,"Invalid OWGT packet length.");

receivedChecksum = readU32(packet(end-3:end));
expectedChecksum = uint32(mod(sum(uint64(packet(1:end-4))),2^32));
assert(receivedChecksum==expectedChecksum,"Invalid OWGT checksum.");

command.phaseIndex = uint8(packet(phaseStart:phaseStart+count-1)).';
assert(all(double(command.phaseIndex)<2^command.phaseBits), ...
    "OWGT packet contains an invalid phase index.");
end

function value = readU16(bytes)
bytes = uint16(bytes);
value = bitor(bitshift(bytes(1),8),bytes(2));
end

function value = readU32(bytes)
bytes = uint32(bytes);
value = bitor(bitshift(bytes(1),24), ...
    bitor(bitshift(bytes(2),16), ...
    bitor(bitshift(bytes(3),8),bytes(4))));
end

function value = readU64(bytes)
value = uint64(0);
for k = 1:8
    value = bitor(bitshift(value,8),uint64(bytes(k)));
end
end

function value = nowUs()
value = uint64(posixtime(datetime("now","TimeZone","UTC"))*1e6);
end
