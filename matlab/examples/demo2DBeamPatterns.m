function results = demo2DBeamPatterns
%DEMO2DBEAMPATTERNS Reliable O-RU / RIS 2-D and 3-D beam visualization.
%
% MATLAB R2025a + Phased Array System Toolbox.
%
% Design principles in this revision:
%    1) The O-RU pattern is computed with MATLAB's array pattern() API so
%         element response, array geometry, steering, and weights are handled
%         by the same model used by Phased Array System Toolbox.
%    2) A back-baffled O-RU panel is used. A planar O-RU with fully isotropic
%         elements otherwise has an equally strong front/back ambiguity.
%    3) Every displayed 2-D target cut is interpolated FROM the same 3-D
%         pattern matrix. Thus the 2-D and 3-D figures cannot disagree merely
%         because they were calculated by different formulas.
%    4) The main 2-D azimuth cut is taken at the UE elevation, NOT blindly at
%         elevation=0 deg. The true x-y-plane (el=0 deg) cut is still returned
%         as a diagnostic product.
%    5) Each RIS has an explicit local panel frame. phased.RectangularRIS is
%         intrinsically a local y-z panel with normal +x, so world directions
%         are transformed to the panel frame before evaluating scattering.
%    6) The RIS normal is chosen as the source/target angular bisector for
%         this demonstration, so O-RU and UE are on the illuminated side.
%
% Run:
%    clear functions; close all; rehash toolboxcache
%    results2D = demo2DBeamPatterns;
%    disp(fieldnames(results2D))
%    size(results2D.oru3DPattern)
% Key returned fields:
%    results.oru3DPattern
%    results.oruTargetCuts
%    results.oruXYPattern
%    results.oruPolarPattern
%    results.ris3DPattern
%    results.risTargetCuts
%    results.risXYPattern
%    results.risPolarPattern
%% 1. Configuration and geometry
cfg = defaultConfig;
cfg.position.oru = [0;0;12];
cfg.position.ris = [20;8;6];
cfg.position.ue   = [38;4;1.5];
cfg.position.activeUEIndex = 1;
cfg.untrustedRIS.enabled = true;
cfg.untrustedRIS.positions = [28 30 10; 30 -15 9; 9 9 7];
oruPos = force3x1(cfg.position.oru,"O-RU");
uePos   = force3x1(cfg.position.ue,"UE");
trustedRISPos = force3x1(cfg.position.ris,"Legitimate RIS");
maliciousRISPos = force3xN(cfg.untrustedRIS.positions,"Malicious RIS positions");
allRISPositions = [trustedRISPos maliciousRISPos];
risNames = ["Legitimate RIS" "Malicious RIS 1" "Malicious RIS 2" "Malicious RIS 3"];
numRIS = size(allRISPositions,2);
%% 2. Frequency
fc = resolveCarrierFrequency(cfg);
c = physconst("LightSpeed");
lambda = c/fc;
%% 3. O-RU panel
% BackBaffled=true removes the nonphysical equal-strength rear radiation of
% an unbaffled isotropic panel while avoiding an arbitrary cosine exponent.
oruElement = phased.IsotropicAntennaElement(BackBaffled=true);
oruArray = phased.URA( ...
      Size=[cfg.oru.rows cfg.oru.columns], ...
      ElementSpacing=[lambda/2 lambda/2], ...
      Element=oruElement, ...
      ArrayNormal="x");
numORUElements = getNumElements(oruArray);
assert(numORUElements == cfg.oru.numElements, ...
      "O-RU array size disagrees with cfg.oru.numElements.");
oruSteering = phased.SteeringVector( ...
      SensorArray=oruArray,PropagationSpeed=c);
%% 4. Physical O-RU directions
[~,angleORUToUE] = rangeangle(uePos,oruPos);
[~,angleORUToTrustedRIS] = rangeangle(trustedRISPos,oruPos);
numMaliciousRIS = size(maliciousRISPos,2);
angleORUToMalicious = zeros(2,numMaliciousRIS);
for k = 1:numMaliciousRIS
      [~,angleORUToMalicious(:,k)] = rangeangle(maliciousRISPos(:,k),oruPos);
end
%% 5. Conventional and defensive O-RU weights
aUE = oruSteering(fc,angleORUToUE);
AThreat = zeros(numORUElements,numMaliciousRIS);
for k = 1:numMaliciousRIS
      AThreat(:,k) = oruSteering(fc,angleORUToMalicious(:,k));
