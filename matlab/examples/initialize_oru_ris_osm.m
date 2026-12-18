clc
close all

% Preserve a deployment supplied by the caller. When this script is run
% without cfg, use the package defaults and enable the two malicious RISs
% already defined by defaultConfig so the complete deployment is visible.
if ~exist("cfg","var") || ~isstruct(cfg)
    cfg = defaultConfig;
    cfg.untrustedRIS.enabled = true;
end

% Select the included Lower Manhattan OpenStreetMap file
matlabRoot = fileparts(fileparts(mfilename("fullpath")));
defaultOSMFile = string(cfg.osm.file);
if strlength(defaultOSMFile)==0
    defaultOSMFile = string(fullfile(matlabRoot,"map.osm"));
end

if isfile(defaultOSMFile)
    osmFile = string(defaultOSMFile);
else
    [fileName,filePath] = uigetfile( ...
        {"*.osm","OpenStreetMap files (*.osm)"}, ...
        "Select an OpenStreetMap file");

    if isequal(fileName,0)
        error("No OpenStreetMap file was selected.");
    end

    osmFile = string(fullfile(filePath,fileName));
end

assert(isfile(osmFile), ...
    "OpenStreetMap file was not found: %s",osmFile);

% Keep cfg ready for a subsequent runDigitalTwin(cfg) call.
cfg.channel.backend = "raytracing-osm";
cfg.osm.file = osmFile;

% Carrier configuration
fc = cfg.fc;
c = cfg.c;
lambda = c/fc;

% Transmit and receiver parameters
transmitPowerW = cfg.radio.transmitPowerW;
transmitPowerDbm = 10*log10(transmitPowerW)+30;

bandwidthHz = cfg.bandwidthHz;
receiverNoiseFigureDb = cfg.radio.noiseFigureDb;
thermalNoiseDensityDbmHz = cfg.radio.thermalNoiseDensityDbmHz;

noisePowerDbm = thermalNoiseDensityDbmHz + ...
    10*log10(bandwidthHz) + receiverNoiseFigureDb;

noisePowerW = 10^((noisePowerDbm-30)/10);
interferencePowerW = cfg.radio.interferencePowerW;

% Launch Site Viewer
viewer = siteviewer( ...
    Buildings=osmFile, ...
    Basemap=cfg.osm.basemap, ...
    Name="O-RAN RIS OpenStreetMap Digital Twin");

% Geographic deployment. Local x/y/z coordinates use east/north/height in
% meters relative to the OSM reference point. cfg.position.ue can be 3-by-N.
referenceLatitude = cfg.osm.referenceLatitude;
referenceLongitude = cfg.osm.referenceLongitude;
oruPosition = cfg.position.oru;
legitimateRISPosition = cfg.position.ris;
uePositions = cfg.position.ue;

validateattributes(oruPosition,{'numeric'}, ...
    {'real','finite','size',[3 1]});
validateattributes(legitimateRISPosition,{'numeric'}, ...
    {'real','finite','size',[3 1]});
validateattributes(uePositions,{'numeric'},{'real','finite','nrows',3});

[oruLatitude,oruLongitude] = localToGeographic( ...
    oruPosition,referenceLatitude,referenceLongitude);
[risLatitude,risLongitude] = localToGeographic( ...
    legitimateRISPosition,referenceLatitude,referenceLongitude);

% Create O-RU transmitter
oruTx = txsite( ...
    Name="O-RU", ...
    Latitude=oruLatitude, ...
    Longitude=oruLongitude, ...
    AntennaHeight=oruPosition(3), ...
    Antenna="isotropic", ...
    TransmitterFrequency=fc, ...
    TransmitterPower=transmitPowerW);

% Create the RIS as a receiver for the O-RU-to-RIS link
risRx = rxsite( ...
    Name="Legitimate RIS", ...
    Latitude=risLatitude, ...
    Longitude=risLongitude, ...
    AntennaHeight=legitimateRISPosition(3), ...
    Antenna="isotropic");

