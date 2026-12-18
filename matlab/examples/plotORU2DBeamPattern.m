function results = plotORU2DBeamPattern( ...
    oruWeights,twin,cfg,ueAngle,trustedRISAngle, ...
    maliciousAngles,outputFolder)
%PLOTORU2DBEAMPATTERN Plot an O-RU azimuth beam-pattern cut.
%
% Inputs
%   oruWeights
%       N_O-by-1 complex O-RU beamforming vector.
%
%   twin
%       Digital-twin structure returned by createDigitalTwin.
%
%   cfg
%       Project configuration returned by defaultConfig.
%
%   ueAngle
%       [azimuth; elevation] direction toward the UE, in degrees.
%
%   trustedRISAngle
%       [azimuth; elevation] direction toward the authorized RIS.
%
%   maliciousAngles
%       2-by-M matrix containing malicious-RIS directions:
%
%           [azimuth_1 ... azimuth_M
%            elevation_1 ... elevation_M]
%
%   outputFolder
%       Folder for PNG, PDF, FIG, and CSV output files.

arguments
    oruWeights (:,1) {mustBeNumeric,mustBeFinite}
    twin (1,1) struct
    cfg (1,1) struct
    ueAngle (2,1) double
    trustedRISAngle (2,1) double
    maliciousAngles (2,:) double = zeros(2,0)
    outputFolder (1,1) string = fullfile( ...
        pwd,"results","oru_2d_beam_pattern")
end

%% Validate and normalize the O-RU weights

numORUElements = cfg.oru.numElements;

oruWeights = complex(double(oruWeights(:)));

if numel(oruWeights) ~= numORUElements
    error( ...
        "oranRIS:InvalidORUWeightCount", ...
        "oruWeights must contain exactly %d weights.", ...
        numORUElements);
end

weightNorm = norm(oruWeights,2);

if weightNorm <= eps || ~isfinite(weightNorm)
    error( ...
        "oranRIS:InvalidORUWeights", ...
        "oruWeights must have a finite, nonzero norm.");
end

oruWeights = oruWeights/weightNorm;

%% Create the output folder

outputFolder = replace(strtrim(outputFolder),"\_","_");

if ~isfolder(outputFolder)
    [folderCreated,message] = mkdir(outputFolder);

    if ~folderCreated
        error( ...
            "oranRIS:OutputFolderCreationFailed", ...
            "Could not create output folder: %s\n%s", ...
            outputFolder,message);
    end
end

%% Select the two-dimensional angular cut

% This is an azimuth cut evaluated at the UE elevation.
elevationCutDeg = ueAngle(2);

azimuthDeg = linspace(-180,180,1441);
numAngles = numel(azimuthDeg);

arrayResponse = complex(zeros(numAngles,1));
powerGainLinear = zeros(numAngles,1);

for angleIndex = 1:numAngles

    evaluationAngle = [ ...
        azimuthDeg(angleIndex); ...
        elevationCutDeg];

    steeringVector = twin.oruSteering( ...
        cfg.fc,evaluationAngle);

    % Complex far-field array response:
    %
    %     A(phi) = w^H a_O(phi,thetaCut)
    arrayResponse(angleIndex) = ...
        oruWeights' * steeringVector;

    % Power pattern:
    %
    %     G(phi) = |w^H a_O(phi,thetaCut)|^2
    powerGainLinear(angleIndex) = ...
        abs(arrayResponse(angleIndex))^2;
end

%% Normalize the beam pattern

maximumGainLinear = max(powerGainLinear);

if maximumGainLinear <= realmin("double")
    error( ...
        "oranRIS:ZeroBeamPattern", ...
        "The calculated beam pattern has zero gain.");
end

normalizedGainLinear = ...
    powerGainLinear/maximumGainLinear;

normalizedGainDb = 10*log10( ...
    max(normalizedGainLinear,10^(-80/10)));

% Limit the displayed dynamic range.
displayFloorDb = -60;
displayGainDb = max(normalizedGainDb,displayFloorDb);

%% Find main-lobe direction