end
weightsConventional = aUE/norm(aUE);
% Minimum-norm linearly constrained weights: unit response at UE, zero at
% threat directions. For the Phased Array System Toolbox steering-vector
% convention, the response is a^H*w, hence C contains Hermitian rows.
C = [aUE AThreat]';
f = [1;zeros(numMaliciousRIS,1)];
reg = 1e-8;
weightsDefensiveIdeal = C' * ((C*C' + reg*eye(size(C,1)))\f);
% Hardware-compatible constant-modulus, phase-quantized weights.
weightsDefensivePhaseOnly = exp(1j*angle(weightsDefensiveIdeal))/sqrt(numORUElements);
numORUPhaseBits = cfg.oru.phaseBits;
oruPhaseStep = 2*pi/(2^numORUPhaseBits);
oruPhaseQuantized = oruPhaseStep*round(angle(weightsDefensivePhaseOnly)/oruPhaseStep);
weightsDefensive = exp(1j*oruPhaseQuantized)/sqrt(numORUElements);
%% 6. Common world az/el grid
% Keep the grid identical for all 3-D maps and derive all 2-D slices from it.
azGrid = -180:1:180;
elGrid = -90:1:90;
patternFloorDb = -45;
polarFloorDb = -40;
%% 7. O-RU 3-D power patterns using MathWorks pattern()
oruConventionalPattern = computeArrayPatternUsingToolbox( ...
      oruArray,fc,c,azGrid,elGrid,weightsConventional);
oruDefensivePattern = computeArrayPatternUsingToolbox( ...
      oruArray,fc,c,azGrid,elGrid,weightsDefensive);
% Target-aligned cuts: exact slices of the SAME 3-D matrices.
oruTargetElevationDeg = angleORUToUE(2);
oruTargetAzimuthDeg = angleORUToUE(1);
oruConventionalAzTargetDb = azimuthCutFromGrid( ...
      oruConventionalPattern,elGrid,oruTargetElevationDeg);
oruDefensiveAzTargetDb = azimuthCutFromGrid( ...
      oruDefensivePattern,elGrid,oruTargetElevationDeg);
oruConventionalElTargetDb = elevationCutFromGrid( ...
      oruConventionalPattern,azGrid,oruTargetAzimuthDeg);
oruDefensiveElTargetDb = elevationCutFromGrid( ...
      oruDefensivePattern,azGrid,oruTargetAzimuthDeg);
% True x-y plane diagnostic cut (el=0). This is intentionally NOT called
% the target cut because the UE is generally above/below the O-RU horizon.
oruConventionalXYDb = azimuthCutFromGrid(oruConventionalPattern,elGrid,0);
oruDefensiveXYDb = azimuthCutFromGrid(oruDefensivePattern,elGrid,0);
%% 8. O-RU reliable plots
oru3DFigure = figure( ...
    Name="O-RU 3D Beam Patterns - World Coordinates",Color="w");
tiledlayout(1,2,TileSpacing="compact",Padding="compact");
nexttile;
plotPattern3DWorld(azGrid,elGrid,oruConventionalPattern,patternFloorDb, ...
      "Conventional O-RU 3-D Power Pattern");
markDirection3D(angleORUToUE,"UE");
nexttile;
plotPattern3DWorld(azGrid,elGrid,oruDefensivePattern,patternFloorDb, ...
      "Defensive O-RU 3-D Power Pattern");
markDirection3D(angleORUToUE,"UE");
oruTargetCutsFigure = figure( ...
    Name="O-RU Target-Aligned 2D Cuts",Color="w");
tiledlayout(1,2,TileSpacing="compact",Padding="compact");
nexttile;
plot(azGrid,oruConventionalAzTargetDb,LineWidth=1.7); hold on;
plot(azGrid,oruDefensiveAzTargetDb,LineWidth=1.7);
xline(oruTargetAzimuthDeg,"--", "UE az");
yline(patternFloorDb,":"); grid on; xlim([-180 180]); ylim([patternFloorDb 1]);
xlabel("Azimuth (deg)"); ylabel("Normalized power (dB)");
title(sprintf("Azimuth cut at UE elevation = %.2f deg",oruTargetElevationDeg));
legend("Conventional","Defensive",Location="southoutside"); hold off;
nexttile;
plot(elGrid,oruConventionalElTargetDb,LineWidth=1.7); hold on;
plot(elGrid,oruDefensiveElTargetDb,LineWidth=1.7);
xline(oruTargetElevationDeg,"--", "UE el");
yline(patternFloorDb,":"); grid on; xlim([-90 90]); ylim([patternFloorDb 1]);
xlabel("Elevation (deg)"); ylabel("Normalized power (dB)");
title(sprintf("Elevation cut at UE azimuth = %.2f deg",oruTargetAzimuthDeg));
legend("Conventional","Defensive",Location="southoutside"); hold off;
oruPolarFigure = figure( ...
    Name="O-RU Polar Cut Through UE",Color="w");
