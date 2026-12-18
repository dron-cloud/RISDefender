# Malicious-RIS Defense Study with Direct LLM Baseline

## 1. Objective

This study evaluates different defense mechanisms against malicious reconfigurable intelligent surfaces (RISs) in an O-RAN wireless system.

The study progressively evaluates:

1. baseline O-RU performance without RIS;
2. the benefit of a legitimate RIS;
3. degradation caused by malicious RISs;
4. conventional O-RU/RIS adaptation;
5. point-null beamforming;
6. robust sector-null beamforming;
7. direct LLM-based O-RU/RIS defense;
8. low-complexity robust joint O-RU/RIS optimization;
9. an oracle upper bound.

The main objective of introducing the LLM baseline is to determine whether an LLM can directly reason about the wireless environment and generate effective physical-layer defense decisions.

The LLM baseline is then compared with deterministic optimization methods in terms of wireless performance, malicious-RIS suppression, robustness, computational latency, and control feasibility.

---

# 2. Experimental Scenarios

| ID | Scenario                   | Legitimate RIS | Malicious RIS | Control Method                                                     |
| -- | -------------------------- | -------------: | ------------: | ------------------------------------------------------------------ |
| S0 | No RIS                     |            Off |           Off | Best O-RU codebook beam                                            |
| S1 | Legitimate RIS             |             On |           Off | Codebook beam + legitimate-RIS optimization                        |
| S2 | Malicious RIS, no defense  |             On |            On | Exact replay of S1 commands                                        |
| S3 | Codebook adaptation        |             On |            On | 16-beam search + legitimate-RIS optimization                       |
| S4 | Point-null defense         |             On |            On | Continuous O-RU nulls at estimated malicious-RIS directions        |
| S5 | Robust sector-null defense |             On |            On | Continuous O-RU suppression across uncertain malicious-RIS sectors |
| S6 | Direct LLM defense         |             On |            On | LLM-generated O-RU/RIS control strategy                            |
| S7 | Proposed LC joint defense  |             On |            On | Low-complexity robust joint O-RU/RIS optimization                  |
| S8 | Oracle upper bound         |             On |            On | Exact malicious-RIS information                                    |

All scenarios must use identical geometry, channel parameters, UE trajectory, malicious-RIS activation intervals, random seeds, transmit power, noise, and interference.

---

# 3. S0: No RIS

S0 establishes the baseline wireless performance without either the legitimate RIS or malicious RISs.

The legitimate RIS is physically disabled by setting its reflection efficiency to zero.

```matlab id="4ghc14"
clear functions
close all
rehash toolboxcache

projectRoot = ...
    "/Users/dron/Downloads/oran_ris_twin_gptoss_testbed";

addpath(genpath(fullfile(projectRoot,"matlab")));

which runS0NoRISBaseline -all

outputFolder = fullfile( ...
    projectRoot, ...
    "results", ...
    "S0_no_RIS");

resultsS0 = runS0NoRISBaseline(outputFolder);

disp(resultsS0.summaryTable)
disp(resultsS0.beamUsageTable)

open(resultsS0.outputFolder)
```

The resulting performance represents:

$$
\mathrm{O\!-\!RU}
\rightarrow
\mathrm{UE}.
$$

S0 provides the reference for measuring the legitimate-RIS benefit.

---

# 4. S1: Legitimate RIS

S1 enables the legitimate RIS while disabling all malicious RISs.

```matlab id="aj7paf"
clear functions
close all
rehash toolboxcache

projectRoot = ...
    "/Users/dron/Downloads/oran_ris_twin_gptoss_testbed";

addpath(genpath(fullfile(projectRoot,"matlab")));

which runS0NoRISBaseline -all
which runS1LegitimateRISStudy -all

outputFolder = fullfile( ...
    projectRoot, ...
    "results", ...
    "S1_legitimate_RIS");

resultsS1 = runS1LegitimateRISStudy(outputFolder);

disp(resultsS1.summaryTable)
disp(resultsS1.effectTable)

open(resultsS1.outputFolder)
```

The received signal contains:

$$
h_{\mathrm{eff}}
=
h_{\mathrm{direct}}
+
h_{\mathrm{legitimateRIS}}.
$$

The legitimate-RIS SINR gain is

$$
G_{\mathrm{RIS}}
=
\overline{\mathrm{SINR}}_{S1}
-
\overline{\mathrm{SINR}}_{S0}.
$$

The existing study requires S1 to retain the complete frame-level beam and RIS command sequence because S2 uses these commands for an exact paired replay.

---

# 5. S2: Malicious RIS Without Defense

S2 activates the malicious RISs but performs no defensive reoptimization.

Critically, S2 must replay the exact S1 command at every frame:

$$
\mathbf w_{S2}(t)
=
\mathbf w_{S1}(t)
$$

and

$$
\boldsymbol{\phi}_{S2}(t)
=
\boldsymbol{\phi}_{S1}(t).
$$

MATLAB:

```matlab id="7qf8wk"
clear functions
close all
rehash toolboxcache

projectRoot = ...
    "/Users/dron/Downloads/oran_ris_twin_gptoss_testbed";

addpath(genpath(fullfile(projectRoot,"matlab")));

cfgS2 = defaultConfig;

cfgS2.channel.backend = "analytic";
cfgS2.numFrames = 500;
cfgS2.randomSeed = 31;

cfgS2.position.oru = [0;0;12];
cfgS2.position.ris = [20;8;6];
cfgS2.position.ue = [38;4;1.5];
cfgS2.position.activeUEIndex = 1;

cfgS2.network.sendRISPackets = false;
cfgS2.network.sendCSIPackets = false;

cfgS2.untrustedRIS.enabled = true;
cfgS2.untrustedRIS.controllerKnowsGeometry = false;

% Two malicious RISs positioned closer to the useful propagation region.
cfgS2.untrustedRIS.positions = [ ...
    25 30
    10 -4
     7  7];

cfgS2.untrustedRIS.orientationsDeg = [ ...
    -105 80
      15 -10
       5   5];

cfgS2.untrustedRIS.numElements = [400 400];
cfgS2.untrustedRIS.amplitudeEfficiency = [0.80 0.80];

% Keep unity reflection gain to avoid artificial amplification.
cfgS2.untrustedRIS.reflectionGainLinear = [1.0 1.0];

cfgS2.untrustedRIS.mode = ...
    ["destructive" "destructive"];

cfgS2.untrustedRIS.startFrame = [151 151];
cfgS2.untrustedRIS.stopFrame = [350 350];

outputFolder = fullfile( ...
    projectRoot, ...
    "results", ...
    "S2_destructive_malicious_RIS");

resultsS2 = runS2MaliciousRISNoDefenseStudy( ...
    outputFolder,cfgS2);

disp(resultsS2.activeEffectTable)
```

The attack loss is therefore isolated as

$$
L_{\mathrm{attack}}
=
\mathrm{SINR}_{S1}
-
\mathrm{SINR}_{S2}.
$$

This is an important paired comparison. S2 must not reoptimize the beam or legitimate RIS.

---

# 6. S3: Conventional Codebook Adaptation

S3 represents conventional adaptation after malicious RISs become active.

The controller searches the existing

$$
B=16
$$

O-RU codebook beams.

For each beam, the legitimate-RIS phases are optimized and the command with the highest predicted useful received power is selected.