% Create the RIS as a transmitter for the RIS-to-UE link
risTx = txsite( ...
    Name="Legitimate RIS Transmitter", ...
    Latitude=risLatitude, ...
    Longitude=risLongitude, ...
    AntennaHeight=legitimateRISPosition(3), ...
    Antenna="isotropic", ...
    TransmitterFrequency=fc, ...
    TransmitterPower=1);

% Create all configured UE receivers. UE 1 is used for the detailed link and
% KPM calculation below; the other UEs remain visible in Site Viewer.
numUsers = size(uePositions,2);
ueSites = cell(1,numUsers);
for userIndex = 1:numUsers
    [ueLatitude,ueLongitude] = localToGeographic( ...
        uePositions(:,userIndex),referenceLatitude,referenceLongitude);
    ueSites{userIndex} = rxsite( ...
        Name=sprintf("UE %d",userIndex), ...
        Latitude=ueLatitude, ...
        Longitude=ueLongitude, ...
        AntennaHeight=uePositions(3,userIndex), ...
        Antenna="isotropic");
end
ueRx = ueSites{1};

% Create a marker for every configured malicious/untrusted RIS.
maliciousRISSites = createMaliciousRISSites( ...
    cfg,referenceLatitude,referenceLongitude);

% Display deployment
show(oruTx,Map=viewer,ShowAntennaHeight=true);
show(risRx,Map=viewer,ShowAntennaHeight=true);
for userIndex = 1:numUsers
    show(ueSites{userIndex},Map=viewer,ShowAntennaHeight=true);
end
for surfaceIndex = 1:numel(maliciousRISSites)
    show(maliciousRISSites{surfaceIndex}, ...
        Map=viewer,ShowAntennaHeight=true);
end

fprintf("Displayed deployment: 1 O-RU, %d UE(s), 1 legitimate RIS, " + ...
    "%d malicious RIS(s).\n",numUsers,numel(maliciousRISSites));

% Image-method model
imageModel = propagationModel( ...
    "raytracing", ...
    Method="image", ...
    MaxNumReflections=1, ...
    BuildingsMaterial="auto", ...
    TerrainMaterial="concrete", ...
    MaxRelativePathLoss=50, ...
    MaxAbsolutePathLoss=170);

% Calculate the O-RU-to-UE paths using the image method
imageRaysORUUE = raytrace( ...
    oruTx, ...
    ueRx, ...
    imageModel, ...
    Map=viewer);

fprintf("\n");
fprintf("============================================\n");
fprintf("            IMAGE METHOD RESULTS\n");
fprintf("============================================\n");
fprintf("O-RU-to-UE rays: %d\n",countRays(imageRaysORUUE));

% Display image-method paths
if countRays(imageRaysORUUE)>0
    plot( ...
        imageRaysORUUE{1}, ...
        Type="pathloss", ...
        TransmitterSite=oruTx, ...
        ReceiverSite=ueRx, ...
        Map=viewer);
end

% SBR ray-tracing model
rayModel = propagationModel( ...
    "raytracing", ...
    Method="sbr", ...
    MaxNumReflections=2, ...
    MaxNumDiffractions=1, ...
    BuildingsMaterial="auto", ...
    TerrainMaterial="concrete", ...
    MaxRelativePathLoss=50, ...
    MaxAbsolutePathLoss=170);

% O-RU-to-RIS ray tracing
raysORURIS = raytrace( ...
    oruTx, ...
    risRx, ...
    rayModel, ...
    Map=viewer);

% RIS-to-UE ray tracing
raysRISUE = raytrace( ...
    risTx, ...
    ueRx, ...
    rayModel, ...
    Map=viewer);

% Direct O-RU-to-UE ray tracing
raysORUUE = raytrace( ...
    oruTx, ...
    ueRx, ...
    rayModel, ...
    Map=viewer);

if countRays(raysORURIS)==0 || countRays(raysRISUE)==0
    warning("No complete O-RU-to-RIS-to-UE route was found. " + ...
        "Move the RIS or increase the path-loss thresholds.");
end

