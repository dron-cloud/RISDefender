function packet = encodeBeamControl(sequence,ueId,beamIndex)
%ENCODEBEAMCONTROL Encode the 24-byte mock O-DU BCTL message.

timestampUs = uint64(posixtime(datetime("now","TimeZone","UTC"))*1e6);
packet = uint8([uint8('BCTL'),uint8(1),uint8(0), ...
    u16be(uint16(beamIndex-1)),u32be(uint32(ueId)), ...
    u32be(uint32(sequence)),u64be(timestampUs)]);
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
