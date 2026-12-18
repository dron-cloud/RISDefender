function measurement = estimateUSRPMeasurement(samples,reference,cfg,dropped)
%ESTIMATEUSRPMEASUREMENT Estimate scalar channel and OTA link KPMs.

samples = samples(:);
reference = reference(:);
if numel(samples)<numel(reference)
    reference = reference(1:numel(samples));
elseif numel(samples)>numel(reference)
    samples = samples(1:numel(reference));
end

% Continuous probe transmission and capture are not frame synchronized.
% Estimate the cyclic delay efficiently in the frequency domain.
cyclicCorrelation = ifft(fft(samples).*conj(fft(reference)));
[~,peakIndex] = max(abs(cyclicCorrelation));
sampleDelay = peakIndex-1;
samples = circshift(samples,-sampleDelay);

active = abs(reference)>0;
if nnz(active)<128 || dropped
    measurement.valid = false;
    measurement.channel = complex(0);
    measurement.sampleDelay = NaN;
    measurement.frequencyOffsetHz = NaN;
    measurement.signalPower = 0;
    measurement.noisePower = 0;
    measurement.sinrDb = -Inf;
    measurement.rxPowerDbfs = NaN;
    measurement.rsrpDbm = NaN;
    measurement.cqi = 0;
    measurement.bler = 1;
    measurement.throughputMbps = 0;
    measurement.dropped = logical(dropped);
    return
end

x = reference(active);
y = samples(active);

% Estimate and remove a constant carrier-frequency offset from the phase
% slope of the known probe before estimating the complex channel.
phaseDifference = unwrap(angle(y.*conj(x)));
sampleIndex = (0:numel(phaseDifference)-1).';
phaseFit = polyfit(sampleIndex,phaseDifference,1);
y = y.*exp(-1j*phaseFit(1)*sampleIndex);
channel = (x'*y)/(x'*x);
errorSignal = y-channel*x;
signalPower = mean(abs(channel*x).^2);
noisePower = max(mean(abs(errorSignal).^2),realmin("double"));
sinrLinear = signalPower/noisePower;
sinrDb = 10*log10(max(sinrLinear,realmin("double")));
rxPowerDbfs = 10*log10(max(mean(abs(y).^2),realmin("double")));

if isfinite(cfg.usrp.dbfsToDbmOffset)
    rsrpDbm = rxPowerDbfs+cfg.usrp.dbfsToDbmOffset;
elseif cfg.usrp.allowUncalibratedRSRP
    rsrpDbm = rxPowerDbfs;
else
    rsrpDbm = NaN;
end

% Use the same abstract KPI mapping as the digital twin. Calibrated dBm is
% preferred; otherwise convert dBFS to a unitless positive power solely for
% CQI/BLER/throughput derivation and keep RSRP explicitly uncalibrated.
if isfinite(rsrpDbm)
    kpmPowerW = 10.^((rsrpDbm-30)/10);
else
    kpmPowerW = max(mean(abs(y).^2),realmin("double"));
end
linkKPM = deriveLinkKPMs(sinrDb,kpmPowerW,cfg.bandwidthHz,cfg);

measurement.valid = all(isfinite([real(channel),imag(channel),sinrDb]));
measurement.channel = channel;
measurement.sampleDelay = sampleDelay;
measurement.frequencyOffsetHz = ...
    phaseFit(1)*cfg.usrp.sampleRateHz/(2*pi);
measurement.signalPower = signalPower;
measurement.noisePower = noisePower;
measurement.rxPowerDbfs = rxPowerDbfs;
measurement.rsrpDbm = rsrpDbm;
measurement.sinrDb = sinrDb;
measurement.cqi = linkKPM.cqi;
measurement.bler = linkKPM.bler;
measurement.throughputMbps = linkKPM.throughputMbps;
measurement.kpiMapping = linkKPM.mapping;
measurement.dropped = logical(dropped);
end
