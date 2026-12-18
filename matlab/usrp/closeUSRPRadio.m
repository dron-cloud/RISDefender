function closeUSRPRadio(radio)
%CLOSEUSRPRADIO Stop RF transmission and release the radio safely.

if isempty(radio)
    return
end
try
    switch radio.model
        case "B210"
            stopTransmission(radio.tx);
            release(radio.rx);
            release(radio.tx);
        case "X310"
            stopTransmission(radio.transceiver);
    end
catch warningException
    warning("oranRIS:USRPRadioCleanup","USRP cleanup: %s", ...
        warningException.message);
end
end
