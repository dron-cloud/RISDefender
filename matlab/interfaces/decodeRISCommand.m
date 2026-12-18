function command = decodeRISCommand(packet,cfg)
%DECODERISCOMMAND Decode the RISC command sent by the C++ xApp.
%
% Current C++ RISC v2 wire layout (network byte order):
%   1:4    magic "RISC"
%   5      version = 2
%   6      RIS phase-resolution bits
%   7:8    rows
%   9:10   columns
%   11:12  zero-based source beam ID
%   13:16  control-command sequence
%   17:24  command-send timestamp [us since Unix epoch]
%   25:28  origin KPM sequence
%   29:36  origin KPM timestamp [us since Unix epoch]
%   37:... one uint8 phase index per RIS element
%   tail   uint32 additive checksum
%
% RISC v1 follows the original prototype layout documented in PROTOCOL.md.

packet = uint8(packet(:).');

assert(numel(packet) >= 16, ...
    "oranRIS:RISCTooShort", ...
    "RISC packet is too short (%d bytes).",numel(packet));

assert(isequal(char(packet(1:4)),'RISC'), ...
    "oranRIS:RISCMagic", ...
    "Invalid RISC magic.");

version = double(packet(5));
phaseBits = double(packet(6));
rows = double(readU16BE(packet(7:8)));
columns = double(readU16BE(packet(9:10)));
beamIndex = double(readU16BE(packet(11:12)));
numElements = rows*columns;

assert(rows == cfg.ris.rows && columns == cfg.ris.columns, ...
    "oranRIS:RISCDimensions", ...
    "RISC dimension mismatch: packet=%dx%d cfg=%dx%d.", ...
    rows,columns,cfg.ris.rows,cfg.ris.columns);

assert(numElements == cfg.ris.numElements, ...
    "oranRIS:RISCElementCount", ...
    "RISC element-count mismatch: packet=%d cfg=%d.", ...
    numElements,cfg.ris.numElements);

assert(phaseBits == cfg.ris.phaseBits, ...
    "oranRIS:RISCPhaseBits", ...
    "RISC phase-bit mismatch: packet=%d cfg=%d.", ...
    phaseBits,cfg.ris.phaseBits);

command = struct();
command.version = uint8(version);
command.phaseBits = uint8(phaseBits);
command.rows = uint16(rows);
command.columns = uint16(columns);
command.numElements = uint16(numElements);
command.beamIndex = beamIndex;

switch version
    case 1
        headerLength = 24;
        expectedLength = headerLength + numElements + 4;
        assert(numel(packet) == expectedLength, ...
            "oranRIS:RISCV1Length", ...
            "Invalid RISC v1 length: received=%d expected=%d.", ...
            numel(packet),expectedLength);

        command.sequence = readU32BE(packet(13:16));
        command.commandTimestampUs = readU64BE(packet(17:24));
        command.originKPMSequence = uint32(0);
        command.originKPMTimestampUs = uint64(0);

    case 2
        headerLength = 36;
        expectedLength = headerLength + numElements + 4;
        assert(numel(packet) == expectedLength, ...
            "oranRIS:RISCV2Length", ...
            "Invalid RISC v2 length: received=%d expected=%d.", ...
            numel(packet),expectedLength);

        command.sequence = readU32BE(packet(13:16));
        command.commandTimestampUs = readU64BE(packet(17:24));
        command.originKPMSequence = readU32BE(packet(25:28));
        command.originKPMTimestampUs = readU64BE(packet(29:36));

    otherwise
        error("oranRIS:RISCVersion", ...
            "Unsupported RISC version: %d",version);
end

phaseFirst = headerLength + 1;
phaseLast = headerLength + numElements;
command.phaseIndex = uint8(packet(phaseFirst:phaseLast)).';

states = 2^cfg.ris.phaseBits;
bad = find(double(command.phaseIndex) >= states,1);
assert(isempty(bad), ...
    "oranRIS:RISCPhaseIndex", ...
    "RISC phase index %d at element %d exceeds %d states.", ...
    double(command.phaseIndex(bad)),bad,states);

receivedChecksum = readU32BE(packet(end-3:end));
expectedChecksum = uint32(mod(sum(uint64(packet(1:end-4))),2^32));
assert(receivedChecksum == expectedChecksum, ...
    "oranRIS:RISCChecksum", ...
    "Invalid RISC checksum: received=%u expected=%u.", ...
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