% Print ray counts
fprintf("\n");
fprintf("============================================\n");
fprintf("             SBR RAY-TRACING RESULTS\n");
fprintf("============================================\n");
fprintf("O-RU-to-RIS rays: %d\n",countRays(raysORURIS));
fprintf("RIS-to-UE rays: %d\n",countRays(raysRISUE));
fprintf("O-RU-to-UE rays: %d\n",countRays(raysORUUE));
fprintf("============================================\n");

% Display O-RU-to-RIS paths
if countRays(raysORURIS)>0
    plot( ...
        raysORURIS{1}, ...
        Type="pathloss", ...
        TransmitterSite=oruTx, ...
        ReceiverSite=risRx, ...
        Map=viewer);
end

% Display RIS-to-UE paths
if countRays(raysRISUE)>0
    plot( ...
        raysRISUE{1}, ...
        Type="pathloss", ...
        TransmitterSite=risTx, ...
        ReceiverSite=ueRx, ...
        Map=viewer);
end

% Display direct O-RU-to-UE paths
if countRays(raysORUUE)>0
    plot( ...
        raysORUUE{1}, ...
        Type="pathloss", ...
        TransmitterSite=oruTx, ...
        ReceiverSite=ueRx, ...
        Map=viewer);
end

% Extract O-RU-to-RIS ray information
oruRisData = extractRayData(raysORURIS);

% Extract RIS-to-UE ray information
risUeData = extractRayData(raysRISUE);

% Extract direct O-RU-to-UE ray information
oruUeData = extractRayData(raysORUUE);

% Display ray tables
fprintf("\nO-RU-to-RIS propagation paths:\n");
disp(oruRisData.table);

fprintf("\nRIS-to-UE propagation paths:\n");
disp(risUeData.table);

fprintf("\nDirect O-RU-to-UE propagation paths:\n");
disp(oruUeData.table);

% Calculate aggregate complex channel coefficients
channelORURIS = oruRisData.aggregateChannel;
channelRISUE = risUeData.aggregateChannel;
channelORUUE = oruUeData.aggregateChannel;

% Configure the RIS
risRows = cfg.ris.rows;
risColumns = cfg.ris.columns;
numRISElements = risRows*risColumns;
numPhaseBits = cfg.ris.phaseBits;
numPhaseStates = 2^numPhaseBits;
phaseStep = 2*pi/numPhaseStates;
risAmplitudeEfficiency = cfg.ris.amplitudeEfficiency;

% Scalar cascaded channel for every RIS element
% This assumes equal illumination across the RIS.
cascadedElementChannel = channelORURIS*channelRISUE;

% Continuous RIS phase needed to align with the direct path
if abs(channelORUUE)>0 && abs(cascadedElementChannel)>0
    desiredRISPhase = angle(channelORUUE) - ...
        angle(cascadedElementChannel);
elseif abs(cascadedElementChannel)>0
    desiredRISPhase = -angle(cascadedElementChannel);
else
    desiredRISPhase = 0;
end

risContinuous = exp(1j*desiredRISPhase) .* ...
    ones(numRISElements,1);

% Quantize RIS phase
continuousPhase = angle(risContinuous);

quantizedPhaseIndex = mod( ...
    round(continuousPhase/phaseStep), ...
    numPhaseStates);

risPhaseIndex = uint8(quantizedPhaseIndex);

risQuantized = risAmplitudeEfficiency .* exp( ...
    1j*phaseStep*double(risPhaseIndex));

% Effective RIS channel
effectiveRISChannel = cascadedElementChannel .* ...
    sum(risQuantized);

% Direct-path blockage or additional attenuation
directPathBlockageDb = 0;

blockedDirectChannel = channelORUUE .* ...
    db2mag(-directPathBlockageDb);

% Total effective channel
totalChannel = blockedDirectChannel + effectiveRISChannel;

% Calculate received power
receivedDirectW = transmitPowerW .* ...
    abs(blockedDirectChannel)^2;

receivedRISW = transmitPowerW .* ...
    abs(effectiveRISChannel)^2;

