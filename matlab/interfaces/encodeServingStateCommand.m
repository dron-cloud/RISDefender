function packet = encodeServingStateCommand(sequence,beamIndex,oruPhaseIndex,risPhaseIndex,cfg)
%ENCODESERVINGSTATECOMMAND Encode the nominal S1 serving state for the xApp.
%
% Layout expected by C++ ServingSyncReceiver (486 bytes for 64+400 elements):
%   1:4    magic "SERV"
%   5      version = 1
%   6      O-RU phase bits
%   7      RIS phase bits
%   8      reserved = 0
%   9:10   zero-based serving beam
%   11:12  O-RU element count
%   13:14  RIS element count
%   15:18  serving-sync sequence
%   19:... O-RU phase indices then RIS phase indices
%   tail   uint32 additive checksum

oruPhaseIndex = uint8(oruPhaseIndex(:).');
risPhaseIndex = uint8(risPhaseIndex(:).');

assert(numel(oruPhaseIndex)==cfg.oru.numElements, ...
    "SERV O-RU element-count mismatch.");
assert(numel(risPhaseIndex)==cfg.ris.numElements, ...
    "SERV RIS element-count mismatch.");

assert(all(double(oruPhaseIndex)<2^cfg.oru.phaseBits), ...
    "SERV contains an invalid O-RU phase index.");
assert(all(double(risPhaseIndex)<2^cfg.ris.phaseBits), ...
    "SERV contains an invalid RIS phase index.");

packet = uint8(['S' 'E' 'R' 'V']);
packet(end+1) = uint8(1);
packet(end+1) = uint8(cfg.oru.phaseBits);
packet(end+1) = uint8(cfg.ris.phaseBits);
packet(end+1) = uint8(0);
packet = [packet encodeU16BE(uint16(beamIndex))]; %#ok<AGROW>
packet = [packet encodeU16BE(uint16(cfg.oru.numElements))]; %#ok<AGROW>
packet = [packet encodeU16BE(uint16(cfg.ris.numElements))]; %#ok<AGROW>
packet = [packet encodeU32BE(uint32(sequence))]; %#ok<AGROW>
packet = [packet oruPhaseIndex risPhaseIndex]; %#ok<AGROW>
checksum = uint32(mod(sum(uint64(packet)),2^32));
packet = [packet encodeU32BE(checksum)]; %#ok<AGROW>
packet = uint8(packet(:).');
end

function bytes = encodeU16BE(value)
value = uint16(value);
bytes = uint8([bitshift(value,-8) bitand(value,255)]);
end

function bytes = encodeU32BE(value)
value = uint32(value);
bytes = uint8([ ...
    bitand(bitshift(value,-24),255), ...
    bitand(bitshift(value,-16),255), ...
    bitand(bitshift(value,-8),255), ...
    bitand(value,255)]);
end
