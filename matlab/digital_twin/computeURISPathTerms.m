function [surfaceAmplitude,propagationPhase,activeMask] = ...
    computeURISPathTerms(cfg,twin,frameIndex,weights,uePosition)
%COMPUTEURISPATHTERMS Per-U-RIS amplitude and two-hop propagation phase.
%
% This utility uses the same geometry and link-level amplitude model as the
% multi-user attack investigation. It supports arbitrary O-RU weight vectors,
% so the same attack model can be applied to codebook beams and RISDefender
% candidate beams.

weights = complex(double(weights(:)));
weights = weights/max(norm(weights,2),realmin('double'));
uePosition = double(uePosition(:));
numberOfURIS = size(cfg.untrustedRIS.positions,2);

surfaceAmplitude = zeros(numberOfURIS,1);
propagationPhase = zeros(numberOfURIS,1);
activeMask = false(numberOfURIS,1);

for m = 1:numberOfURIS
    active = frameIndex>=cfg.untrustedRIS.startFrame(m) && ...
        frameIndex<=cfg.untrustedRIS.stopFrame(m);
    activeMask(m) = active;

    risPosition = double(cfg.untrustedRIS.positions(:,m));
    [distanceORURIS,angleORUToRIS] = rangeangle( ...
        risPosition,cfg.position.oru);
    distanceRISUE = norm(uePosition-risPosition);

    directionToORU = cfg.position.oru-risPosition;
    directionToORU = directionToORU/max(norm(directionToORU),realmin('double'));
    directionToUE = uePosition-risPosition;
    directionToUE = directionToUE/max(norm(directionToUE),realmin('double'));

    if isfield(cfg.untrustedRIS,'orientationsDeg') && ...
            size(cfg.untrustedRIS.orientationsDeg,2)>=m
        normal = surfaceNormalFromEulerLocal( ...
            cfg.untrustedRIS.orientationsDeg(:,m));
    else
        normal = [1;0;0];
    end

    orientationGain = sqrt( ...
        abs(dot(normal,directionToORU))*abs(dot(normal,directionToUE)));

    pathAmplitude = ...
        double(cfg.untrustedRIS.numElements(m))* ...
        double(cfg.untrustedRIS.amplitudeEfficiency(m))* ...
        double(cfg.untrustedRIS.reflectionGainLinear(m))* ...
        orientationGain* ...
        db2mag(-fspl(distanceORURIS,cfg.lambda))* ...
        db2mag(-fspl(distanceRISUE,cfg.lambda));

    steeringVector = twin.oruSteering(cfg.fc,angleORUToRIS);
    beamResponse = abs(weights'*steeringVector);

    if active
        surfaceAmplitude(m) = pathAmplitude*beamResponse;
    else
        surfaceAmplitude(m) = 0;
    end
    propagationPhase(m) = ...
        -2*pi*(distanceORURIS+distanceRISUE)/cfg.lambda;
end
end

function normal = surfaceNormalFromEulerLocal(eulerDeg)
yaw = deg2rad(double(eulerDeg(1)));
pitch = deg2rad(double(eulerDeg(2)));
roll = deg2rad(double(eulerDeg(3)));
Rz = [cos(yaw) -sin(yaw) 0; sin(yaw) cos(yaw) 0; 0 0 1];
Ry = [cos(pitch) 0 sin(pitch); 0 1 0; -sin(pitch) 0 cos(pitch)];
Rx = [1 0 0; 0 cos(roll) -sin(roll); 0 sin(roll) cos(roll)];
normal = Rz*Ry*Rx*[1;0;0];
normal = normal/max(norm(normal,2),realmin('double'));
end