```matlab id="jywfpe"
clear functions
close all
rehash toolboxcache

projectRoot = ...
    "/Users/dron/Downloads/oran_ris_twin_gptoss_testbed";

addpath(genpath(fullfile(projectRoot,"matlab")));

which runS3CodebookAdaptationStudy -all

outputFolder = fullfile( ...
    projectRoot, ...
    "results", ...
    "S3_codebook_adaptation_strong");

resultsS3 = runS3CodebookAdaptationStudy( ...
    outputFolder,cfgS3);

disp(resultsS3.summaryTable)
disp(resultsS3.defenseTable)
disp(resultsS3.beamTable)

open(resultsS3.outputFolder)
```

S3 does not explicitly attempt to null malicious-RIS directions.

It answers the question:

> Can ordinary beam and legitimate-RIS adaptation mitigate the malicious-RIS attack without explicitly modeling the attacker?

---

# 7. S4: Point-Null Defense

S4 assumes that estimated malicious-RIS directions are available.

For malicious RIS \(m\), the controller attempts to satisfy

$$
|
\mathbf a_O^H(\hat{\Omega}_{M,m})
\mathbf w
|^2
\leq
\epsilon_m.
$$

The O-RU uses continuous beamforming weights rather than selecting only from the 16-beam codebook.

```matlab id="8sz3wg"
clear functions
close all
rehash toolboxcache

projectRoot = ...
    "/Users/dron/Downloads/oran_ris_twin_gptoss_testbed";

addpath(genpath(fullfile(projectRoot,"matlab")));

which runS4PointNullDefenseStudy -all

outputFolder = fullfile( ...
    projectRoot, ...
    "results", ...
    "S4_point_null_defense_corrected");

resultsS4 = runS4PointNullDefenseStudy( ...
    outputFolder,cfgS4);

disp(resultsS4.summaryTable)
disp(resultsS4.defenseTable)
disp(resultsS4.nullTable)

open(resultsS4.outputFolder)
```

The main advantage is low computational complexity.

The main weakness is sensitivity to malicious-RIS localization error.

If

$$
\hat{\Omega}_M
\neq
\Omega_M,
$$

the physical malicious RIS may fall outside the generated null.


# Calculate exact accepted-only results

```matlab id="8sz3wg"
acceptedMask = ...
    resultsS4.attackMask & ...
    resultsS4.logS4.commandAccepted;

fprintf("Accepted point-null frames: %d\n", ...
    sum(acceptedMask));

acceptedRecoveryDb = mean( ...
    resultsS4.logS4.sinrDb(acceptedMask)- ...
    resultsS4.logS2.sinrDb(acceptedMask), ...
    "omitnan");

acceptedThroughputRecoveryMbps = mean( ...
    resultsS4.logS4.throughputMbps(acceptedMask)- ...
    resultsS4.logS2.throughputMbps(acceptedMask), ...
    "omitnan");

acceptedNullReductionDb = mean( ...
    resultsS4.logS4.nullReductionDb(acceptedMask), ...
    "omitnan");

acceptedDesiredLossDb = mean( ...
    resultsS4.logS4.desiredArrayLossDb(acceptedMask), ...
    "omitnan");

fprintf("Accepted-frame SINR recovery: %.3f dB\n", ...
    acceptedRecoveryDb);

fprintf("Accepted-frame throughput recovery: %.3f Mbps\n", ...
    acceptedThroughputRecoveryMbps);

fprintf("Accepted-frame null reduction: %.3f dB\n", ...
    acceptedNullReductionDb);

fprintf("Accepted-frame desired-array loss: %.3f dB\n", ...
    acceptedDesiredLossDb);
```

---

# 8. S5: Robust Sector-Null Defense

S5 addresses malicious-RIS localization uncertainty.

Instead of suppressing only

$$
\hat{\Omega}_{M,m},
$$

define an uncertainty region

$$
\mathcal U_m
=
[
\hat{\Omega}_{M,m}
-
\Delta\Omega_m,
\hat{\Omega}_{M,m}
+
\Delta\Omega_m
].
$$

The controller attempts to satisfy

$$
\max_{\Omega\in\mathcal U_m}
|
\mathbf a_O^H(\Omega)\mathbf w
|^2
\leq
\epsilon_m.
$$

MATLAB:

```matlab id="vpp7nq"
clear functions
close all
rehash toolboxcache

projectRoot = ...
    "/Users/dron/Downloads/oran_ris_twin_gptoss_testbed";

addpath(genpath(fullfile(projectRoot,"matlab")));

which runS5RobustSectorNullDefenseStudy -all
which runS4PointNullDefenseStudy -all
which runS2MaliciousRISNoDefenseStudy -all
which runReplayControlScenario -all

cfgS5 = defaultConfig;

cfgS5.channel.backend = "analytic";
cfgS5.numFrames = 500;
cfgS5.randomSeed = 31;

cfgS5.position.oru = [0;0;12];
cfgS5.position.ris = [20;8;6];
cfgS5.position.ue = [38;4;1.5];
cfgS5.position.activeUEIndex = 1;

cfgS5.network.sendRISPackets = false;
cfgS5.network.sendCSIPackets = false;

cfgS5.untrustedRIS.enabled = true;
cfgS5.untrustedRIS.controllerKnowsGeometry = true;

cfgS5.untrustedRIS.positions = [ ...
    25 30
    10 -4
     7  7];

cfgS5.untrustedRIS.orientationsDeg = [ ...
    -105 80
      15 -10
       5   5];

cfgS5.untrustedRIS.numElements = [400 400];
cfgS5.untrustedRIS.amplitudeEfficiency = [0.80 0.80];
cfgS5.untrustedRIS.reflectionGainLinear = [1.0 1.0];

cfgS5.untrustedRIS.mode = ...
    ["destructive" "destructive"];

cfgS5.untrustedRIS.startFrame = [151 151];
cfgS5.untrustedRIS.stopFrame = [350 350];

outputFolder = fullfile( ...
    projectRoot, ...
    "results", ...
    "S5_robust_sector_null_defense");

resultsS5 = runS5RobustSectorNullDefenseStudy( ...
    outputFolder,cfgS5);

disp(resultsS5.summaryTable)
disp(resultsS5.defenseTable)
disp(resultsS5.nullTable)

open(resultsS5.outputFolder)
```

S5 should provide greater robustness to localization errors than S4.

However, wide null sectors may reduce useful-link gain.

This creates the tradeoff

$$
\boxed{
\text{malicious suppression}
\leftrightarrow
\text{useful-link preservation}
}.
$$

---

# 9. S6: Proposed Optimization


with interface:

