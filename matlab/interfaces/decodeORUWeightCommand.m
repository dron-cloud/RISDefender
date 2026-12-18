function command = decodeORUWeightCommand(packet,cfg)
%DECODEORUWEIGHTCOMMAND Decode the O-RU OWGT command sent by the C++ xApp.
%
% Current C++ OWGT v2 wire layout (network byte order):
%   1:4    magic "OWGT"
%   5      version = 2
%   6      O-RU phase-resolution bits
%   7:8    O-RU element count
%   9:12   control-command sequence
%   13:20  command-send timestamp [us since Unix epoch]
%   21:24  origin KPM sequence
%   25:32  origin KPM timestamp [us since Unix epoch]
%   33:... one uint8 phase index per O-RU element
%   tail   uint32 additive checksum
%
% V1 support is retained for the historical 20-byte-header layout, but the
% software-in-the-loop RISDefender stack uses v2.

packet = uint8(packet(:).');

assert(numel(packet) >= 12, ...
    "oranRIS:OWGTTooShort", ...
    "OWGT packet is too short (%d bytes).",numel(packet));

assert(isequal(char(packet(1:4)),'OWGT'), ...
    "oranRIS:OWGTMagic", ...
    "Invalid OWGT magic.");

version = double(packet(5));
phaseBits = double(packet(6));
numElements = double(readU16BE(packet(7:8)));

assert(numElements == cfg.oru.numElements, ...
    "oranRIS:OWGTElementCount", ...
    "OWGT element-count mismatch: packet=%d cfg=%d.", ...
    numElements,cfg.oru.numElements);

assert(phaseBits == cfg.oru.phaseBits, ...
    "oranRIS:OWGTPhaseBits", ...
    "OWGT phase-bit mismatch: packet=%d cfg=%d.", ...
    phaseBits,cfg.oru.phaseBits);

command = struct();
command.version = uint8(version);
command.phaseBits = uint8(phaseBits);
command.numElements = uint16(numElements);
command.sequence = readU32BE(packet(9:12));

switch version
    case 1
        % Historical compatibility path.
        headerLength = 20;
        expectedLength = headerLength + numElements + 4;

        assert(numel(packet) == expectedLength, ...
            "oranRIS:OWGTV1Length", ...
            "Invalid OWGT v1 length: received=%d expected=%d.", ...
            numel(packet),expectedLength);

        command.commandTimestampUs = uint64(0);
        command.originKPMSequence = uint32(0);
        command.originKPMTimestampUs = uint64(0);

    case 2
        headerLength = 32;
        expectedLength = headerLength + numElements + 4;

        assert(numel(packet) == expectedLength, ...
            "oranRIS:OWGTV2Length", ...
            "Invalid OWGT v2 length: received=%d expected=%d.", ...
            numel(packet),expectedLength);

        command.commandTimestampUs = ...
            readU64BE(packet(13:20));

        command.originKPMSequence = ...
            readU32BE(packet(21:24));

        command.originKPMTimestampUs = ...
            readU64BE(packet(25:32));

    otherwise
        error("oranRIS:OWGTVersion", ...
            "Unsupported OWGT version: %d",version);
end

phaseFirst = headerLength + 1;
phaseLast = headerLength + numElements;
command.phaseIndex = uint8(packet(phaseFirst:phaseLast)).';

states = 2^cfg.oru.phaseBits;
bad = find(double(command.phaseIndex) >= states,1);
assert(isempty(bad), ...
    "oranRIS:OWGTPhaseIndex", ...
    "OWGT phase index %d at element %d exceeds %d states.", ...
    double(command.phaseIndex(bad)),bad,states);

receivedChecksum = readU32BE(packet(end-3:end));
expectedChecksum = uint32(mod(sum(uint64(packet(1:end-4))),2^32));
assert(receivedChecksum == expectedChecksum, ...
    "oranRIS:OWGTChecksum", ...
    "Invalid OWGT checksum: received=%u expected=%u.", ...
    receivedChecksum,expectedChecksum);

command.checksum = receivedChecksum;
command.originKpmSequence = command.originKPMSequence;
command.originKpmTimestampUs = command.originKPMTimestampUs;

if command.originKPMTimestampUs > 0
    nowUs = uint64(floor(posixtime(datetime("now","TimeZone","UTC"))*1e6));
    if nowUs >= command.originKPMTimestampUs
        command.closedLoopLatencyMs = ...
            double(nowUs-command.originKPMTimestampUs)/1000;
    else
        command.closedLoopLatencyMs = NaN;
    end
else
    command.closedLoopLatencyMs = NaN;
end

end

function value = readU16BE(bytes)
bytes = uint16(bytes);
value = bitor(bitshift(bytes(1),8),bytes(2));
end

function value = readU32BE(bytes)
bytes = uint32(bytes);
value = bitor(bitshift(bytes(1),24), ...
    bitor(bitshift(bytes(2),16), ...
    bitor(bitshift(bytes(3),8),bytes(4))));
end

function value = readU64BE(bytes)
bytes = uint64(bytes);
value = uint64(0);
for k = 1:8
    value = bitor(bitshift(value,8),bytes(k));
end
end
