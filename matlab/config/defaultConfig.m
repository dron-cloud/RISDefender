function cfg = defaultConfig
%DEFAULTCONFIG Configuration for the O-RAN/RIS research prototype.

cfg.fc = 28e9;
cfg.c = physconst("LightSpeed");
cfg.lambda = cfg.c/cfg.fc;
cfg.sampleRate = 10e6;
cfg.bandwidthHz = 10e6;
cfg.samplesPerFrame = 1024;
cfg.numFrames = 200;
cfg.controlPeriodSeconds = 0.1;

% Canonical experiment/KPI contract shared by simulation and HIL. These
% mappings are still link-abstraction metrics, not UE-reported NR KPMs.
cfg.schema.version = uint16(2);
cfg.schema.configurationId = uint32(1);
cfg.kpi.mapping = "prototype-v2";
cfg.kpi.blerScale = 0.5;
cfg.kpi.blerSlope = 0.18;
cfg.kpi.blerOffsetDb = 3;
cfg.kpi.applyBLERToThroughput = true;
cfg.kpi.minimumPowerW = realmin("double");

% Backends: analytic, raytracing-cartesian, raytracing-osm, deepmimo.
% The legacy value "raytracing" selects Cartesian mode.
cfg.channel.backend = "analytic";

% Cartesian STL/glTF ray tracing.
cfg.rayTracing.map = "none";
cfg.rayTracing.maxNumReflections = 2;
cfg.rayTracing.maxNumDiffractions = 1;
cfg.rayTracing.maxRelativePathLossDb = 40;
cfg.rayTracing.surfaceMaterial = "concrete";

% Geographic OSM ray tracing. Included map.osm covers Lower Manhattan.
matlabRoot = fileparts(fileparts(mfilename("fullpath")));
cfg.osm.file = fullfile(matlabRoot,"map.osm");
cfg.osm.referenceLatitude = 40.70220;
cfg.osm.referenceLongitude = -74.01350;
cfg.osm.method = "sbr";
cfg.osm.maxNumReflections = 2;
cfg.osm.maxNumDiffractions = 1;
cfg.osm.maxRelativePathLossDb = 50;
cfg.osm.maxAbsolutePathLossDb = 170;
cfg.osm.buildingsMaterial = "auto";
cfg.osm.terrainMaterial = "concrete";
cfg.osm.basemap = "streets";
cfg.osm.showSites = true;
cfg.osm.additionalDirectBlockageDb = 0;

% Preprocessed DeepMIMO MAT file. See loadDeepMIMOChannels.m.
cfg.deepMIMO.matFile = "";
cfg.deepMIMO.loopSnapshots = true;

cfg.oru.rows = 8;
cfg.oru.columns = 8;
cfg.oru.numElements = cfg.oru.rows*cfg.oru.columns;
cfg.oru.numBeams = 16;
cfg.oru.phaseBits = 5;

cfg.ris.rows = 20;
cfg.ris.columns = 20;
cfg.ris.numElements = cfg.ris.rows*cfg.ris.columns;
cfg.ris.phaseBits = 2;
cfg.ris.amplitudeEfficiency = 0.8;

% Third-party or malicious RISs hidden from the optimizer. Each column is one
% surface. Orientation is [yaw; pitch; roll] in degrees. Supported modes are
% destructive, coherent-destructive, random-search, and fast-switching.
% The aliases random and coherent remain accepted by some legacy scripts, but
% publication experiments should use the canonical names above.
cfg.untrustedRIS.enabled = false;
cfg.untrustedRIS.controllerKnowsGeometry = false;
cfg.untrustedRIS.positions = [25 62; -18 38; 8 14];
cfg.untrustedRIS.orientationsDeg = [35 -120; 10 25; 0 15];
cfg.untrustedRIS.numElements = [256 400];
cfg.untrustedRIS.amplitudeEfficiency = [0.70 0.80];
cfg.untrustedRIS.reflectionGainLinear = [1.0 1.0];
cfg.untrustedRIS.mode = ["destructive" "random-search"];
% Analytic mock calibration. "physical" uses the raw cascaded path-loss
% model. "target-relative" is intended for controlled SIL experiments and
% uses targetAmplitudeRatio relative to the clean effective serving channel.
cfg.untrustedRIS.calibrationMode = "physical";
cfg.untrustedRIS.targetAmplitudeRatio = [0.30 0.20];
cfg.untrustedRIS.phaseBits = 2;
cfg.untrustedRIS.randomSearchCandidates = 16;
cfg.untrustedRIS.startFrame = [80 100];
cfg.untrustedRIS.stopFrame = [130 160];

