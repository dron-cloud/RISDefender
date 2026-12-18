function [samples,dropped] = captureUSRPFrame(radio,cfg)
%CAPTUREUSRPFRAME Capture one complex baseband measurement frame.

switch radio.model
    case "B210"
        [samples,dropped] = radio.rx();
    case "X310"
        [samples,~,dropped] = capture( ...
            radio.transceiver,seconds(cfg.usrp.captureDurationSeconds));
    otherwise
        error("oranRIS:UnsupportedUSRP","Unknown open radio model.");
end
samples = double(samples(:,1));
dropped = any(logical(dropped));
end
