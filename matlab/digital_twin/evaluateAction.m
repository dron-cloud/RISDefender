function metrics = evaluateAction( ...
    channels,beamIndex,risCoeff,twin,cfg)
%EVALUATEACTION Evaluate a commanded O-RU beam and authorized-RIS state.
%
% Desired received power:
%
%   P_S = Pt | h_d + h_L + h_M,signal |^2
%
% where:
%   h_d          = direct channel
%   h_L          = authorized-RIS channel
%   h_M,signal   = destructive/passive U-RIS contribution
%
% SINR:
%
%                  P_S
%   SINR = ---------------------------
%          N + I_bg + I_U-RIS
%
% Random and coherent U-RIS modes enter I_U-RIS.
% Destructive and passive U-RIS modes enter the signal-domain channel.

%% ========================================================================
% Validate beam
% ========================================================================

beam = ...
    double(beamIndex);

if beam<1 || ...
        beam>numel(channels.hd) || ...
        beam~=round(beam)

    error( ...
        "oranRIS:InvalidBeamIndex", ...
        "Invalid O-RU beam index: %g.", ...
        beam);

end

%% ========================================================================
% Validate authorized-RIS coefficients
% ========================================================================

risCoeff = ...
    complex( ...
        double(risCoeff(:)));

if numel(risCoeff)~=cfg.ris.numElements

    error( ...
        "oranRIS:InvalidRISCoefficientCount", ...
        "Expected %d authorized-RIS coefficients, received %d.", ...
        cfg.ris.numElements, ...
        numel(risCoeff));

end

%% ========================================================================
% Authorized-RIS contribution
% ========================================================================

cascaded = ...
    channels.h .* ...
    channels.g(:,beam);

physicalRISCoeff = ...
    cfg.ris.amplitudeEfficiency .* ...
    risCoeff;

authorizedRISChannel = ...
    sum( ...
        cascaded .* ...
        physicalRISCoeff);

%% ========================================================================
% Signal-domain channel
%
% channels.hd already contains:
%   clean direct channel
%   + destructive U-RIS contribution, if present
%   + passive U-RIS contribution, if present
% ========================================================================

directAndSignalDomainURIS = ...
    channels.hd(beam);

effectiveChannel = ...
    directAndSignalDomainURIS + ...
    authorizedRISChannel;

%% ========================================================================
% Useful received power
% ========================================================================

receivedPowerW = ...
    cfg.radio.transmitPowerW * ...
    abs(effectiveChannel)^2;

%% ========================================================================
% U-RIS interference
%
% channels.untrustedRISInterferenceGain is dimensionless:
%
%   I_U-RIS = Pt * G_U-RIS
% ========================================================================

untrustedRISInterferenceGain = ...
    0;

if isfield( ...
        channels, ...
        "untrustedRISInterferenceGain")

    interferenceGainVector = ...
        double( ...
            channels.untrustedRISInterferenceGain(:));

    if numel(interferenceGainVector)>=beam

        untrustedRISInterferenceGain = ...
            max( ...
                interferenceGainVector(beam), ...
                0);

    end

end

untrustedRISInterferencePowerW = ...
    cfg.radio.transmitPowerW * ...
    untrustedRISInterferenceGain;

%% ========================================================================
% Noise and background interference
% ========================================================================

noisePowerW = ...
    double(twin.noisePowerW);

backgroundInterferencePowerW = ...
    double(cfg.radio.interferencePowerW);

%% ========================================================================
% SINR denominator
% ========================================================================

denominatorPowerW = ...
    noisePowerW + ...
    backgroundInterferencePowerW + ...
    untrustedRISInterferencePowerW;

denominatorPowerW = ...
    max( ...
        denominatorPowerW, ...
        realmin("double"));

%% ========================================================================
% SINR
% ========================================================================

sinrLinear = ...
    receivedPowerW / ...
    denominatorPowerW;

sinrDb = ...
    10*log10( ...
        max( ...
            sinrLinear, ...
            realmin("double")));

%% ========================================================================
% KPM mapping
% ========================================================================

linkKPM = ...
    deriveLinkKPMs( ...
        sinrDb, ...
        receivedPowerW, ...
        cfg.bandwidthHz, ...
        cfg);

%% ========================================================================
% Existing output contract
% ========================================================================

metrics.receivedPowerW = ...
    receivedPowerW;

metrics.rsrpDbm = ...
    linkKPM.rsrpDbm;

metrics.sinrDb = ...
    linkKPM.sinrDb;

metrics.cqi = ...
    linkKPM.cqi;

metrics.bler = ...
    linkKPM.bler;

metrics.throughputMbps = ...
    linkKPM.throughputMbps;

metrics.spectralEfficiency = ...
    linkKPM.spectralEfficiency;

metrics.kpiMapping = ...
    linkKPM.mapping;

%% ========================================================================
% Additional diagnostics
% ========================================================================

metrics.effectiveChannel = ...
    effectiveChannel;

metrics.authorizedRISChannel = ...
    authorizedRISChannel;

metrics.noisePowerW = ...
    noisePowerW;

metrics.backgroundInterferencePowerW = ...
    backgroundInterferencePowerW;

metrics.untrustedRISInterferenceGain = ...
    untrustedRISInterferenceGain;

metrics.untrustedRISInterferencePowerW = ...
    untrustedRISInterferencePowerW;

metrics.denominatorPowerW = ...
    denominatorPowerW;

end