% Thrust-2 malicious-RIS localization supplied to the controller. These are
% estimates, not hidden digital-twin ground truth. Set allowDigitalTwinOracle
% true only for controlled simulation/debugging experiments.
cfg.localization.enabled = false;
cfg.localization.maliciousRISPositionEstimateM = zeros(3,0);
cfg.localization.positionCovarianceM2 = zeros(3,3,0);
cfg.localization.confidence = zeros(0,1);
cfg.localization.timestampUtc = "";
cfg.localization.maximumAgeSeconds = 5;
cfg.localization.minimumConfidence = 0.70;
cfg.localization.allowDigitalTwinOracle = false;

% Local x/y/z deployment. For OSM, x=east and y=north in meters.
cfg.position.oru = [0;0;12];
cfg.position.ris = [45;22;6];
cfg.position.ue = [88;10;1.5];
% The optimizer controls one serving UE per run. cfg.position.ue may be
% 3-by-N for deployment visualization; this index selects the simulated UE.
cfg.position.activeUEIndex = 1;

cfg.radio.transmitPowerW = 0.05;
cfg.radio.noiseFigureDb = 7;
cfg.radio.thermalNoiseDensityDbmHz = -174;
cfg.radio.directBlockageDb = 25;
cfg.radio.interferencePowerW = 0;

cfg.measurement.csiErrorStd = 0.04;
cfg.measurement.kpmNoiseStd = [1.0 0.8 0.3 0.01 1.0 0.2];
cfg.measurement.dropoutProbability = 0.02;

cfg.controller.switchPenalty = 0.02;
cfg.controller.phaseChangePenalty = 0.002;
cfg.controller.minimumSINRDb = -5;
cfg.controller.maxPhaseStepIndex = 1;
cfg.controller.holdOnInvalidCSI = true;

cfg.attack.enabled = false;
cfg.attack.startFrame = 80;
cfg.attack.stopFrame = 130;
cfg.attack.type = "phase-corruption";
cfg.attack.fraction = 0.25;
cfg.attack.csiBiasRadians = pi/2;

cfg.network.sendRISPackets = false;
cfg.network.sendCSIPackets = false;
cfg.network.risHost = "127.0.0.1";
cfg.network.risPort = 39002;
cfg.network.kpmHost = "127.0.0.1";
cfg.network.kpmPort = 39001;
cfg.network.oruToODUHost = "127.0.0.1";
cfg.network.oruToODUPort = 39000;
cfg.network.oduToOCUPort = 39005;
cfg.network.ocuToRICPort = 39001;
cfg.network.ricToODUPort = 39004;
cfg.network.csiHost = "127.0.0.1";
cfg.network.csiPort = 39003;
cfg.network.servingSyncPort = 39008;
% The mock per-RIS experiment can launch/stop the C++ stack automatically.
cfg.network.autoStartMockPerRISStack = true;
cfg.network.autoStopMockPerRISStack = true;
cfg.network.commandStartupGraceFrames = 30;
cfg.network.oruActuatorHost = "127.0.0.1";
cfg.network.oruActuatorPort = 39007;
cfg.network.commandAckTimeoutSeconds = 0.050;
cfg.network.maximumCSIAgeSeconds = 0.200;
cfg.network.maxCommandAgeSeconds = 1.0;
cfg.network.verbose = true;

% USRP hardware-in-the-loop configuration. B210 uses Communications Toolbox
% Support Package for USRP Radio. X310 uses Wireless Testbench and a saved
% Radio Setup configuration. Use a legal, cabled, or shielded RF setup.
cfg.usrp.enabled = false;
cfg.usrp.model = "B210";             % B210 or X310
cfg.usrp.serialNumber = "";          % Required for B210
cfg.usrp.radioConfiguration = "";    % Required for X310
cfg.usrp.centerFrequencyHz = 3.5e9;   % Direct RF, not cfg.fc=28 GHz
cfg.usrp.sampleRateHz = 1e6;
cfg.usrp.masterClockRateHz = 20e6;
cfg.usrp.txGainDb = 0;
cfg.usrp.rxGainDb = 20;
cfg.usrp.channelMapping = 1;
cfg.usrp.samplesPerFrame = 20000;
cfg.usrp.numWarmupFrames = 5;
cfg.usrp.captureDurationSeconds = 0.02;
cfg.usrp.maxTransmitAmplitude = 0.25;
cfg.usrp.dbfsToDbmOffset = NaN; % Set from a calibrated power measurement.
cfg.usrp.csiMode = "twin-calibrated";
cfg.usrp.allowUncalibratedRSRP = false;
cfg.usrp.sendBeamPackets = false;
cfg.usrp.beamHost = "127.0.0.1";
cfg.usrp.beamPort = 39004;
cfg.usrp.externalMmWaveConverter = false;
cfg.usrp.rfOutputFrequencyHz = cfg.usrp.centerFrequencyHz;

