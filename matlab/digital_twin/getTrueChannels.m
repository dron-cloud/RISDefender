function channels = getTrueChannels(twin,cfg,frameIndex)
%GETTRUECHANNELS Produce the hidden plant channel for evaluation.

switch lower(string(cfg.channel.backend))
    case "analytic"
        channels = getAnalyticChannels(twin,cfg,frameIndex);
    case {"raytracing","raytracing-cartesian"}
        channels = getRayTracingChannels(twin,cfg,frameIndex);
    case "raytracing-osm"
        channels = getOSMRayTracingChannels(twin,cfg,frameIndex);
    case "deepmimo"
        channels = loadDeepMIMOChannels(cfg,frameIndex);
    otherwise
        error("Unsupported channel backend: %s",cfg.channel.backend);
end

channels = applyUntrustedRIS(channels,twin,cfg,frameIndex);
end

function channels = getAnalyticChannels(twin,cfg,frameIndex)

ueDrift = [0;0.025*(frameIndex-1);0];
[activeUEPosition,activeUEIndex,numUsers] = getActiveUEPosition(cfg);
uePosition = activeUEPosition+ueDrift;
[distanceRISUE,angleRISToUE] = rangeangle(uePosition,cfg.position.ris);
[distanceORUUE,angleORUToUE] = rangeangle(uePosition,cfg.position.oru);

risFromORU = twin.risSteering(cfg.fc,twin.angleRISFromORU);
risToUE = twin.risSteering(cfg.fc,angleRISToUE);

pathLossORURIS = fspl(twin.distanceORURIS,cfg.lambda);
pathLossRISUE = fspl(distanceRISUE,cfg.lambda);
pathLossORUUE = fspl(distanceORUUE,cfg.lambda);

channels.g = complex(zeros(cfg.ris.numElements,cfg.oru.numBeams));
channels.hd = complex(zeros(cfg.oru.numBeams,1));

for beam = 1:cfg.oru.numBeams
    responseRIS = abs(twin.beamWeights(:,beam)' * ...
        twin.oruSteering(cfg.fc,twin.angleORUToRIS));
    responseUE = twin.beamWeights(:,beam)' * ...
        twin.oruSteering(cfg.fc,angleORUToUE);
    channels.g(:,beam) = responseRIS*db2mag(-pathLossORURIS)* ...
        exp(-1j*2*pi*twin.distanceORURIS/cfg.lambda).*risFromORU;
    channels.hd(beam) = responseUE*db2mag(-pathLossORUUE)* ...
        db2mag(-cfg.radio.directBlockageDb)* ...
        exp(-1j*2*pi*distanceORUUE/cfg.lambda);
end

channels.h = db2mag(-pathLossRISUE)* ...
    exp(-1j*2*pi*distanceRISUE/cfg.lambda).*risToUE;
channels.uePosition = uePosition;
channels.metadata.backend = "analytic";
channels.metadata.activeUEIndex = activeUEIndex;
channels.metadata.numUsers = numUsers;
end
