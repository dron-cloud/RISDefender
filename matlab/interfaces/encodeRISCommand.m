function packet = encodeRISCommand(sequence,beamIndex,phaseIndex,cfg, ...
    originKpmSequence,originKpmTimestampUs)
%ENCODERISCOMMAND Encode a laboratory RIS controller UDP command.
%
% Version 2 carries the KPM sequence/timestamp that triggered the command.
% The final two inputs are optional for backward-compatible MATLAB callers.

if nargin<5 || isempty(originKpmSequence)
    originKpmSequence = uint32(0);
end
if nargin<6 || isempty(originKpmTimestampUs)
    originKpmTimestampUs = uint64(0);
end

phaseIndex = uint8(phaseIndex(:));
if numel(phaseIndex)~=cfg.ris.numElements
    error("RIS phase vector must contain %d entries.",cfg.ris.numElements);
end
if any(double(phaseIndex)>=2^cfg.ris.phaseBits)
    error("RIS phase index exceeds the configured phase resolution.");
end

timestampUs = uint64(posixtime(datetime("now","TimeZone","UTC"))*1e6);
header = [uint8('RISC'),uint8(2),uint8(cfg.ris.phaseBits), ...
    u16be(uint16(cfg.ris.rows)),u16be(uint16(cfg.ris.columns)), ...
    u16be(uint16(beamIndex-1)),u32be(uint32(sequence)),u64be(timestampUs), ...
    u32be(uint32(originKpmSequence)),u64be(uint64(originKpmTimestampUs))];
body = [header,phaseIndex.'];
checksum = uint32(mod(sum(uint64(body)),2^32));
packet = uint8([body,u32be(checksum)]);
end

function value = u16be(x)
value = uint8([bitshift(x,-8),bitand(x,255)]);
end

function value = u32be(x)
value = uint8([bitshift(x,-24),bitand(bitshift(x,-16),255), ...
    bitand(bitshift(x,-8),255),bitand(x,255)]);
end

function value = u64be(x)
value = zeros(1,8,"uint8");
for k = 1:8
    value(k) = uint8(bitand(bitshift(x,-8*(8-k)),uint64(255)));
end
end