% Toolbox-independent constrained-DQN beam controller.
cfg.cdrl.enabled = false;
cfg.cdrl.stateSize = 30;
cfg.cdrl.numActions = cfg.oru.numBeams;
cfg.cdrl.hiddenUnits = [128 64];
cfg.cdrl.numEpisodes = 250;
cfg.cdrl.stepsPerEpisode = 100;
cfg.cdrl.discountFactor = 0.98;
cfg.cdrl.learnRate = 1e-3;
cfg.cdrl.epsilonStart = 1.0;
cfg.cdrl.epsilonMinimum = 0.05;
cfg.cdrl.epsilonDecay = 0.985;
cfg.cdrl.targetUpdatePeriod = 100;
cfg.cdrl.replayCapacity = 50000;
cfg.cdrl.minimumReplaySize = 512;
cfg.cdrl.miniBatchSize = 128;
cfg.cdrl.gradientClip = 5;
cfg.cdrl.constraintLimit = 0.05;
cfg.cdrl.lambdaLearnRate = 0.02;
cfg.cdrl.maxLagrangeMultiplier = 50;
cfg.cdrl.maxMaliciousGainDb = -25;
cfg.cdrl.localizationUncertaintyDeg = 5;
cfg.cdrl.phaseBits = cfg.oru.phaseBits;
cfg.cdrl.minimumActionMargin = 0.05;
cfg.cdrl.onlineLearning = false;
cfg.cdrl.onlineUpdatePeriod = 20;
cfg.cdrl.onlineUpdatesPerPeriod = 4;
cfg.cdrl.shadowEvaluationFrames = 50;
cfg.cdrl.maximumAllowedSINRLossDb = 0.5;
cfg.cdrl.maximumAllowedRewardLoss = 0.025;
cfg.cdrl.checkpointPeriod = 100;
cfg.cdrl.checkpointFile = "models/cdrl_last_safe.mat";
cfg.cdrl.sendWeightPackets = false;
cfg.cdrl.weightHost = "127.0.0.1";
cfg.cdrl.weightPort = 39006;

% Training-free GPT-OSS supervisor. The API key is read from the environment;
% never store credentials in this configuration or in source control.
cfg.llm.enabled = false;
cfg.llm.apiBase = string(getenv("OLLAMA_API_BASE"));
if strlength(cfg.llm.apiBase)==0
    cfg.llm.apiBase = "https://ollama.com/api";
end
cfg.llm.apiKeyEnvironmentVariable = "OLLAMA_API_KEY";
cfg.llm.model = "gpt-oss:20b";
cfg.llm.transport = "sidecar"; % sidecar (recommended) or direct
cfg.llm.sidecarBase = "http://127.0.0.1:39110";
cfg.llm.sidecarTimeoutSeconds = 2;
cfg.llm.enforceWallClockPeriod = true;
cfg.llm.timeoutSeconds = 30;
cfg.llm.temperature = 0.1;
cfg.llm.decisionPeriodFrames = 50;
cfg.llm.minimumConfidence = 0.60;
cfg.llm.maximumContextCharacters = 12000;
cfg.llm.standardsContextFile = "";
cfg.llm.trustedRISAuthenticationConfidence = 1.0;
cfg.llm.maximumNullWidthDeg = 20;
cfg.llm.fallbackOnAPIError = true;
cfg.llm.rejectConstraintViolations = true;
cfg.llm.rejectBelowMinimumSINR = true;
cfg.llm.holdLastSafeCommand = true;
cfg.llm.minimumOperationalSINRDb = 3;
cfg.llm.maximumOperationalBLER = 0.20;
cfg.llm.minimumOperationalCQI = 4;
cfg.llm.logPrompts = false;

% Output/plot controls. Numerical experiment drivers may disable all
% figure creation and export to avoid graphics/exporter failures.
cfg.output.enablePlots = true;

% RQ3 ablation switches. All are disabled for the full RISDefender.
% These switches are consumed by runS6ProposedJointOptimizationStudy.
cfg.rq3.geometryOnlySelection = false;
cfg.rq3.disableCoordinateRefinement = false;
cfg.rq3.disableAuthorizedRISPreservation = false;
cfg.rq3.disablePerRISValidation = false;
cfg.rq3.disableIndependentValidation = false;
cfg.rq3.disableFallback = false;

cfg.randomSeed = 7;
end
