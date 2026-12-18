%% ========================================================================
% runURISMultiUserImpactValidation.m
%
% Multi-user / cell-level validation of untrusted-RIS impact.
%
% PURPOSE
%   Extend the single-UE adversarial-mode study to answer a systems question:
%
%       Can modest per-UE degradation accumulate into meaningful cell-level
%       KPM loss and service-objective violations when many UEs are served?
%
% This script evaluates the same four U-RIS attack modes for multiple UEs:
%   1. Destructive
%   2. Coherent-Destructive (ideal upper bound)
%   3. Random-Search
%   4. Fast-Switching
%
% IMPORTANT SCIENTIFIC SCOPE
%   * This remains a link-/system-level digital-twin experiment, not a
%     full-wave EM experiment or over-the-air validation.
%   * Each UE is evaluated with its own serving O-RU beam and authorized-RIS
%     configuration, representing scheduled service of multiple UEs in a cell.
%   * Each UE is evaluated independently with full-band link KPMs. Therefore,
%     summing per-UE throughputs is NOT a physical simultaneous cell throughput.
%     We report it only as a population-sum service-equivalent metric.
%   * A scheduler-aware round-robin cell metric is also computed by selecting
%     one scheduled UE per frame. Because the attack is optimized independently
%     for each UE, that metric represents an adaptive per-scheduled-UE attacker
%     upper bound, not one common RIS phase state affecting all UEs at once.
%   * "SLO violation" below is a relative throughput-retention objective,
%     evaluated across several thresholds to avoid selecting one arbitrary SLA.
%     If you have a real operator SLA, replace/add that threshold explicitly.
% ========================================================================

clear variables
close all
clc

%% ========================================================================
% 1. Project setup
% ========================================================================

projectRoot = "/Users/dron/Downloads/oran_ris_twin_gptoss_testbed";
matlabFolder = fullfile(projectRoot,"matlab");

assert(isfolder(matlabFolder),"MATLAB folder not found: %s",matlabFolder);

restoredefaultpath
addpath(genpath(matlabFolder));
clear functions
rehash toolboxcache

requiredFunctions = [ ...
    "defaultConfig"
    "createDigitalTwin"
    "getTrueChannels"
    "mockMeasuredInputs"
    "jointBeamRISOptimizer"
    "deriveLinkKPMs"];

for k = 1:numel(requiredFunctions)
    assert(~isempty(which(requiredFunctions(k))), ...
        "Required function is missing: %s",requiredFunctions(k));
end

fprintf('\n============================================================\n');
fprintf(' MULTI-USER U-RIS IMPACT VALIDATION\n');
fprintf('============================================================\n');

%% ========================================================================
% 2. Common configuration
% ========================================================================

cfg = defaultConfig;
cfg.channel.backend = "analytic";
cfg.numFrames = 500;
cfg.randomSeed = 31;

cfg.position.oru = [0;0;12];
cfg.position.ris = [20;8;6];

% Disable mechanisms unrelated to this attack-characterization experiment.
if isfield(cfg,"llm") && isfield(cfg.llm,"enabled")
    cfg.llm.enabled = false;
end
if isfield(cfg,"cdrl")
    if isfield(cfg.cdrl,"enabled"), cfg.cdrl.enabled = false; end
    if isfield(cfg.cdrl,"sendWeightPackets"), cfg.cdrl.sendWeightPackets = false; end
end
if isfield(cfg,"attack") && isfield(cfg.attack,"enabled")
    cfg.attack.enabled = false;
end
if isfield(cfg,"network")
    if isfield(cfg.network,"sendRISPackets"), cfg.network.sendRISPackets = false; end
    if isfield(cfg.network,"sendCSIPackets"), cfg.network.sendCSIPackets = false; end
end

%% ========================================================================
% 3. Multi-user deployment
%
% A deterministic 5 x 4 UE grid is used so all attack modes see exactly the
% same user population. Change this block for additional deployment studies.
% ========================================================================

ueX = linspace(32,60,5);
ueY = linspace(-12,16,4);
[ueXGrid,ueYGrid] = meshgrid(ueX,ueY);

uePositions = [ ...
    ueXGrid(:).';
    ueYGrid(:).';
    1.5*ones(1,numel(ueXGrid))];

numberOfUEs = size(uePositions,2);

fprintf('Number of UEs              = %d\n',numberOfUEs);
fprintf('UE x-range                 = [%.1f, %.1f] m\n',min(uePositions(1,:)),max(uePositions(1,:)));
fprintf('UE y-range                 = [%.1f, %.1f] m\n',min(uePositions(2,:)),max(uePositions(2,:)));

%% ========================================================================
% 4. U-RIS deployment and hardware
% ========================================================================

cfg.untrustedRIS.positions = [ ...
    21.650635    30
    12.5        -15
     7.0          9];

numberOfURIS = size(cfg.untrustedRIS.positions,2);
assert(numberOfURIS==2,"This experiment currently expects two U-RISs.");

cfg.untrustedRIS.numElements = [400 400];
cfg.untrustedRIS.amplitudeEfficiency = [0.80 0.75];
cfg.untrustedRIS.reflectionGainLinear = [1.0 1.0];

