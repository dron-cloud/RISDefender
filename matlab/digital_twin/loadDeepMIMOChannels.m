function channels = loadDeepMIMOChannels(cfg,frameIndex)
%LOADDEEPMIMOCHANNELS Load preprocessed DeepMIMO CSI for one snapshot.
% Expected MAT variables:
%   g  - 400-by-16-by-N complex O-RU-to-RIS beam-domain CSI
%   h  - 400-by-N complex RIS-to-UE CSI
%   hd - 16-by-N complex direct O-RU-to-UE CSI
% Optional variable:
%   uePosition - 3-by-N positions in meters

persistent cachedFile cachedData
matFile = string(cfg.deepMIMO.matFile);
if strlength(matFile)==0 || ~isfile(matFile)
    error("oranRIS:MissingDeepMIMOFile", ...
        "Set cfg.deepMIMO.matFile to a preprocessed DeepMIMO MAT file containing g, h, and hd.");
end

if isempty(cachedData) || cachedFile~=matFile
    cachedData = load(matFile);
    cachedFile = matFile;
    required = ["g","h","hd"];
    for name = required
        if ~isfield(cachedData,name)
            error("DeepMIMO MAT file is missing variable '%s'.",name);
        end
    end
end

numSnapshots = size(cachedData.g,3);
if cfg.deepMIMO.loopSnapshots
    snapshot = mod(frameIndex-1,numSnapshots)+1;
else
    snapshot = min(frameIndex,numSnapshots);
end

channels.g = cachedData.g(:,:,snapshot);
channels.h = cachedData.h(:,snapshot);
channels.hd = cachedData.hd(:,snapshot);

if ~isequal(size(channels.g),[cfg.ris.numElements cfg.oru.numBeams])
    error("DeepMIMO g must be %d-by-%d-by-N.", ...
        cfg.ris.numElements,cfg.oru.numBeams);
end
if ~isequal(size(channels.h),[cfg.ris.numElements 1])
    error("DeepMIMO h must be %d-by-N.",cfg.ris.numElements);
end
if ~isequal(size(channels.hd),[cfg.oru.numBeams 1])
    error("DeepMIMO hd must be %d-by-N.",cfg.oru.numBeams);
end

if isfield(cachedData,"uePosition")
    channels.uePosition = cachedData.uePosition(:,snapshot);
else
    channels.uePosition = getActiveUEPosition(cfg);
end
channels.metadata.snapshot = snapshot;
end
