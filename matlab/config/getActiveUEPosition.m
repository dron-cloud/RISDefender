function [uePosition,ueIndex,numUsers] = getActiveUEPosition(cfg)
%GETACTIVEUEPOSITION Select one serving UE from a 3-by-N deployment.

uePositions = cfg.position.ue;
validateattributes(uePositions,{'numeric'}, ...
    {'real','finite','nrows',3,'nonempty'});
numUsers = size(uePositions,2);

ueIndex = 1;
if isfield(cfg.position,"activeUEIndex")
    ueIndex = cfg.position.activeUEIndex;
end
validateattributes(ueIndex,{'numeric'}, ...
    {'real','finite','scalar','integer','positive'});

if ueIndex>numUsers
    error("oranRIS:InvalidActiveUEIndex", ...
        "cfg.position.activeUEIndex=%d, but cfg.position.ue contains %d UE(s).", ...
        ueIndex,numUsers);
end

uePosition = uePositions(:,ueIndex);
end
