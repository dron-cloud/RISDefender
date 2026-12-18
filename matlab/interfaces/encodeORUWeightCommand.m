function packet = encodeORUWeightCommand(sequence,phaseIndex,cfg, ...
    originKpmSequence,originKpmTimestampUs)
%ENCODEORUWEIGHTCOMMAND Encode 64 quantized O-RU phase-shifter states.
%
% Version 2 carries the KPM sequence/timestamp that triggered the command.
% The final two inputs are optional for backward-compatible MATLAB callers.

if nargin<4 || isempty(originKpmSequence)
    originKpmSequence = uint32(0);
end
if nargin<5 || isempty(originKpmTimestampUs)
    originKpmTimestampUs = uint64(0);
end

phaseIndex = uint8(phaseIndex(:));
if numel(phaseIndex)~=cfg.oru.numElements
    error("oranRIS:InvalidORUWeightCount", ...
        "O-RU weight command requires %d phase indices.", ...
        cfg.oru.numElements);
end
if any(double(phaseIndex)>=2^cfg.cdrl.phaseBits)
    error("oranRIS:InvalidORUWeightPhase", ...
        "O-RU phase index exceeds the configured resolution.");
end

timestampUs = uint64(posixtime(datetime("now","TimeZone","UTC"))*1e6);
header = [uint8('OWGT'),uint8(2),uint8(cfg.cdrl.phaseBits), ...
    u16be(uint16(cfg.oru.numElements)),u32be(uint32(sequence)), ...
    u64be(timestampUs),u32be(uint32(originKpmSequence)), ...
    u64be(uint64(originKpmTimestampUs))];
body = uint8([header,phaseIndex.']);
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
