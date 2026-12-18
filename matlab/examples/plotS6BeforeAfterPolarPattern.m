function plotResults = plotS6BeforeAfterPolarPattern( ...
        resultsS6,outputFolder,selectedFrame)
%PLOTS6BEFOREAFTERPOLARPATTERN Compare S2 and S6 O-RU beam patterns.
%
% The function selects a representative accepted attack frame unless a
% frame is supplied. The polar panel uses one common normalization for the
% S2 replay and S6 patterns. The bar panel evaluates the exact 3-D steering
% direction of the authorized RIS and every malicious RIS.

arguments
    resultsS6 (1,1) struct
    outputFolder (1,1) string = ""
    selectedFrame (1,1) double = NaN
end

requiredFields = [ ...
    "configS6" "logS1" "logS2" "logS6" "attackMask"];
for fieldIndex = 1:numel(requiredFields)
    assert(isfield(resultsS6,requiredFields(fieldIndex)), ...
        "oranRIS:MissingS6PlotInput", ...
        "resultsS6.%s is required.",requiredFields(fieldIndex));
end

cfg = resultsS6.configS6;
logS1 = resultsS6.logS1;
logS2 = resultsS6.logS2;
logS6 = resultsS6.logS6;
attackMask = logical(resultsS6.attackMask(:));

if strlength(outputFolder)==0
    if isfield(resultsS6,"outputFolder")
        outputFolder = string(resultsS6.outputFolder);
    else
        outputFolder = fullfile(pwd,"results", ...
            "S6_CSI_RS_joint_optimization");
    end
end
if ~isfolder(outputFolder)
    mkdir(outputFolder);
end

numberOfFrames = numel(logS6.sinrDb);
assert(numel(attackMask)==numberOfFrames, ...
    "oranRIS:S6PlotLengthMismatch", ...
    "The attack mask and S6 log must have the same number of frames.");

physicalRecoveryDb = logS6.sinrDb(:)-logS2.sinrDb(:);
acceptedMask = attackMask & logical(logS6.commandAccepted(:));

if isnan(selectedFrame)
    acceptedFrames = find(acceptedMask & physicalRecoveryDb>0);
    assert(~isempty(acceptedFrames), ...
        "oranRIS:NoAcceptedS6Frame", ...
        "No accepted S6 frame with positive physical recovery exists.");
    acceptedRecovery = physicalRecoveryDb(acceptedFrames);
    medianRecovery = median(acceptedRecovery,"omitnan");
    [~,representativeIndex] = min(abs( ...
        acceptedRecovery-medianRecovery));
    selectedFrame = acceptedFrames(representativeIndex);
else
    assert(selectedFrame>=1 && selectedFrame<=numberOfFrames && ...
        mod(selectedFrame,1)==0, ...
        "oranRIS:InvalidS6PlotFrame", ...
        "selectedFrame must be an integer from 1 to %d.",numberOfFrames);
end

twin = createDigitalTwin(cfg);
referenceBeam = uint16(logS1.beam(selectedFrame));
beforeWeights = twin.beamWeights(:,double(referenceBeam));
beforeWeights = beforeWeights/norm(beforeWeights,2);
afterWeights = logS6.oruWeights(:,selectedFrame);
afterWeights = afterWeights/norm(afterWeights,2);

[~,authorizedRISAngleDeg] = rangeangle( ...
    cfg.position.ris,cfg.position.oru);
[~,maliciousRISAnglesDeg] = rangeangle( ...
    cfg.untrustedRIS.positions,cfg.position.oru);

% An azimuth polar plot requires one elevation cut. The average elevation
% of all RIS directions makes the cut representative of the surfaces being
% protected or suppressed. Exact 3-D gains are shown separately.
cutElevationDeg = mean([authorizedRISAngleDeg(2) ...
    maliciousRISAnglesDeg(2,:)]);
azimuthDeg = -180:0.5:180;
beforePower = zeros(size(azimuthDeg));
afterPower = zeros(size(azimuthDeg));

