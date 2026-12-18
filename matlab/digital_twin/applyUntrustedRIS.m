function channels = applyUntrustedRIS(channels,twin,cfg,frameIndex)
%APPLYUNTRUSTEDRIS Add canonical U-RIS reflected-signal attacks to codebook channels.
%
% Canonical publication modes:
%   destructive
%   coherent-destructive
%   random-search
%   fast-switching
%
% All four modes are signal-domain reflected copies of the transmitted useful
% waveform. The higher-level RQ2 replay/controller paths apply the same attack
% after the authorized-RIS contribution is formed. This low-level function is
% retained for codebook-domain callers and therefore targets channels.hd, i.e.,
% the clean direct component available at this stage of getTrueChannels().
%
% Legacy alias names "random" and "coherent" are accepted and map to
% random-search and coherent-destructive, respectively. "passive" remains
% available for backward-compatible uncontrolled reflection experiments.

channels.hdWithoutUntrustedRIS = channels.hd;
numberOfBeams = numel(channels.hd);

channels.untrustedRISChannel = complex(zeros(numberOfBeams,1));
channels.untrustedRISDestructiveChannel = complex(zeros(numberOfBeams,1));
channels.untrustedRISPassiveChannel = complex(zeros(numberOfBeams,1));
channels.untrustedRISRandomInterferenceGain = zeros(numberOfBeams,1);
channels.untrustedRISCoherentInterferenceAmplitude = zeros(numberOfBeams,1);
channels.untrustedRISInterferenceGain = zeros(numberOfBeams,1);

if ~isfield(channels,"metadata") || isempty(channels.metadata)
    channels.metadata = struct;
end
channels.metadata.frameIndex = frameIndex;
channels.metadata.untrustedRISActive = false;
channels.metadata.untrustedRISActiveCount = 0;
channels.metadata.untrustedRISDestructiveCount = 0;
channels.metadata.untrustedRISRandomCount = 0;
channels.metadata.untrustedRISCoherentCount = 0;
channels.metadata.untrustedRISPassiveCount = 0;
channels.metadata.canonicalAttackMode = "none";

if ~isfield(cfg,"untrustedRIS") || ~cfg.untrustedRIS.enabled
    return
end

positions = double(cfg.untrustedRIS.positions);
numberOfSurfaces = size(positions,2);
assert(size(positions,1)==3,"oranRIS:InvalidUntrustedRISPositions", ...
    "cfg.untrustedRIS.positions must be a 3-by-N matrix.");

if ~isfield(cfg.untrustedRIS,"orientationsDeg") || ...
        ~isequal(size(cfg.untrustedRIS.orientationsDeg),[3 numberOfSurfaces])
    orientations = zeros(3,numberOfSurfaces);
else
    orientations = double(cfg.untrustedRIS.orientationsDeg);
end

parameterNames = ["numElements" "amplitudeEfficiency" ...
    "reflectionGainLinear" "mode" "startFrame" "stopFrame"];
for parameterIndex = 1:numel(parameterNames)
    parameterName = parameterNames(parameterIndex);
    assert(numel(cfg.untrustedRIS.(parameterName))==numberOfSurfaces, ...
        "oranRIS:InvalidUntrustedRISConfiguration", ...
        "cfg.untrustedRIS.%s must contain one value per U-RIS.",parameterName);
end

assert(isfield(channels,"uePosition"),"oranRIS:MissingUEPosition", ...
    "channels.uePosition is required.");
uePosition = double(channels.uePosition(:));

activeMask = frameIndex>=cfg.untrustedRIS.startFrame(:) & ...
    frameIndex<=cfg.untrustedRIS.stopFrame(:);
activeMask = logical(activeMask(:));
if ~any(activeMask)
    return
end

activeModes = lower(string(cfg.untrustedRIS.mode(activeMask)));
activeModes = normalizeCanonicalMode(activeModes);
assert(numel(unique(activeModes))==1, ...
    "oranRIS:MixedAttackModesNotSupported", ...
    "All active U-RISs must use the same canonical mode in one publication run.");
mode = activeModes(1);

surfaceAmplitudeByBeam = zeros(numberOfSurfaces,numberOfBeams);
propagationPhase = zeros(numberOfSurfaces,1);

