function channels = getRayTracingChannels(twin,cfg,frameIndex)
%GETRAYTRACINGCHANNELS Build CSI from MATLAB site-based propagation rays.
% The configured map can be "none", an STL/glTF filename, a triangulation,
% or a siteviewer object. With Map="none", only unobstructed free-space
% propagation is available; use a real 3-D scene for meaningful multipath.

ueDrift = [0;0.025*(frameIndex-1);0];
[activeUEPosition,activeUEIndex,numUsers] = getActiveUEPosition(cfg);
uePosition = activeUEPosition+ueDrift;

pm = propagationModel("raytracing", ...
    CoordinateSystem="cartesian", ...
    MaxNumReflections=cfg.rayTracing.maxNumReflections, ...
    MaxNumDiffractions=cfg.rayTracing.maxNumDiffractions, ...
    MaxRelativePathLoss=cfg.rayTracing.maxRelativePathLossDb, ...
    SurfaceMaterial=cfg.rayTracing.surfaceMaterial);

oruSite = txsite("cartesian", ...
    AntennaPosition=cfg.position.oru, ...
    TransmitterFrequency=cfg.fc, ...
    TransmitterPower=cfg.radio.transmitPowerW);
risRxSite = rxsite("cartesian",AntennaPosition=cfg.position.ris);
risTxSite = txsite("cartesian", ...
    AntennaPosition=cfg.position.ris, ...
    TransmitterFrequency=cfg.fc,TransmitterPower=1);
ueSite = rxsite("cartesian",AntennaPosition=uePosition);

oruRisCell = raytrace(oruSite,risRxSite,pm,Map=cfg.rayTracing.map);
risUeCell = raytrace(risTxSite,ueSite,pm,Map=cfg.rayTracing.map);
oruUeCell = raytrace(oruSite,ueSite,pm,Map=cfg.rayTracing.map);

oruRisRays = unwrapRays(oruRisCell);
risUeRays = unwrapRays(risUeCell);
oruUeRays = unwrapRays(oruUeCell);

channels.g = complex(zeros(cfg.ris.numElements,cfg.oru.numBeams));
channels.h = complex(zeros(cfg.ris.numElements,1));
channels.hd = complex(zeros(cfg.oru.numBeams,1));

for ray = oruRisRays
    pathCoefficient = db2mag(-ray.PathLoss)*exp(1j*ray.PhaseShift);
    departureVector = twin.oruSteering(cfg.fc,ray.AngleOfDeparture);
    arrivalVector = twin.risSteering(cfg.fc,ray.AngleOfArrival);
    for beam = 1:cfg.oru.numBeams
        beamResponse = twin.beamWeights(:,beam)'*departureVector;
        channels.g(:,beam) = channels.g(:,beam) + ...
            pathCoefficient*beamResponse.*arrivalVector;
    end
end

for ray = risUeRays
    pathCoefficient = db2mag(-ray.PathLoss)*exp(1j*ray.PhaseShift);
    departureVector = twin.risSteering(cfg.fc,ray.AngleOfDeparture);
    channels.h = channels.h + pathCoefficient.*departureVector;
end

for ray = oruUeRays
    pathCoefficient = db2mag(-ray.PathLoss)*exp(1j*ray.PhaseShift);
    departureVector = twin.oruSteering(cfg.fc,ray.AngleOfDeparture);
    for beam = 1:cfg.oru.numBeams
        channels.hd(beam) = channels.hd(beam) + ...
            pathCoefficient*(twin.beamWeights(:,beam)'*departureVector);
    end
end

channels.hd = channels.hd.*db2mag(-cfg.radio.directBlockageDb);
channels.uePosition = uePosition;
channels.metadata.oruRisRayCount = numel(oruRisRays);
channels.metadata.risUeRayCount = numel(risUeRays);
channels.metadata.oruUeRayCount = numel(oruUeRays);
channels.metadata.activeUEIndex = activeUEIndex;
channels.metadata.numUsers = numUsers;

if isempty(oruRisRays) || isempty(risUeRays)
    warning("Ray tracing found no complete O-RU-to-RIS-to-UE path. " + ...
        "Check the scene, site positions, and path-loss thresholds.");
end
end

function rays = unwrapRays(rayCell)
if isempty(rayCell) || isempty(rayCell{1})
    rays = [];
else
    rays = rayCell{1};
end
end