pax = polaraxes; hold(pax,"on");
polarplot(pax,deg2rad(azGrid),dbToDisplayRadius(oruConventionalAzTargetDb,polarFloorDb),LineWidth=1.7);
polarplot(pax,deg2rad(azGrid),dbToDisplayRadius(oruDefensiveAzTargetDb,polarFloorDb),LineWidth=1.7);
formatPolarPowerAxes(pax,polarFloorDb, ...
      sprintf("O-RU azimuth cut at UE elevation %.2f deg",oruTargetElevationDeg));
legend(pax,"Conventional","Defensive",Location="southoutside"); hold(pax,"off");
%% 9. RIS model and explicit panel orientations
% Use the RectangularRIS default cosine unit cell. Unlike an isotropic cell,
% it represents a front-facing surface. World angles are converted into the
% panel-local frame before the RIS is evaluated.
risSurface = phased.RectangularRIS( ...
      Size=[cfg.ris.rows cfg.ris.columns], ...
      Spacing=[lambda/2 lambda/2]);
numRISElements = getNumElements(risSurface);
assert(numRISElements == cfg.ris.numElements, ...
      "RIS size disagrees with cfg.ris.numElements.");
numRISPhaseBits = cfg.ris.phaseBits;
risPhaseStep = 2*pi/(2^numRISPhaseBits);
risWeights = cell(1,numRIS);
risPanelBasis = cell(1,numRIS);
risIncidentLocal = zeros(2,numRIS);
risTargetLocal = zeros(2,numRIS);
risAnglesFromORU = zeros(2,numRIS);
risAnglesToUE = zeros(2,numRIS);
risPatterns = cell(1,numRIS);
risAzTargetCutsDb = cell(1,numRIS);
risElTargetCutsDb = cell(1,numRIS);
risXYCutsDb = cell(1,numRIS);
for k = 1:numRIS
      risPos = allRISPositions(:,k);
      % World directions FROM RIS toward source and target.
      [~,risAnglesFromORU(:,k)] = rangeangle(oruPos,risPos);
      [~,risAnglesToUE(:,k)] = rangeangle(uePos,risPos);
      uSourceWorld = unitDirection(risPos,oruPos);
      uTargetWorld = unitDirection(risPos,uePos);
      % Local x-axis = panel normal. A bisector panel normal is a clear,
      % explicit mechanical-orientation assumption for this visualization.
      RlocalToWorld = makeBisectorPanelBasis(uSourceWorld,uTargetWorld);
      risPanelBasis{k} = RlocalToWorld;
      risIncidentLocal(:,k) = worldVectorToLocalAzEl(RlocalToWorld,uSourceWorld);
      risTargetLocal(:,k) = worldVectorToLocalAzEl(RlocalToWorld,uTargetWorld);
      targetCellResponse = risSurface(fc,risIncidentLocal(:,k),risTargetLocal(:,k));
      continuousPhase = -angle(targetCellResponse(:));
      quantizedPhase = risPhaseStep*round(continuousPhase/risPhaseStep);
      risWeights{k} = exp(1j*quantizedPhase);
      % Evaluate RIS scattering over WORLD az/el directions after transforming
      % each direction into the RIS local panel coordinates.
      risPatterns{k} = computeRISWorldPatternDb( ...
            risSurface,fc,risIncidentLocal(:,k),RlocalToWorld, ...
            azGrid,elGrid,risWeights{k});
      risAzTargetCutsDb{k} = azimuthCutFromGrid( ...
            risPatterns{k},elGrid,risAnglesToUE(2,k));
      risElTargetCutsDb{k} = elevationCutFromGrid( ...
            risPatterns{k},azGrid,risAnglesToUE(1,k));
      risXYCutsDb{k} = azimuthCutFromGrid(risPatterns{k},elGrid,0);
