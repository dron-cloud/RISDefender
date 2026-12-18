function channels = getOSMRayTracingChannels(twin,cfg,frameIndex)
%GETOSMRAYTRACINGCHANNELS Build element-level CSI using OSM buildings.
% Local deployment coordinates use x=east, y=north, and z=antenna height.

persistent cache
osmFile = string(cfg.osm.file);
if ~isfile(osmFile)
    error("OpenStreetMap file was not found: %s",osmFile);
end

untrustedRISKey = createUntrustedRISCacheKey(cfg);
[~,configuredActiveUEIndex] = getActiveUEPosition(cfg);
cacheKey = strjoin([osmFile,string(cfg.fc),cfg.osm.method, ...
    string(cfg.osm.referenceLatitude), ...
    string(cfg.osm.referenceLongitude), ...
    string(cfg.osm.maxNumReflections), ...
    string(cfg.osm.maxNumDiffractions), ...
    string(cfg.osm.maxRelativePathLossDb), ...
    string(cfg.osm.maxAbsolutePathLossDb), ...
    string(cfg.osm.showSites), ...
    string(cfg.position.oru.'),string(cfg.position.ris.'), ...
    string(mat2str(cfg.position.ue,17)), ...
    string(configuredActiveUEIndex), ...
    untrustedRISKey],"|");

if ~isOSMCacheValid(cache,cacheKey)
    cache = initializeOSMEnvironment(twin,cfg,osmFile,cacheKey);
end

ueDrift = [0;0.025*(frameIndex-1);0];
[activeUEPosition,activeUEIndex,numUsers] = getActiveUEPosition(cfg);
ueLocalPosition = activeUEPosition+ueDrift;
[ueLatitude,ueLongitude] = localToGeographic( ...
    ueLocalPosition,cfg.osm.referenceLatitude, ...
    cfg.osm.referenceLongitude);

ueSite = rxsite( ...
    Name="UE",Latitude=ueLatitude,Longitude=ueLongitude, ...
    AntennaHeight=ueLocalPosition(3),Antenna="isotropic");

risUeCell = raytrace(cache.risTx,ueSite,cache.model,Map=cache.viewer);
oruUeCell = raytrace(cache.oruTx,ueSite,cache.model,Map=cache.viewer);

oruRisRays = unwrapRays(cache.oruRisCell);
risUeRays = unwrapRays(risUeCell);
oruUeRays = unwrapRays(oruUeCell);

channels.g = complex(zeros(cfg.ris.numElements,cfg.oru.numBeams));
channels.h = complex(zeros(cfg.ris.numElements,1));
channels.hd = complex(zeros(cfg.oru.numBeams,1));

for ray = oruRisRays
    pathCoefficient = rayCoefficient(ray);
    departureVector = twin.oruSteering(cfg.fc,ray.AngleOfDeparture);
    arrivalVector = twin.risSteering(cfg.fc,ray.AngleOfArrival);
    for beam = 1:cfg.oru.numBeams
        beamResponse = twin.beamWeights(:,beam)'*departureVector;
        channels.g(:,beam) = channels.g(:,beam) + ...
            pathCoefficient*beamResponse.*arrivalVector;
    end
end

for ray = risUeRays
    pathCoefficient = rayCoefficient(ray);
    departureVector = twin.risSteering(cfg.fc,ray.AngleOfDeparture);
    channels.h = channels.h + pathCoefficient.*departureVector;
end