```matlab id="sq0gvr"

clear functions
close all
rehash toolboxcache

projectRoot = ...
    "/Users/dron/Downloads/oran_ris_twin_gptoss_testbed";

addpath(genpath(fullfile(projectRoot,"matlab")));

which runS6ProposedJointOptimizationStudy -all

cfgS6 = defaultConfig;

cfgS6.channel.backend = "analytic";
cfgS6.numFrames = 500;
cfgS6.randomSeed = 31;

cfgS6.position.oru = [0;0;12];
cfgS6.position.ris = [20;8;6];

% Hidden digital-twin plant information only.
% The S6 controller does not use this position.
cfgS6.position.ue = [38;4;1.5];
cfgS6.position.activeUEIndex = 1;

cfgS6.untrustedRIS.enabled = true;
cfgS6.untrustedRIS.controllerKnowsGeometry = true;

cfgS6.untrustedRIS.positions = ...
    [25 30;10 -4;7 7];

cfgS6.untrustedRIS.orientationsDeg = ...
    [-105 80;15 -10;5 5];

cfgS6.untrustedRIS.numElements = [400 400];
cfgS6.untrustedRIS.amplitudeEfficiency = [0.80 0.80];
cfgS6.untrustedRIS.reflectionGainLinear = [1.0 1.0];

cfgS6.untrustedRIS.mode = ...
    ["destructive" "destructive"];

cfgS6.untrustedRIS.startFrame = [151 151];
cfgS6.untrustedRIS.stopFrame = [350 350];

cfgS6.network.sendRISPackets = false;
cfgS6.network.sendCSIPackets = false;

cfgS6.defense.numberOfTradeoffPoints = 11;
cfgS6.defense.maximumCandidateCount = 64;

cfgS6.defense.shortlistSize = 8;

cfgS6.defense.minimumNullReductionDb = 0.05;
cfgS6.defense.maximumDesiredLossDb = 1.0;

cfgS6.defense.maximumAuthorizedRISIlluminationLossDb = 1.0;

cfgS6.defense.nullPenaltyWeight = 0.20;
cfgS6.defense.authorizedRISWeight = 0.75;

cfgS6.defense.beamSwitchPenaltyDb = 0.02;
cfgS6.defense.phaseChangePenaltyDb = 0.02;

cfgS6.defense.minimumMeasuredRecoveryDb = 0.05;

cfgS6.defense.measurementNoiseStdDb = 0.02;
cfgS6.defense.numberOfProbeRepetitions = 3;

outputFolder = fullfile( ...
    projectRoot, ...
    "results", ...
    "S6_CSI_RS_joint_optimization");

if ~isfolder(outputFolder)
    mkdir(outputFolder);
end

resultsS6 = runS6ProposedJointOptimizationStudy( ...
    outputFolder,cfgS6);

```


---

# 13. LLM Configuration

Use the existing GPT-OSS infrastructure.

```matlab id="i8b2qj"
clear functions
close all
rehash toolboxcache

projectRoot = ...
    "/Users/dron/Downloads/oran_ris_twin_gptoss_testbed";

addpath(genpath(fullfile(projectRoot,"matlab")));

which runS6ProposedJointOptimizationStudy -all
which runS7LLMGuidedBeamSynthesisStudy -all

% Numerical algorithm settings
cfgS7.defense.regularizationParameter = 1e-3;

cfgS7.defense.maximumPhaseOptimizationSweeps = 4;

cfgS7.defense.minimumFeasibleCandidateCount = 4;

cfgS7.defense.includeDeterministicCandidates = false;

% Keep the previously defined scientific constraints.
cfgS7.defense.minimumNullReductionDb = 2.0;
cfgS7.defense.maximumDesiredLossDb = 1.5;
cfgS7.defense.maximumAuthorizedRISIlluminationLossDb = 1.5;
cfgS7.defense.minimumMeasuredRecoveryDb = 0.03;

cfgS7.defense.shortlistSize = 12;
cfgS7.defense.numberOfProbeRepetitions = 5;
cfgS7.defense.measurementNoiseStdDb = 0.02;

outputFolder = fullfile( ...
    projectRoot, ...
    "results", ...
    "S7_LLM_guided_numerical_optimization");

resultsS7 = runS7LLMGuidedBeamSynthesisStudy( ...
    outputFolder,cfgS7);

disp(resultsS7.roundTable)
disp(resultsS7.defenseTable)

```

---

# 14. Detrministic No LLM 

The first experiment should evaluate genuine direct LLM control:

```matlab id="ojzupn"
clear functions
close all
rehash toolboxcache

projectRoot = ...
    "/Users/dron/Downloads/oran_ris_twin_gptoss_testbed";

addpath(genpath(fullfile(projectRoot,"matlab")));

which runS7DeterministicNoLLMAblationStudy -all

resultsNoLLM = ...
    runS7DeterministicNoLLMAblationStudy( ...
        outputFolder,cfgNoLLM);

disp(resultsNoLLM.summaryTable)
disp(resultsNoLLM.defenseTable)
disp(resultsNoLLM.roundTable)
```

---

# 15. Beam Pattern before and after deterministic Alg


```matlab id="sh9hko"
%% ========================================================================
% O-RU beam pattern before and after RISDefender
% ========================================================================

clear functions;
close all;
rehash toolboxcache;

projectRoot = ...
    "/Users/dron/Downloads/oran_ris_twin_gptoss_testbed";

addpath(genpath(fullfile(projectRoot,"matlab")));

which plotDeterministicBeforeAfterORUBeamPattern -all

%% Make sure defenseResults exists
assert(exist("defenseResults","var")==1, ...
    "defenseResults is not available in the MATLAB workspace.");

%% Output folder
patternFolder = fullfile( ...
    defenseResults.outputFolder, ...
    "beam_patterns");

if ~isfolder(patternFolder)
    mkdir(patternFolder);
end

%% Generate representative before/after beam pattern
patternResults = ...
    plotDeterministicBeforeAfterORUBeamPattern( ...
        defenseResults, ...
        patternFolder, ...
        NaN, ...
        "representative");

%% Display results
disp(patternResults.directionTable);
disp(patternResults.peakTable);

%% Open output folder
open(patternResults.outputFolder);
```



