function measured = mockMeasuredInputs(trueChannels,previousKPM,cfg,frameIndex)
%MOCKMEASUREDINPUTS Add estimation noise, dropout, and optional attacks.

scaleG = max(max(abs(trueChannels.g(:))),realmin("double"));
scaleH = max(max(abs(trueChannels.h(:))),realmin("double"));
scaleD = max(max(abs(trueChannels.hd(:))),realmin("double"));

noiseG = cfg.measurement.csiErrorStd*scaleG/sqrt(2).* ...
    (randn(size(trueChannels.g))+1j*randn(size(trueChannels.g)));
noiseH = cfg.measurement.csiErrorStd*scaleH/sqrt(2).* ...
    (randn(size(trueChannels.h))+1j*randn(size(trueChannels.h)));
noiseD = cfg.measurement.csiErrorStd*scaleD/sqrt(2).* ...
    (randn(size(trueChannels.hd))+1j*randn(size(trueChannels.hd)));

measured.g = trueChannels.g+noiseG;
measured.h = trueChannels.h+noiseH;
measured.hd = trueChannels.hd+noiseD;
measured.csiValid = rand >= cfg.measurement.dropoutProbability;
measured.attacked = false;

attackActive = cfg.attack.enabled && ...
    frameIndex>=cfg.attack.startFrame && frameIndex<=cfg.attack.stopFrame;
if attackActive
    measured.attacked = true;
    switch cfg.attack.type
        case "csi-bias"
            measured.h = measured.h.*exp(1j*cfg.attack.csiBiasRadians);
        case "phase-corruption"
            count = max(1,round(cfg.attack.fraction*cfg.ris.numElements));
            index = randperm(cfg.ris.numElements,count);
            measured.h(index) = measured.h(index).*exp(1j*pi*rand(count,1));
        case "kpm-spoofing"
            previousKPM(2) = previousKPM(2)+15;
        otherwise
            error("Unknown attack type: %s",cfg.attack.type);
    end
end

measured.kpm = previousKPM(:);
measured.kpm = measured.kpm + ...
    cfg.measurement.kpmNoiseStd(:).*randn(6,1);
end