receivedCombinedW = transmitPowerW .* ...
    abs(totalChannel)^2;

% Convert received powers to dBm
receivedDirectDbm = convertWattsToDbm(receivedDirectW);
receivedRISDbm = convertWattsToDbm(receivedRISW);
receivedCombinedDbm = convertWattsToDbm(receivedCombinedW);

% Calculate SNR and SINR in the linear-power domain
directSNRLinear = receivedDirectW/noisePowerW;
risSNRLinear = receivedRISW/noisePowerW;
combinedSINRLinear = receivedCombinedW/ ...
    (noisePowerW+interferencePowerW);

directSNRDb = 10*log10(max(directSNRLinear,realmin("double")));
risSNRDb = 10*log10(max(risSNRLinear,realmin("double")));
combinedSINRDb = 10*log10(max(combinedSINRLinear,realmin("double")));

% Shannon upper-bound throughput
spectralEfficiency = log2(1+combinedSINRLinear);

throughputMbps = bandwidthHz .* ...
    spectralEfficiency ./ 1e6;

% Print link KPMs
kpmNames = [
    "Carrier frequency"
    "Transmit power"
    "Noise power"
    "O-RU-to-RIS ray count"
    "RIS-to-UE ray count"
    "O-RU-to-UE ray count"
    "Direct received power"
    "RIS received power"
    "Combined received power"
    "Direct SNR"
    "RIS-only SNR"
    "Combined SINR"
    "Spectral efficiency"
    "Throughput upper bound"
    ];

kpmValues = [
    fc/1e9
    transmitPowerDbm
    noisePowerDbm
    countRays(raysORURIS)
    countRays(raysRISUE)
    countRays(raysORUUE)
    receivedDirectDbm
    receivedRISDbm
    receivedCombinedDbm
    directSNRDb
    risSNRDb
    combinedSINRDb
    spectralEfficiency
    throughputMbps
    ];

kpmUnits = [
    "GHz"
    "dBm"
    "dBm"
    "count"
    "count"
    "count"
    "dBm"
    "dBm"
    "dBm"
    "dB"
    "dB"
    "dB"
    "bit/s/Hz"
    "Mbps"
    ];

ueKPMTable = table( ...
    kpmNames, ...
    kpmValues, ...
    kpmUnits, ...
    VariableNames=["KPM","Value","Unit"]);

fprintf("\n");
fprintf("============================================\n");
fprintf("             UE RADIO KPM REPORT\n");
fprintf("============================================\n");
disp(ueKPMTable);

% Display O-RU coverage in Site Viewer
 % coverage( ...
 %     oruTx, ...
 %     rayModel, ...
 %     Map=viewer, ...
 %     SignalStrengths=-120:5:-60, ...
 %     MaxRange=500, ...
 %     Resolution=5);

% Test a larger relative path-loss threshold
savedRelativePathLoss = rayModel.MaxRelativePathLoss;
rayModel.MaxRelativePathLoss = Inf;

allRaysORUUE = raytrace( ...
    oruTx, ...
    ueRx, ...
    rayModel, ...
    Map=viewer);

fprintf("\nO-RU-to-UE rays with MaxRelativePathLoss=Inf: %d\n", ...
    countRays(allRaysORUUE));

rayModel.MaxRelativePathLoss = savedRelativePathLoss;

function numberOfRays = countRays(rayCell)

if isempty(rayCell) || isempty(rayCell{1})
    numberOfRays = 0;
else
    numberOfRays = numel(rayCell{1});
end

end

function rayData = extractRayData(rayCell)

if isempty(rayCell) || isempty(rayCell{1})
    rayData.pathLossDb = [];
    rayData.phaseShiftRad = [];
    rayData.delaySeconds = [];
    rayData.distanceM = [];
    rayData.lineOfSight = [];
    rayData.numInteractions = [];
    rayData.complexPathGain = [];
    rayData.aggregateChannel = complex(0);
    rayData.table = table;
    return
end

rays = rayCell{1};

