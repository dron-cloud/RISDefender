function packet = encodeMockKPM(sequence,ueId,kpm,csiValid)
%ENCODEMOCKKPM Encode a fixed 45-byte laboratory KPM datagram.

sequence = uint32(sequence);
ueId = uint32(ueId);
kpm = single(kpm(:).');
csiValid = logical(csiValid);

if numel(kpm) ~= 6
    error("oranRIS:InvalidKPMSize", ...
        "KPM input must contain exactly six values.");
end

timestampUs = uint64( ...
    posixtime(datetime("now","TimeZone","UTC"))*1e6);

packet = [ ...
    uint8('KPM1'), ...
    encodeUint32BE(sequence), ...
    encodeUint64BE(timestampUs), ...
    encodeUint32BE(ueId)];

[~,~,endian] = computer;

for index = 1:numel(kpm)
    bytes = typecast(kpm(index),"uint8");

    if endian == 'L'
        bytes = fliplr(bytes);
    end

    packet = [packet,bytes]; %#ok<AGROW>
end

packet = uint8([packet,uint8(csiValid)]);

if numel(packet) ~= 45
    error("oranRIS:InvalidKPMPacketLength", ...
        "Encoded KPM packet must contain exactly 45 bytes.");
end
end

function bytes = encodeUint32BE(value)
value = uint32(value);

bytes = uint8([ ...
    bitand(bitshift(value,-24),uint32(255)), ...
    bitand(bitshift(value,-16),uint32(255)), ...
    bitand(bitshift(value,-8),uint32(255)), ...
    bitand(value,uint32(255))]);
end

function bytes = encodeUint64BE(value)
value = uint64(value);
bytes = zeros(1,8,"uint8");

for index = 1:8
    shiftAmount = 8*(8-index);

    bytes(index) = uint8( ...
        bitand( ...
            bitshift(value,-shiftAmount), ...
            uint64(255)));
end
end