function kpm = deriveLinkKPMs(sinrDb,receivedPowerW,bandwidthHz,cfg)
%DERIVELINKKPMS Canonical link-abstraction mapping for simulation and HIL.
% This function deliberately centralizes prototype CQI, BLER, and throughput
% calculations. Replace it with decoded NR reference-signal and transport-
% block measurements for standards-conformant OTA experiments.

validateattributes(sinrDb,{'numeric'}, ...
    {'scalar','real','finite'},mfilename,'sinrDb');
validateattributes(receivedPowerW,{'numeric'}, ...
    {'scalar','real','finite','nonnegative'},mfilename,'receivedPowerW');
validateattributes(bandwidthHz,{'numeric'}, ...
    {'scalar','real','finite','positive'},mfilename,'bandwidthHz');

sinrLinear = db2pow(double(sinrDb));
if isfield(cfg,"kpi") && isfield(cfg.kpi,"mapping") && ...
        string(cfg.kpi.mapping)=="mock-adaptive-link-v1"
    % Smooth prototype link abstraction for software-in-the-loop testing.
    % It is intentionally not presented as a 3GPP SINR-to-CQI mapping.
    % The purpose is to retain informative CQI/BLER/goodput variation even
    % under weak links while remaining monotonic in SINR.
    cqi = max(0,min(15,round((double(sinrDb)+15)/2)));
    bler = 1/(1+exp(0.70*(double(sinrDb)+10)));
    spectralEfficiency = log2(1+sinrLinear);
else
    bler = cfg.kpi.blerScale*exp(-cfg.kpi.blerSlope* ...
        (double(sinrDb)+cfg.kpi.blerOffsetDb));
    bler = min(1,max(0,bler));
    cqi = max(0,min(15,round((double(sinrDb)+6)/2)));
    spectralEfficiency = log2(1+sinrLinear);
end
goodputFactor = 1;
if cfg.kpi.applyBLERToThroughput
    goodputFactor = 1-bler;
end

kpm.rsrpDbm = 10*log10(max(double(receivedPowerW), ...
    cfg.kpi.minimumPowerW))+30;
kpm.sinrDb = double(sinrDb);
kpm.cqi = cqi;
kpm.bler = bler;
kpm.spectralEfficiency = spectralEfficiency;
kpm.throughputMbps = double(bandwidthHz)*spectralEfficiency* ...
    goodputFactor/1e6;
kpm.mapping = string(cfg.kpi.mapping);
end