for ray = oruUeRays
    pathCoefficient = rayCoefficient(ray);
    departureVector = twin.oruSteering(cfg.fc,ray.AngleOfDeparture);
    for beam = 1:cfg.oru.numBeams
        channels.hd(beam) = channels.hd(beam) + ...
            pathCoefficient*(twin.beamWeights(:,beam)'*departureVector);
    end
end

channels.hd = channels.hd.* ...
    db2mag(-cfg.osm.additionalDirectBlockageDb);
channels.uePosition = ueLocalPosition;
channels.metadata.backend = "raytracing-osm";
channels.metadata.oruRisRayCount = numel(oruRisRays);
channels.metadata.risUeRayCount = numel(risUeRays);
channels.metadata.oruUeRayCount = numel(oruUeRays);
channels.metadata.activeUEIndex = activeUEIndex;
channels.metadata.numUsers = numUsers;

if isempty(oruRisRays) || isempty(risUeRays)
    warning("OSM ray tracing found no complete O-RU-to-RIS-to-UE " + ...
        "route. Move the RIS or increase the path-loss thresholds.");
end
end

function valid = isOSMCacheValid(cache,cacheKey)
valid = false;
if isempty(cache) || ~isfield(cache,"key") || cache.key~=cacheKey || ...
        ~isfield(cache,"viewer")
    return
end

try
    valid = isvalid(cache.viewer) && ...
        strcmpi(string(cache.viewer.CoordinateSystem),"geographic");
catch
    % A closed Site Viewer leaves a deleted handle in the persistent cache.
    valid = false;
end
end

function cache = initializeOSMEnvironment(twin,cfg,osmFile,cacheKey)
cache.key = cacheKey;
cache.viewer = siteviewer(Buildings=osmFile, ...
    Basemap=cfg.osm.basemap,Name="O-RAN RIS OSM Digital Twin");
cache.model = propagationModel("raytracing", ...
    Method=cfg.osm.method, ...
    MaxNumReflections=cfg.osm.maxNumReflections, ...
    MaxNumDiffractions=cfg.osm.maxNumDiffractions, ...
    MaxRelativePathLoss=cfg.osm.maxRelativePathLossDb, ...
    MaxAbsolutePathLoss=cfg.osm.maxAbsolutePathLossDb, ...
    BuildingsMaterial=cfg.osm.buildingsMaterial, ...
    TerrainMaterial=cfg.osm.terrainMaterial);

[oruLatitude,oruLongitude] = localToGeographic(cfg.position.oru, ...
    cfg.osm.referenceLatitude,cfg.osm.referenceLongitude);
[risLatitude,risLongitude] = localToGeographic(cfg.position.ris, ...
    cfg.osm.referenceLatitude,cfg.osm.referenceLongitude);

cache.oruTx = txsite(Name="O-RU",Latitude=oruLatitude, ...
    Longitude=oruLongitude,AntennaHeight=cfg.position.oru(3), ...
    Antenna="isotropic",TransmitterFrequency=cfg.fc, ...
    TransmitterPower=cfg.radio.transmitPowerW);
cache.risRx = rxsite(Name="Legitimate RIS",Latitude=risLatitude, ...
    Longitude=risLongitude,AntennaHeight=cfg.position.ris(3), ...
    Antenna="isotropic");
cache.risTx = txsite(Name="RIS Transmitter",Latitude=risLatitude, ...
    Longitude=risLongitude,AntennaHeight=cfg.position.ris(3), ...
    Antenna="isotropic",TransmitterFrequency=cfg.fc,TransmitterPower=1);

cache.oruRisCell = raytrace(cache.oruTx,cache.risRx, ...
    cache.model,Map=cache.viewer);

if cfg.osm.showSites
    show(cache.oruTx,Map=cache.viewer,ShowAntennaHeight=true);
    show(cache.risRx,Map=cache.viewer,ShowAntennaHeight=true);
    cache.ueSites = showUESites(cache.viewer,cfg);
    cache.untrustedRISSites = showUntrustedRISSites(cache.viewer,cfg);
else
    cache.ueSites = {};
    cache.untrustedRISSites = {};
end

% Use the input to make code-analysis intent explicit.
assert(getNumElements(twin.risSurface)==cfg.ris.numElements);
end

function sites = showUESites(viewer,cfg)
positions = cfg.position.ue;
validateattributes(positions,{'numeric'}, ...
    {'real','finite','nrows',3,'nonempty'});
numUsers = size(positions,2);
sites = cell(1,numUsers);

for userIndex = 1:numUsers
    [latitude,longitude] = localToGeographic( ...
        positions(:,userIndex),cfg.osm.referenceLatitude, ...
        cfg.osm.referenceLongitude);
    sites{userIndex} = rxsite( ...
        Name=sprintf("UE %d",userIndex), ...
        Latitude=latitude,Longitude=longitude, ...
        AntennaHeight=positions(3,userIndex),Antenna="isotropic");
    show(sites{userIndex},Map=viewer,ShowAntennaHeight=true);
end
end

function key = createUntrustedRISCacheKey(cfg)
if ~isfield(cfg,"untrustedRIS") || ~cfg.untrustedRIS.enabled
    key = "untrusted-ris-disabled";
    return
end

key = strjoin([ ...
    "untrusted-ris-enabled", ...
    string(mat2str(cfg.untrustedRIS.positions,17)), ...
    string(mat2str(cfg.untrustedRIS.orientationsDeg,17)), ...
    string(cfg.untrustedRIS.mode(:).'), ...
    string(cfg.untrustedRIS.numElements(:).'), ...
    string(cfg.untrustedRIS.startFrame(:).'), ...
    string(cfg.untrustedRIS.stopFrame(:).')],"|");
end

function sites = showUntrustedRISSites(viewer,cfg)
sites = {};
if ~isfield(cfg,"untrustedRIS") || ~cfg.untrustedRIS.enabled
    return
end

positions = cfg.untrustedRIS.positions;
orientations = cfg.untrustedRIS.orientationsDeg;
numSurfaces = size(positions,2);
sites = cell(1,numSurfaces);

for surfaceIndex = 1:numSurfaces
    [latitude,longitude] = localToGeographic( ...
        positions(:,surfaceIndex),cfg.osm.referenceLatitude, ...
        cfg.osm.referenceLongitude);
    orientation = orientations(:,surfaceIndex);
    mode = string(cfg.untrustedRIS.mode(surfaceIndex));
    siteName = sprintf( ...
        "Malicious RIS %d [%s, yaw %.1f, pitch %.1f, roll %.1f]", ...
        surfaceIndex,mode,orientation(1),orientation(2),orientation(3));
    sites{surfaceIndex} = rxsite( ...
        Name=siteName,Latitude=latitude,Longitude=longitude, ...
        AntennaHeight=positions(3,surfaceIndex),Antenna="isotropic");
    show(sites{surfaceIndex},Map=viewer,ShowAntennaHeight=true);
end
end

function [latitude,longitude] = localToGeographic(position,lat0,lon0)
earthRadiusM = 6378137;
latitude = lat0+rad2deg(position(2)/earthRadiusM);
longitude = lon0+rad2deg(position(1)/(earthRadiusM*cosd(lat0)));
end

function coefficient = rayCoefficient(ray)
coefficient = db2mag(-ray.PathLoss)*exp(1j*ray.PhaseShift);
end

function rays = unwrapRays(rayCell)
if isempty(rayCell) || isempty(rayCell{1})
    rays = [];
else
    rays = rayCell{1};
end
end