[~,mainLobeIndex] = max(powerGainLinear);

mainLobeAzimuthDeg = ...
    azimuthDeg(mainLobeIndex);

%% Evaluate important directions using the full 3-D angles

ueGainDb = calculateNormalizedDirectionGain( ...
    oruWeights,twin,cfg,ueAngle,maximumGainLinear);

trustedRISGainDb = calculateNormalizedDirectionGain( ...
    oruWeights,twin,cfg,trustedRISAngle,maximumGainLinear);

numMaliciousRISs = size(maliciousAngles,2);
maliciousRISGainDb = zeros(numMaliciousRISs,1);

for maliciousIndex = 1:numMaliciousRISs
    maliciousRISGainDb(maliciousIndex) = ...
        calculateNormalizedDirectionGain( ...
            oruWeights,twin,cfg, ...
            maliciousAngles(:,maliciousIndex), ...
            maximumGainLinear);
end

%% Cartesian beam-pattern figure

patternFigure = figure( ...
    Name="O-RU Two-Dimensional Beam Pattern", ...
    Color="white", ...
    Position=[100 100 1350 720]);

axesHandle = axes(patternFigure);

plot( ...
    axesHandle, ...
    azimuthDeg, ...
    displayGainDb, ...
    Color=[0.05 0.25 0.75], ...
    LineWidth=2.2);

hold(axesHandle,"on")

xline( ...
    axesHandle,ueAngle(1), ...
    Color=[0.10 0.60 0.20], ...
    LineWidth=1.8, ...
    LineStyle="--", ...
    Label="UE");

xline( ...
    axesHandle,trustedRISAngle(1), ...
    Color=[0.10 0.45 0.85], ...
    LineWidth=1.8, ...
    LineStyle="-.", ...
    Label="Authorized RIS");

maliciousColor = [0.85 0.15 0.15];

for maliciousIndex = 1:numMaliciousRISs
    xline( ...
        axesHandle, ...
        maliciousAngles(1,maliciousIndex), ...
        Color=maliciousColor, ...
        LineWidth=1.7, ...
        LineStyle=":", ...
        Label=sprintf( ...
            "Malicious RIS %d",maliciousIndex));
end

yline( ...
    axesHandle, ...
    cfg.cdrl.maxMaliciousGainDb, ...
    Color=[0.25 0.25 0.25], ...
    LineStyle="--", ...
    LineWidth=1.2, ...
    Label="Maximum permitted malicious-RIS gain");

hold(axesHandle,"off")

grid(axesHandle,"on")
box(axesHandle,"on")

xlim(axesHandle,[-180 180])
ylim(axesHandle,[displayFloorDb 3])

xticks(axesHandle,-180:30:180)

xlabel(axesHandle,"Azimuth angle (degrees)")
ylabel(axesHandle,"Normalized array gain (dB)")

title(axesHandle,sprintf( ...
    "O-RU azimuth beam pattern at elevation %.1f degrees", ...
    elevationCutDeg), ...
    FontWeight="bold")

subtitle(axesHandle,sprintf( ...
    "Main-lobe azimuth: %.2f degrees", ...
    mainLobeAzimuthDeg))

axesHandle.FontSize = 11;
axesHandle.GridAlpha = 0.20;

% Prevent axes toolbar controls from appearing in exported figures.
try
    axesHandle.Toolbar.Visible = "off";
catch
    % Older MATLAB releases may not expose the Toolbar property.
end

%% Polar beam-pattern figure

polarFigure = figure( ...
    Name="O-RU Polar Beam Pattern", ...
    Color="white", ...
    Position=[120 120 900 780]);

polarAxes = polaraxes(polarFigure);

% Shift the dB values because polarplot requires nonnegative radius data.
polarRadius = displayGainDb-displayFloorDb;

polarplot( ...
    polarAxes, ...
    deg2rad(azimuthDeg), ...
    polarRadius, ...
    Color=[0.05 0.25 0.75], ...
    LineWidth=2.2);

