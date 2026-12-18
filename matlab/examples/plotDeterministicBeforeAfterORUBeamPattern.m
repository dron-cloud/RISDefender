function plotResults = plotDeterministicBeforeAfterORUBeamPattern( ...
        resultsNoLLM,outputFolder,selectedFrame,selectionMode)
%PLOTDETERMINISTICBEFOREAFTERORUBEAMPATTERN Plot actual O-RU weights.
%
% The function compares the exact S2 replay weights against the applied
% deterministic no-LLM weights. It creates one common-scale O-RU polar
% pattern at the authorized-RIS elevation and overlays the directions and
% locations of the UE, authorized RIS, and all malicious RISs. Exact 3-D
% directional gains are returned in a table.
%
% The plots use one common normalization based on the BEFORE pattern. Thus,
% a reduction cannot be hidden by separately normalizing each pattern.

arguments
    resultsNoLLM (1,1) struct
    outputFolder (1,1) string = ""
    selectedFrame (1,1) double = NaN
    selectionMode (1,1) string {mustBeMember(selectionMode, ...
        ["representative" "maximum-recovery" "deepest-null"])} = ...
        "representative"
end

requiredFields = ["config" "logS1" "logS2" "logNoLLM" "attackMask"];
for fieldIndex = 1:numel(requiredFields)
    assert(isfield(resultsNoLLM,requiredFields(fieldIndex)), ...
        "oranRIS:MissingNoLLMPlotInput", ...
        "resultsNoLLM.%s is required.",requiredFields(fieldIndex));
end

cfg = resultsNoLLM.config;
logS1 = resultsNoLLM.logS1;
logS2 = resultsNoLLM.logS2;
logAfter = resultsNoLLM.logNoLLM;
attackMask = logical(resultsNoLLM.attackMask(:));

if strlength(outputFolder)==0
    if isfield(resultsNoLLM,"outputFolder")
        outputFolder = string(resultsNoLLM.outputFolder);
    else
        outputFolder = fullfile(pwd,"results", ...
            "S7_deterministic_no_LLM_ablation");
    end
end
if ~isfolder(outputFolder)
    mkdir(outputFolder);
end

numberOfFrames = numel(logAfter.sinrDb);
assert(numel(attackMask)==numberOfFrames, ...
    "oranRIS:NoLLMPlotLengthMismatch", ...
    "attackMask and logNoLLM must have equal lengths.");

physicalRecoveryDb = logAfter.sinrDb(:)-logS2.sinrDb(:);
acceptedMask = attackMask & logical(logAfter.commandAccepted(:));
selectedFrame = chooseFrame(logAfter,physicalRecoveryDb, ...
    acceptedMask,selectedFrame,selectionMode);

twin = createDigitalTwin(cfg);
referenceBeam = uint16(logS1.beam(selectedFrame));
if isfield(logS2,"oruWeights") && ...
        size(logS2.oruWeights,2)>=selectedFrame && ...
        norm(logS2.oruWeights(:,selectedFrame),2)>0
    beforeWeights = logS2.oruWeights(:,selectedFrame);
else
    beforeWeights = twin.beamWeights(:,double(referenceBeam));
end
beforeWeights = beforeWeights/norm(beforeWeights,2);
afterWeights = logAfter.oruWeights(:,selectedFrame);
afterWeights = afterWeights/norm(afterWeights,2);