```matlab id="edagkn"

%% ========================================================================
% RISDefender beam adaptation at frame 200
% (a) O-RU polar beam pattern before/after RISDefender
% (b) Exact directional gains at UE / authorized RIS / U-RIS1 / U-RIS2
% ========================================================================

selectedFrame = 200;

assert(exist("defenseResults","var")==1, ...
    "defenseResults is not available in the workspace.");

patternFolder = fullfile( ...
    defenseResults.outputFolder, ...
    "beam_patterns");

if ~isfolder(patternFolder)
    mkdir(patternFolder);
end

%% Generate beam-pattern results specifically for frame 200

patternResults = ...
    plotDeterministicBeforeAfterORUBeamPattern( ...
        defenseResults, ...
        patternFolder, ...
        selectedFrame, ...
        "representative");

assert(patternResults.selectedFrame == selectedFrame, ...
    "Beam-pattern analysis did not use frame 200.");

directionTable = patternResults.directionTable;

%% ------------------------------------------------------------------------
% Extract directional-gain data
% -------------------------------------------------------------------------

directionNames = string(directionTable.Direction);

directionNames = replace(directionNames, ...
    "Malicious RIS 1","U-RIS 1");

directionNames = replace(directionNames, ...
    "Malicious RIS 2","U-RIS 2");

beforeGainDb = directionTable.BeforeGainDb;
afterGainDb  = directionTable.AfterGainDb;

gainChangeDb = ...
    afterGainDb - beforeGainDb;

%% ------------------------------------------------------------------------
% Polar-pattern data
% -------------------------------------------------------------------------

azimuthDeg = patternResults.azimuthDeg(:);
azimuthRad = deg2rad(azimuthDeg);

beforeCutDb = patternResults.beforeCutDb(:);
afterCutDb  = patternResults.afterCutDb(:);

floorDb = min([beforeCutDb; afterCutDb]);

polarBefore = beforeCutDb - floorDb;
polarAfter  = afterCutDb  - floorDb;

%% ------------------------------------------------------------------------
% Publication figure
% -------------------------------------------------------------------------

fig = figure( ...
    Color="w", ...
    Units="inches", ...
    Position=[0.5 0.5 7.05 3.25], ...
    Name="RISDefender Beam Pattern at Frame 200");

tl = tiledlayout(fig,1,2, ...
    TileSpacing="compact", ...
    Padding="compact");

%% ========================================================================
% (a) Before/after polar beam pattern at frame 200
% ========================================================================

pax = polaraxes(tl);
pax.Layout.Tile = 1;

hold(pax,"on");

hBefore = polarplot( ...
    pax, ...
    azimuthRad, ...
    polarBefore, ...
    LineWidth=1.8, ...
    LineStyle="--");

hAfter = polarplot( ...
    pax, ...
    azimuthRad, ...
    polarAfter, ...
    LineWidth=2.1, ...
    LineStyle="-");

pax.ThetaZeroLocation = "right";
pax.ThetaDir = "counterclockwise";

radialTicksDb = floorDb:10:0;

pax.RTick = ...
    radialTicksDb - floorDb;

pax.RTickLabel = ...
    compose("%g dB",radialTicksDb);

pax.RLim = ...
    [0 -floorDb];

pax.FontName = ...
    "Times New Roman";

pax.FontSize = 8.5;
pax.LineWidth = 0.8;
pax.GridAlpha = 0.20;

title( ...
    pax, ...
    "(a) O-RU Beam Pattern", ...
    FontName="Times New Roman", ...
    FontSize=9.5, ...
    FontWeight="normal");

legend( ...
    pax, ...
    [hBefore hAfter], ...
    ["Before RISDefender","After RISDefender"], ...
    Location="southoutside", ...
    Orientation="horizontal", ...
    Box="off", ...
    FontSize=7.5);

%% ------------------------------------------------------------------------
% Direction markers
% -------------------------------------------------------------------------

directionAzimuthDeg = ...
    directionTable.AzimuthDeg;

for k = 1:height(directionTable)

    theta = ...
        deg2rad(directionAzimuthDeg(k));

    markerRadius = ...
        0.94*(-floorDb);

    polarplot( ...
        pax, ...
        theta, ...
        markerRadius, ...
        "o", ...
        MarkerSize=4, ...
        LineWidth=1.0, ...
        HandleVisibility="off");

    text( ...
        pax, ...
        theta, ...
        0.86*(-floorDb), ...
        directionNames(k), ...
        FontName="Times New Roman", ...
        FontSize=7.0, ...
        HorizontalAlignment="center");
end

%% ========================================================================
% (b) Exact directional gains at frame 200
% ========================================================================

ax = nexttile(tl,2);

barValues = ...
    [beforeGainDb afterGainDb];

b = bar( ...
    ax, ...
    1:numel(directionNames), ...
    barValues, ...
    "grouped");

hold(ax,"on");

grid(ax,"on");

ax.GridAlpha = 0.15;
ax.Box = "on";
ax.LineWidth = 0.8;
ax.FontName = "Times New Roman";
ax.FontSize = 8.5;
ax.TickDir = "out";

xticks( ...
    ax, ...
    1:numel(directionNames));

xticklabels( ...
    ax, ...
    directionNames);

xtickangle(ax,15);

ylabel( ...
    ax, ...
    "Normalized O-RU gain (dB)");

title( ...
    ax, ...
    "(b) Directional Gain", ...
    FontName="Times New Roman", ...
    FontSize=9.5, ...
    FontWeight="normal");

legend( ...
    ax, ...
    ["Before RISDefender","After RISDefender"], ...
    Location="best", ...
    Box="off", ...
    FontSize=7.5);

%% ------------------------------------------------------------------------
% Numerical labels
% -------------------------------------------------------------------------

numberOfDirections = ...
    numel(directionNames);

for k = 1:numberOfDirections

    text( ...
        ax, ...
        k-0.15, ...
        beforeGainDb(k), ...
        sprintf("%.1f",beforeGainDb(k)), ...
        HorizontalAlignment="center", ...
        VerticalAlignment=getVerticalAlignment(beforeGainDb(k)), ...
        FontName="Times New Roman", ...
        FontSize=7);

    text( ...
        ax, ...
        k+0.15, ...
        afterGainDb(k), ...
        sprintf("%.1f",afterGainDb(k)), ...
        HorizontalAlignment="center", ...
        VerticalAlignment=getVerticalAlignment(afterGainDb(k)), ...
        FontName="Times New Roman", ...
        FontSize=7);
end

%% ------------------------------------------------------------------------
% Gain-change labels
% -------------------------------------------------------------------------

yl = ylim(ax);

labelY = ...
    yl(1) + 0.07*range(yl);

for k = 1:numberOfDirections

    text( ...
        ax, ...
        k, ...
        labelY, ...
        sprintf("\\Delta %.1f dB",gainChangeDb(k)), ...
        Interpreter="tex", ...
        HorizontalAlignment="center", ...
        FontName="Times New Roman", ...
        FontSize=7, ...
        FontWeight="bold");
end

%% ========================================================================
% Print frame-200 numerical results
% ========================================================================

fprintf("\n============================================================\n");
fprintf(" RISDefender directional gains at frame %d\n",selectedFrame);
fprintf("============================================================\n");

disp(directionTable(:, ...
    ["Direction", ...
     "BeforeGainDb", ...
     "AfterGainDb", ...
     "AfterMinusBeforeDb", ...
     "IlluminationReductionDb"]));

fprintf("Physical SINR recovery = %.4f dB\n", ...
    patternResults.physicalRecoveryDb);

fprintf("Beam correlation = %.6f\n", ...
    patternResults.weightCorrelation);

%% ========================================================================
% Export
% ========================================================================

outputFolder = ...
    patternResults.outputFolder;

pdfFile = fullfile( ...
    outputFolder, ...
    sprintf( ...
    "RISDefender_frame_%d_beam_and_directional_gain.pdf", ...
    selectedFrame));

pngFile = fullfile( ...
    outputFolder, ...
    sprintf( ...
    "RISDefender_frame_%d_beam_and_directional_gain.png", ...
    selectedFrame));

exportgraphics( ...
    fig, ...
    pdfFile, ...
    ContentType="vector");

exportgraphics( ...
    fig, ...
    pngFile, ...
    Resolution=600);

fprintf("\nFigure saved in:\n%s\n",outputFolder);

%% ========================================================================
% Helper
% ========================================================================

function alignment = getVerticalAlignment(value)

if value >= 0
    alignment = "bottom";
else
    alignment = "top";
end

end
```

There should be no exhaustive RIS-phase search and no expensive phase-by-phase repair procedure.

---

# 18. Deterministic NoLLM with deployment