pathLossDb = [rays.PathLoss].';
phaseShiftRad = [rays.PhaseShift].';
delaySeconds = [rays.PropagationDelay].';
distanceM = [rays.PropagationDistance].';
lineOfSight = [rays.LineOfSight].';
numInteractions = [rays.NumInteractions].';

complexPathGain = ...
    db2mag(-pathLossDb) .* ...
    exp(1j*phaseShiftRad);

aggregateChannel = sum(complexPathGain);

rayIndex = (1:numel(rays)).';

rayTable = table( ...
    rayIndex, ...
    pathLossDb, ...
    phaseShiftRad, ...
    delaySeconds, ...
    distanceM, ...
    lineOfSight, ...
    numInteractions, ...
    abs(complexPathGain), ...
    angle(complexPathGain), ...
    VariableNames=[ ...
    "Ray","PathLossDb","PhaseShiftRad", ...
    "DelaySeconds","DistanceM","LineOfSight", ...
    "Interactions","Magnitude","ChannelPhaseRad"]);

rayData.pathLossDb = pathLossDb;
rayData.phaseShiftRad = phaseShiftRad;
rayData.delaySeconds = delaySeconds;
rayData.distanceM = distanceM;
rayData.lineOfSight = lineOfSight;
rayData.numInteractions = numInteractions;
rayData.complexPathGain = complexPathGain;
rayData.aggregateChannel = aggregateChannel;
rayData.table = rayTable;

end

function powerDbm = convertWattsToDbm(powerW)

powerDbm = 10*log10( ...
    max(powerW,realmin("double"))) + 30;

end

function sites = createMaliciousRISSites(cfg,lat0,lon0)

sites = {};
if ~isfield(cfg,"untrustedRIS") || ...
        ~isfield(cfg.untrustedRIS,"positions")
    return
end

isEnabled = isfield(cfg.untrustedRIS,"enabled") && ...
    cfg.untrustedRIS.enabled;
if isEnabled
    deploymentState = "enabled";
else
    deploymentState = "disabled";
end

positions = cfg.untrustedRIS.positions;
validateattributes(positions,{'numeric'},{'real','finite','nrows',3});
numSurfaces = size(positions,2);

if numSurfaces==0
    return
end

if isfield(cfg.untrustedRIS,"orientationsDeg")
    orientations = cfg.untrustedRIS.orientationsDeg;
else
    orientations = zeros(3,numSurfaces);
end
if ~isequal(size(orientations),[3 numSurfaces])
    error("oranRIS:InvalidUntrustedRISOrientation", ...
        "untrustedRIS.orientationsDeg must be 3-by-%d.",numSurfaces);
end

if isfield(cfg.untrustedRIS,"mode")
    modes = string(cfg.untrustedRIS.mode);
else
    modes = repmat("unknown",1,numSurfaces);
end
if numel(modes)~=numSurfaces
    error("oranRIS:InvalidUntrustedRISMode", ...
        "untrustedRIS.mode must contain one mode per malicious RIS.");
end

sites = cell(1,numSurfaces);
for surfaceIndex = 1:numSurfaces
    [latitude,longitude] = localToGeographic( ...
        positions(:,surfaceIndex),lat0,lon0);
    orientation = orientations(:,surfaceIndex);
    siteName = sprintf( ...
        "Malicious RIS %d [%s, %s; yaw %.1f, pitch %.1f, roll %.1f]", ...
        surfaceIndex,modes(surfaceIndex),deploymentState,orientation(1), ...
        orientation(2),orientation(3));
    sites{surfaceIndex} = rxsite( ...
        Name=siteName, ...
        Latitude=latitude, ...
        Longitude=longitude, ...
        AntennaHeight=positions(3,surfaceIndex), ...
        Antenna="isotropic");
end

end

function [latitude,longitude] = localToGeographic(position,lat0,lon0)

earthRadiusM = 6378137;
latitude = lat0+rad2deg(position(2)/earthRadiusM);
longitude = lon0+rad2deg( ...
    position(1)/(earthRadiusM*cosd(lat0)));

end
