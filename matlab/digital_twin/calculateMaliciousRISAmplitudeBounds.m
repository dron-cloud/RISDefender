function amplitudeBounds = ...
    calculateMaliciousRISAmplitudeBounds(cfg,uePosition)
%CALCULATEMALICIOUSRISAMPLITUDEBOUNDS Calculate two-hop amplitude bounds.
%
% The returned amplitude excludes the O-RU beam response:
%
%   beta_m |w^H a(Omega_m)|
%
% This allows the robust controller to optimize the illumination term.

arguments
    cfg (1,1) struct
    uePosition (3,1) double
end

positions = ...
    double(cfg.untrustedRIS.positions);

orientationsDeg = ...
    double(cfg.untrustedRIS.orientationsDeg);

numSurfaces = size(positions,2);

numElements = expandSurfaceParameter( ...
    cfg.untrustedRIS.numElements,numSurfaces);

amplitudeEfficiency = expandSurfaceParameter( ...
    cfg.untrustedRIS.amplitudeEfficiency,numSurfaces);

reflectionGainLinear = expandSurfaceParameter( ...
    cfg.untrustedRIS.reflectionGainLinear,numSurfaces);

amplitudeBounds = ...
    zeros(1,numSurfaces);

for surfaceIndex = 1:numSurfaces

    risPosition = ...
        positions(:,surfaceIndex);

    distanceORURIS = norm( ...
        risPosition-cfg.position.oru);

    distanceRISUE = norm( ...
        uePosition-risPosition);

    directionToORU = normalizeVector( ...
        cfg.position.oru-risPosition);

    directionToUE = normalizeVector( ...
        uePosition-risPosition);

    surfaceNormalVector = surfaceNormalFromAngles( ...
        orientationsDeg(:,surfaceIndex));

    incidenceFactor = abs( ...
        dot(surfaceNormalVector,directionToORU));

    departureFactor = abs( ...
        dot(surfaceNormalVector,directionToUE));

    orientationAmplitude = sqrt( ...
        incidenceFactor*departureFactor);

    oruRISAmplitude = ...
        db2mag(-fspl( ...
            distanceORURIS,cfg.lambda));

    risUEAmplitude = ...
        db2mag(-fspl( ...
            distanceRISUE,cfg.lambda));

    amplitudeBounds(surfaceIndex) = ...
        numElements(surfaceIndex) * ...
        amplitudeEfficiency(surfaceIndex) * ...
        reflectionGainLinear(surfaceIndex) * ...
        orientationAmplitude * ...
        oruRISAmplitude * ...
        risUEAmplitude;
end

end


function values = expandSurfaceParameter(value,count)

values = double(value(:).');

if isscalar(values)
    values = repmat(values,1,count);
elseif numel(values)~=count
    error( ...
        "oranRIS:InvalidUntrustedRISParameter", ...
        "Expected one value per malicious RIS.");
end

end


function unitValue = normalizeVector(value)

value = double(value(:));

valueNorm = norm(value,2);

if valueNorm<=eps
    error( ...
        "oranRIS:CoincidentPositions", ...
        "Two physical nodes have the same position.");
end

unitValue = value/valueNorm;

end


function normal = surfaceNormalFromAngles(orientationDeg)
%SURFACENORMALFROMANGLES Convert yaw and pitch into a unit normal.
%
% orientationDeg is [yaw; pitch; roll]. Roll does not change the normal
% of an ideal planar surface.

orientationDeg = double(orientationDeg(:));

yawDeg = orientationDeg(1);
pitchDeg = orientationDeg(2);

normal = [ ...
    cosd(pitchDeg)*cosd(yawDeg)
    cosd(pitchDeg)*sind(yawDeg)
    sind(pitchDeg)];

normal = normal/norm(normal,2);

end