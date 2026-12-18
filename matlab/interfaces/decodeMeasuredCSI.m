function report = decodeMeasuredCSI(packet,cfg)
%DECODEMEASUREDCSI Validate and decode one CSI2 laboratory datagram.

packet = uint8(packet(:).');
expectedPayloadBytes = 8*(cfg.ris.numElements*cfg.oru.numBeams + ...
    cfg.ris.numElements + cfg.oru.numBeams);
expectedLength = 30+expectedPayloadBytes+4;
if numel(packet)~=expectedLength
    error("oranRIS:InvalidCSILength","Unexpected CSI2 packet length.");
end
if ~isequal(char(packet(1:4)),'CSI2')
    error("oranRIS:InvalidCSIMagic","Invalid CSI2 magic.");
end
if double(packet(5))~=double(cfg.schema.version)
    error("oranRIS:InvalidCSIVersion","Unsupported CSI2 schema version.");
end
report.valid = logical(bitand(packet(6),1));
report.numBeams = double(readU16(packet(7:8)));
report.numRISElements = double(readU16(packet(9:10)));
report.configurationId = readU32(packet(11:14));
report.sequence = readU32(packet(15:18));
report.timestampUs = readU64(packet(19:26));
report.ueId = readU32(packet(27:30));
if report.numBeams~=cfg.oru.numBeams || ...
        report.numRISElements~=cfg.ris.numElements || ...
        report.configurationId~=uint32(cfg.schema.configurationId)
    error("oranRIS:CSIConfigurationMismatch", ...
        "CSI2 dimensions or configuration ID do not match cfg.");
end
receivedChecksum = readU32(packet(end-3:end));
calculatedChecksum = uint32(mod(sum(uint64(packet(1:end-4))),2^32));
if receivedChecksum~=calculatedChecksum
    error("oranRIS:CSIChecksum","CSI2 checksum failed.");
end

offset = 31;
gCount = cfg.ris.numElements*cfg.oru.numBeams;
[gVector,offset] = readComplex(packet,offset,gCount);
[hVector,offset] = readComplex(packet,offset,cfg.ris.numElements);
[hdVector,offset] = readComplex(packet,offset,cfg.oru.numBeams); %#ok<ASGLU>
report.g = reshape(gVector,cfg.ris.numElements,cfg.oru.numBeams);
report.h = reshape(hVector,cfg.ris.numElements,1);
report.hd = reshape(hdVector,cfg.oru.numBeams,1);
end

function [values,nextOffset] = readComplex(packet,offset,count)
byteCount = 8*count;
raw = reshape(packet(offset:offset+byteCount-1),4,[]);
[~,~,endian] = computer;
if endian=='L'
    raw = flipud(raw);
end
floats = typecast(reshape(raw,1,[]),'single');
values = complex(floats(1:2:end),floats(2:2:end)).';
nextOffset = offset+byteCount;
end
function value = readU16(bytes)
value = bitor(bitshift(uint16(bytes(1)),8),uint16(bytes(2)));
end
function value = readU32(bytes)
value = uint32(0);
for k=1:4, value=bitor(bitshift(value,8),uint32(bytes(k))); end
end
function value = readU64(bytes)
value = uint64(0);
for k=1:8, value=bitor(bitshift(value,8),uint64(bytes(k))); end
end