weightCorrelation = abs(beforeWeights'*afterWeights)^2;
weightDistance = norm(beforeWeights-afterWeights,2);

[~,ueAngleDeg] = rangeangle( ...
    cfg.position.ue,cfg.position.oru);
[~,authorizedAngleDeg] = rangeangle( ...
    cfg.position.ris,cfg.position.oru);
[~,maliciousAnglesDeg] = rangeangle( ...
    cfg.untrustedRIS.positions,cfg.position.oru);

directionAnglesDeg = [ueAngleDeg authorizedAngleDeg maliciousAnglesDeg];
directionNames = ["UE" "Authorized RIS" compose("Malicious RIS %d", ...
    1:size(maliciousAnglesDeg,2))];
numberOfDirections = size(directionAnglesDeg,2);

[beforeDirectionGainDb,afterDirectionGainDb] = ...
    directionGains(twin,cfg,directionAnglesDeg, ...
    beforeWeights,afterWeights);
gainChangeDb = afterDirectionGainDb-beforeDirectionGainDb;
illuminationReductionDb = -gainChangeDb;
remainingPowerPercent = 100*10.^(gainChangeDb/10);

directionTable = table(directionNames.', ...
    directionAnglesDeg(1,:).',directionAnglesDeg(2,:).', ...
    beforeDirectionGainDb,afterDirectionGainDb,gainChangeDb, ...
    illuminationReductionDb,remainingPowerPercent, ...
    'VariableNames',{ ...
    'Direction','AzimuthDeg','ElevationDeg','BeforeGainDb', ...
    'AfterGainDb','AfterMinusBeforeDb','IlluminationReductionDb', ...
    'RemainingPowerPercent'});

oruPosition = cfg.position.oru(:);
uePosition = cfg.position.ue(:);
authorizedPosition = cfg.position.ris(:);
maliciousPositions = cfg.untrustedRIS.positions;
locationNames = ["O-RU" "UE" "Authorized RIS" compose( ...
    "Malicious RIS %d",1:size(maliciousPositions,2))];
locationTypes = ["O-RU" "UE" "Authorized RIS" repmat( ...
    "Malicious RIS",1,size(maliciousPositions,2))];
locationPositions = [oruPosition uePosition authorizedPosition ...
    maliciousPositions];
locationDistancesM = vecnorm(locationPositions-oruPosition,2,1);
locationTable = table(locationNames.',locationTypes.', ...
    locationPositions(1,:).',locationPositions(2,:).', ...
    locationPositions(3,:).',locationDistancesM.', ...
    'VariableNames',{'Location','Type','XMeter','YMeter','ZMeter', ...
    'DistanceFromORUMeter'});

azimuthDeg = -180:0.5:180;
displayElevationDeg = authorizedAngleDeg(2);
[beforeCutPower,afterCutPower] = evaluateAzimuthCut( ...
    twin,cfg,azimuthDeg,displayElevationDeg,beforeWeights,afterWeights);

% Use the BEFORE-pattern maximum as the common reference. Do not normalize
% the after pattern independently because that can hide global attenuation.
commonReferencePower = max(beforeCutPower);
commonReferencePower = max(commonReferencePower,realmin("double"));
floorDb = -40;
beforeCutDb = 10*log10(max( ...
    beforeCutPower/commonReferencePower,realmin("double")));
afterCutDb = 10*log10(max( ...
    afterCutPower/commonReferencePower,realmin("double")));
beforeCutDb = max(beforeCutDb,floorDb);
afterCutDb = max(afterCutDb,floorDb);

objectDistancesM = locationDistancesM(2:end);
polarFigure = createUnifiedPolarFigure( ...
    azimuthDeg,beforeCutDb,afterCutDb,floorDb, ...
    directionNames,directionAnglesDeg,objectDistancesM, ...
    beforeDirectionGainDb,afterDirectionGainDb, ...
    illuminationReductionDb,displayElevationDeg,selectedFrame, ...
    physicalRecoveryDb(selectedFrame));

baseName = "deterministic_before_after_frame_"+string(selectedFrame);
saveFigureSet(polarFigure,outputFolder,baseName+"_single_polar_pattern");
writetable(directionTable,fullfile(outputFolder, ...
    baseName+"_direction_gains.csv"));

weightTable = table((1:numel(beforeWeights)).', ...
    real(beforeWeights),imag(beforeWeights),angle(beforeWeights)*180/pi, ...
    real(afterWeights),imag(afterWeights),angle(afterWeights)*180/pi, ...
    'VariableNames',{ ...
    'AntennaElement','BeforeReal','BeforeImaginary','BeforePhaseDeg', ...
    'AfterReal','AfterImaginary','AfterPhaseDeg'});
writetable(weightTable,fullfile(outputFolder, ...
    baseName+"_weights.csv"));
writetable(locationTable,fullfile(outputFolder, ...
    baseName+"_locations.csv"));

plotResults = struct();
plotResults.selectedFrame = selectedFrame;
plotResults.selectionMode = selectionMode;
plotResults.physicalRecoveryDb = physicalRecoveryDb(selectedFrame);
plotResults.nullReductionDb = getFrameValue( ...
    logAfter,"nullReductionDb",selectedFrame,NaN);
plotResults.referenceBeam = referenceBeam;
plotResults.beforeWeights = beforeWeights;
plotResults.afterWeights = afterWeights;
plotResults.weightCorrelation = weightCorrelation;
plotResults.weightDistance = weightDistance;
plotResults.directionTable = directionTable;
plotResults.locationTable = locationTable;
plotResults.weightTable = weightTable;
plotResults.azimuthDeg = azimuthDeg;
plotResults.displayElevationDeg = displayElevationDeg;
plotResults.beforeCutDb = beforeCutDb;
plotResults.afterCutDb = afterCutDb;
plotResults.polarFigure = polarFigure;
plotResults.outputFolder = outputFolder;

resultsToSave = plotResults;
resultsToSave.polarFigure = [];
save(fullfile(outputFolder,baseName+"_pattern_data.mat"), ...
    "resultsToSave","-v7.3");

disp(directionTable);
disp(locationTable);
fprintf("Selected deterministic frame: %d\n",selectedFrame);
fprintf("Selection mode: %s\n",selectionMode);
fprintf("Physical SINR recovery: %.4f dB\n", ...
    physicalRecoveryDb(selectedFrame));
fprintf("Beam-weight correlation: %.6f\n",weightCorrelation);
fprintf("Beam-weight distance: %.6f\n",weightDistance);
fprintf("Beam-pattern files saved in:\n%s\n",outputFolder);
end

function frame = chooseFrame(logAfter,recoveryDb, ...
        acceptedMask,requestedFrame,selectionMode)
numberOfFrames = numel(recoveryDb);
if ~isnan(requestedFrame)
    assert(requestedFrame>=1 && requestedFrame<=numberOfFrames && ...
        mod(requestedFrame,1)==0, ...
        "oranRIS:InvalidNoLLMPlotFrame", ...
        "selectedFrame must be an integer from 1 to %d.",numberOfFrames);
    frame = requestedFrame;
    return
end

acceptedFrames = find(acceptedMask & isfinite(recoveryDb));
assert(~isempty(acceptedFrames), ...
    "oranRIS:NoAcceptedNoLLMFrame", ...
    "No accepted deterministic command is available for plotting.");

switch selectionMode
    case "maximum-recovery"
        [~,index] = max(recoveryDb(acceptedFrames));
    case "deepest-null"
        assert(isfield(logAfter,"nullReductionDb"), ...
            "oranRIS:MissingNullReductionLog", ...
            "logNoLLM.nullReductionDb is required for deepest-null mode.");
        validFrames = acceptedFrames(recoveryDb(acceptedFrames)>0);
        assert(~isempty(validFrames), ...
            "oranRIS:NoPositiveRecoveryFrame", ...
            "No accepted frame has positive physical recovery.");
        [~,localIndex] = max(logAfter.nullReductionDb(validFrames));
        frame = validFrames(localIndex);
        return
    otherwise
        acceptedRecovery = recoveryDb(acceptedFrames);
        targetRecovery = median(acceptedRecovery,"omitnan");
        [~,index] = min(abs(acceptedRecovery-targetRecovery));
end
frame = acceptedFrames(index);
end

function [beforeGainDb,afterGainDb] = directionGains( ...
        twin,cfg,directions,beforeWeights,afterWeights)
numberOfDirections = size(directions,2);
beforeGainDb = zeros(numberOfDirections,1);
afterGainDb = zeros(numberOfDirections,1);
for index = 1:numberOfDirections
    steering = twin.oruSteering(cfg.fc,directions(:,index));
    steering = steering/norm(steering,2);
    beforeGainDb(index) = 10*log10(max( ...
        abs(beforeWeights'*steering)^2,realmin("double")));
    afterGainDb(index) = 10*log10(max( ...
        abs(afterWeights'*steering)^2,realmin("double")));
end
end

function [beforePower,afterPower] = evaluateAzimuthCut( ...
        twin,cfg,azimuthDeg,elevationDeg,beforeWeights,afterWeights)
beforePower = zeros(size(azimuthDeg));
afterPower = zeros(size(azimuthDeg));
for index = 1:numel(azimuthDeg)
    steering = twin.oruSteering(cfg.fc,[azimuthDeg(index);elevationDeg]);
    steering = steering/norm(steering,2);
    beforePower(index) = abs(beforeWeights'*steering)^2;
    afterPower(index) = abs(afterWeights'*steering)^2;
end
end

function [beforeMapDb,afterMapDb,differenceMapDb] = ...
        evaluatePatternMaps(twin,cfg,azimuthDeg,elevationDeg, ...
        beforeWeights,afterWeights)
beforePower = zeros(numel(elevationDeg),numel(azimuthDeg));
afterPower = zeros(size(beforePower));
for elevationIndex = 1:numel(elevationDeg)
    for azimuthIndex = 1:numel(azimuthDeg)
        steering = twin.oruSteering(cfg.fc,[ ...
            azimuthDeg(azimuthIndex);elevationDeg(elevationIndex)]);
        steering = steering/norm(steering,2);
        beforePower(elevationIndex,azimuthIndex) = ...
            abs(beforeWeights'*steering)^2;
        afterPower(elevationIndex,azimuthIndex) = ...
            abs(afterWeights'*steering)^2;
    end
end
referencePower = max(beforePower,[],"all");
referencePower = max(referencePower,realmin("double"));
beforeMapDb = 10*log10(max( ...
    beforePower/referencePower,realmin("double")));
afterMapDb = 10*log10(max( ...
    afterPower/referencePower,realmin("double")));
differenceMapDb = 10*log10(max( ...
    afterPower,realmin("double"))./max( ...
    beforePower,realmin("double")));
beforeMapDb = max(beforeMapDb,-40);
afterMapDb = max(afterMapDb,-40);
differenceMapDb = min(max(differenceMapDb,-15),15);
end

function fig = createUnifiedPolarFigure( ...
        azimuthDeg,beforeDb,afterDb,floorDb,directionNames, ...
        directionAnglesDeg,objectDistancesM,beforeDirectionGainDb, ...
        afterDirectionGainDb,illuminationReductionDb, ...
        displayElevationDeg,selectedFrame,recoveryDb)
fig = figure(Name="Unified O-RU Polar Beam Pattern", ...
    Color="white",Position=[80 60 1120 820]);
polarAxes = polaraxes(Parent=fig,Units="normalized", ...
    Position=[0.08 0.18 0.70 0.70]);
hold(polarAxes,"on");

radialOffset = -floorDb;
beforeRadius = beforeDb(:).'+radialOffset;
afterRadius = afterDb(:).'+radialOffset;
polarplot(polarAxes,deg2rad(azimuthDeg),beforeRadius, ...
    Color=[0.84 0.18 0.18],LineWidth=2.2, ...
    DisplayName="Before optimization");
polarplot(polarAxes,deg2rad(azimuthDeg),afterRadius, ...
    Color=[0.10 0.35 0.90],LineWidth=2.2, ...
    DisplayName="After deterministic optimization");

objectColors = [0.10 0.65 0.20; ...
    0.05 0.70 0.75; ...
    0.90 0.12 0.12; ...
    0.65 0.10 0.75; ...
    0.95 0.55 0.05];
objectMarkers = ['p' 's' 'd' 'd' 'd'];
maximumRadius = radialOffset+8;
for objectIndex = 1:numel(directionNames)
    colorIndex = min(objectIndex,size(objectColors,1));
    markerIndex = min(objectIndex,numel(objectMarkers));
    objectAzimuthRad = deg2rad(directionAnglesDeg(1,objectIndex));
    polarplot(polarAxes,[objectAzimuthRad objectAzimuthRad], ...
        [0 radialOffset],':',Color=objectColors(colorIndex,:), ...
        LineWidth=1.4,HandleVisibility="off");
    polarscatter(polarAxes,objectAzimuthRad,radialOffset+2.5,85, ...
        objectColors(colorIndex,:),objectMarkers(markerIndex), ...
        "filled",MarkerEdgeColor="black",HandleVisibility="off");

    if startsWith(directionNames(objectIndex),"Malicious")
        resultText = sprintf('null change %.2f dB', ...
            illuminationReductionDb(objectIndex));
    else
        resultText = sprintf('after-before %.2f dB', ...
            afterDirectionGainDb(objectIndex)- ...
            beforeDirectionGainDb(objectIndex));
    end
    labelText = sprintf([ ...
        '%s\naz %.1f deg, el %.1f deg, d %.1f m\n' ...
        'before %.2f dB, after %.2f dB\n%s'], ...
        char(directionNames(objectIndex)), ...
        directionAnglesDeg(1,objectIndex), ...
        directionAnglesDeg(2,objectIndex), ...
        objectDistancesM(objectIndex), ...
        beforeDirectionGainDb(objectIndex), ...
        afterDirectionGainDb(objectIndex),resultText);
    labelAngle = objectAzimuthRad+deg2rad(2.5*(objectIndex-1));
    text(polarAxes,labelAngle,radialOffset+4.5,labelText, ...
        FontSize=8,FontWeight="bold",Color=objectColors(colorIndex,:), ...
        HorizontalAlignment="left",VerticalAlignment="middle");
end

hold(polarAxes,"off");
polarAxes.ThetaZeroLocation = "right";
polarAxes.ThetaDir = "counterclockwise";
rlim(polarAxes,[0 maximumRadius]);
rticks(polarAxes,0:10:radialOffset);
rticklabels(polarAxes,string((0:10:radialOffset)+floorDb));
grid(polarAxes,"on");
polarAxes.Toolbar.Visible = "off";
title(polarAxes,sprintf( ...
    'Single O-RU polar pattern at authorized-RIS elevation %.2f deg', ...
    displayElevationDeg),FontWeight="bold");
legend(polarAxes,Location="southoutside");

summaryText = sprintf([ ...
    'Frame %d | physical SINR recovery %.3f dB\n' ...
    'Positive null change means reduced malicious-RIS illumination.\n' ...
    'Near-overlapping curves indicate that the optimizer changed the beam only slightly.'], ...
    selectedFrame,recoveryDb);
annotation(fig,"textbox",[0.79 0.30 0.20 0.36], ...
    String=summaryText,EdgeColor=[0.35 0.35 0.35], ...
    BackgroundColor="white",FontSize=10,FitBoxToText="off");
end

function fig = createMapFigure( ...
        azimuthDeg,elevationDeg,beforeDb,afterDb,differenceDb, ...
        directionNames,directionAnglesDeg,selectedFrame,recoveryDb)
fig = figure(Name="Deterministic O-RU 2-D Beam Maps", ...
    Color="white",Position=[70 70 1550 600]);
layout = tiledlayout(fig,1,3,TileSpacing="compact",Padding="compact");
title(layout,sprintf( ...
    "O-RU azimuth-elevation pattern, frame %d, recovery %.3f dB", ...
    selectedFrame,recoveryDb),FontSize=15,FontWeight="bold");

titles = ["Before: S2 replay" "After: deterministic" ...
    "After minus before"];
maps = {beforeDb,afterDb,differenceDb};
for mapIndex = 1:3
    axesHandle = nexttile(layout);
    imagesc(axesHandle,azimuthDeg,elevationDeg,maps{mapIndex});
    axis(axesHandle,"xy");
    hold(axesHandle,"on");
    markerColors = [0.10 0.75 0.25;0.90 0.10 0.10;0.65 0.10 0.75];
    for directionIndex = 1:size(directionAnglesDeg,2)
        colorIndex = min(directionIndex,size(markerColors,1));
        plot(axesHandle,directionAnglesDeg(1,directionIndex), ...
            directionAnglesDeg(2,directionIndex),"o", ...
            MarkerSize=9,LineWidth=1.8, ...
            MarkerEdgeColor="white", ...
            MarkerFaceColor=markerColors(colorIndex,:));
        text(axesHandle,directionAnglesDeg(1,directionIndex)+2, ...
            directionAnglesDeg(2,directionIndex), ...
            directionNames(directionIndex),Color="white", ...
            FontWeight="bold",FontSize=8);
    end
    hold(axesHandle,"off");
    xlabel(axesHandle,"Azimuth (deg)");
    ylabel(axesHandle,"Elevation (deg)");
    title(axesHandle,titles(mapIndex));
    grid(axesHandle,"on");
    if mapIndex<3
        clim(axesHandle,[-40 0]);
        colormap(axesHandle,"turbo");
        colorBarHandle = colorbar(axesHandle);
        colorBarHandle.Label.String = ...
            "Gain relative to before-pattern peak (dB)";
    else
        clim(axesHandle,[-15 15]);
        colormap(axesHandle,redBlueMap(256));
        colorBarHandle = colorbar(axesHandle);
        colorBarHandle.Label.String = "Gain change (dB)";
    end
    axesHandle.Toolbar.Visible = "off";
end
end

function fig = createDirectionBarFigure( ...
        directionNames,beforeGainDb,afterGainDb,reductionDb,selectedFrame)
fig = figure(Name="Exact UE and RIS Direction Gains", ...
    Color="white",Position=[100 100 1100 600]);
axesHandle = axes(fig);
barValues = [beforeGainDb afterGainDb];
bars = bar(axesHandle,categorical(directionNames, ...
    directionNames,Ordinal=true),barValues,"grouped");
bars(1).FaceColor = [0.84 0.18 0.18];
bars(2).FaceColor = [0.15 0.35 0.85];
grid(axesHandle,"on");
ylabel(axesHandle,"Exact 3-D normalized array gain (dB)");
title(axesHandle,sprintf( ...
    "Gain at exact UE and RIS directions, frame %d",selectedFrame));
legend(axesHandle,["Before: S2 replay" "After: deterministic"], ...
    Location="best");
xtickangle(axesHandle,12);
for index = 1:numel(directionNames)
    text(axesHandle,index, ...
        max(beforeGainDb(index),afterGainDb(index))+0.5, ...
        sprintf("reduction %.2f dB",reductionDb(index)), ...
        HorizontalAlignment="center",FontWeight="bold",FontSize=9);
end
axesHandle.Toolbar.Visible = "off";
end

function fig = createDeploymentFigure( ...
        twin,cfg,beforeWeights,afterWeights,oruPosition,uePosition, ...
        authorizedPosition,maliciousPositions,directionTable, ...
        selectedFrame,recoveryDb)
% The footprint is an azimuth cut evaluated at the authorized-RIS
% elevation. Exact
% gains at each object's own azimuth and elevation are shown in callouts.
[~,authorizedAnglesDeg] = rangeangle( ...
    authorizedPosition,oruPosition);
footprintElevationDeg = authorizedAnglesDeg(2);
azimuthDeg = -180:1:180;
[beforePower,afterPower] = evaluateAzimuthCut( ...
    twin,cfg,azimuthDeg,footprintElevationDeg,beforeWeights,afterWeights);
commonReference = max(max(beforePower),realmin("double"));
beforeRelative = min(max(beforePower/commonReference,0),1);
afterRelative = min(max(afterPower/commonReference,0),1);

allPositions = [oruPosition uePosition authorizedPosition maliciousPositions];
maximumRange = max(vecnorm(allPositions(1:2,:)-oruPosition(1:2),2,1));
beamRadius = 0.78*maximumRange;
thetaRad = deg2rad(azimuthDeg);

fig = figure(Name="O-RU Deployment and Beam Illumination", ...
    Color="white",Position=[80 80 1500 680]);
layout = tiledlayout(fig,1,2,TileSpacing="compact",Padding="compact");
deploymentTitle = sprintf( ...
    'Physical deployment and O-RU beam footprint, frame %d, SINR recovery %.3f dB', ...
    selectedFrame,recoveryDb);
title(layout,deploymentTitle, ...
    FontSize=15,FontWeight="bold");

profiles = {beforeRelative,afterRelative};
panelTitles = ["Before: attacked replay command" ...
    "After: deterministic defense"];
for panelIndex = 1:2
    axesHandle = nexttile(layout);
    hold(axesHandle,"on");
    profile = profiles{panelIndex};
    beamX = oruPosition(1)+beamRadius*profile.*cos(thetaRad);
    beamY = oruPosition(2)+beamRadius*profile.*sin(thetaRad);
    patch(axesHandle,[oruPosition(1) beamX oruPosition(1)], ...
        [oruPosition(2) beamY oruPosition(2)], ...
        [0.35 0.65 0.95],FaceAlpha=0.28,EdgeColor=[0.05 0.30 0.75], ...
        LineWidth=1.4,DisplayName="O-RU beam footprint");

    plot(axesHandle,oruPosition(1),oruPosition(2),"^", ...
        MarkerSize=12,MarkerFaceColor=[0.10 0.25 0.75], ...
        MarkerEdgeColor="black",DisplayName="O-RU");
    plot(axesHandle,uePosition(1),uePosition(2),"p", ...
        MarkerSize=14,MarkerFaceColor=[0.10 0.70 0.25], ...
        MarkerEdgeColor="black",DisplayName="UE");
    plot(axesHandle,authorizedPosition(1),authorizedPosition(2),"s", ...
        MarkerSize=11,MarkerFaceColor=[0.10 0.75 0.75], ...
        MarkerEdgeColor="black",DisplayName="Authorized RIS");
    plot(axesHandle,maliciousPositions(1,:),maliciousPositions(2,:),"d", ...
        MarkerSize=11,MarkerFaceColor=[0.90 0.15 0.15], ...
        MarkerEdgeColor="black",DisplayName="Malicious RIS");

    targetPositions = [uePosition authorizedPosition maliciousPositions];
    for targetIndex = 1:size(targetPositions,2)
        if panelIndex==1
            exactGainDb = directionTable.BeforeGainDb(targetIndex);
        else
            exactGainDb = directionTable.AfterGainDb(targetIndex);
        end
        plot(axesHandle,[oruPosition(1) targetPositions(1,targetIndex)], ...
            [oruPosition(2) targetPositions(2,targetIndex)],":", ...
            Color=[0.35 0.35 0.35],HandleVisibility="off");
        label = string(sprintf("%s\n%.2f dB", ...
            directionTable.Direction(targetIndex),exactGainDb));
        if startsWith(directionTable.Direction(targetIndex),"Malicious")
            reduction = directionTable.IlluminationReductionDb(targetIndex);
            if reduction>=0
                label = label+string(sprintf( ...
                    "\nreduced %.2f dB",reduction));
            else
                label = label+string(sprintf( ...
                    "\nincreased %.2f dB",-reduction));
            end
        end
        text(axesHandle,targetPositions(1,targetIndex)+0.7, ...
            targetPositions(2,targetIndex)+0.7,label, ...
            FontSize=8,FontWeight="bold",BackgroundColor="white", ...
            Margin=2,Clipping="on");
    end

    axis(axesHandle,"equal");
    grid(axesHandle,"on");
    xlabel(axesHandle,"East-west coordinate, x (m)");
    ylabel(axesHandle,"North-south coordinate, y (m)");
    title(axesHandle,panelTitles(panelIndex));
    legend(axesHandle,Location="southoutside",NumColumns=3);
    axesHandle.Toolbar.Visible = "off";
    padding = max(3,0.08*maximumRange);
    xlim(axesHandle,[min(allPositions(1,:))-padding ...
        max(allPositions(1,:))+padding]);
    ylim(axesHandle,[min(allPositions(2,:))-padding ...
        max(allPositions(2,:))+padding]);
    hold(axesHandle,"off");
end

footprintNote = sprintf( ...
    ['Beam footprint is the azimuth cut at the authorized-RIS ' ...
    'elevation %.2f deg; ' ...
    'callouts are exact 3-D directional gains.'],footprintElevationDeg);
annotation(fig,"textbox",[0.25 0.005 0.5 0.035], ...
    String=footprintNote, ...
    EdgeColor="none",HorizontalAlignment="center",FontSize=9);
end

function map = redBlueMap(numberOfColors)
half = floor(numberOfColors/2);
blueToWhite = [linspace(0,1,half).' linspace(0,1,half).' ...
    ones(half,1)];
whiteToRedCount = numberOfColors-half;
whiteToRed = [ones(whiteToRedCount,1) ...
    linspace(1,0,whiteToRedCount).' ...
    linspace(1,0,whiteToRedCount).'];
map = [blueToWhite;whiteToRed];
end

function saveFigureSet(fig,outputFolder,baseName)
exportgraphics(fig,fullfile(outputFolder,baseName+".png"), ...
    Resolution=300);
exportgraphics(fig,fullfile(outputFolder,baseName+".pdf"), ...
    ContentType="vector");
savefig(fig,fullfile(outputFolder,baseName+".fig"));
end

function value = getFrameValue(logStruct,fieldName,frame,defaultValue)
if isfield(logStruct,fieldName)
    values = logStruct.(fieldName);
    value = values(frame);
else
    value = defaultValue;
end
end
