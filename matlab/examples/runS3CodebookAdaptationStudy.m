function results = runS3CodebookAdaptationStudy(outputFolder,cfg)
%RUNS3CODEBOOKADAPTATIONSTUDY Evaluate location-aware codebook defense.
%
% S3 knows every malicious-RIS location but does not control its phases.
% During malicious-RIS activity, S3 evaluates all existing O-RU codebook
% beams and retains only candidates that (i) remain within the configured
% useful-power margin, (ii) improve predicted attacked-link power over the
% exact S1 replay command by a safety margin, and (iii) reduce physically
% weighted malicious illumination. It then selects the least-risk feasible
% beam. If none exists, it safely replays S1. Authorized-RIS phases are
% optimized for the selected beam. No continuous weights are synthesized.

arguments
    outputFolder (1,1) string = fullfile( ...
        pwd,"results","S3_codebook_adaptation")
    cfg (1,1) struct = struct()
end

if isempty(fieldnames(cfg))
    cfg = defaultS3Config();
end

assert(lower(string(cfg.channel.backend))=="analytic", ...
    "oranRIS:S3RequiresAnalyticBackend", ...
    "S3 currently requires the paired deterministic analytic backend.");

requiredFunctions = [ ...
    "runS2MaliciousRISNoDefenseStudy" "createDigitalTwin" ...
    "getTrueChannels" "mockMeasuredInputs" "evaluateAction"];
for k = 1:numel(requiredFunctions)
    assert(~isempty(which(requiredFunctions(k))), ...
        "oranRIS:MissingFunction", ...
        "Required function is missing: %s",requiredFunctions(k));
end

if ~isfolder(outputFolder)
    mkdir(outputFolder);
end

% Conservative safe-improvement parameters. A new beam must remain within
% 1 dB of the best predicted useful beam, exceed the replayed S1 command by
% at least 0.25 dB, and reduce weighted malicious illumination by 1 dB.
maximumAllowedUsefulLossDb = 1.0;
minimumUsefulPowerFraction = 10^(-maximumAllowedUsefulLossDb/10);
minimumPredictedImprovementDb = 0.25;
minimumMaliciousRiskReductionDb = 1.0;

% Recreate the paired S1 reference and S2 no-defense baseline.
baselineFolder = fullfile(outputFolder,"S1_S2_reference");
baselineResults = runS2MaliciousRISNoDefenseStudy(baselineFolder,cfg);
cfgS3 = baselineResults.configS2;
logS1 = baselineResults.logS1;
logS2 = baselineResults.logS2;
attackMask = baselineResults.attackMask;

fprintf("Running S3 location-aware codebook adaptation...\n");
logS3 = runCodebookDefense( ...
    cfgS3,logS1,minimumUsefulPowerFraction, ...
    minimumPredictedImprovementDb,minimumMaliciousRiskReductionDb);

assert(isequal(logS3.beam(~attackMask),logS1.beam(~attackMask)), ...
    "oranRIS:S3InactiveBeamMismatch", ...
    "S3 must replay S1 beams outside the attack interval.");
assert(isequal(logS3.phaseIndex(:,~attackMask), ...
    logS1.phaseIndex(:,~attackMask)), ...
    "oranRIS:S3InactivePhaseMismatch", ...
    "S3 must replay S1 RIS phases outside the attack interval.");

attackLossDb = logS1.sinrDb(:)-logS2.sinrDb(:);
sinrRecoveryDb = logS3.sinrDb(:)-logS2.sinrDb(:);
residualSINRLossDb = logS1.sinrDb(:)-logS3.sinrDb(:);
throughputRecoveryMbps = ...
    logS3.throughputMbps(:)-logS2.throughputMbps(:);

meanAttackLossDb = mean(attackLossDb(attackMask),"omitnan");
meanRecoveryDb = mean(sinrRecoveryDb(attackMask),"omitnan");
meanResidualLossDb = mean(residualSINRLossDb(attackMask),"omitnan");

if meanAttackLossDb>0.05
    mitigationPercent = 100*meanRecoveryDb/meanAttackLossDb;
else
    mitigationPercent = NaN;
end

summaryTable = buildSummaryTable(logS1,logS2,logS3);