for angleIndex = 1:numel(azimuthDeg)
    steering = twin.oruSteering(cfg.fc, ...
        [azimuthDeg(angleIndex);cutElevationDeg]);
    steering = steering/norm(steering,2);
    beforePower(angleIndex) = abs(beforeWeights'*steering)^2;
    afterPower(angleIndex) = abs(afterWeights'*steering)^2;
end

commonMaximumPower = max([beforePower afterPower]);
commonMaximumPower = max(commonMaximumPower,realmin("double"));
beforePatternDb = 10*log10(max( ...
    beforePower/commonMaximumPower,realmin("double")));
afterPatternDb = 10*log10(max( ...
    afterPower/commonMaximumPower,realmin("double")));

floorDb = -40;
beforePatternDb = max(beforePatternDb,floorDb);
afterPatternDb = max(afterPatternDb,floorDb);
beforeRadius = beforePatternDb-floorDb;
afterRadius = afterPatternDb-floorDb;

directionAnglesDeg = [authorizedRISAngleDeg maliciousRISAnglesDeg];
directionNames = ["Authorized RIS" compose("Malicious RIS %d", ...
    1:size(maliciousRISAnglesDeg,2))];
numberOfDirections = size(directionAnglesDeg,2);
beforeDirectionGainDb = zeros(numberOfDirections,1);
afterDirectionGainDb = zeros(numberOfDirections,1);

for directionIndex = 1:numberOfDirections
    steering = twin.oruSteering( ...
        cfg.fc,directionAnglesDeg(:,directionIndex));
    steering = steering/norm(steering,2);
    beforeDirectionGainDb(directionIndex) = 10*log10(max( ...
        abs(beforeWeights'*steering)^2,realmin("double")));
    afterDirectionGainDb(directionIndex) = 10*log10(max( ...
        abs(afterWeights'*steering)^2,realmin("double")));
end

gainChangeDb = afterDirectionGainDb-beforeDirectionGainDb;
directionTable = table(directionNames.', ...
    directionAnglesDeg(1,:).',directionAnglesDeg(2,:).', ...
    beforeDirectionGainDb,afterDirectionGainDb,gainChangeDb, ...
    'VariableNames',{ ...
    'Direction','AzimuthDeg','ElevationDeg','S2GainDb', ...
    'S6GainDb','S6MinusS2GainDb'});

comparisonFigure = figure( ...
    Name="S6 O-RU Polar Pattern Before and After Optimization", ...
    Color="white",Position=[80 80 1500 720]);
layout = tiledlayout(comparisonFigure,1,2, ...
    TileSpacing="compact",Padding="compact");
title(layout,sprintf( ...
    "S6 O-RU beam pattern, frame %d, recovery %.3f dB", ...
    selectedFrame,physicalRecoveryDb(selectedFrame)), ...
    FontSize=16,FontWeight="bold");

polarAxes = polaraxes(Parent=layout);
polarAxes.Layout.Tile = 1;
hold(polarAxes,"on");
polarplot(polarAxes,deg2rad(azimuthDeg),beforeRadius, ...
    Color=[0.84 0.18 0.18],LineWidth=1.8, ...
    DisplayName="Before S6: S2 replay");
polarplot(polarAxes,deg2rad(azimuthDeg),afterRadius, ...
    Color=[0.10 0.35 0.85],LineWidth=1.8, ...
    DisplayName="After S6 optimization");

polarplot(polarAxes, ...
    deg2rad([authorizedRISAngleDeg(1) authorizedRISAngleDeg(1)]), ...
    [0 -floorDb],"--",Color=[0.10 0.60 0.25],LineWidth=1.2, ...
    DisplayName="Authorized-RIS azimuth");
for maliciousIndex = 1:size(maliciousRISAnglesDeg,2)
    polarplot(polarAxes,deg2rad([ ...
        maliciousRISAnglesDeg(1,maliciousIndex) ...
        maliciousRISAnglesDeg(1,maliciousIndex)]), ...
        [0 -floorDb],":",Color=[0.45 0.15 0.55],LineWidth=1.2, ...
        DisplayName=sprintf("Malicious RIS %d azimuth",maliciousIndex));
end
hold(polarAxes,"off");
polarAxes.ThetaZeroLocation = "right";
polarAxes.ThetaDir = "counterclockwise";
rlim(polarAxes,[0 -floorDb]);
radialTicks = 0:10:-floorDb;
rticks(polarAxes,radialTicks);
rticklabels(polarAxes,string(radialTicks+floorDb));
title(polarAxes,sprintf( ...
    "Azimuth cut at elevation %.2f deg (dB)",cutElevationDeg));
legend(polarAxes,Location="southoutside");
grid(polarAxes,"on");

barAxes = nexttile(layout,2);
barValues = [beforeDirectionGainDb afterDirectionGainDb];
barHandle = bar(barAxes,categorical(directionNames, ...
    directionNames,Ordinal=true),barValues,"grouped");
barHandle(1).FaceColor = [0.84 0.18 0.18];
barHandle(2).FaceColor = [0.10 0.35 0.85];
grid(barAxes,"on");
ylabel(barAxes,"Exact 3-D normalized array gain (dB)");
title(barAxes,"Gain at exact RIS directions");
legend(barAxes,["Before S6: S2 replay" ...
    "After S6 optimization"],Location="best");
xtickangle(barAxes,15);

for directionIndex = 1:numberOfDirections
    text(barAxes,directionIndex-0.15, ...
        beforeDirectionGainDb(directionIndex), ...
        sprintf("%.2f",beforeDirectionGainDb(directionIndex)), ...
        HorizontalAlignment="center",VerticalAlignment="bottom", ...
        FontSize=9);
    text(barAxes,directionIndex+0.15, ...
        afterDirectionGainDb(directionIndex), ...
        sprintf("%.2f",afterDirectionGainDb(directionIndex)), ...
        HorizontalAlignment="center",VerticalAlignment="bottom", ...
        FontSize=9);
end

polarAxes.Toolbar.Visible = "off";
barAxes.Toolbar.Visible = "off";

baseName = sprintf("S6_polar_before_after_frame_%d",selectedFrame);
baseName = string(baseName);
exportgraphics(comparisonFigure, ...
    fullfile(outputFolder,baseName+".png"),Resolution=300);
exportgraphics(comparisonFigure, ...
    fullfile(outputFolder,baseName+".pdf"),ContentType="vector");
savefig(comparisonFigure,fullfile(outputFolder,baseName+".fig"));
writetable(directionTable,fullfile(outputFolder, ...
    baseName+"_direction_gains.csv"));

plotResults = struct;
plotResults.selectedFrame = selectedFrame;
plotResults.physicalRecoveryDb = physicalRecoveryDb(selectedFrame);
plotResults.referenceBeam = referenceBeam;
plotResults.cutElevationDeg = cutElevationDeg;
plotResults.azimuthDeg = azimuthDeg;
plotResults.beforePatternDb = beforePatternDb;
plotResults.afterPatternDb = afterPatternDb;
plotResults.directionTable = directionTable;
plotResults.figure = comparisonFigure;
plotResults.outputFolder = outputFolder;

disp(directionTable);
fprintf("Representative S6 frame: %d\n",selectedFrame);
fprintf("Physical SINR recovery: %.4f dB\n", ...
    physicalRecoveryDb(selectedFrame));
fprintf("Polar-pattern files saved in:\n%s\n",outputFolder);
end
