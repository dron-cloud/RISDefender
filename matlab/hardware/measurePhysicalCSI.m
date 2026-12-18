function measured = measurePhysicalCSI(cfg,provider,sequence,ueId)
%MEASUREPHYSICALCSI Estimate direct and cascaded beam/RIS CSI by sounding.
% provider must expose function handles:
%   applyBeam(beamIndex)              -> logical acknowledgement
%   setRISDisabled()                  -> logical acknowledgement
%   applyRIS(phaseIndex400x1)         -> logical acknowledgement
%   captureChannel()                  -> complex scalar channel
% The returned representation sets h=ones and g=cascadedCSI. The joint
% optimizer only uses h.*g, so this avoids an unidentifiable factorization.

arguments
    cfg struct
    provider struct
    sequence (1,1) uint32
    ueId (1,1) uint32
end
required = ["applyBeam","setRISDisabled","applyRIS","captureChannel"];
for name = required
    if ~isfield(provider,name) || ~isa(provider.(name),'function_handle')
        error("oranRIS:InvalidMeasurementProvider", ...
            "provider.%s must be a function handle.",name);
    end
end

n = cfg.ris.numElements;
b = cfg.oru.numBeams;
trainingLength = 2^nextpow2(n);
training = hadamard(trainingLength);
training = training(:,1:n);
phasePositive = uint8(0);
phaseNegative = uint8(2^(cfg.ris.phaseBits-1));

measured.g = complex(zeros(n,b));
measured.h = complex(ones(n,1));
measured.hd = complex(zeros(b,1));
measured.csiValid = true;
measured.sequence = sequence;
measured.ueId = ueId;
measured.configurationId = uint32(cfg.schema.configurationId);
measured.timestampUs = uint64(posixtime(datetime("now","TimeZone","UTC"))*1e6);

for beam = 1:b
    requireAck(provider.applyBeam(uint16(beam)),"O-RU beam",beam);
    requireAck(provider.setRISDisabled(),"RIS disable",beam);
    measured.hd(beam) = provider.captureChannel();
    observations = complex(zeros(trainingLength,1));
    for pattern = 1:trainingLength
        phaseIndex = repmat(phasePositive,n,1);
        phaseIndex(training(pattern,:)<0) = phaseNegative;
        requireAck(provider.applyRIS(phaseIndex),"RIS pattern",pattern);
        observations(pattern) = provider.captureChannel();
    end
    reflected = observations-measured.hd(beam);
    measured.g(:,beam) = training.'*reflected/ ...
        (trainingLength*cfg.ris.amplitudeEfficiency);
end

finiteCSI = all(isfinite(real(measured.g(:)))) && ...
    all(isfinite(imag(measured.g(:)))) && ...
    all(isfinite(real(measured.hd(:)))) && ...
    all(isfinite(imag(measured.hd(:))));
measured.csiValid = finiteCSI;
end

function requireAck(value,operation,index)
if ~isscalar(value) || ~logical(value)
    error("oranRIS:HardwareCommandRejected", ...
        "%s command %d was not acknowledged.",operation,index);
end
end