defenseTable = table( ...
    sum(attackMask),meanAttackLossDb,meanRecoveryDb, ...
    meanResidualLossDb,mitigationPercent, ...
    mean(throughputRecoveryMbps(attackMask),"omitnan"), ...
    mean(logS2.bler(attackMask)-logS3.bler(attackMask),"omitnan"), ...
    100*mean(sinrRecoveryDb(attackMask)>0,"omitnan"), ...
    mean(logS3.maximumMaliciousGainDb(attackMask),"omitnan"), ...
    mean(logS3.referenceMaliciousGainDb(attackMask),"omitnan"), ...
    mean(logS3.maliciousIlluminationReductionDb(attackMask),"omitnan"), ...
    mean(logS3.weightedRiskReductionDb(attackMask),"omitnan"), ...
    mean(logS3.predictedUsefulLossDb(attackMask),"omitnan"), ...
    mean(logS3.predictedImprovementOverReplayDb(attackMask),"omitnan"), ...
    mean(logS3.feasibleBeamCount(attackMask),"omitnan"), ...
    100*mean(logS3.beam(attackMask)~=logS1.beam(attackMask)), ...
    finitePercentile(logS3.controlLatencyMs(attackMask),95), ...
    'VariableNames',{ ...
    'ActiveFrames','S2AttackMeanSINRLossDb','S3SINRRecoveryDb', ...
    'S3ResidualSINRLossDb','S3MitigationPercent', ...
    'S3ThroughputRecoveryMbps','S3BLERReduction', ...
    'FramesWithPositiveRecoveryPercent','S3MeanMaximumMaliciousGainDb', ...
    'S2MeanMaximumMaliciousGainDb', ...
    'MeanMaliciousIlluminationReductionDb', ...
    'MeanWeightedRiskReductionDb','MeanPredictedUsefulLossDb', ...
    'MeanPredictedImprovementOverReplayDb','MeanFeasibleBeamCount', ...
    'AttackFrameBeamChangePercent','P95ControlLatencyMs'});

beamTable = buildBeamTable(logS1,logS2,logS3,attackMask,cfgS3.oru.numBeams);

pairedTable = table( ...
    logS3.frame(:),attackMask,logS1.beam(:),logS2.beam(:),logS3.beam(:), ...
    logS1.sinrDb(:),logS2.sinrDb(:),logS3.sinrDb(:), ...
    attackLossDb,sinrRecoveryDb,residualSINRLossDb, ...
    logS3.maximumMaliciousGainDb(:), ...
    logS3.referenceMaliciousGainDb(:), ...
    logS3.maliciousIlluminationReductionDb(:), ...
    logS3.weightedRiskReductionDb(:), ...
    logS3.predictedUsefulLossDb(:), ...
    logS3.predictedImprovementOverReplayDb(:), ...
    logS3.feasibleBeamCount(:), ...
    'VariableNames',{ ...
    'Frame','AttackActive','S1Beam','S2Beam','S3Beam', ...
    'S1SINRDb','S2SINRDb','S3SINRDb','AttackLossDb', ...
    'S3RecoveryDb','S3ResidualLossDb','S3MaximumMaliciousGainDb', ...
    'S2MaximumMaliciousGainDb','IlluminationReductionDb', ...
    'WeightedRiskReductionDb','PredictedUsefulLossDb', ...
    'PredictedImprovementOverReplayDb','FeasibleBeamCount'});

comparisonFigure = createS3Figure( ...
    logS1,logS2,logS3,attackMask,sinrRecoveryDb, ...
    residualSINRLossDb,defenseTable);

exportgraphics(comparisonFigure, ...
    fullfile(outputFolder,"S3_codebook_adaptation.png"),Resolution=300);
exportgraphics(comparisonFigure, ...
    fullfile(outputFolder,"S3_codebook_adaptation.pdf"), ...
    ContentType="vector");
savefig(comparisonFigure, ...
    fullfile(outputFolder,"S3_codebook_adaptation.fig"));

writetable(summaryTable,fullfile(outputFolder,"S1_S2_S3_summary.csv"));
writetable(defenseTable,fullfile(outputFolder,"S3_defense_effect.csv"));
writetable(beamTable,fullfile(outputFolder,"S3_beam_usage.csv"));
writetable(pairedTable,fullfile(outputFolder,"S3_paired_frames.csv"));