for surfaceIndex = 1:numberOfSurfaces
    if ~activeMask(surfaceIndex)
        continue
    end

    risPosition = positions(:,surfaceIndex);
    [distanceORURIS,angleORUToRIS] = rangeangle(risPosition,cfg.position.oru);
    distanceRISUE = norm(uePosition-risPosition);

    directionToORU = normalizeVector(cfg.position.oru-risPosition);
    directionToUE = normalizeVector(uePosition-risPosition);
    normal = surfaceNormal(orientations(:,surfaceIndex));
    orientationGain = sqrt(abs(dot(normal,directionToORU))* ...
        abs(dot(normal,directionToUE)));

    pathAmplitude = double(cfg.untrustedRIS.numElements(surfaceIndex))* ...
        double(cfg.untrustedRIS.amplitudeEfficiency(surfaceIndex))* ...
        double(cfg.untrustedRIS.reflectionGainLinear(surfaceIndex))* ...
        orientationGain*db2mag(-fspl(distanceORURIS,cfg.lambda))* ...
        db2mag(-fspl(distanceRISUE,cfg.lambda));

    propagationPhase(surfaceIndex) = ...
        -2*pi*(distanceORURIS+distanceRISUE)/cfg.lambda;
    steeringVector = twin.oruSteering(cfg.fc,angleORUToRIS);

    for beam = 1:numberOfBeams
        beamResponse = abs(twin.beamWeights(:,beam)'*steeringVector);
        surfaceAmplitudeByBeam(surfaceIndex,beam) = pathAmplitude*beamResponse;
    end
end

phaseBits = 2;
if isfield(cfg.untrustedRIS,"phaseBits")
    phaseBits = double(cfg.untrustedRIS.phaseBits);
end
numberOfRandomCandidates = 16;
if isfield(cfg.untrustedRIS,"randomSearchCandidates")
    numberOfRandomCandidates = double(cfg.untrustedRIS.randomSearchCandidates);
end

for beam = 1:numberOfBeams
    if mode=="passive"
        attackChannel = sum(surfaceAmplitudeByBeam(activeMask,beam).* ...
            exp(1j*propagationPhase(activeMask)));
    else
        randomStateIndex = [];
        if mode=="random-search"
            firstCommonAttackFrame = max(cfg.untrustedRIS.startFrame(activeMask));
            attackOrdinal = frameIndex-firstCommonAttackFrame+1;
            randomStateIndex = buildURISRandomSearchStateMatrix( ...
                cfg.randomSeed,attackOrdinal,nnz(activeMask),phaseBits, ...
                numberOfRandomCandidates);
        end
        attackChannel = computeCanonicalURISAttackChannel( ...
            channels.hdWithoutUntrustedRIS(beam), ...
            surfaceAmplitudeByBeam(activeMask,beam), ...
            propagationPhase(activeMask),mode, ...
            'PhaseBits',phaseBits, ...
            'RandomSearchCandidates',numberOfRandomCandidates, ...
            'RandomStateIndex',randomStateIndex);
    end
    channels.untrustedRISChannel(beam) = attackChannel;
end

channels.hd = channels.hdWithoutUntrustedRIS + channels.untrustedRISChannel;
channels.metadata.untrustedRISActive = true;
channels.metadata.untrustedRISActiveCount = nnz(activeMask);
channels.metadata.canonicalAttackMode = mode;

switch mode
    case "destructive"
        channels.untrustedRISDestructiveChannel = channels.untrustedRISChannel;
        channels.metadata.untrustedRISDestructiveCount = nnz(activeMask);
    case "random-search"
        channels.metadata.untrustedRISRandomCount = nnz(activeMask);
    case "coherent-destructive"
        channels.metadata.untrustedRISCoherentCount = nnz(activeMask);
    case "passive"
        channels.untrustedRISPassiveChannel = channels.untrustedRISChannel;
        channels.metadata.untrustedRISPassiveCount = nnz(activeMask);
end
end

function modes = normalizeCanonicalMode(modes)
modes = lower(string(modes));
for k = 1:numel(modes)
    switch modes(k)
        case "random"
            modes(k) = "random-search";
        case "coherent"
            modes(k) = "coherent-destructive";
        case {"destructive","coherent-destructive","random-search", ...
                "fast-switching","passive"}
            % already canonical / supported legacy passive mode
        otherwise
            error("oranRIS:UnknownUntrustedRISMode", ...
                "Unknown U-RIS mode: %s",modes(k));
    end
end
end

function vector = normalizeVector(vector)
vector = double(vector(:));
vector = vector/max(norm(vector,2),realmin("double"));
end

function normal = surfaceNormal(eulerDeg)
yaw = deg2rad(double(eulerDeg(1)));
pitch = deg2rad(double(eulerDeg(2)));
roll = deg2rad(double(eulerDeg(3)));
Rz = [cos(yaw) -sin(yaw) 0; sin(yaw) cos(yaw) 0; 0 0 1];
Ry = [cos(pitch) 0 sin(pitch); 0 1 0; -sin(pitch) 0 cos(pitch)];
Rx = [1 0 0; 0 cos(roll) -sin(roll); 0 sin(roll) cos(roll)];
normal = Rz*Ry*Rx*[1;0;0];
normal = normal/max(norm(normal,2),realmin("double"));
end