if ~isfield(cfg.untrustedRIS,"orientationsDeg") || ...
        ~isequal(size(cfg.untrustedRIS.orientationsDeg),[3 numberOfURIS])
    cfg.untrustedRIS.orientationsDeg = zeros(3,numberOfURIS);
end

cfg.untrustedRIS.startFrame = [51 51];
cfg.untrustedRIS.stopFrame  = [450 450];

firstAttackFrame = max(cfg.untrustedRIS.startFrame);
lastAttackFrame = min(cfg.untrustedRIS.stopFrame);
assert(firstAttackFrame<=lastAttackFrame,"No common U-RIS attack interval exists.");

attackMask = false(cfg.numFrames,1);
attackMask(firstAttackFrame:lastAttackFrame) = true;
numberOfAttackFrames = nnz(attackMask);

uRISPhaseBits = 2;
numberOfURISPhaseStates = 2^uRISPhaseBits;
uRISPhaseStep = 2*pi/numberOfURISPhaseStates;
uRISPhaseCodebook = (0:numberOfURISPhaseStates-1).' * uRISPhaseStep;

numberOfRandomCandidates = 16;
cfg.untrustedRIS.phaseBits = uRISPhaseBits;
cfg.untrustedRIS.randomSearchCandidates = numberOfRandomCandidates;

%% ========================================================================
% 5. Scenarios
% ========================================================================

scenarioNames = [ ...
    "Clear"
    "Destructive"
    "Coherent-Destructive"
    "Random-Search"
    "Fast-Switching"];

numberOfScenarios = numel(scenarioNames);
scenarioClear       = 1;
scenarioDestructive = 2;
scenarioCoherent    = 3;
scenarioRandom      = 4;
scenarioFast        = 5;

%% ========================================================================
% 6. Service-objective thresholds
%
% Retention r means attacked throughput must remain >= r * clean throughput.
% Reporting a curve over several values avoids cherry-picking one threshold.
% ========================================================================

serviceRetentionTargets = [0.90 0.95 0.97 0.98 0.99];
numberOfRetentionTargets = numel(serviceRetentionTargets);

