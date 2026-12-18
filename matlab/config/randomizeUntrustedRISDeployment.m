function cfg = randomizeUntrustedRISDeployment( ...
    cfg,numSurfaces,areaBounds,randomSeed)
%RANDOMIZEUNTRUSTEDRISDEPLOYMENT Create hidden random 3D RIS deployments.
% areaBounds is [xmin xmax; ymin ymax; zmin zmax] in meters.

arguments
    cfg (1,1) struct
    numSurfaces (1,1) double {mustBeInteger,mustBePositive}
    areaBounds (3,2) double {mustBeReal,mustBeFinite}
    randomSeed (1,1) double {mustBeInteger,mustBeNonnegative} = 31
end

if any(areaBounds(:,2)<=areaBounds(:,1))
    error("oranRIS:InvalidDeploymentBounds", ...
        "Every upper deployment bound must exceed its lower bound.");
end

stream = RandStream("mt19937ar","Seed",randomSeed);
span = areaBounds(:,2)-areaBounds(:,1);
cfg.untrustedRIS.positions = areaBounds(:,1)+ ...
    span.*rand(stream,3,numSurfaces);
cfg.untrustedRIS.orientationsDeg = [ ...
    -180+360*rand(stream,1,numSurfaces); ...
    -90+180*rand(stream,1,numSurfaces); ...
    -180+360*rand(stream,1,numSurfaces)];
cfg.untrustedRIS.numElements = repmat(256,1,numSurfaces);
cfg.untrustedRIS.amplitudeEfficiency = repmat(0.7,1,numSurfaces);
cfg.untrustedRIS.reflectionGainLinear = ones(1,numSurfaces);
modes = ["destructive" "random"];
cfg.untrustedRIS.mode = modes(mod(0:numSurfaces-1,numel(modes))+1);
cfg.untrustedRIS.startFrame = ones(1,numSurfaces);
cfg.untrustedRIS.stopFrame = repmat(cfg.numFrames,1,numSurfaces);
cfg.untrustedRIS.enabled = true;
cfg.untrustedRIS.controllerKnowsGeometry = false;
end
