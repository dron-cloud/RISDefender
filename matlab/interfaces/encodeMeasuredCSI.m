function packet = encodeMeasuredCSI(sequence,ueId,measured,cfg)
%ENCODEMEASUREDCSI Encode one fixed-size CSI2 laboratory datagram.
% Layout is documented in protocol/PROTOCOL.md. g is serialized in MATLAB
% column-major order: all RIS elements for beam 1, then beam 2, and so on.

assert(isequal(size(measured.g),[cfg.ris.numElements cfg.oru.numBeams]), ...
    "oranRIS:InvalidCSIShape","measured.g has an invalid shape.");
assert(isequal(size(measured.h),[cfg.ris.numElements 1]), ...
    "oranRIS:InvalidCSIShape","measured.h has an invalid shape.");
assert(isequal(size(measured.hd),[cfg.oru.numBeams 1]), ...
    "oranRIS:InvalidCSIShape","measured.hd has an invalid shape.");

timestampUs = uint64(posixtime(datetime("now","TimeZone","UTC"))*1e6);
flags = uint8(logical(measured.csiValid));
header = uint8([uint8('CSI2'),uint8(cfg.schema.version),flags, ...
    u16be(uint16(cfg.oru.numBeams)),u16be(uint16(cfg.ris.numElements)), ...
    u32be(uint32(cfg.schema.configurationId)),u32be(uint32(sequence)), ...
    u64be(timestampUs),u32be(uint32(ueId))]);
payload = [complexSingleBE(measured.g(:)), ...
    complexSingleBE(measured.h(:)),complexSingleBE(measured.hd(:))];
body = uint8([header,payload]);
checksum = uint32(mod(sum(uint64(body)),2^32));
packet = uint8([body,u32be(checksum)]);

if numel(packet)>65507
    error("oranRIS:CSIPacketTooLarge", ...
        "CSI2 packet exceeds the maximum UDP payload.");
end
end

function bytes = complexSingleBE(values)
values = single(values(:));
interleaved = zeros(2*numel(values),1,'single');
interleaved(1:2:end) = real(values);
interleaved(2:2:end) = imag(values);
raw = reshape(typecast(interleaved,'uint8'),4,[]);
[~,~,endian] = computer;
if endian=='L'
    raw = flipud(raw);
end
bytes = reshape(raw,1,[]);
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
