function report = validateUSRPConfiguration(cfg,requireHardware)
%VALIDATEUSRPCONFIGURATION Validate software and RF configuration.

if nargin<2
    requireHardware = false;
end

u = cfg.usrp;
model = upper(string(u.model));
if ~ismember(model,["B210" "X310"])
    error("oranRIS:UnsupportedUSRP","USRP model must be B210 or X310.");
end

validateattributes(u.centerFrequencyHz,{'numeric'}, ...
    {'scalar','real','finite','positive'});
validateattributes(u.sampleRateHz,{'numeric'}, ...
    {'scalar','real','finite','positive'});
validateattributes(u.samplesPerFrame,{'numeric'}, ...
    {'scalar','integer','positive'});
validateattributes(u.maxTransmitAmplitude,{'numeric'}, ...
    {'scalar','real','finite','>',0,'<=',1});

if u.centerFrequencyHz>6e9
    message = "The configured direct-USRP frequency exceeds 6 GHz. " + ...
        "cfg.usrp.centerFrequencyHz is the USRP IF and must remain " + ...
        "within the installed RF front-end range. Put the converted " + ...
        "RF frequency in cfg.usrp.rfOutputFrequencyHz.";
    error("oranRIS:USRPFrequencyRange",message);
end

report.model = model;
report.hardwareRequired = logical(requireHardware);
report.ready = false;
report.message = "";

switch model
    case "B210"
        report.api = "comm.SDRuTransmitter/Receiver";
        report.softwareAvailable = ...
            ~isempty(which("comm.SDRuTransmitter")) && ...
            ~isempty(which("comm.SDRuReceiver")) && ...
            ~isempty(which("findsdru"));
        report.identifierConfigured = strlength(string(u.serialNumber))>0;
        if requireHardware && ~report.softwareAvailable
            message = "Install Communications Toolbox Support Package " + ...
                "for USRP Radio. comm.SDRuTransmitter, " + ...
                "comm.SDRuReceiver, or findsdru is unavailable.";
            error("oranRIS:MissingUSRPSupport",message);
        end
        if requireHardware && ~report.identifierConfigured
            error("oranRIS:MissingUSRPSerial", ...
                "Set cfg.usrp.serialNumber to the B210 serial number.");
        end
    case "X310"
        report.api = "Wireless Testbench basebandTransceiver";
        report.softwareAvailable = ...
            ~isempty(which("radioConfigurations")) && ...
            ~isempty(which("basebandTransceiver"));
        report.identifierConfigured = ...
            strlength(string(u.radioConfiguration))>0;
        if requireHardware && ~report.softwareAvailable
            message = "X310 requires Wireless Testbench and its NI " + ...
                "USRP Radios support package in R2025a.";
            error("oranRIS:MissingWirelessTestbench",message);
        end
        if requireHardware && ~report.identifierConfigured
            message = "Use the Wireless Testbench Radio Setup wizard, " + ...
                "then set cfg.usrp.radioConfiguration to the saved " + ...
                "configuration name.";
            error("oranRIS:MissingX310Configuration",message);
        end
end

report.ready = report.softwareAvailable && report.identifierConfigured;
if report.ready
    report.message = "Software and radio identifier are configured.";
else
    report.message = "Support software or radio identifier is missing.";
end
end
