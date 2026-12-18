function twin = runPatternDigitalTwin(cfg)
%RUNPATTERNDIGITALTWIN Preserve the original array and RIS visualization.

twin = createDigitalTwin(cfg);
channels = getTrueChannels(twin,cfg,1);
initialKPM = [-120;-20;0;1;0;0];
previousPhase = zeros(cfg.ris.numElements,1,"uint8");
[beamIndex,phaseIndex,risCoeff] = jointBeamRISOptimizer( ...
    channels.g,channels.h,channels.hd,initialKPM,uint16(1),previousPhase, ...
    uint8(cfg.ris.phaseBits),cfg.controller.switchPenalty, ...
    cfg.controller.phaseChangePenalty,true);

figure(Name="O-RU Array Geometry");
viewArray(twin.oruArray,ShowIndex=[1 8 57 64],ShowNormals=true, ...
    ShowLocalCoordinates=true,ShowAnnotation=true, ...
    Title="8-by-8 O-RU Array");

figure(Name="Selected O-RU Beam");
pattern(twin.oruArray,cfg.fc,Weights=twin.beamWeights(:,double(beamIndex)), ...
    PropagationSpeed=cfg.c,CoordinateSystem="polar",Type="powerdb", ...
    Normalize=true);
title("Selected O-RU Beam "+double(beamIndex));

figure(Name="Optimized RIS Pattern");
pattern(twin.risSurface,cfg.fc,twin.angleRISFromORU,-90:2:90,-45:2:45, ...
    Weights=risCoeff,PropagationSpeed=cfg.c,CoordinateSystem="polar", ...
    Type="powerdb",Normalize=true);
title("Measured-CSI Quantized RIS Pattern");

fprintf("Selected beam: %d\n",beamIndex);
fprintf("RIS phase states used: %s\n",mat2str(unique(phaseIndex).'));
end