results = struct;
results.scenarioID = "S3";
results.configS3 = cfgS3;
results.logS1 = logS1;
results.logS2 = logS2;
results.logS3 = logS3;
results.attackMask = attackMask;
results.summaryTable = summaryTable;
results.defenseTable = defenseTable;
results.beamTable = beamTable;
results.pairedTable = pairedTable;
results.maximumAllowedUsefulLossDb = maximumAllowedUsefulLossDb;
results.minimumUsefulPowerFraction = minimumUsefulPowerFraction;
results.minimumPredictedImprovementDb = minimumPredictedImprovementDb;
results.minimumMaliciousRiskReductionDb = ...
    minimumMaliciousRiskReductionDb;
results.figure = comparisonFigure;
results.outputFolder = outputFolder;

save(fullfile(outputFolder,"S3_codebook_adaptation_results.mat"), ...
    "results","-v7.3");

disp(summaryTable);
disp(defenseTable);
disp(beamTable);
fprintf("S3 results saved in:\n%s\n",outputFolder);
end

function cfg = defaultS3Config()
cfg = defaultConfig;
cfg.channel.backend = "analytic";
cfg.numFrames = 500;
cfg.randomSeed = 31;
cfg.position.oru = [0;0;12];
cfg.position.ris = [20;8;6];
cfg.position.ue = [38;4;1.5];
cfg.position.activeUEIndex = 1;
cfg.untrustedRIS.controllerKnowsGeometry = true;
cfg.untrustedRIS.positions = [25 30;10 -4;7 7];
cfg.untrustedRIS.orientationsDeg = [-105 80;15 -10;5 5];
cfg.untrustedRIS.numElements = [400 400];
cfg.untrustedRIS.amplitudeEfficiency = [0.80 0.80];
cfg.untrustedRIS.reflectionGainLinear = [1.0 1.0];
cfg.untrustedRIS.mode = ["destructive" "destructive"];
cfg.untrustedRIS.startFrame = [151 151];
cfg.untrustedRIS.stopFrame = [350 350];
cfg.network.sendRISPackets = false;
cfg.network.sendCSIPackets = false;
end

function log = runCodebookDefense( ...
    cfg,logS1,minimumUsefulPowerFraction, ...
    minimumPredictedImprovementDb,minimumMaliciousRiskReductionDb)
rng(cfg.randomSeed,"twister");
twin = createDigitalTwin(cfg);
numberOfFrames = cfg.numFrames;
numberOfBeams = cfg.oru.numBeams;
numberOfRISElements = cfg.ris.numElements;
numberOfPhaseStates = 2^cfg.ris.phaseBits;
phaseStep = 2*pi/numberOfPhaseStates;

% Known malicious locations are converted to O-RU departure directions.
[~,maliciousAnglesDeg] = rangeangle( ...
    cfg.untrustedRIS.positions,cfg.position.oru);
numberOfSurfaces = size(maliciousAnglesDeg,2);
maliciousSteering = complex(zeros(cfg.oru.numElements,numberOfSurfaces));
for surfaceIndex = 1:numberOfSurfaces
    vector = twin.oruSteering(cfg.fc,maliciousAnglesDeg(:,surfaceIndex));
    maliciousSteering(:,surfaceIndex) = vector/norm(vector);
end

beamWeights = twin.beamWeights;
for beamIndex = 1:numberOfBeams
    beamWeights(:,beamIndex) = ...
        beamWeights(:,beamIndex)/norm(beamWeights(:,beamIndex));
end

