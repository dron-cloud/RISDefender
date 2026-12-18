function runMockORANKPMSource(cfg)
%RUNMOCKORANKPMSOURCE Send UE KPMs through the mock O-DU and O-CU path.

requiredFields = ["oruToODUHost","oruToODUPort"];
for fieldName = requiredFields
    if ~isfield(cfg.network,fieldName)
        error("oranRIS:MissingNetworkConfiguration", ...
            "Missing cfg.network.%s.",fieldName);
    end
end

cfg.network.kpmHost = cfg.network.oruToODUHost;
cfg.network.kpmPort = cfg.network.oruToODUPort;
if ~isfield(cfg.network,"verbose") || cfg.network.verbose
    messageFormat = "Mock O-RU KPM source: %d report(s) -> " + ...
        "O-DU %s:%d, period %.3f s.\n";
    fprintf(messageFormat,cfg.numFrames,cfg.network.kpmHost, ...
        cfg.network.kpmPort,cfg.controlPeriodSeconds);
end
runMockE2KPMSource(cfg);
end