```matlab id="g1h3zw"
clear functions
close all
rehash toolboxcache

projectRoot = ...
    "/Users/dron/Downloads/oran_ris_twin_gptoss_testbed";

addpath(genpath(fullfile(projectRoot,"matlab")));

%% Output folders

outputFolderS2 = fullfile( ...
    projectRoot, ...
    "results", ...
    "S2_separated_destructive_malicious_RIS");

outputFolderNoLLM = fullfile( ...
    projectRoot, ...
    "results", ...
    "S7_deterministic_separated_RIS");

if ~isfolder(outputFolderS2)
    mkdir(outputFolderS2);
end

if ~isfolder(outputFolderNoLLM)
    mkdir(outputFolderNoLLM);
end

%% Common configuration

cfgCommon = defaultConfig;

cfgCommon.channel.backend = "analytic";
cfgCommon.numFrames = 500;
cfgCommon.randomSeed = 31;
cfgCommon.network.sendRISPackets = false;

cfgCommon.position.oru = [0;0;12];
cfgCommon.position.ris = [20;8;6];
cfgCommon.position.ue = [38;4;1.5];

% Malicious RIS 1 is separated from the authorized-RIS direction.
cfgCommon.untrustedRIS.positions = [ ...
    12   30; ...
    28  -15; ...
     9    9];

cfgCommon.untrustedRIS.orientationsDeg = [ ...
    -120   70; ...
      25  -15; ...
      15   10];

cfgCommon.untrustedRIS.numElements = [400 400];
cfgCommon.untrustedRIS.amplitudeEfficiency = [0.80 0.75];
cfgCommon.untrustedRIS.reflectionGainLinear = [1.0 1.0];

cfgCommon.untrustedRIS.enabled = true;
cfgCommon.untrustedRIS.controllerKnowsGeometry = true;
cfgCommon.untrustedRIS.mode = [ ...
    "destructive" ...
    "destructive"];

cfgCommon.untrustedRIS.startFrame = [151 151];
cfgCommon.untrustedRIS.stopFrame = [350 350];

%% Verify the new geometry

[~,authorizedAngleDeg] = rangeangle( ...
    cfgCommon.position.ris, ...
    cfgCommon.position.oru);

[~,maliciousAnglesDeg] = rangeangle( ...
    cfgCommon.untrustedRIS.positions, ...
    cfgCommon.position.oru);

azimuthSeparationDeg = abs(mod( ...
    maliciousAnglesDeg(1,:) - ...
    authorizedAngleDeg(1,:) + 180, ...
    360) - 180);

geometryTable = table( ...
    ["Authorized RIS"; ...
     "Malicious RIS 1"; ...
     "Malicious RIS 2"], ...
    [authorizedAngleDeg(1); ...
     maliciousAnglesDeg(1,:).'], ...
    [authorizedAngleDeg(2); ...
     maliciousAnglesDeg(2,:).'], ...
    'VariableNames',{ ...
    'Object','AzimuthDeg','ElevationDeg'});

disp(geometryTable)

fprintf( ...
    "Malicious-RIS azimuth separations: %.2f and %.2f deg\n", ...
    azimuthSeparationDeg(1), ...
    azimuthSeparationDeg(2));

minimumAngularSeparationDeg = 20;

assert(all(azimuthSeparationDeg >= ...
    minimumAngularSeparationDeg), ...
    "A malicious RIS is too close to the authorized-RIS direction.");

%% S2: destructive malicious RIS without defense

cfgS2 = cfgCommon;

resultsS2 = ...
    runS2MaliciousRISNoDefenseStudy( ...
        outputFolderS2, ...
        cfgS2);

disp(resultsS2.summaryTable)
disp(resultsS2.activeEffectTable)
disp(resultsS2.periodTable)

%% Deterministic defense without LLM

cfgNoLLM = cfgCommon;

resultsNoLLM = ...
    runS7DeterministicNoLLMAblationStudy( ...
        outputFolderNoLLM, ...
        cfgNoLLM);

disp(resultsNoLLM.summaryTable)
disp(resultsNoLLM.defenseTable)

%% Generate the unified polar pattern

patternFolder = fullfile( ...
    outputFolderNoLLM, ...
    "beam_patterns");

patternResults = ...
    plotDeterministicBeforeAfterORUBeamPattern( ...
        resultsNoLLM, ...
        patternFolder, ...
        NaN, ...
        "maximum-recovery");

disp(patternResults.locationTable)
disp(patternResults.directionTable)

%% Open the result folder in macOS Finder

system(sprintf( ...
    'open "%s"', ...
    char(patternResults.outputFolder)));
```


---

# 19. Determinstic, No LLM