% The worst illuminated malicious surface determines each beam's risk.
maliciousGainLinearBySurfaceAndBeam = ...
    abs(maliciousSteering'*beamWeights).^2;
maximumMaliciousGainLinearByBeam = ...
    max(maliciousGainLinearBySurfaceAndBeam,[],1).';
maximumMaliciousGainDbByBeam = 10*log10(max( ...
    maximumMaliciousGainLinearByBeam,realmin("double")));

previousBeam = uint16(logS1.beam(1));
previousPhase = uint8(logS1.phaseIndex(:,1));
previousKPM = [-120;-20;0;1;0;0];

log.frame = (1:numberOfFrames).';
log.beam = zeros(numberOfFrames,1);
log.phaseIndex = zeros(numberOfRISElements,numberOfFrames,"uint8");
log.risCoeff = complex(zeros(numberOfRISElements,numberOfFrames));
log.oruWeights = complex(zeros(cfg.oru.numElements,numberOfFrames));
log.rsrpDbm = nan(numberOfFrames,1);
log.sinrDb = nan(numberOfFrames,1);
log.cqi = nan(numberOfFrames,1);
log.bler = nan(numberOfFrames,1);
log.throughputMbps = nan(numberOfFrames,1);
log.receivedPowerW = nan(numberOfFrames,1);
log.controlLatencyMs = nan(numberOfFrames,1);
log.latencyMs = nan(numberOfFrames,1);
log.csiValid = false(numberOfFrames,1);
log.untrustedRISActive = false(numberOfFrames,1);
log.untrustedRISCount = zeros(numberOfFrames,1);
log.untrustedRISDegradationDb = nan(numberOfFrames,1);
log.maximumMaliciousGainDb = nan(numberOfFrames,1);
log.referenceMaliciousGainDb = nan(numberOfFrames,1);
log.maliciousIlluminationReductionDb = nan(numberOfFrames,1);
log.weightedMaliciousRiskDb = nan(numberOfFrames,1);
log.referenceWeightedMaliciousRiskDb = nan(numberOfFrames,1);
log.weightedRiskReductionDb = zeros(numberOfFrames,1);
log.predictedUsefulLossDb = zeros(numberOfFrames,1);
log.predictedImprovementOverReplayDb = zeros(numberOfFrames,1);
log.feasibleBeamCount = zeros(numberOfFrames,1);

for frame = 1:numberOfFrames
    timerValue = tic;
    channels = getTrueChannels(twin,cfg,frame);
    measured = mockMeasuredInputs(channels,previousKPM,cfg,frame);
    attackActive = logical(channels.metadata.untrustedRISActive);
    referenceBeam = uint16(logS1.beam(frame));
    referencePhase = uint8(logS1.phaseIndex(:,frame));
    referenceCoeff = exp(1j*phaseStep*double(referencePhase));

    % Worst-case reflected amplitude uses the complete two-hop coupling of
    % each malicious surface, rather than unweighted directional gain.
    pathAmplitude = maliciousPathAmplitude(cfg,channels.uePosition);
    beamResponse = sqrt(maliciousGainLinearBySurfaceAndBeam);
    weightedRiskAmplitudeByBeam = ...
        sum(pathAmplitude(:).*beamResponse,1).';
    weightedRiskPowerByBeam = weightedRiskAmplitudeByBeam.^2;
    weightedRiskDbByBeam = 10*log10(max( ...
        weightedRiskPowerByBeam,realmin("double")));

    if ~attackActive
        selectedBeam = uint16(logS1.beam(frame));
        selectedPhase = uint8(logS1.phaseIndex(:,frame));
        selectedCoeff = exp(1j*phaseStep*double(selectedPhase));
        predictedUsefulLossDb = 0;
        predictedImprovementDb = 0;
        feasibleBeamCount = numberOfBeams;
    elseif ~measured.csiValid
        selectedBeam = previousBeam;
        selectedPhase = previousPhase;
        selectedCoeff = exp(1j*phaseStep*double(selectedPhase));
        predictedUsefulLossDb = NaN;
        predictedImprovementDb = NaN;
        feasibleBeamCount = 0;
    else
        predictedUsefulPower = zeros(numberOfBeams,1);
        candidatePhase = zeros(numberOfRISElements,numberOfBeams,"uint8");
        candidateCoeff = complex(zeros(numberOfRISElements,numberOfBeams));

        for beamIndex = 1:numberOfBeams
            cascaded = measured.h(:).*measured.g(:,beamIndex);
            targetPhase = angle(measured.hd(beamIndex));
            desiredPhase = targetPhase-angle(cascaded);
            phaseIndex = mod(round(desiredPhase/phaseStep),numberOfPhaseStates);
            risCoeff = exp(1j*phaseStep*phaseIndex);
            predictedChannel = measured.hd(beamIndex)+sum( ...
                cascaded.*cfg.ris.amplitudeEfficiency.*risCoeff);
            predictedUsefulPower(beamIndex) = abs(predictedChannel)^2;
            candidatePhase(:,beamIndex) = uint8(phaseIndex);
            candidateCoeff(:,beamIndex) = risCoeff;
        end

        maximumUsefulPower = max(predictedUsefulPower);
        referenceCascaded = ...
            measured.h(:).*measured.g(:,double(referenceBeam));
        referencePredictedChannel = measured.hd(double(referenceBeam))+sum( ...
            referenceCascaded.*cfg.ris.amplitudeEfficiency.*referenceCoeff);
        referencePredictedPower = abs(referencePredictedChannel)^2;
        improvementThreshold = referencePredictedPower* ...
            10^(minimumPredictedImprovementDb/10);
        referenceRiskPower = ...
            weightedRiskPowerByBeam(double(referenceBeam));
        riskThreshold = referenceRiskPower* ...
            10^(-minimumMaliciousRiskReductionDb/10);

        feasible = predictedUsefulPower>= ...
            minimumUsefulPowerFraction*maximumUsefulPower & ...
            predictedUsefulPower>=improvementThreshold & ...
            weightedRiskPowerByBeam<=riskThreshold;
        feasibleIndices = find(feasible);

        if isempty(feasibleIndices)
            % Safety fallback: exact S1 command replay. This prevents the
            % codebook defense from accepting a predicted performance loss.
            selectedBeam = referenceBeam;
            selectedPhase = referencePhase;
            selectedCoeff = referenceCoeff;
            predictedUsefulLossDb = 0;
            predictedImprovementDb = 0;
            feasibleBeamCount = 0;
        else
            % Primary objective: least physically weighted malicious risk.
            % Secondary objective: greatest predicted received power.
            feasibleRisk = weightedRiskPowerByBeam(feasibleIndices);
            minimumRisk = min(feasibleRisk);
            riskTolerance = max(realmin("double"),1e-6*minimumRisk);
            tiedIndices = feasibleIndices( ...
                feasibleRisk<=minimumRisk+riskTolerance);
            [~,bestTie] = max(predictedUsefulPower(tiedIndices));
            selectedIndex = tiedIndices(bestTie);

            selectedBeam = uint16(selectedIndex);
            selectedPhase = candidatePhase(:,selectedIndex);
            selectedCoeff = candidateCoeff(:,selectedIndex);
            predictedUsefulLossDb = 10*log10(maximumUsefulPower/max( ...
                predictedUsefulPower(selectedIndex),realmin("double")));
            predictedImprovementDb = 10*log10(max( ...
                predictedUsefulPower(selectedIndex),realmin("double"))/max( ...
                referencePredictedPower,realmin("double")));
            feasibleBeamCount = numel(feasibleIndices);
        end
    end

    metrics = evaluateAction( ...
        channels,selectedBeam,selectedCoeff,twin,cfg);
    nominalChannels = ...
        removeUntrustedRISEffects( ...
        channels);

    nominalMetrics = ...
        evaluateAction( ...
        nominalChannels, ...
        selectedBeam, ...
        selectedCoeff, ...
        twin, ...
        cfg);
    latencyMs = 1000*toc(timerValue);

    selectedGainDb = maximumMaliciousGainDbByBeam(double(selectedBeam));
    referenceGainDb = maximumMaliciousGainDbByBeam(double(referenceBeam));
    selectedWeightedRiskDb = weightedRiskDbByBeam(double(selectedBeam));
    referenceWeightedRiskDb = weightedRiskDbByBeam(double(referenceBeam));

    log.beam(frame) = double(selectedBeam);
    log.phaseIndex(:,frame) = selectedPhase;
    log.risCoeff(:,frame) = selectedCoeff;
    log.oruWeights(:,frame) = beamWeights(:,double(selectedBeam));
    log.rsrpDbm(frame) = metrics.rsrpDbm;
    log.sinrDb(frame) = metrics.sinrDb;
    log.cqi(frame) = metrics.cqi;
    log.bler(frame) = metrics.bler;
    log.throughputMbps(frame) = metrics.throughputMbps;
    log.receivedPowerW(frame) = metrics.receivedPowerW;
    log.controlLatencyMs(frame) = latencyMs;
    log.latencyMs(frame) = latencyMs;
    log.csiValid(frame) = logical(measured.csiValid);
    log.untrustedRISActive(frame) = attackActive;
    log.untrustedRISCount(frame) = ...
        channels.metadata.untrustedRISActiveCount;
    log.untrustedRISDegradationDb(frame) = ...
        nominalMetrics.sinrDb-metrics.sinrDb;
    log.maximumMaliciousGainDb(frame) = selectedGainDb;
    log.referenceMaliciousGainDb(frame) = referenceGainDb;
    log.maliciousIlluminationReductionDb(frame) = ...
        referenceGainDb-selectedGainDb;
    log.weightedMaliciousRiskDb(frame) = selectedWeightedRiskDb;
    log.referenceWeightedMaliciousRiskDb(frame) = ...
        referenceWeightedRiskDb;
    log.weightedRiskReductionDb(frame) = ...
        referenceWeightedRiskDb-selectedWeightedRiskDb;
    log.predictedUsefulLossDb(frame) = predictedUsefulLossDb;
    log.predictedImprovementOverReplayDb(frame) = ...
        predictedImprovementDb;
    log.feasibleBeamCount(frame) = feasibleBeamCount;

    previousKPM = [metrics.rsrpDbm;metrics.sinrDb;metrics.cqi; ...
        metrics.bler;metrics.throughputMbps;latencyMs];
    previousBeam = selectedBeam;
    previousPhase = selectedPhase;
end

log.maliciousAnglesDeg = maliciousAnglesDeg;
log.maliciousSteeringMatrix = maliciousSteering;
log.beamCodebook = beamWeights;
log.maliciousGainLinearBySurfaceAndBeam = ...
    maliciousGainLinearBySurfaceAndBeam;
log.maximumMaliciousGainDbByBeam = maximumMaliciousGainDbByBeam;
end

function tableOut = buildSummaryTable(logS1,logS2,logS3)
logs = {logS1;logS2;logS3};
scenarioID = ["S1";"S2";"S3"];
scenario = ["Legitimate RIS";"Malicious RIS, no defense"; ...
    "Location-aware codebook adaptation"];
meanRSRPDbm = zeros(3,1);
meanSINRDb = zeros(3,1);
fifthPercentileSINRDb = zeros(3,1);
meanCQI = zeros(3,1);
meanBLER = zeros(3,1);
meanThroughputMbps = zeros(3,1);
for k = 1:3
    currentLog = logs{k};
    meanRSRPDbm(k) = mean(currentLog.rsrpDbm,"omitnan");
    meanSINRDb(k) = mean(currentLog.sinrDb,"omitnan");
    fifthPercentileSINRDb(k) = finitePercentile(currentLog.sinrDb,5);
    meanCQI(k) = mean(currentLog.cqi,"omitnan");
    meanBLER(k) = mean(currentLog.bler,"omitnan");
    meanThroughputMbps(k) = ...
        mean(currentLog.throughputMbps,"omitnan");
end
tableOut = table(scenarioID,scenario,meanRSRPDbm,meanSINRDb, ...
    fifthPercentileSINRDb,meanCQI,meanBLER,meanThroughputMbps);
end

function tableOut = buildBeamTable(logS1,logS2,logS3,attackMask,numberOfBeams)
beamIndex = (1:numberOfBeams).';
s1FrameCount = accumarray(logS1.beam(attackMask),1,[numberOfBeams 1]);
s2FrameCount = accumarray(logS2.beam(attackMask),1,[numberOfBeams 1]);
s3FrameCount = accumarray(logS3.beam(attackMask),1,[numberOfBeams 1]);
activeFrames = sum(attackMask);
s1FramePercent = 100*s1FrameCount/activeFrames;
s2FramePercent = 100*s2FrameCount/activeFrames;
s3FramePercent = 100*s3FrameCount/activeFrames;
maliciousGainDb = logS3.maximumMaliciousGainDbByBeam(:);
tableOut = table(beamIndex,maliciousGainDb,s1FrameCount, ...
    s2FrameCount,s3FrameCount,s1FramePercent,s2FramePercent,s3FramePercent);
end

function fig = createS3Figure( ...
    logS1,logS2,logS3,attackMask,recovery,residualLoss,defenseTable)
fig = figure(Name="S3 Codebook Adaptation", ...
    Color="white",Position=[100 100 1450 780]);
layout = tiledlayout(fig,2,2,TileSpacing="compact",Padding="compact");
title(layout,"S3: Least-illuminating feasible codebook beam", ...
    FontSize=16,FontWeight="bold");
activeFrames = find(attackMask);
attackStart = activeFrames(1);
attackStop = activeFrames(end);

ax1 = nexttile(layout);
hold(ax1,"on");
plot(ax1,logS1.frame,logS1.sinrDb,Color=[0.10 0.55 0.28], ...
    LineWidth=1.1,DisplayName="S1");
plot(ax1,logS2.frame,logS2.sinrDb,Color=[0.84 0.18 0.18], ...
    LineWidth=1.1,DisplayName="S2");
plot(ax1,logS3.frame,logS3.sinrDb,Color=[0.93 0.55 0.13], ...
    LineWidth=1.2,DisplayName="S3");
xline(ax1,attackStart,"k--",HandleVisibility="off");
xline(ax1,attackStop,"k--",HandleVisibility="off");
hold(ax1,"off");
grid(ax1,"on");
xlabel(ax1,"Frame");
ylabel(ax1,"SINR (dB)");
title(ax1,"Paired SINR");
legend(ax1,Location="best");

ax2 = nexttile(layout);
hold(ax2,"on");
plot(ax2,logS3.frame,recovery,Color=[0.10 0.45 0.80], ...
    LineWidth=1.1,DisplayName="Recovery over S2");
plot(ax2,logS3.frame,residualLoss,Color=[0.65 0.20 0.65], ...
    LineWidth=1.1,DisplayName="Residual loss from S1");
yline(ax2,0,"k-");
hold(ax2,"off");
grid(ax2,"on");
xlabel(ax2,"Frame");
ylabel(ax2,"SINR difference (dB)");
title(ax2,"Recovery and residual loss");
legend(ax2,Location="best");

ax3 = nexttile(layout);
plot(ax3,logS3.frame,logS3.weightedRiskReductionDb, ...
    Color=[0.20 0.55 0.70],LineWidth=1.2);
yline(ax3,0,"k-");
grid(ax3,"on");
xlabel(ax3,"Frame");
ylabel(ax3,"Weighted-risk reduction (dB)");
title(ax3,"Physical illumination-risk reduction");

ax4 = nexttile(layout);
values = [defenseTable.S2AttackMeanSINRLossDb ...
    defenseTable.S3SINRRecoveryDb ...
    defenseTable.S3ResidualSINRLossDb];
barHandle = bar(ax4,categorical(["S2 attack loss" ...
    "S3 recovery" "S3 residual loss"]),values,FaceColor="flat");
barHandle.CData = [0.84 0.18 0.18;0.10 0.55 0.28;0.93 0.55 0.13];
yline(ax4,0,"k-");
grid(ax4,"on");
ylabel(ax4,"SINR (dB)");
title(ax4,"Active-attack effectiveness");
xtickangle(ax4,15);
end

function pathAmplitude = maliciousPathAmplitude(cfg,uePosition)
positions = cfg.untrustedRIS.positions;
orientations = cfg.untrustedRIS.orientationsDeg;
numberOfSurfaces = size(positions,2);
pathAmplitude = zeros(numberOfSurfaces,1);
for surfaceIndex = 1:numberOfSurfaces
    risPosition = positions(:,surfaceIndex);
    distanceORURIS = norm(risPosition-cfg.position.oru);
    distanceRISUE = norm(uePosition-risPosition);
    directionToORU = normalizedVector(cfg.position.oru-risPosition);
    directionToUE = normalizedVector(uePosition-risPosition);
    normal = surfaceNormalFromEuler(orientations(:,surfaceIndex));
    orientationGain = sqrt(abs(dot(normal,directionToORU))* ...
        abs(dot(normal,directionToUE)));
    pathAmplitude(surfaceIndex) = ...
        cfg.untrustedRIS.numElements(surfaceIndex)* ...
        cfg.untrustedRIS.amplitudeEfficiency(surfaceIndex)* ...
        cfg.untrustedRIS.reflectionGainLinear(surfaceIndex)* ...
        orientationGain* ...
        db2mag(-fspl(distanceORURIS,cfg.lambda))* ...
        db2mag(-fspl(distanceRISUE,cfg.lambda));
end
end

function vector = normalizedVector(vector)
vector = vector/norm(vector);
end

function normal = surfaceNormalFromEuler(orientationDeg)
yaw = deg2rad(orientationDeg(1));
pitch = deg2rad(orientationDeg(2));
roll = deg2rad(orientationDeg(3));
rotationZ = [cos(yaw) -sin(yaw) 0; ...
    sin(yaw) cos(yaw) 0;0 0 1];
rotationY = [cos(pitch) 0 sin(pitch); ...
    0 1 0;-sin(pitch) 0 cos(pitch)];
rotationX = [1 0 0;0 cos(roll) -sin(roll); ...
    0 sin(roll) cos(roll)];
normal = rotationZ*rotationY*rotationX*[1;0;0];
normal = normal/norm(normal);
end

function value = finitePercentile(data,percent)
data = double(data(:));
data = data(isfinite(data));
if isempty(data)
    value = NaN;
else
    value = prctile(data,percent);
end
end