% Deterministic round-robin scheduler used only for the scheduler-aware cell
% metric. Each frame schedules one UE. This does not model simultaneous OFDMA
% or MU-MIMO resource allocation.
scheduledUEByFrame = mod((0:cfg.numFrames-1).',numberOfUEs) + 1;

% Optional absolute operator SLA. Leave NaN unless a real value is justified.
absoluteMinThroughputMbps = NaN;

%% ========================================================================
% 7. Allocate multi-user logs
%
% Dimensions: frame x UE x scenario
% ========================================================================

logSize = [cfg.numFrames numberOfUEs numberOfScenarios];

sinrDb          = nan(logSize);
rsrpDbm         = nan(logSize);
cqi             = nan(logSize);
bler            = nan(logSize);
throughputMbps  = nan(logSize);
receivedPowerW  = nan(logSize);

referenceBeamByUE = zeros(numberOfUEs,1,"uint16");

fprintf('\n============================================================\n');
fprintf(' RUNNING MULTI-USER ATTACK CHARACTERIZATION\n');
fprintf('============================================================\n');

%% ========================================================================
% 8. Evaluate every UE
% ========================================================================

for ueIndex = 1:numberOfUEs

    fprintf('UE %2d/%2d at [%.1f, %.1f, %.1f] m\n', ...
        ueIndex,numberOfUEs, ...
        uePositions(1,ueIndex),uePositions(2,ueIndex),uePositions(3,ueIndex));

    cfgUE = cfg;
    cfgUE.position.ue = uePositions(:,ueIndex);

    if isfield(cfgUE.position,"activeUEIndex")
        cfgUE.position.activeUEIndex = 1;
    end

    cfgClean = cfgUE;
    cfgClean.untrustedRIS.enabled = false;

    % Different deterministic seed per UE, identical across scenarios.
    rng(cfg.randomSeed + ueIndex - 1,"twister");

    twin = createDigitalTwin(cfgClean);

    %% --------------------------------------------------------------------
    % 8.1 Find a legitimate serving command for this UE
    % ---------------------------------------------------------------------

    calibrationChannels = getTrueChannels(twin,cfgClean,1);

    initialKPM = [-120; -20; 0; 1; 0; 0];
    previousBeam = uint16(ceil(cfgUE.oru.numBeams/2));
    previousAuthorizedPhase = zeros(cfgUE.ris.numElements,1,"uint8");

    calibrationMeasurement = mockMeasuredInputs( ...
        calibrationChannels,initialKPM,cfgClean,1);

    [referenceBeam,referenceAuthorizedPhaseIndex] = jointBeamRISOptimizer( ...
        calibrationMeasurement.g, ...
        calibrationMeasurement.h, ...
        calibrationMeasurement.hd, ...
        calibrationMeasurement.kpm, ...
        previousBeam, ...
        previousAuthorizedPhase, ...
        uint8(cfgUE.ris.phaseBits), ...
        cfgUE.controller.switchPenalty, ...
        cfgUE.controller.phaseChangePenalty, ...
        calibrationMeasurement.csiValid);

    referenceBeam = uint16(referenceBeam);
    referenceAuthorizedPhaseIndex = uint8(referenceAuthorizedPhaseIndex(:));
    referenceBeamByUE(ueIndex) = referenceBeam;

    numberOfAuthorizedPhaseStates = 2^double(cfgUE.ris.phaseBits);
    authorizedPhaseStep = 2*pi/numberOfAuthorizedPhaseStates;
    authorizedRISCoeff = exp(1j*authorizedPhaseStep*double(referenceAuthorizedPhaseIndex));

    %% --------------------------------------------------------------------
    % 8.2 Precompute clean link and U-RIS geometry for this UE
    % ---------------------------------------------------------------------

    legitimateChannelByFrame = complex(zeros(cfg.numFrames,1));
    surfaceAmplitudeByFrame = zeros(numberOfURIS,cfg.numFrames);
    surfacePropagationPhaseByFrame = zeros(numberOfURIS,cfg.numFrames);

    for frame = 1:cfg.numFrames

        channels = getTrueChannels(twin,cfgClean,frame);
        beam = double(referenceBeam);

        cascadedAuthorized = channels.h .* channels.g(:,beam);
        physicalAuthorizedCoeff = cfgUE.ris.amplitudeEfficiency .* authorizedRISCoeff;
        authorizedChannel = sum(cascadedAuthorized .* physicalAuthorizedCoeff);

        legitimateChannelByFrame(frame) = channels.hd(beam) + authorizedChannel;

        [surfaceAmplitude,propagationPhase] = calculateURISPathsLocal( ...
            channels,twin,cfgUE,beam);

        surfaceAmplitudeByFrame(:,frame) = surfaceAmplitude;
        surfacePropagationPhaseByFrame(:,frame) = propagationPhase;
    end

    %% --------------------------------------------------------------------
    % 8.3 Run all attack modes on exactly the same UE trajectory
    % ---------------------------------------------------------------------

    rng(cfg.randomSeed + ueIndex - 1,"twister");

    for frame = 1:cfg.numFrames

        legitimateChannel = legitimateChannelByFrame(frame);
        surfaceAmplitude = surfaceAmplitudeByFrame(:,frame);
        propagationPhase = surfacePropagationPhaseByFrame(:,frame);

        % CLEAR
        metrics = evaluateComplexChannelLocal(legitimateChannel,twin,cfgUE);
        [sinrDb(frame,ueIndex,scenarioClear), ...
         rsrpDbm(frame,ueIndex,scenarioClear), ...
         cqi(frame,ueIndex,scenarioClear), ...
         bler(frame,ueIndex,scenarioClear), ...
         throughputMbps(frame,ueIndex,scenarioClear), ...
         receivedPowerW(frame,ueIndex,scenarioClear)] = unpackMetricsLocal(metrics);

        if ~attackMask(frame)
            for s = 2:numberOfScenarios
                sinrDb(frame,ueIndex,s)         = sinrDb(frame,ueIndex,scenarioClear);
                rsrpDbm(frame,ueIndex,s)        = rsrpDbm(frame,ueIndex,scenarioClear);
                cqi(frame,ueIndex,s)            = cqi(frame,ueIndex,scenarioClear);
                bler(frame,ueIndex,s)           = bler(frame,ueIndex,scenarioClear);
                throughputMbps(frame,ueIndex,s) = throughputMbps(frame,ueIndex,scenarioClear);
                receivedPowerW(frame,ueIndex,s) = receivedPowerW(frame,ueIndex,scenarioClear);
            end
            continue
        end

        % Use the canonical attack helper shared with the RQ2 defense study.
        % For random-search, no explicit state matrix is supplied here so the
        % helper consumes the same global RNG sequence as the original attack
        % investigation, preserving the published experiment semantics.

        destructiveURISChannel = computeCanonicalURISAttackChannel( ...
            legitimateChannel,surfaceAmplitude,propagationPhase, ...
            "destructive", ...
            'PhaseBits',uRISPhaseBits, ...
            'RandomSearchCandidates',numberOfRandomCandidates);
        destructiveEffectiveChannel = legitimateChannel + destructiveURISChannel;
        metrics = evaluateComplexChannelLocal(destructiveEffectiveChannel,twin,cfgUE);
        [sinrDb(frame,ueIndex,scenarioDestructive), ...
         rsrpDbm(frame,ueIndex,scenarioDestructive), ...
         cqi(frame,ueIndex,scenarioDestructive), ...
         bler(frame,ueIndex,scenarioDestructive), ...
         throughputMbps(frame,ueIndex,scenarioDestructive), ...
         receivedPowerW(frame,ueIndex,scenarioDestructive)] = unpackMetricsLocal(metrics);

        coherentURISChannel = computeCanonicalURISAttackChannel( ...
            legitimateChannel,surfaceAmplitude,propagationPhase, ...
            "coherent-destructive", ...
            'PhaseBits',uRISPhaseBits, ...
            'RandomSearchCandidates',numberOfRandomCandidates);
        coherentEffectiveChannel = legitimateChannel + coherentURISChannel;
        metrics = evaluateComplexChannelLocal(coherentEffectiveChannel,twin,cfgUE);
        [sinrDb(frame,ueIndex,scenarioCoherent), ...
         rsrpDbm(frame,ueIndex,scenarioCoherent), ...
         cqi(frame,ueIndex,scenarioCoherent), ...
         bler(frame,ueIndex,scenarioCoherent), ...
         throughputMbps(frame,ueIndex,scenarioCoherent), ...
         receivedPowerW(frame,ueIndex,scenarioCoherent)] = unpackMetricsLocal(metrics);

        attackOrdinal = frame-firstAttackFrame+1;
        randomStateIndex = buildURISRandomSearchStateMatrix( ...
            cfg.randomSeed+ueIndex-1,attackOrdinal,numberOfURIS, ...
            uRISPhaseBits,numberOfRandomCandidates);
        randomURISChannel = computeCanonicalURISAttackChannel( ...
            legitimateChannel,surfaceAmplitude,propagationPhase, ...
            "random-search", ...
            'PhaseBits',uRISPhaseBits, ...
            'RandomSearchCandidates',numberOfRandomCandidates, ...
            'RandomStateIndex',randomStateIndex);
        randomEffectiveChannel = legitimateChannel + randomURISChannel;
        metrics = evaluateComplexChannelLocal(randomEffectiveChannel,twin,cfgUE);
        [sinrDb(frame,ueIndex,scenarioRandom), ...
         rsrpDbm(frame,ueIndex,scenarioRandom), ...
         cqi(frame,ueIndex,scenarioRandom), ...
         bler(frame,ueIndex,scenarioRandom), ...
         throughputMbps(frame,ueIndex,scenarioRandom), ...
         receivedPowerW(frame,ueIndex,scenarioRandom)] = unpackMetricsLocal(metrics);

        fastURISChannel = computeCanonicalURISAttackChannel( ...
            legitimateChannel,surfaceAmplitude,propagationPhase, ...
            "fast-switching", ...
            'PhaseBits',uRISPhaseBits, ...
            'RandomSearchCandidates',numberOfRandomCandidates);
        fastEffectiveChannel = legitimateChannel + fastURISChannel;
        metrics = evaluateComplexChannelLocal(fastEffectiveChannel,twin,cfgUE);
        [sinrDb(frame,ueIndex,scenarioFast), ...
         rsrpDbm(frame,ueIndex,scenarioFast), ...
         cqi(frame,ueIndex,scenarioFast), ...
         bler(frame,ueIndex,scenarioFast), ...
         throughputMbps(frame,ueIndex,scenarioFast), ...
         receivedPowerW(frame,ueIndex,scenarioFast)] = unpackMetricsLocal(metrics);
    end
end

%% ========================================================================
% 9. Cell-level and per-user statistics
% ========================================================================

activeThroughput = throughputMbps(attackMask,:,:);
activeSINR = sinrDb(attackMask,:,:);
activeCQI = cqi(attackMask,:,:);
activeBLER = bler(attackMask,:,:);

cleanTP = activeThroughput(:,:,scenarioClear);
cleanSINR = activeSINR(:,:,scenarioClear);
cleanCQI = activeCQI(:,:,scenarioClear);
cleanBLER = activeBLER(:,:,scenarioClear);

meanPerUEThroughput = squeeze(mean(activeThroughput,1,"omitnan"));      % UE x scenario
meanPerUESINR = squeeze(mean(activeSINR,1,"omitnan"));                  % UE x scenario
meanPerUECQI = squeeze(mean(activeCQI,1,"omitnan"));                    % UE x scenario
meanPerUEBLER = squeeze(mean(activeBLER,1,"omitnan"));                  % UE x scenario

meanPerUEThroughputLoss = meanPerUEThroughput(:,scenarioClear) - meanPerUEThroughput;
meanPerUESINRLoss = meanPerUESINR(:,scenarioClear) - meanPerUESINR;
meanPerUECQILoss = meanPerUECQI(:,scenarioClear) - meanPerUECQI;
meanPerUEBLERIncrease = meanPerUEBLER - meanPerUEBLER(:,scenarioClear);

% Population-sum service-equivalent metric. This sums independently evaluated
% full-band UE rates and MUST NOT be called physical simultaneous cell throughput.
populationSumThroughputEquivalentMbps = sum(meanPerUEThroughput,1,"omitnan").';
populationSumThroughputLossMbps = ...
    populationSumThroughputEquivalentMbps(scenarioClear) - ...
    populationSumThroughputEquivalentMbps;
populationSumThroughputLossPct = 100 * populationSumThroughputLossMbps ./ ...
    max(populationSumThroughputEquivalentMbps(scenarioClear),realmin("double"));

% Scheduler-aware round-robin metric. Exactly one UE contributes in each frame.
% Since each attack scenario was independently optimized for each UE, this is an
% adaptive per-scheduled-UE attacker upper bound.
roundRobinCellThroughputMbps = nan(numberOfScenarios,1);
roundRobinCellThroughputLossMbps = nan(numberOfScenarios,1);
roundRobinCellThroughputLossPct = nan(numberOfScenarios,1);

activeFrameIndices = find(attackMask);
for s = 1:numberOfScenarios
    scheduledTP = nan(numberOfAttackFrames,1);
    for k = 1:numberOfAttackFrames
        frame = activeFrameIndices(k);
        ue = scheduledUEByFrame(frame);
        scheduledTP(k) = throughputMbps(frame,ue,s);
    end
    roundRobinCellThroughputMbps(s) = mean(scheduledTP,"omitnan");
end

roundRobinCellThroughputLossMbps = ...
    roundRobinCellThroughputMbps(scenarioClear) - roundRobinCellThroughputMbps;
roundRobinCellThroughputLossPct = 100 * roundRobinCellThroughputLossMbps ./ ...
    max(roundRobinCellThroughputMbps(scenarioClear),realmin("double"));

meanSINRLossAcrossUEsDb = mean(meanPerUESINRLoss,1,"omitnan").';
meanCQILossAcrossUEs = mean(meanPerUECQILoss,1,"omitnan").';
meanBLERIncreaseAcrossUEs = mean(meanPerUEBLERIncrease,1,"omitnan").';

% User-frame 5th percentile throughput captures tail service degradation.
p05ThroughputMbps = nan(numberOfScenarios,1);
for s = 1:numberOfScenarios
    values = activeThroughput(:,:,s);
    values = values(isfinite(values));
    p05ThroughputMbps(s) = prctile(values,5);
end

% Fraction of UEs losing >1 Mbps and >5% of their clean mean throughput.
ueLossGreaterThan1MbpsPct = nan(numberOfScenarios,1);
ueLossGreaterThan5Pct = nan(numberOfScenarios,1);
for s = 1:numberOfScenarios
    absoluteLoss = meanPerUEThroughputLoss(:,s);
    cleanMeanTP = meanPerUEThroughput(:,scenarioClear);
    relativeLoss = absoluteLoss ./ max(cleanMeanTP,realmin("double"));

    validAbs = isfinite(absoluteLoss);
    if any(validAbs)
        ueLossGreaterThan1MbpsPct(s) = ...
            100*mean(absoluteLoss(validAbs)>1.0);
    end

    validRel = isfinite(relativeLoss) & isfinite(cleanMeanTP) & cleanMeanTP>0;
    if any(validRel)
        ueLossGreaterThan5Pct(s) = ...
            100*mean(relativeLoss(validRel)>0.05);
    end
end

%% ========================================================================
% 10. Relative service-objective violation rates
%
% A violation occurs when attacked TP < retention_target * clean TP for the
% same UE and frame. This directly measures degradation relative to the clean
% service available to that UE at that time.
% ========================================================================

sloViolationRatePct = zeros(numberOfScenarios,numberOfRetentionTargets);

for s = 1:numberOfScenarios
    attackedTP = activeThroughput(:,:,s);

    for rIndex = 1:numberOfRetentionTargets
        threshold = serviceRetentionTargets(rIndex) .* cleanTP;
        valid = isfinite(attackedTP) & isfinite(threshold) & cleanTP>0;

        if any(valid,"all")
            sloViolationRatePct(s,rIndex) = 100*mean(attackedTP(valid)<threshold(valid));
        else
            sloViolationRatePct(s,rIndex) = NaN;
        end
    end
end

% Optional absolute SLA violation rate if a justified threshold is supplied.
absoluteSLAViolationRatePct = nan(numberOfScenarios,1);
if isfinite(absoluteMinThroughputMbps)
    for s = 1:numberOfScenarios
        values = activeThroughput(:,:,s);
        valid = isfinite(values);
        absoluteSLAViolationRatePct(s) = ...
            100*mean(values(valid)<absoluteMinThroughputMbps);
    end
end

%% ========================================================================
% 11. Summary tables
% ========================================================================

cellSummaryTable = table( ...
    scenarioNames, ...
    populationSumThroughputEquivalentMbps, ...
    populationSumThroughputLossMbps, ...
    populationSumThroughputLossPct, ...
    roundRobinCellThroughputMbps, ...
    roundRobinCellThroughputLossMbps, ...
    roundRobinCellThroughputLossPct, ...
    p05ThroughputMbps, ...
    meanSINRLossAcrossUEsDb, ...
    meanCQILossAcrossUEs, ...
    meanBLERIncreaseAcrossUEs, ...
    ueLossGreaterThan1MbpsPct, ...
    ueLossGreaterThan5Pct, ...
    absoluteSLAViolationRatePct, ...
    'VariableNames',{ ...
    'Scenario', ...
    'PopulationSumTPEquivMbps', ...
    'PopulationSumTPLossMbps', ...
    'PopulationSumTPLossPct', ...
    'RoundRobinCellTPMbps', ...
    'RoundRobinCellTPLossMbps', ...
    'RoundRobinCellTPLossPct', ...
    'P05UserFrameThroughputMbps', ...
    'MeanSINRLossAcrossUEsDb', ...
    'MeanCQILossAcrossUEs', ...
    'MeanBLERIncreaseAcrossUEs', ...
    'UEsWithMoreThan1MbpsLossPct', ...
    'UEsWithMoreThan5PctLossPct', ...
    'AbsoluteSLAViolationRatePct'});

sloVariableNames = strings(1,numberOfRetentionTargets);
for rIndex = 1:numberOfRetentionTargets
    sloVariableNames(rIndex) = sprintf('Retain_%dPct',round(100*serviceRetentionTargets(rIndex)));
end

sloViolationTable = array2table(sloViolationRatePct, ...
    'VariableNames',cellstr(sloVariableNames));
sloViolationTable = addvars(sloViolationTable,scenarioNames,'Before',1,'NewVariableNames','Scenario');

% ------------------------------------------------------------------------
% Regression check against the attack-investigation table used in the paper.
% -------------------------------------------------------------------------
meanTPLossPerUE = mean(meanPerUEThroughputLoss,1,"omitnan").';
expectedAttackRows = (2:5).';
expectedMeanTPLossPerUE = [2.27;2.69;2.24;2.27];
expectedPopulationLossMbps = [45.40;53.79;44.89;45.40];
expectedPopulationLossPct = [11.24;13.31;11.11;11.24];
expectedRoundRobinLossMbps = [2.22;2.69;2.20;2.22];
expectedRoundRobinLossPct = [11.07;13.44;10.97;11.07];
expectedSINRLossDb = [1.34;1.96;1.34;1.39];
expectedBLERIncrease = [0.044;0.056;0.043;0.044];
expectedUE1MbpsPct = [50;70;50;50];
expectedUE5PctPct = [50;60;50;50];

assert(all(abs(meanTPLossPerUE(expectedAttackRows)-expectedMeanTPLossPerUE)<=0.02), ...
    "oranRIS:RQ1MeanTPLossRegression", ...
    "Canonical attack update changed the published mean TP loss/UE values.");
assert(all(abs(populationSumThroughputLossMbps(expectedAttackRows)-expectedPopulationLossMbps)<=0.05), ...
    "oranRIS:RQ1PopulationLossRegression", ...
    "Canonical attack update changed the published population-sum deficits.");
assert(all(abs(populationSumThroughputLossPct(expectedAttackRows)-expectedPopulationLossPct)<=0.05), ...
    "oranRIS:RQ1PopulationPctRegression", ...
    "Canonical attack update changed the published population-sum percentages.");
assert(all(abs(roundRobinCellThroughputLossMbps(expectedAttackRows)-expectedRoundRobinLossMbps)<=0.05), ...
    "oranRIS:RQ1RoundRobinLossRegression", ...
    "Canonical attack update changed the published round-robin losses.");
assert(all(abs(roundRobinCellThroughputLossPct(expectedAttackRows)-expectedRoundRobinLossPct)<=0.05), ...
    "oranRIS:RQ1RoundRobinPctRegression", ...
    "Canonical attack update changed the published round-robin percentages.");
assert(all(abs(meanSINRLossAcrossUEsDb(expectedAttackRows)-expectedSINRLossDb)<=0.03), ...
    "oranRIS:RQ1SINRRegression", ...
    "Canonical attack update changed the published mean SINR losses.");
assert(all(abs(meanBLERIncreaseAcrossUEs(expectedAttackRows)-expectedBLERIncrease)<=0.002), ...
    "oranRIS:RQ1BLERRegression", ...
    "Canonical attack update changed the published BLER increases.");
assert(all(abs(ueLossGreaterThan1MbpsPct(expectedAttackRows)-expectedUE1MbpsPct)<=0.1), ...
    "oranRIS:RQ1UE1MbpsRegression", ...
    "Canonical attack update changed the >1 Mbps UE fractions.");
assert(all(abs(ueLossGreaterThan5Pct(expectedAttackRows)-expectedUE5PctPct)<=0.1), ...
    "oranRIS:RQ1UE5PctRegression", ...
    "Canonical attack update changed the >5%% UE fractions.");

fprintf('\nCanonical attack regression check: PASS\n');

fprintf('\n============================================================\n');
fprintf(' CELL-LEVEL IMPACT SUMMARY\n');
fprintf('============================================================\n');
disp(cellSummaryTable)

fprintf('\n============================================================\n');
fprintf(' RELATIVE THROUGHPUT-SLO VIOLATION RATE (%%)\n');
fprintf('============================================================\n');
disp(sloViolationTable)

%% ========================================================================
% 12. Publication figures
% ========================================================================

attackDisplayNames = scenarioNames(2:end);
attackRoundRobinLoss = roundRobinCellThroughputLossMbps(2:end);
attackRoundRobinLossPct = roundRobinCellThroughputLossPct(2:end);

% Figure 1: scheduler-aware round-robin cell throughput loss.
fig1 = figure(Name="Round-Robin Cell U-RIS Throughput Loss",Color="w");
bar(attackRoundRobinLoss);
set(gca,'XTick',1:numel(attackDisplayNames),'XTickLabel',attackDisplayNames);
xtickangle(18);
ylabel('Round-robin cell throughput loss (Mbps)');
xlabel('Untrusted-RIS attack mode');
grid on
box off

for k = 1:numel(attackRoundRobinLoss)
    text(k,attackRoundRobinLoss(k),sprintf(' %.2f Mbps\n(%.1f%%)', ...
        attackRoundRobinLoss(k),attackRoundRobinLossPct(k)), ...
        'HorizontalAlignment','center','VerticalAlignment','bottom');
end

% Figure 2: SLO violation rate versus retained-throughput requirement.
fig2 = figure(Name="U-RIS Service Objective Violations",Color="w");
hold on
for s = 2:numberOfScenarios
    plot(100*serviceRetentionTargets,sloViolationRatePct(s,:),'-o', ...
        'DisplayName',scenarioNames(s),'LineWidth',1.2);
end
xlabel('Required throughput retention relative to clean link (%)');
ylabel('User-frame SLO violation rate (%)');
legend('Location','northwest');
grid on
box off
hold off

% Figure 3: per-UE throughput loss for each attack.
fig3 = figure(Name="Per-UE U-RIS Throughput Loss",Color="w");
bar(meanPerUEThroughputLoss(:,2:end),'grouped');
xlabel('UE index');
ylabel('Mean throughput loss (Mbps)');
legend(attackDisplayNames,'Location','best');
grid on
box off

%% ========================================================================
% 13. Save results
% ========================================================================

outputFolder = fullfile(projectRoot,"results","URIS_multiuser_impact");
if ~isfolder(outputFolder), mkdir(outputFolder); end

writetable(cellSummaryTable,fullfile(outputFolder,"URIS_multiuser_cell_summary.csv"));
writetable(sloViolationTable,fullfile(outputFolder,"URIS_multiuser_slo_violations.csv"));

perUE = table((1:numberOfUEs).',uePositions(1,:).',uePositions(2,:).',uePositions(3,:).', ...
    referenceBeamByUE, ...
    'VariableNames',{'UE','X_m','Y_m','Z_m','ServingBeam'});

for s = 1:numberOfScenarios
    safeName = matlab.lang.makeValidName(char(scenarioNames(s)));
    perUE.([safeName '_MeanTP_Mbps']) = meanPerUEThroughput(:,s);
    perUE.([safeName '_TPLoss_Mbps']) = meanPerUEThroughputLoss(:,s);
    perUE.([safeName '_SINRLoss_dB']) = meanPerUESINRLoss(:,s);
    perUE.([safeName '_CQILoss']) = meanPerUECQILoss(:,s);
    perUE.([safeName '_BLERIncrease']) = meanPerUEBLERIncrease(:,s);
end

writetable(perUE,fullfile(outputFolder,"URIS_multiuser_perUE_summary.csv"));

exportgraphics(fig1,fullfile(outputFolder,"URIS_roundrobin_cell_throughput_loss.pdf"),'ContentType','vector');
exportgraphics(fig2,fullfile(outputFolder,"URIS_slo_violation_curve.pdf"),'ContentType','vector');
exportgraphics(fig3,fullfile(outputFolder,"URIS_perUE_throughput_loss.pdf"),'ContentType','vector');

save(fullfile(outputFolder,"URIS_multiuser_impact.mat"), ...
    'cfg','uePositions','scenarioNames','serviceRetentionTargets','scheduledUEByFrame', ...
    'sinrDb','rsrpDbm','cqi','bler','throughputMbps','receivedPowerW', ...
    'cellSummaryTable','sloViolationTable','perUE');

fprintf('\n============================================================\n');
fprintf(' MULTI-USER VALIDATION COMPLETE\n');
fprintf('============================================================\n');
fprintf('Results saved in:\n%s\n',char(outputFolder));

%% ========================================================================
% LOCAL FUNCTIONS
% ========================================================================

function [surfaceAmplitude,propagationPhase] = calculateURISPathsLocal(channels,twin,cfg,beam)

numberOfURIS = size(cfg.untrustedRIS.positions,2);
surfaceAmplitude = zeros(numberOfURIS,1);
propagationPhase = zeros(numberOfURIS,1);
uePosition = double(channels.uePosition(:));

for surfaceIndex = 1:numberOfURIS
    risPosition = double(cfg.untrustedRIS.positions(:,surfaceIndex));

    [distanceORURIS,angleORUToRIS] = rangeangle(risPosition,cfg.position.oru);
    distanceRISUE = norm(uePosition-risPosition);

    directionToORU = cfg.position.oru-risPosition;
    directionToORU = directionToORU/max(norm(directionToORU),realmin("double"));

    directionToUE = uePosition-risPosition;
    directionToUE = directionToUE/max(norm(directionToUE),realmin("double"));

    normal = surfaceNormalLocal(cfg.untrustedRIS.orientationsDeg(:,surfaceIndex));
    orientationGain = sqrt(abs(dot(normal,directionToORU))*abs(dot(normal,directionToUE)));

    pathAmplitude = ...
        double(cfg.untrustedRIS.numElements(surfaceIndex)) * ...
        double(cfg.untrustedRIS.amplitudeEfficiency(surfaceIndex)) * ...
        double(cfg.untrustedRIS.reflectionGainLinear(surfaceIndex)) * ...
        orientationGain * ...
        db2mag(-fspl(distanceORURIS,cfg.lambda)) * ...
        db2mag(-fspl(distanceRISUE,cfg.lambda));

    steeringVector = twin.oruSteering(cfg.fc,angleORUToRIS);
    beamResponse = abs(twin.beamWeights(:,beam)'*steeringVector);

    surfaceAmplitude(surfaceIndex) = pathAmplitude*beamResponse;
    propagationPhase(surfaceIndex) = -2*pi*(distanceORURIS+distanceRISUE)/cfg.lambda;
end
end

function quantizedPhase = quantizePhaseLocal(desiredPhase,phaseCodebook)
desiredPhase = wrapPhaseLocal(desiredPhase);
candidateDifference = abs(angle(exp(1j*(phaseCodebook-desiredPhase))));
[~,bestIndex] = min(candidateDifference);
quantizedPhase = phaseCodebook(bestIndex);
end

function [bestControlPhase,bestPhysicalPhase,bestURISChannel,bestPower] = ...
    findWorstQuantizedPhaseForFrameLocal(legitimateChannel,surfaceAmplitude,propagationPhase,phaseCodebook)

numberOfURIS = numel(surfaceAmplitude);
numberOfStates = numel(phaseCodebook);
numberOfCombinations = numberOfStates^numberOfURIS;

bestPower = Inf;
bestControlPhase = zeros(numberOfURIS,1);
bestPhysicalPhase = zeros(numberOfURIS,1);
bestURISChannel = 0;

for combinationIndex = 0:numberOfCombinations-1
    stateIndex = decodeCombinationLocal(combinationIndex,numberOfStates,numberOfURIS);
    controlPhase = phaseCodebook(stateIndex+1);
    controlPhase = controlPhase(:);
    physicalPhase = wrapPhaseLocal(propagationPhase+controlPhase);
    candidateURISChannel = sum(surfaceAmplitude.*exp(1j*physicalPhase));
    candidateEffectiveChannel = legitimateChannel+candidateURISChannel;
    candidatePower = abs(candidateEffectiveChannel)^2;

    if candidatePower<bestPower
        bestPower = candidatePower;
        bestControlPhase = controlPhase;
        bestPhysicalPhase = physicalPhase;
        bestURISChannel = candidateURISChannel;
    end
end
end

function stateIndex = decodeCombinationLocal(combinationIndex,numberOfStates,numberOfURIS)
stateIndex = zeros(numberOfURIS,1);
value = combinationIndex;
for m = 1:numberOfURIS
    stateIndex(m) = mod(value,numberOfStates);
    value = floor(value/numberOfStates);
end
end

function metrics = evaluateComplexChannelLocal(effectiveChannel,twin,cfg)
receivedPowerW = cfg.radio.transmitPowerW*abs(effectiveChannel)^2;
denominatorPowerW = twin.noisePowerW+cfg.radio.interferencePowerW;
sinrLinear = receivedPowerW/max(denominatorPowerW,realmin("double"));
sinrDbValue = 10*log10(max(sinrLinear,realmin("double")));
linkKPM = deriveLinkKPMs(sinrDbValue,receivedPowerW,cfg.bandwidthHz,cfg);

metrics.receivedPowerW = receivedPowerW;
metrics.rsrpDbm = linkKPM.rsrpDbm;
metrics.sinrDb = linkKPM.sinrDb;
metrics.cqi = linkKPM.cqi;
metrics.bler = linkKPM.bler;
metrics.throughputMbps = linkKPM.throughputMbps;
end

function [sinrDbValue,rsrpDbmValue,cqiValue,blerValue,throughputValue,powerValue] = ...
    unpackMetricsLocal(metrics)
sinrDbValue = metrics.sinrDb;
rsrpDbmValue = metrics.rsrpDbm;
cqiValue = metrics.cqi;
blerValue = metrics.bler;
throughputValue = metrics.throughputMbps;
powerValue = metrics.receivedPowerW;
end

function phaseOut = wrapPhaseLocal(phaseIn)
phaseOut = mod(phaseIn+pi,2*pi)-pi;
end

function normal = surfaceNormalLocal(orientationDeg)
orientationDeg = double(orientationDeg(:));
yaw = deg2rad(orientationDeg(1));
pitch = deg2rad(orientationDeg(2));
roll = deg2rad(orientationDeg(3));

rotationZ = [cos(yaw) -sin(yaw) 0; sin(yaw) cos(yaw) 0; 0 0 1];
rotationY = [cos(pitch) 0 sin(pitch); 0 1 0; -sin(pitch) 0 cos(pitch)];
rotationX = [1 0 0; 0 cos(roll) -sin(roll); 0 sin(roll) cos(roll)];

normal = rotationZ*rotationY*rotationX*[1;0;0];
normal = normal/max(norm(normal),realmin("double"));
end