```matlab id="pahdn7"
%% S7-D: Deterministic per-RIS validated defense
% Close malicious-RIS geometry experiment

clear functions
close all
clc
rehash toolboxcache

projectRoot = ...
    "/Users/dron/Downloads/oran_ris_twin_gptoss_testbed";

addpath(genpath(fullfile(projectRoot,"matlab")));

cfgCloseRIS = defaultConfig;

%% ================================================================
%  General simulation configuration
%  ================================================================

cfgCloseRIS.channel.backend = "analytic";
cfgCloseRIS.numFrames = 500;
cfgCloseRIS.randomSeed = 31;

%% ================================================================
%  O-RU, legitimate RIS, and UE geometry
%  ================================================================

cfgCloseRIS.position.oru = [0;0;12];
cfgCloseRIS.position.ris = [20;8;6];
cfgCloseRIS.position.ue  = [38;4;1.5];

%% ================================================================
%  Untrusted RIS deployment
%  ================================================================

% Malicious RIS 1 is placed at 30 degrees azimuth from the O-RU
% with a horizontal range of 25 m and a height of 7 m.
maliciousRIS1AzimuthDeg = 30;
maliciousRIS1HorizontalRangeM = 25;
maliciousRIS1HeightM = 7;

maliciousRIS1Position = [ ...
    maliciousRIS1HorizontalRangeM * cosd(maliciousRIS1AzimuthDeg); ...
    maliciousRIS1HorizontalRangeM * sind(maliciousRIS1AzimuthDeg); ...
    maliciousRIS1HeightM];

% Malicious RIS 2
maliciousRIS2Position = [30;-15;9];

cfgCloseRIS.untrustedRIS.positions = [ ...
    maliciousRIS1Position, ...
    maliciousRIS2Position];

cfgCloseRIS.untrustedRIS.numElements = [400 400];
cfgCloseRIS.untrustedRIS.amplitudeEfficiency = [0.80 0.75];
cfgCloseRIS.untrustedRIS.reflectionGainLinear = [1.0 1.0];

cfgCloseRIS.untrustedRIS.enabled = true;
cfgCloseRIS.untrustedRIS.controllerKnowsGeometry = true;

cfgCloseRIS.untrustedRIS.mode = [ ...
    "destructive" ...
    "destructive"];

cfgCloseRIS.untrustedRIS.startFrame = [51 51];
cfgCloseRIS.untrustedRIS.stopFrame  = [450 450];

% Disable network packet transmission for this numerical study.
cfgCloseRIS.network.sendRISPackets = false;
cfgCloseRIS.network.sendCSIPackets = false;

%% ================================================================
%  Verify physical and angular separation
%  ================================================================

legitimateRISPosition = cfgCloseRIS.position.ris;

maliciousRISPositions = ...
    cfgCloseRIS.untrustedRIS.positions;

physicalSeparationM = norm( ...
    maliciousRISPositions(:,1) - legitimateRISPosition);

[~,legitimateAngleDeg] = rangeangle( ...
    legitimateRISPosition, ...
    cfgCloseRIS.position.oru);

[~,maliciousAnglesDeg] = rangeangle( ...
    maliciousRISPositions, ...
    cfgCloseRIS.position.oru);

azimuthDifferenceDeg = abs(mod( ...
    maliciousAnglesDeg(1,1) - ...
    legitimateAngleDeg(1) + 180, ...
    360) - 180);

elevationDifferenceDeg = abs( ...
    maliciousAnglesDeg(2,1) - ...
    legitimateAngleDeg(2));

fprintf( ...
    "Legitimate RIS to malicious RIS 1 distance: %.3f m\n", ...
    physicalSeparationM);

fprintf( ...
    "Azimuth separation: %.3f deg\n", ...
    azimuthDifferenceDeg);

fprintf( ...
    "Elevation separation: %.3f deg\n", ...
    elevationDifferenceDeg);

geometryTable = table( ...
    ["Legitimate RIS"; ...
     "Malicious RIS 1"; ...
     "Malicious RIS 2"], ...
    [legitimateAngleDeg(1); ...
     maliciousAnglesDeg(1,:).'], ...
    [legitimateAngleDeg(2); ...
     maliciousAnglesDeg(2,:).'], ...
    'VariableNames',{ ...
    'Object', ...
    'AzimuthDeg', ...
    'ElevationDeg'});

disp(geometryTable)

%% ================================================================
%  Configure deterministic per-RIS beam synthesis
%  ================================================================

% ------------------------------------------------
% Hard per-RIS suppression requirements
% ------------------------------------------------

% Candidate passes RIS m when either:
%
% g_M,m^q <= maximumAllowedMaliciousGainDb
%
% OR
%
% Delta g_M,m >= minimumPerRISReductionDb

cfgCloseRIS.defense.maximumAllowedMaliciousGainDb = -25;
cfgCloseRIS.defense.minimumPerRISReductionDb = 3;

% ------------------------------------------------
% Desired-link protection
% ------------------------------------------------

cfgCloseRIS.defense.maximumDesiredLossDb = 2;

cfgCloseRIS.defense. ...
    maximumAuthorizedRISIlluminationLossDb = 2;

% ------------------------------------------------
% Measurement-based deployment requirement
% ------------------------------------------------

% Minimum validated improvement over current serving command.
cfgCloseRIS.defense.minimumMeasuredRecoveryDb = 0.03;

% Independent measurement noise applied to CSI-RS estimates.
cfgCloseRIS.defense.measurementNoiseStdDb = 0.02;

% L_sel in the proposed algorithm.
cfgCloseRIS.defense.numberOfSelectionRepetitions = 5;

% L_val in the proposed algorithm.
cfgCloseRIS.defense.numberOfValidationRepetitions = 5;

% ------------------------------------------------
% Candidate shortlist
% ------------------------------------------------

cfgCloseRIS.defense.shortlistSize = 12;

% ------------------------------------------------
% Regularized untrusted-subspace suppression
% ------------------------------------------------

cfgCloseRIS.defense.regularizationParameter = 1e-3;

% ------------------------------------------------
% Hardware-constrained coordinate refinement
% ------------------------------------------------

% I_max
cfgCloseRIS.defense.maximumPhaseOptimizationSweeps = 4;

% ------------------------------------------------
% Geometric candidate-ranking weights
% ------------------------------------------------

% lambda_M: worst-surface suppression-margin reward
cfgCloseRIS.defense.scoreSuppressionWeight = 0.50;

% lambda_L: authorized-RIS illumination-loss penalty
cfgCloseRIS.defense.scoreAuthorizedRISWeight = 0.75;

% lambda_C: command-change cost
cfgCloseRIS.defense.scoreCommandCostWeight = 0.04;

%% ================================================================
%  Fixed deterministic strategy set
%  ================================================================

% These parameters generate one fixed deterministic strategy set:
%
% kappa_k = (c_CB,k, c_L,k, alpha_k)
%
% They DO NOT represent repeated optimization rounds.

cfgCloseRIS.ablation.strategiesPerRound = 8;

% Minimum c_CB across the deterministic strategy set.
cfgCloseRIS.ablation.minimumAnchorWeight = 0.55;

% Maximum c_L across the deterministic strategy set.
cfgCloseRIS.ablation.maximumAuthorizedRISWeight = 1.0;

% Range of suppression strengths alpha_k.
cfgCloseRIS.ablation.minimumNullStrength = 0.20;
cfgCloseRIS.ablation.maximumNullStrength = 1.0;

% No numberOfRounds is used.
% The updated S7-D algorithm constructs one fixed deterministic set.

%% ================================================================
%  Run deterministic defense
%  ================================================================

outputFolderCloseRIS = fullfile( ...
    projectRoot, ...
    "results", ...
    "S7_close_malicious_RIS_1");

resultsCloseRIS = ...
    runS7DeterministicNoLLMAblationStudy( ...
        outputFolderCloseRIS, ...
        cfgCloseRIS);

%% ================================================================
%  Display main results
%  ================================================================

disp(resultsCloseRIS.summaryTable)
disp(resultsCloseRIS.defenseTable)
disp(resultsCloseRIS.perRISResultsTable)

% roundTable is intentionally not used here.
% The updated algorithm employs one fixed deterministic strategy set.

%% ================================================================
%  Inspect attack-active frames
%  ================================================================

attackMask = resultsCloseRIS.attackMask;
logCloseRIS = resultsCloseRIS.logNoLLM;

acceptedCommandPercent = ...
    100 * mean( ...
    logCloseRIS.commandAccepted(attackMask));

allRISAcceptablePercent = ...
    100 * mean( ...
    logCloseRIS.allMaliciousRISAcceptable(attackMask));

fprintf( ...
    "Accepted-command percentage: %.2f%%\n", ...
    acceptedCommandPercent);

fprintf( ...
    "All-RIS acceptable percentage: %.2f%%\n", ...
    allRISAcceptablePercent);

fprintf( ...
    "Safety states observed during attack-active frames:\n");

disp(unique( ...
    logCloseRIS.safetyStatus(attackMask)))

%% ================================================================
%  Compute per-frame SINR recovery relative to S2
%  ================================================================

recoveryDb = ...
    resultsCloseRIS.logNoLLM.sinrDb(:) - ...
    resultsCloseRIS.logS2.sinrDb(:);

acceptedFrames = find( ...
    resultsCloseRIS.attackMask & ...
    resultsCloseRIS.logNoLLM.commandAccepted);

%% ================================================================
%  Select an accepted frame for beam-pattern visualization
%  ================================================================

if ~isempty(acceptedFrames)

    % Choose the accepted frame with the largest measured
    % SINR recovery only for post-processing visualization.
    [~,bestIndex] = max( ...
        recoveryDb(acceptedFrames));

    selectedFrame = ...
        acceptedFrames(bestIndex);

    fprintf( ...
        "Selected accepted frame for visualization: %d\n", ...
        selectedFrame);

    fprintf( ...
        "SINR recovery at selected frame: %.3f dB\n", ...
        recoveryDb(selectedFrame));

else

    warning( ...
        "No candidate satisfied the deterministic defense constraints.");

    attackFrames = find( ...
        resultsCloseRIS.attackMask);

    selectedFrame = ...
        attackFrames( ...
        ceil(numel(attackFrames)/2));

    fprintf( ...
        "Plotting fallback attack frame: %d\n", ...
        selectedFrame);

end

%% ================================================================
%  Plot O-RU beam pattern before and after defense
%  ================================================================

patternFolder = fullfile( ...
    resultsCloseRIS.outputFolder, ...
    "beam_patterns");

patternResultsCloseRIS = ...
    plotDeterministicBeforeAfterORUBeamPattern( ...
        resultsCloseRIS, ...
        patternFolder, ...
        selectedFrame, ...
        "maximum-recovery");

disp(patternResultsCloseRIS.locationTable)
disp(patternResultsCloseRIS.directionTable)

%% ================================================================
%  Final experiment summary
%  ================================================================

fprintf("\n");
fprintf("===== S7-D Close-RIS Experiment Summary =====\n");
fprintf("Attack-active frames: %d\n",sum(attackMask));
fprintf( ...
    "Accepted commands: %.2f%%\n", ...
    acceptedCommandPercent);
fprintf( ...
    "All untrusted RISs acceptable: %.2f%%\n", ...
    allRISAcceptablePercent);
fprintf( ...
    "Selected visualization frame: %d\n", ...
    selectedFrame);
fprintf( ...
    "Results folder:\n%s\n", ...
    resultsCloseRIS.outputFolder);
fprintf("=============================================\n");

```

