function channels = removeUntrustedRISEffects(channels)
%REMOVEUNTRUSTEDRISEFFECTS Remove all U-RIS signal and interference effects.
%
% Restores the nominal channel while preserving the authorized-RIS channel.

%% Restore original direct channel

if isfield(channels,"hdWithoutUntrustedRIS")

    channels.hd = ...
        channels.hdWithoutUntrustedRIS;

end

%% Remove signal-domain U-RIS components

fieldNames = [ ...
    "untrustedRISChannel"
    "untrustedRISDestructiveChannel"
    "untrustedRISPassiveChannel"];

for k = 1:numel(fieldNames)

    fieldName = fieldNames(k);

    if isfield(channels,fieldName)

        channels.(fieldName)(:) = ...
            0;

    end
end

%% Remove random-interference contribution

if isfield( ...
        channels, ...
        "untrustedRISRandomInterferenceGain")

    channels.untrustedRISRandomInterferenceGain(:) = ...
        0;

end

%% Remove coherent-interference contribution

if isfield( ...
        channels, ...
        "untrustedRISCoherentInterferenceChannel")

    channels.untrustedRISCoherentInterferenceChannel(:) = ...
        0;

end

%% Remove aggregate U-RIS interference

if isfield( ...
        channels, ...
        "untrustedRISInterferenceGain")

    channels.untrustedRISInterferenceGain(:) = ...
        0;

end

%% Reset metadata

if isfield(channels,"metadata")

    channels.metadata.untrustedRISActive = ...
        false;

    channels.metadata.untrustedRISActiveCount = ...
        0;

end

end