end
%% 10. RIS world-coordinate 3-D plots
ris3DFigure = figure( ...
    Name="RIS 3D Scattering Patterns - World Coordinates",Color="w");
tiledlayout(2,2,TileSpacing="compact",Padding="compact");
for k = 1:numRIS
      nexttile;
      plotPattern3DWorld(azGrid,elGrid,risPatterns{k},patternFloorDb, ...
            risNames(k)+" - 3-D Scattering");
      markDirection3D(risAnglesToUE(:,k),"UE");
end
%% 11. RIS target-aligned 2-D cuts
risTargetCutsFigure = figure( ...
    Name="RIS Target-Aligned 2D Cuts",Color="w");
tiledlayout(2,2,TileSpacing="compact",Padding="compact");
for k = 1:numRIS
      nexttile;
      plot(azGrid,risAzTargetCutsDb{k},LineWidth=1.7); hold on;
      xline(risAnglesToUE(1,k),"--","UE az");
      yline(patternFloorDb,":");
      grid on; xlim([-180 180]); ylim([patternFloorDb 1]);
      xlabel("World azimuth (deg)"); ylabel("Normalized power (dB)");
      title(sprintf("%s: cut at UE el %.2f deg",risNames(k),risAnglesToUE(2,k)));
      hold off;
end
%% 12. Quantitative O-RU gains at true 3-D directions
directions = [angleORUToUE angleORUToTrustedRIS angleORUToMalicious];
entity = ["UE";"Legitimate RIS";compose( ...
    "Malicious RIS %d",(1:numMaliciousRIS).')];
numDirections = size(directions,2);
conventionalGainDb = zeros(numDirections,1);
defensiveGainDb = zeros(numDirections,1);
for k = 1:numDirections
      conventionalGainDb(k) = samplePatternDb( ...
            oruConventionalPattern,azGrid,elGrid,directions(:,k));
      defensiveGainDb(k) = samplePatternDb( ...
            oruDefensivePattern,azGrid,elGrid,directions(:,k));
end
suppressionDb = conventionalGainDb-defensiveGainDb;
gainTable = table(entity,conventionalGainDb,defensiveGainDb,suppressionDb, ...
      'VariableNames',{'Entity','ConventionalGainDb', ...
      'DefensiveGainDb','SuppressionDb'});
%% 13. Results - preserve previous names and add reliability metadata
results = struct;
results.fc = fc;
results.lambda = lambda;
results.oruArray = oruArray;
results.risSurface = risSurface;
results.cfg = cfg;
results.propagationSpeed = c;
results.weightsConventional = weightsConventional;
results.weightsDefensiveIdeal = weightsDefensiveIdeal;
results.weightsDefensivePhaseOnly = weightsDefensivePhaseOnly;
results.weightsDefensive = weightsDefensive;
results.oruPhaseQuantized = oruPhaseQuantized;
results.risWeights = risWeights;
results.risNames = risNames;
results.angleORUToUE = angleORUToUE;
results.angleORUToTrustedRIS = angleORUToTrustedRIS;
results.angleORUToMalicious = angleORUToMalicious;
results.risAnglesFromORU = risAnglesFromORU;
results.risAnglesToUE = risAnglesToUE;
results.risIncidentLocal = risIncidentLocal;
results.risTargetLocal = risTargetLocal;
results.risPanelBasis = risPanelBasis;
results.azGrid = azGrid;
results.elGrid = elGrid;
results.oruAz = azGrid;
results.oruEl = elGrid;
results.oruConventionalPattern = oruConventionalPattern;
results.oruDefensivePattern = oruDefensivePattern;
results.oru3DPattern = struct( ...
      "azimuthDeg",azGrid,"elevationDeg",elGrid, ...
      "conventionalDb",oruConventionalPattern, ...
      "defensiveDb",oruDefensivePattern,"floorDb",patternFloorDb, ...
      "coordinateFrame","world","quantity","normalized power dB");
results.oruTargetCuts = struct( ...
      "targetAzimuthDeg",oruTargetAzimuthDeg, ...
      "targetElevationDeg",oruTargetElevationDeg, ...
      "azimuthDeg",azGrid(:), ...
      "azConventionalDb",oruConventionalAzTargetDb(:), ...
      "azDefensiveDb",oruDefensiveAzTargetDb(:), ...
      "elevationDeg",elGrid(:), ...
      "elConventionalDb",oruConventionalElTargetDb(:), ...
      "elDefensiveDb",oruDefensiveElTargetDb(:));
% Backward-compatible field. Explicitly records that this is el=0 only.
results.oruXYPattern = struct( ...
      "azimuthDeg",azGrid(:),"elevationDeg",0, ...
      "conventionalDb",oruConventionalXYDb(:), ...
      "defensiveDb",oruDefensiveXYDb(:), ...
      "note","True x-y-plane cut; it need not contain the UE beam axis.");
% Polar now uses the physically meaningful target-elevation cut.
results.oruPolarPattern = struct( ...
      "azimuthDeg",azGrid(:), ...
      "cutElevationDeg",oruTargetElevationDeg, ...
      "conventionalDb",oruConventionalAzTargetDb(:), ...
      "defensiveDb",oruDefensiveAzTargetDb(:), ...
      "floorDb",polarFloorDb);
results.risPatterns = risPatterns;
results.risAzCutsDb = risAzTargetCutsDb; % now target-elevation cuts
results.ris3DPattern = struct( ...
      "azimuthDeg",azGrid,"elevationDeg",elGrid, ...
      "patternDb",{risPatterns},"floorDb",patternFloorDb, ...
      "coordinateFrame","world","quantity","normalized scattered power dB");
results.risTargetCuts = struct( ...
      "azimuthDb",{risAzTargetCutsDb}, ...
      "elevationDb",{risElTargetCutsDb}, ...
      "targetWorldAzEl",risAnglesToUE);
results.risXYPattern = struct( ...
      "azimuthDeg",azGrid(:),"elevationDeg",0, ...
      "patternDb",{risXYCutsDb}, ...
      "note","True world x-y-plane cuts; they need not contain the UE direction.");
results.risPolarPattern = struct( ...
      "azimuthDeg",azGrid(:),"patternDb",{risAzTargetCutsDb}, ...
      "cutElevationDeg",risAnglesToUE(2,:),"floorDb",polarFloorDb);
results.numORUPhaseBits = numORUPhaseBits;
results.numRISPhaseBits = numRISPhaseBits;
results.polarFloorDb = polarFloorDb;
results.gainTable = gainTable;
results.figures = struct( ...
    "oru3D",oru3DFigure, ...
    "oruTargetCuts",oruTargetCutsFigure, ...
    "oruPolar",oruPolarFigure, ...
    "ris3D",ris3DFigure, ...
    "risTargetCuts",risTargetCutsFigure);
results.visualizationAssumptions = struct( ...
      "oruBackBaffled",true, ...
      "oruArrayNormal","+x", ...
      "risLocalSurface","y-z plane, normal +x", ...
      "risWorldOrientation","source/target bisector normal", ...
      "targetCutsDerivedFrom3DGrid",true);
%% 14. Console diagnostics
fprintf("\n============================================================\n");
fprintf("         RELIABLE O-RU / RIS BEAM-PATTERN DIAGNOSTICS\n");
fprintf("============================================================\n");
fprintf("Carrier                   : %.3f GHz\n",fc/1e9);
fprintf("O-RU                         : %d x %d, back-baffled, normal +x\n",cfg.oru.rows,cfg.oru.columns);
fprintf("UE world az/el          : %+7.2f / %+7.2f deg\n",angleORUToUE(1),angleORUToUE(2));
fprintf("Main 2-D azimuth cut : elevation = %+7.2f deg (UE elevation)\n",oruTargetElevationDeg);
fprintf("Diagnostic x-y cut    : elevation = 0 deg\n");
fprintf("RIS orientation         : explicit local frame, bisector normal\n");
fprintf("2-D source                : interpolated from the displayed 3-D matrices\n\n");
disp(gainTable);
fprintf("============================================================\n\n");
end
%% ------------------------------------------------------------------------
function patDb = computeArrayPatternUsingToolbox(array,fc,c,az,el,w)
[pat,azOut,elOut] = pattern(array,fc,az,el, ...
      PropagationSpeed=c,CoordinateSystem="rectangular", ...
      Type="powerdb",Normalize=true,Weights=w);
patDb = standardizePatternGrid(pat,azOut,elOut,az,el,"O-RU");
patDb(~isfinite(patDb)) = -300;
% Re-normalize numerically to exactly 0 dB peak after orientation handling.
patDb = patDb-max(patDb(:));
end
%% ------------------------------------------------------------------------
function patDb = computeRISWorldPatternDb(ris,fc,angInLocal,RlocalToWorld,az,el,w)
numEl = numel(el); numAz = numel(az);
fieldMag = zeros(numEl,numAz);
chunkEl = 5;
for i0 = 1:chunkEl:numEl
      ii = i0:min(i0+chunkEl-1,numEl);
      [AZ,EL] = meshgrid(az,el(ii));
      uWorld = [cosd(EL(:)').*cosd(AZ(:)'); ...
                     cosd(EL(:)').*sind(AZ(:)'); ...
                     sind(EL(:)')];
      uLocal = RlocalToWorld.'*uWorld;
      azLocal = atan2d(uLocal(2,:),uLocal(1,:));
      elLocal = atan2d(uLocal(3,:),hypot(uLocal(1,:),uLocal(2,:)));
      % phased.RectangularRIS requires ANGIN and ANGOUT to have the same
      % number of columns.   The physical incident direction is fixed for
      % this RIS, so repeat that same 2x1 angle for every outgoing sample.
      angOutLocal = [azLocal;elLocal];
      angInGrid = repmat(angInLocal(:),1,size(angOutLocal,2));
      resp = ris(fc,angInGrid,angOutLocal);
      % Each response column corresponds to one outgoing direction. Apply
      % the element reflection coefficients and coherently sum over RIS
      % elements.   Keep this defensive shape check because toolbox releases
      % can otherwise turn a dimension mismatch into an implicit expansion.
      if size(resp,1) ~= numel(w) && size(resp,2) == numel(w)
            resp = resp.';
      end
      if size(resp,1) ~= numel(w)
            error("oranRIS:RISResponseSize", ...
                  "RectangularRIS returned %dx%d response for %d RIS weights.", ...
                  size(resp,1),size(resp,2),numel(w));
      end
      f = sum(resp.*w(:),1);
      fieldMag(ii,:) = reshape(abs(f),numel(ii),numAz);
end
peak = max(fieldMag(:));
if ~(isfinite(peak) && peak>0)
      error("oranRIS:InvalidRISPattern","RIS pattern has no finite positive response.");
end
fieldMag = fieldMag/peak;
patDb = 20*log10(max(fieldMag,1e-15));
end
%% ------------------------------------------------------------------------
function out = standardizePatternGrid(pat,azOut,elOut,azReq,elReq,label)
pat = double(pat);
azOut = double(azOut(:)); elOut = double(elOut(:));
if numel(azOut)~=numel(azReq) || numel(elOut)~=numel(elReq)
      error("oranRIS:PatternGridMismatch","%s returned unexpected angular grids.",label);
end
if isequal(size(pat),[numel(elReq),numel(azReq)])
      out = pat;
elseif isequal(size(pat),[numel(azReq),numel(elReq)])
      out = pat.';
else
      error("oranRIS:PatternSizeMismatch", ...
            "%s pattern size is %s; expected %dx%d or transpose.", ...
            label,mat2str(size(pat)),numel(elReq),numel(azReq));
end
% Guard against a future API returning reversed coordinate order.
if max(abs(sort(azOut)-sort(double(azReq(:)))))>1e-9 || ...
     max(abs(sort(elOut)-sort(double(elReq(:)))))>1e-9
      error("oranRIS:PatternCoordinateMismatch","%s returned unexpected coordinates.",label);
end
end
%% ------------------------------------------------------------------------
function cut = azimuthCutFromGrid(P,elGrid,cutEl)
cut = interp1(double(elGrid(:)),double(P),double(cutEl),'linear');
cut = cut(:);
end
%% ------------------------------------------------------------------------
function cut = elevationCutFromGrid(P,azGrid,cutAz)
cut = interp1(double(azGrid(:)),double(P.'),double(cutAz),'linear');
cut = cut(:);
end
%% ------------------------------------------------------------------------
function val = samplePatternDb(P,azGrid,elGrid,azel)
val = interp2(double(azGrid),double(elGrid),double(P), ...
      double(azel(1)),double(azel(2)),'linear');
end
%% ------------------------------------------------------------------------
function R = makeBisectorPanelBasis(uSource,uTarget)
% R maps local [x;y;z] coordinates to world coordinates.
ex = uSource(:)+uTarget(:);
if norm(ex)<1e-9
      ex = uSource(:);
end
ex = ex/norm(ex);
worldZ = [0;0;1];
ez = worldZ-ex*(ex.'*worldZ);
if norm(ez)<1e-8
      worldY = [0;1;0];
      ez = worldY-ex*(ex.'*worldY);
end
ez = ez/norm(ez);
ey = cross(ez,ex); ey = ey/norm(ey);
ez = cross(ex,ey); ez = ez/norm(ez);
R = [ex ey ez];
end
%% ------------------------------------------------------------------------
function azel = worldVectorToLocalAzEl(R,uWorld)
u = R.'*uWorld(:); u = u/norm(u);
azel = [atan2d(u(2),u(1)); atan2d(u(3),hypot(u(1),u(2)))];
end
%% ------------------------------------------------------------------------
function u = unitDirection(fromPos,toPos)
u = toPos(:)-fromPos(:);
u = u/norm(u);
end
%% ------------------------------------------------------------------------
function plotPattern3DWorld(az,el,Pdb,floorDb,ttl)
Pc = max(double(Pdb),floorDb);
r = 10.^(Pc/20); % field-magnitude radius corresponding to power dB
[AZ,EL] = meshgrid(az,el);
x = r.*cosd(EL).*cosd(AZ);
y = r.*cosd(EL).*sind(AZ);
z = r.*sind(EL);
surf(x,y,z,Pc,EdgeColor="none",FaceColor="interp");
axis equal; axis vis3d; grid on; view(42,28); clim([floorDb 0]);
cb=colorbar; cb.Label.String="Normalized power (dB)";
xlabel("World x"); ylabel("World y"); zlabel("World z");
title(ttl,FontWeight="bold"); hold on;
plot3([0 1.08],[0 0],[0 0],"k--",LineWidth=0.8);
text(1.1,0,0,"+x",FontWeight="bold");
hold off;
end
%% ------------------------------------------------------------------------
function markDirection3D(azel,labelText)
hold on;
u = [cosd(azel(2))*cosd(azel(1));cosd(azel(2))*sind(azel(1));sind(azel(2))];
plot3([0 1.08*u(1)],[0 1.08*u(2)],[0 1.08*u(3)],"k-.",LineWidth=1.1);
text(1.12*u(1),1.12*u(2),1.12*u(3),labelText,FontWeight="bold");
hold off;
end
%% ------------------------------------------------------------------------
function r = dbToDisplayRadius(db,floorDb)
% Shift dB so MATLAB polar radii are nonnegative while preserving dB scale.
db = max(double(db(:)),floorDb);
r = db-floorDb;
end
%% ------------------------------------------------------------------------
function formatPolarPowerAxes(pax,floorDb,ttl)
rlim(pax,[0 -floorDb]);
ticks = floorDb:10:0;
rticks(pax,ticks-floorDb);
rticklabels(pax,string(ticks));
pax.ThetaZeroLocation="right";
pax.ThetaDir="counterclockwise";
title(pax,ttl,FontWeight="bold");
end
%% ------------------------------------------------------------------------
function p = force3x1(p,name)
validateattributes(p,{'numeric'},{'real','finite','nonnan'});
p=double(p(:));
if numel(p)~=3, error("oranRIS:InvalidPosition","%s must contain [x;y;z].",name); end
end
%% ------------------------------------------------------------------------
function p = force3xN(p,name)
validateattributes(p,{'numeric'},{'real','finite','nonnan'});
p=double(p);
if size(p,1)~=3
      if size(p,2)==3, p=p.'; else
            error("oranRIS:InvalidPositionMatrix","%s must be 3xN or Nx3.",name);
      end
end
end
%% ------------------------------------------------------------------------
function fc = resolveCarrierFrequency(cfg)
if isfield(cfg,"carrier") && isstruct(cfg.carrier) && isfield(cfg.carrier,"frequencyHz")
      fc=cfg.carrier.frequencyHz;
elseif isfield(cfg,"fc")
      fc=cfg.fc;
elseif isfield(cfg,"frequencyHz")
      fc=cfg.frequencyHz;
else
      fc=28e9;
      warning("oranRIS:DefaultCarrier","Carrier frequency not found. Using 28 GHz.");
end
validateattributes(fc,{'numeric'},{'scalar','real','finite','positive'});
fc=double(fc);
end