Run a complete platform

```matlab id="sln5kk"

cd("/Users/dron/Downloads/oran_ris_twin_gptoss_testbed")

addpath(genpath( ...
    "/Users/dron/Downloads/oran_ris_twin_gptoss_testbed/matlab"));

validateRISDefenderPlatform

```


---

# 20. Polar beam and reflection patterns

```matlab id="sln5kk"
cfg = defaultConfig();

result = plotSpatialRadioBehaviorPolar(cfg);
```

and 

```matlab id="sln5kk"
cfg = defaultConfig();
result = plotSpatialRadioBehavior(cfg);
```
---

# 21. OpenStreetMap-based deployment and ray-traced propagation environment

```matlab id="sln5kk"


clear
clc

projectRoot = ...
    "/Users/dron/Downloads/oran_ris_twin_gptoss_testbed";

restoredefaultpath
addpath(genpath(fullfile(projectRoot,"matlab")));

clear functions
rehash toolboxcache

%% ========================================================================
% Base configuration
% ========================================================================

cfg = ...
    defaultConfig;


%% ========================================================================
% PHY / carrier
% ========================================================================

cfg.fc = ...
    28e9;

cfg.channel.backend = ...
    "raytracing-osm";


%% ========================================================================
% OpenStreetMap ray-tracing environment
% ========================================================================

cfg.osm.file = ...
    fullfile( ...
        projectRoot, ...
        "matlab", ...
        "map.osm");

assert( ...
    isfile(cfg.osm.file), ...
    "OSM file not found: %s", ...
    cfg.osm.file);


%% ========================================================================
% PHY node positions
%
% Coordinate convention:
%
%   x = east
%   y = north
%   z = height
% ========================================================================

cfg.position.oru = ...
    [ ...
     0
     0
    12];


cfg.position.ris = ...
    [ ...
    20
     8
     6];


cfg.position.ue = ...
    [ ...
    38
     4
     1.5];


cfg.position.activeUEIndex = ...
    1;


%% ========================================================================
% Authorized RIS
% ========================================================================

cfg.ris.numElements = ...
    400;

cfg.ris.phaseBits = ...
    2;

cfg.ris.amplitudeEfficiency = ...
    0.80;


%% ========================================================================
% Untrusted RIS deployment
% ========================================================================

cfg.untrustedRIS.enabled = ...
    true;


% RIS 1:
%
% azimuth approximately 30 degrees
% horizontal distance approximately 25 m
% height = 7 m
%
% RIS 2:
%
% [30, -15, 9] m

cfg.untrustedRIS.positions = [ ...
    21.650635    30.000000
    12.500000   -15.000000
     7.000000     9.000000];


cfg.untrustedRIS.numElements = ...
    [400 400];


cfg.untrustedRIS.amplitudeEfficiency = ...
    [0.80 0.75];


cfg.untrustedRIS.reflectionGainLinear = ...
    [1.0 1.0];


cfg.untrustedRIS.mode = ...
    ["destructive" "destructive"];


%% ========================================================================
% O-RU array / beam codebook
% ========================================================================

% Keep the default O-RU array configuration generated by defaultConfig.
% The current testbed uses 16 logical/codebook beams.

cfg.oru.numBeams = ...
    16;


%% ========================================================================
% Measurement configuration
% ========================================================================

% CSI is generated from the ray-traced physical channel using
% mockMeasuredInputs(...).

if ~isfield(cfg,"measurement")
    cfg.measurement = struct();
end


% Keep CSI valid unless you intentionally want dropout testing.
if ~isfield(cfg.measurement,"csiErrorStd")
    cfg.measurement.csiErrorStd = 0;
end


if ~isfield(cfg.measurement,"csiDropoutProbability")
    cfg.measurement.csiDropoutProbability = 0;
end


%% ========================================================================
% Controller configuration
% ========================================================================

% Keep existing controller settings from defaultConfig.
% Only provide fallbacks if these fields are absent.

if ~isfield(cfg,"controller")
    cfg.controller = struct();
end


if ~isfield(cfg.controller,"switchPenalty")
    cfg.controller.switchPenalty = 0;
end


if ~isfield(cfg.controller,"phaseChangePenalty")
    cfg.controller.phaseChangePenalty = 0;
end


%% ========================================================================
% Mock O-RAN network
% ========================================================================

if ~isfield(cfg,"network")
    cfg.network = struct();
end


% PHY KPM -> O-DU
cfg.network.oduHost = ...
    "127.0.0.1";

cfg.network.oduKPMPort = ...
    39000;


% O-DU -> O-CU
cfg.network.oduToOcuPort = ...
    39005;


% O-CU -> near-RT RIC/xApp
cfg.network.ocuToRicPort = ...
    39001;


% PHY measured CSI -> near-RT RIC/xApp
cfg.network.csiHost = ...
    "127.0.0.1";

cfg.network.csiPort = ...
    39003;

cfg.network.sendCSIPackets = ...
    true;


% near-RT RIC/xApp -> O-DU
cfg.network.ricToOduPort = ...
    39004;


% near-RT RIC/xApp -> authorized RIS
cfg.network.risPort = ...
    39002;


% near-RT RIC/xApp -> O-RU weights
cfg.network.oruWeightPort = ...
    39006;


% Serving-command synchronization
cfg.network.servingSyncPort = ...
    39008;


%% ========================================================================
% Experiment duration
% ========================================================================

cfg.numFrames = ...
    100;


%% ========================================================================
% Reproducibility
% ========================================================================

cfg.randomSeed = ...
    1;


%% ========================================================================
% Check configuration
% ========================================================================

fprintf(1,'\n');
fprintf(1,'============================================================\n');
fprintf(1,'LIVE PHY CONFIGURATION\n');
fprintf(1,'============================================================\n');

fprintf(1, ...
    'Backend              : %s\n', ...
    cfg.channel.backend);

fprintf(1, ...
    'Carrier              : %.3f GHz\n', ...
    cfg.fc/1e9);

fprintf(1, ...
    'O-RU                 : [%.2f %.2f %.2f] m\n', ...
    cfg.position.oru);

fprintf(1, ...
    'Authorized RIS       : [%.2f %.2f %.2f] m\n', ...
    cfg.position.ris);

fprintf(1, ...
    'UE                   : [%.2f %.2f %.2f] m\n', ...
    cfg.position.ue);

fprintf(1, ...
    'Untrusted RISs       : %d\n', ...
    size(cfg.untrustedRIS.positions,2));

fprintf(1, ...
    'Authorized RIS elems : %d\n', ...
    cfg.ris.numElements);

fprintf(1, ...
    'O-RU beams           : %d\n', ...
    cfg.oru.numBeams);

fprintf(1, ...
    'KPM -> O-DU          : UDP %d\n', ...
    cfg.network.oduKPMPort);

fprintf(1, ...
    'CSI -> xApp          : UDP %d\n', ...
    cfg.network.csiPort);

fprintf(1,'============================================================\n');


%% ========================================================================
% Optional PHY visualization
%
% Your updated visualization function does NOT execute coverage(...).
% ========================================================================

visualizePHYNetworkEnvironment(cfg);


%% ========================================================================
% Live KPM + CSI stream
% ========================================================================

log = ...
    runLivePHYToNearRTRICKPM(cfg);



```