polarAxes.ThetaZeroLocation = "right";
polarAxes.ThetaDir = "counterclockwise";
polarAxes.ThetaLim = [-180 180];
polarAxes.RLim = [0 -displayFloorDb];

radialTicksDb = displayFloorDb:10:0;
polarAxes.RTick = radialTicksDb-displayFloorDb;
polarAxes.RTickLabel = string(radialTicksDb) + " dB";
polarAxes.FontSize = 11;

title(polarAxes,sprintf( ...
    "O-RU polar pattern, elevation cut = %.1f degrees", ...
    elevationCutDeg), ...
    FontWeight="bold")

try
    polarAxes.Toolbar.Visible = "off";
catch
end

%% Direction-gain table

directionName = [ ...
    "UE"
    "Authorized RIS"
    "Malicious RIS " + string((1:numMaliciousRISs).')];

azimuthDirectionDeg = [ ...
    ueAngle(1)
    trustedRISAngle(1)
    maliciousAngles(1,:).'];

elevationDirectionDeg = [ ...
    ueAngle(2)
    trustedRISAngle(2)
    maliciousAngles(2,:).'];

normalizedDirectionGainDb = [ ...
    ueGainDb
    trustedRISGainDb
    maliciousRISGainDb];

directionTable = table( ...
    directionName, ...
    azimuthDirectionDeg, ...
    elevationDirectionDeg, ...
    normalizedDirectionGainDb, ...
    VariableNames=[ ...
        "Direction"
        "AzimuthDeg"
        "ElevationDeg"
        "NormalizedGainDb"]);

%% Save output files

cartesianPNG = fullfile( ...
    outputFolder,"oru_2d_beam_pattern.png");

cartesianPDF = fullfile( ...
    outputFolder,"oru_2d_beam_pattern.pdf");

cartesianFIG = fullfile( ...
    outputFolder,"oru_2d_beam_pattern.fig");

polarPNG = fullfile( ...
    outputFolder,"oru_2d_beam_pattern_polar.png");

polarFIG = fullfile( ...
    outputFolder,"oru_2d_beam_pattern_polar.fig");

directionCSV = fullfile( ...
    outputFolder,"oru_direction_gains.csv");

exportgraphics( ...
    patternFigure,cartesianPNG,Resolution=300);

exportgraphics( ...
    patternFigure,cartesianPDF,ContentType="vector");

savefig(patternFigure,cartesianFIG);

exportgraphics( ...
    polarFigure,polarPNG,Resolution=300);

savefig(polarFigure,polarFIG);

writetable(directionTable,directionCSV);

%% Return results

results = struct;

results.oruWeights = oruWeights;
results.azimuthDeg = azimuthDeg;
results.elevationCutDeg = elevationCutDeg;
results.complexArrayResponse = arrayResponse;
results.powerGainLinear = powerGainLinear;
results.normalizedGainDb = normalizedGainDb;
results.mainLobeAzimuthDeg = mainLobeAzimuthDeg;

results.ueGainDb = ueGainDb;
results.trustedRISGainDb = trustedRISGainDb;
results.maliciousRISGainDb = maliciousRISGainDb;
results.directionTable = directionTable;

results.patternFigure = patternFigure;
results.polarFigure = polarFigure;
results.outputFolder = outputFolder;

results.files = struct( ...
    cartesianPNG=cartesianPNG, ...
    cartesianPDF=cartesianPDF, ...
    cartesianFIG=cartesianFIG, ...
    polarPNG=polarPNG, ...
    polarFIG=polarFIG, ...
    directionCSV=directionCSV);

disp(directionTable)
fprintf("Beam-pattern results saved in:\n%s\n",outputFolder)

end


function gainDb = calculateNormalizedDirectionGain( ...
    weights,twin,cfg,directionAngle,normalizationGain)
%CALCULATENORMALIZEDDIRECTIONGAIN Evaluate gain at one 3-D direction.

steeringVector = twin.oruSteering( ...
    cfg.fc,directionAngle);

gainLinear = abs(weights' * steeringVector)^2;

gainDb = 10*log10(max( ...
    gainLinear/normalizationGain, ...
    10^(-80/10)));

end