## Run the Mock O-RAN Stack

Open three separate Terminal windows and start the mock O-DU, O-CU, and near-RT RIC/xApp.

### Terminal 1: Start the Mock O-DU

```bash
cd /Users/dron/Downloads/oran_ris_twin_gptoss_testbed
./cpp/build/oran_odu_mock
```

### Terminal 2: Start the Mock O-CU

```bash
cd /Users/dron/Downloads/oran_ris_twin_gptoss_testbed
./cpp/build/oran_ocu_mock
```

### Terminal 3: Start the Near-RT RIC/xApp

```bash
cd /Users/dron/Downloads/oran_ris_twin_gptoss_testbed
./cpp/build/oran_ris_xapp --mock
```


Build C++ xApp
```bash
cd /Users/dron/Downloads/oran_ris_twin_gptoss_testbed

rm -rf cpp/build

cmake -S cpp -B cpp/build
cmake --build cpp/build -j
```

The expected startup messages are similar to:

```text
O-DU mock started: O-RU KPM=39000 E2 control=39004 F1->O-CU=39005
O-CU mock started: F1 input=39005 E2 KPM->near-RT RIC=39001
O-RAN RIS xApp started in mock mode
```


# Run the Closed-Loop Mock O-RAN Stack

This setup runs the MATLAB PHY environment together with the mock O-DU, mock O-CU, and near-RT RIC/xApp in a closed-loop measurement and control workflow.

## System Architecture

```text
MATLAB PHY
  │
  │ KPM :39000
  ▼
Mock O-DU
  │
  │ F1-like :39005
  ▼
Mock O-CU
  │
  │ E2-like :39001
  ▼
Near-RT RIC / xApp
  │
  ├── OWGT :39006 ───────► MATLAB O-RU weight controller
  │
  ├── RISC :39002 ───────► MATLAB authorized-RIS controller
  │
  └── BCTL :39004 ───────► Mock O-DU beam-control path

MATLAB PHY
  └── CSI :39003 ────────► Near-RT RIC / xApp

MATLAB PHY
  └── SERV :39008 ───────► xApp serving-state synchronization
```

The forward path carries KPM reports from the MATLAB PHY through the mock O-DU and O-CU to the near-RT RIC/xApp. Measured CSI is delivered directly to the xApp. The reverse path carries O-RU beam-weight and authorized-RIS phase commands from the xApp back to the MATLAB PHY environment.

## 1. Start the Mock O-DU

Open Terminal 1:

```bash
cd /Users/dron/Downloads/oran_ris_twin_gptoss_testbed
./cpp/build/oran_odu_mock
```

Expected startup message:

```text
O-DU mock started: O-RU KPM=39000 E2 control=39004 F1->O-CU=39005
```

## 2. Start the Mock O-CU

Open Terminal 2:

```bash
cd /Users/dron/Downloads/oran_ris_twin_gptoss_testbed
./cpp/build/oran_ocu_mock
```

Expected startup message:

```text
O-CU mock started: F1 input=39005 E2 KPM->near-RT RIC=39001
```

## 3. Start the Near-RT RIC / xApp

Open Terminal 3:

```bash
cd /Users/dron/Downloads/oran_ris_twin_gptoss_testbed

./cpp/build/oran_ris_xapp \
  --mock \
  --per-ris \
  --per-ris-config cpp/config/per_ris_close_ris.cfg
```

The xApp receives KPM reports over UDP port `39001` and measured CSI over port `39003`. It executes the deterministic per-RIS defense and returns O-RU and authorized-RIS control commands to the MATLAB PHY environment.

## 4. Run the MATLAB Closed-Loop Experiment

Open MATLAB and run:

```matlab
cd('/Users/dron/Downloads/oran_ris_twin_gptoss_testbed')

restoredefaultpath
addpath(genpath(fullfile(pwd,'matlab')))
clear functions
rehash toolboxcache

runMockPerRISXAppExperiment
```

The MATLAB experiment sends KPM and CSI measurements to the running C++ stack, receives the control commands generated by the xApp, applies the returned O-RU and authorized-RIS configurations, and evaluates the resulting radio state in subsequent frames.

## Closed-Loop Operation

The frame-level feedback loop is:

```text
Current PHY state
      │
      ▼
Generate channel and measurements
      │
      ├── KPM ──► O-DU ──► O-CU ──► near-RT RIC/xApp
      │
      └── CSI ─────────────────────► near-RT RIC/xApp
                                      │
                                      ▼
                          Deterministic per-RIS defense
                                      │
                      ┌───────────────┴───────────────┐
                      │                               │
                      ▼                               ▼
               O-RU command                    RIS command
                UDP :39006                     UDP :39002
                      │                               │
                      └───────────────┬───────────────┘
                                      ▼
                              MATLAB PHY applies
                              returned commands
                                      │
                                      ▼
                           Next PHY measurement
                                      │
                                      └────► feedback loop
```

The serving-state synchronization interface on UDP port `39008` keeps the xApp aligned with the current PHY serving configuration for candidate validation and fallback.


# Experiment 1: Closed-Loop xApp Control and Actuation

This README describes how to rebuild the RISDefender testbed, launch the mock O-RAN components, run the closed-loop experiment, and generate the latency statistics and figures.

## 1. Rebuild build the C++ stack

After replacing the updated source files, rebuild the C++ components.

```bash
cd /Users/dron/Downloads/oran_ris_twin_gptoss_testbed/cpp

mkdir -p build
cd build

cmake ..
cmake --build . -j
```



## 2. Terminal 1: Start the Mock O-DU

After replacing the updated source files, rebuild the C++ components.

```bash
cd /Users/dron/Downloads/oran_ris_twin_gptoss_testbed

./cpp/build/oran_odu_mock
```


## 2. Terminal 2: Start the Mock O-CU


```bash
cd /Users/dron/Downloads/oran_ris_twin_gptoss_testbed

./cpp/build/oran_ocu_mock
```


## 3. Terminal 3: Start the Near-RT RIC/xApp


```bash
cd /Users/dron/Downloads/oran_ris_twin_gptoss_testbed

./cpp/build/oran_ris_xapp \
  --mock \
  --per-ris \
  --per-ris-config cpp/config/per_ris_close_ris.cfg \
  --per-ris-csv results/mock_S7D_nearRT_RIC/per_ris_xapp.csv

```


## 4. Run the Closed-Loop Experiment in MATLAB



```matlab id="sln5kk"
clear;
clc;
close all;

projectRoot = ...
    "/Users/dron/Downloads/oran_ris_twin_gptoss_testbed";

addpath(genpath(fullfile(projectRoot,"matlab")));

results = ...
    runMockPerRISXAppExperiment(projectRoot);
```


## 4. Experiment 2: Closed-loop RISDefender performance under four U-RIS attack modes

```matlab id="sln5kk"
clear;
clc;
close all;

projectRoot = ...
    "/Users/dron/Downloads/oran_ris_twin_gptoss_testbed";

addpath( ...
    genpath( ...
    fullfile(projectRoot,"matlab")));

comparisonTable = ...
    runFourAttackModesClosedLoopComparison( ...
    projectRoot);
```