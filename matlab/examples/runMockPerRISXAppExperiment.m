function results = runMockPerRISXAppExperiment(projectRoot,cfgOverride)
%RUNMOCKPERRISXAPPEXPERIMENT Closed-loop RISDefender software-in-the-loop experiment.
%
% This wrapper does NOT implement RISDefender. The external C++ xApp does.
% MATLAB owns the hidden PHY/channel state and applies returned OWGT/RISC
% commands through runMockPerRISXAppPlant().
%
% Update goals:
%   1) require one unambiguous plant implementation on the MATLAB path,
%   2) reject broken command-transport runs before interpreting performance,
%   3) report aggregate S1/S2/RISDefender performance without unstable
%      frame-wise normalization,
%   4) export reproducible summary and frame-level results.

if nargin < 1 || strlength(string(projectRoot)) == 0
    projectRoot = fileparts(fileparts(fileparts(mfilename("fullpath"))));
end

projectRoot = string(projectRoot);

restoredefaultpath
addpath(genpath(fullfile(projectRoot,"matlab")));
clear functions
rehash toolboxcache

plants = string(which("runMockPerRISXAppPlant","-all"));
plants = plants(strlength(plants)>0);

fprintf("Resolved runMockPerRISXAppPlant:\n");
disp(plants)

assert(numel(plants)==1, ...
    ["Multiple runMockPerRISXAppPlant.m files are on the MATLAB path. " + ...
     "Run cleanupRISDefenderPath(projectRoot) before the experiment."]);

% Start from the repository defaults, then apply cfgOverride recursively.
% This allows cfgOverride to contain only the fields that need to change
% without deleting required nested configuration fields.
try
    baseCfg = defaultConfig(projectRoot);
catch
    baseCfg = defaultConfig;
end

if nargin >= 2 && ~isempty(cfgOverride)
    cfg = mergeStructRecursive(baseCfg,cfgOverride);
else
    cfg = baseCfg;
end

%% ------------------------------------------------------------------------
% Mock-stack lifecycle
%% ------------------------------------------------------------------------

if ~isfield(cfg,"network")
    cfg.network = struct;
end

% MATLAB-managed mode:
%   autoStartMockPerRISStack = true
% MATLAB launches the O-DU/O-CU/xApp stack.  The stack is stopped at the end
% only if MATLAB actually started it and autoStopMockPerRISStack is true.
%
% Externally-managed mode:
%   autoStartMockPerRISStack = false
% Start oran_odu_mock, oran_ocu_mock, and oran_ris_xapp manually in Terminal.
% MATLAB never invokes the start/stop scripts in this mode; it only waits for
% the required UDP receive sockets to become ready.

% Default to externally managed/manual mode for this experiment wrapper.
% This prevents MATLAB from terminating O-DU/O-CU/xApp instances that you
% intentionally started in Terminal.  To restore MATLAB-managed mode, pass:
%   cfgOverride.network.autoStartMockPerRISStack = true;
%   cfgOverride.network.autoStopMockPerRISStack  = true;
overrideSetsAutoStart = ...
    nargin >= 2 && ...
    ~isempty(cfgOverride) && ...
    isfield(cfgOverride,"network") && ...
    isfield(cfgOverride.network,"autoStartMockPerRISStack");

if ~overrideSetsAutoStart
    cfg.network.autoStartMockPerRISStack = false;
end

if ~isfield(cfg.network,"autoStopMockPerRISStack")
    cfg.network.autoStopMockPerRISStack = true;
end

if ~isfield(cfg.network,"servingSyncPort")
    cfg.network.servingSyncPort = 39008;
end

if ~isfield(cfg.network,"externalStackReadyTimeoutSeconds")
    cfg.network.externalStackReadyTimeoutSeconds = 30;
end

if ~isfield(cfg.network,"externalStackPollSeconds")
    cfg.network.externalStackPollSeconds = 0.25;
end

% Ports required before the MATLAB PHY loop is allowed to start.
% These are receive-side ports for the current mock transport:
%   39000 O-DU KPM input
%   39005 O-CU F1-like input
%   39004 O-DU E2-control input
%   39001 xApp KPM input
%   39003 xApp CSI input
%   39008 xApp SERV synchronization input
if ~isfield(cfg.network,"mockODUKpmPort")
    cfg.network.mockODUKpmPort = 39000;
end
if ~isfield(cfg.network,"mockOCUF1Port")
    cfg.network.mockOCUF1Port = 39005;
end
if ~isfield(cfg.network,"mockODUE2ControlPort")
    cfg.network.mockODUE2ControlPort = 39004;
end
if ~isfield(cfg.network,"mockXAppKpmPort")
    cfg.network.mockXAppKpmPort = 39001;
end
if ~isfield(cfg.network,"mockXAppCsiPort")
    cfg.network.mockXAppCsiPort = 39003;
end

stackStartedHere = false;
stackCleanup = []; %#ok<NASGU>

if cfg.network.autoStartMockPerRISStack

    [stackStartedHere,stackMessage] = ...
        startMockPerRISStack(projectRoot,cfg);

    fprintf("%s\n",stackMessage);

    % Critical safety rule:
    % Never stop a stack that MATLAB did not start.
    if stackStartedHere && cfg.network.autoStopMockPerRISStack
        stackCleanup = ...
            onCleanup(@() stopMockPerRISStack(projectRoot)); %#ok<NASGU>
    end

else

    fprintf([ ...
        "Using externally managed mock O-DU/O-CU/xApp stack.\n" + ...
        "MATLAB will not start or terminate these processes.\n"]);

    [ready,readinessMessage] = ...
        waitForMockStackReady(cfg);

    if ~ready
        error( ...
            "oranRIS:ExternalMockStackNotReady", ...
            "%s", ...
            readinessMessage);
    end

    fprintf("%s\n",readinessMessage);

end

%% ------------------------------------------------------------------------
% Core experiment settings
%% ------------------------------------------------------------------------

cfg.channel.backend = "analytic";
cfg.numFrames = 500;
cfg.controlPeriodSeconds = 0.10;
cfg.randomSeed = 31;
cfg.measurement.dropoutProbability = 0;
cfg.kpi.mapping = "mock-adaptive-link-v1";

cfg.position.oru = [0;0;12];
cfg.position.ris = [20;8;6];
cfg.position.ue  = [38;4;1.5];

% Keep the U-RIS scenario explicit. If you already have a calibrated scenario
% in cfgOverride, pass it to this function and it will be preserved below.
if nargin < 2 || isempty(cfgOverride)
    az = 30;
    horizontalRange = 25;
    malicious1 = [horizontalRange*cosd(az);horizontalRange*sind(az);7];
    malicious2 = [30;-15;9];

    cfg.untrustedRIS.positions = [malicious1 malicious2];
    cfg.untrustedRIS.numElements = [400 400];
    cfg.untrustedRIS.amplitudeEfficiency = [0.95 0.90];
    cfg.untrustedRIS.reflectionGainLinear = [1.00 0.75];
    cfg.untrustedRIS.mode = ["destructive" "destructive"];
    cfg.untrustedRIS.startFrame = [51 51];
    cfg.untrustedRIS.stopFrame = [450 450];
    cfg.untrustedRIS.enabled = true;
    cfg.untrustedRIS.controllerKnowsGeometry = true;

    % Calibrated analytic attack.  The two U-RISs jointly remove roughly
    % half of the clean complex serving amplitude when illuminated by the
    % nominal beam, giving a reproducible multi-dB S2 degradation.
    % Candidate nulls still reduce the attack through illuminationScale.
    cfg.untrustedRIS.calibrationMode = "target-relative";
    cfg.untrustedRIS.targetAmplitudeRatio = [0.30 0.20];
end

% The current software-in-the-loop path sends KPMs through the mock
% O-DU/O-CU path and may additionally send CSI2 directly to the xApp.
cfg.network.sendRISPackets = false;
cfg.network.sendCSIPackets = true;

%% ------------------------------------------------------------------------
% Output directory
%% ------------------------------------------------------------------------

outputDirectory = fullfile( ...
    projectRoot,"results","mock_per_ris_stack_logs");

if ~isfolder(outputDirectory)
    mkdir(outputDirectory);
end

%% ------------------------------------------------------------------------
% Run
%% ------------------------------------------------------------------------

fprintf("\n============================================================\n");
fprintf(" MOCK PER-U-RIS RISDEFENDER EXPERIMENT\n");
fprintf("============================================================\n");
fprintf("Backend            : %s\n",string(cfg.channel.backend));
fprintf("Frames             : %d\n",cfg.numFrames);
fprintf("Control period     : %.1f ms\n",1000*cfg.controlPeriodSeconds);
fprintf("Random seed        : %d\n",cfg.randomSeed);
fprintf("U-RIS count        : %d\n",size(cfg.untrustedRIS.positions,2));
fprintf("Plant              : %s\n",plants(1));
fprintf("============================================================\n");

results = runMockPerRISXAppPlant(cfg);

%% ------------------------------------------------------------------------
% Validate returned structure
%% ------------------------------------------------------------------------

required = [ ...
    "sinrDb"
    "throughputMbps"
    "s1SinrDb"
    "s2SinrDb"
    "commandUpdated"
    "oruCommandUpdated"
    "risCommandUpdated"
    "closedLoopLatencyMs"
    "reliability"];

for k = 1:numel(required)
    assert(isfield(results,required(k)), ...
        "Plant result is missing required field '%s'.",required(k));
end

R = results.reliability;

requiredReliability = [ ...
    "oruPacketCount"
    "risPacketCount"
    "invalidORUPacketCount"
    "invalidRISPacketCount"
    "oruStateChangeCount"
    "risStateChangeCount"
    "uniqueORUCommands"
    "uniqueRISCommands"
    "postAttackORURestored"
    "postAttackRISRestored"];

for k = 1:numel(requiredReliability)
    assert(isfield(R,requiredReliability(k)), ...
        "results.reliability is missing '%s'.",requiredReliability(k));
end

%% ------------------------------------------------------------------------
% Hard platform gates
%% ------------------------------------------------------------------------

assert(R.invalidORUPacketCount==0, ...
    ["One or more OWGT packets were rejected. " + ...
     "Do not interpret RISDefender performance until the OWGT protocol " + ...
     "and MATLAB decoder are synchronized."]);

assert(R.invalidRISPacketCount==0, ...
    "One or more RISC packets were rejected.");

assert(R.oruPacketCount>0, ...
    ["No OWGT commands were received on UDP " + string(cfg.cdrl.weightPort) + ". " + ...
     "The MATLAB plant completed without seeing an xApp command. Check " + ...
     "results/mock_per_ris_stack_logs/xapp.log and verify that the mock " + ...
     "stack was started successfully."]);

assert(R.risPacketCount>0, ...
    ["No RISC commands were received on UDP " + string(cfg.network.risPort) + ". " + ...
     "Check results/mock_per_ris_stack_logs/xapp.log for send/transport errors."]);

assert(R.oruStateChangeCount>0, ...
    ["OWGT packets arrived but the O-RU state never changed. " + ...
     "RISDefender beam actuation did not occur."]);

assert(R.uniqueORUCommands>1, ...
    ["Only one unique O-RU command was observed. " + ...
     "Candidate probing/actuation is not operating as expected."]);

%% ------------------------------------------------------------------------
% Attack mask
%% ------------------------------------------------------------------------

attackMask = false(cfg.numFrames,1);

for m = 1:size(cfg.untrustedRIS.positions,2)
    firstFrame = max(1,double(cfg.untrustedRIS.startFrame(m)));
    lastFrame  = min(cfg.numFrames,double(cfg.untrustedRIS.stopFrame(m)));

    if firstFrame <= lastFrame
        attackMask(firstFrame:lastFrame) = true;
    end
end

results.attackMask = attackMask;

%% ------------------------------------------------------------------------
% Aggregate performance
%
% Use aggregate differences. Do not average per-frame recovery ratios because
% very small S1-S2 denominators can create meaningless percentages.
%% ------------------------------------------------------------------------

meanS1 = mean(results.s1SinrDb(attackMask),"omitnan");
meanS2 = mean(results.s2SinrDb(attackMask),"omitnan");
meanDefense = mean(results.sinrDb(attackMask),"omitnan");
meanThroughput = mean(results.throughputMbps(attackMask),"omitnan");

attackLossDb = meanS1 - meanS2;
recoveryDb = meanDefense - meanS2;
residualLossDb = meanS1 - meanDefense;

minimumMeaningfulAttackLossDb = 2.0;

if attackLossDb >= minimumMeaningfulAttackLossDb
    recoveryPercent = 100*recoveryDb/attackLossDb;
else
    recoveryPercent = NaN;
end

fprintf("\n============================================================\n");
fprintf(" PERFORMANCE\n");
fprintf("============================================================\n");
fprintf("Attack-active mean S1 SINR       : %.3f dB\n",meanS1);
fprintf("Attack-active mean S2 SINR       : %.3f dB\n",meanS2);
fprintf("Attack-active RISDefender SINR   : %.3f dB\n",meanDefense);
fprintf("Attack-active throughput         : %.3f Mbps\n",meanThroughput);
fprintf("Attack-induced SINR loss         : %.3f dB\n",attackLossDb);
fprintf("Recovered SINR                   : %.3f dB\n",recoveryDb);
fprintf("Residual loss                    : %.3f dB\n",residualLossDb);

if isfinite(recoveryPercent)
    fprintf("Aggregate SINR recovery          : %.2f %%\n",recoveryPercent);
else
    fprintf("Aggregate SINR recovery          : N/A\n");
end

assert( ...
    attackLossDb >= minimumMeaningfulAttackLossDb, ...
    "oranRIS:WeakAttack", ...
    ["The calibrated attack produced only %.3f dB S1-S2 loss; " + ...
     "at least %.3f dB is required for a reportable defense run. " + ...
     "Check U-RIS calibration, geometry, and the S2 path before " + ...
     "interpreting RISDefender performance."], ...
    attackLossDb, ...
    minimumMeaningfulAttackLossDb);

%% ------------------------------------------------------------------------
% Reliability
%% ------------------------------------------------------------------------

fprintf("\n============================================================\n");
fprintf(" COMMAND / ACTUATION RELIABILITY\n");
fprintf("============================================================\n");
fprintf("Frames with any command          : %d\n",sum(results.commandUpdated));
fprintf("Frames with O-RU command         : %d\n",sum(results.oruCommandUpdated));
fprintf("Frames with A-RIS command        : %d\n",sum(results.risCommandUpdated));
fprintf("OWGT packets received            : %d\n",R.oruPacketCount);
fprintf("RISC packets received            : %d\n",R.risPacketCount);
fprintf("Invalid OWGT packets             : %d\n",R.invalidORUPacketCount);
fprintf("Invalid RISC packets             : %d\n",R.invalidRISPacketCount);
fprintf("O-RU state changes               : %d\n",R.oruStateChangeCount);
fprintf("A-RIS state changes              : %d\n",R.risStateChangeCount);
fprintf("Unique O-RU commands             : %d\n",R.uniqueORUCommands);
fprintf("Unique A-RIS commands            : %d\n",R.uniqueRISCommands);
fprintf("Post-attack O-RU restore         : %d\n",R.postAttackORURestored);
fprintf("Post-attack A-RIS restore        : %d\n",R.postAttackRISRestored);

if isfield(R,"postAttackRestoredFrame")
    fprintf("Post-attack restored frame       : %.0f\n", ...
        R.postAttackRestoredFrame);
end

if isfield(R,"postAttackSameFrameS1ErrorDb")
    fprintf("Post-attack S1 SINR error        : %.6g dB\n", ...
        R.postAttackSameFrameS1ErrorDb);

    assert( ...
        isfinite(R.postAttackSameFrameS1ErrorDb) && ...
        R.postAttackSameFrameS1ErrorDb <= 0.05, ...
        "oranRIS:RestoreMismatch", ...
        ["The first actually restored post-attack frame differs from its " + ...
         "same-frame S1 reference by %.3f dB. The control state and PHY " + ...
         "reference are not synchronized."], ...
        R.postAttackSameFrameS1ErrorDb);
end

if isfield(R,"risQuantizedNoChange")
    fprintf("A-RIS quantized no-change cmds   : %d\n", ...
        R.risQuantizedNoChange);
end

if R.uniqueRISCommands <= 1
    warning( ...
        "oranRIS:StaticAuthorizedRIS", ...
        ["Only one unique A-RIS command was observed. This is not a " + ...
         "transport failure, but it means the quantized common-phase " + ...
         "correction collapsed to the same safe RIS state in this run."]);
end

%% ------------------------------------------------------------------------
% Closed-loop latency
%% ------------------------------------------------------------------------

loop = double(results.closedLoopLatencyMs(:));
loop = loop(isfinite(loop) & loop>=0);

fprintf("\n============================================================\n");
fprintf(" CLOSED-LOOP LATENCY\n");
fprintf("============================================================\n");

if isempty(loop)
    warning("oranRIS:NoClosedLoopLatency", ...
        ["No paired closed-loop latency sample was produced. " + ...
         "Verify that OWGT and RISC carry and decode the origin KPM ID."]);
else
    fprintf("Samples               : %d\n",numel(loop));
    fprintf("Mean                  : %.3f ms\n",mean(loop));
    fprintf("Median                : %.3f ms\n",median(loop));
    fprintf("P95                   : %.3f ms\n",localPercentile(loop,95));
    fprintf("P99                   : %.3f ms\n",localPercentile(loop,99));
    fprintf("Max                   : %.3f ms\n",max(loop));
end

%% ------------------------------------------------------------------------
% Export
%% ------------------------------------------------------------------------

frame = (1:cfg.numFrames).';

frameTable = table( ...
    frame, ...
    results.s1SinrDb, ...
    results.s2SinrDb, ...
    results.sinrDb, ...
    results.throughputMbps, ...
    results.commandUpdated, ...
    results.oruCommandUpdated, ...
    results.risCommandUpdated, ...
    results.closedLoopLatencyMs, ...
    'VariableNames',{ ...
    'Frame', ...
    'S1SINRDb', ...
    'S2SINRDb', ...
    'RISDefenderSINRDb', ...
    'ThroughputMbps', ...
    'AnyCommandUpdated', ...
    'ORUCommandUpdated', ...
    'RISCommandUpdated', ...
    'ClosedLoopLatencyMs'});

writetable(frameTable, ...
    fullfile(outputDirectory,"frame_level_results.csv"));

summaryTable = table( ...
    meanS1,meanS2,meanDefense,attackLossDb,recoveryDb,residualLossDb, ...
    recoveryPercent,meanThroughput, ...
    R.oruPacketCount,R.risPacketCount, ...
    R.invalidORUPacketCount,R.invalidRISPacketCount, ...
    R.oruStateChangeCount,R.risStateChangeCount, ...
    R.uniqueORUCommands,R.uniqueRISCommands, ...
    R.postAttackRestoredFrame,R.postAttackSameFrameS1ErrorDb, ...
    'VariableNames',{ ...
    'S1SINRDb','S2SINRDb','RISDefenderSINRDb', ...
    'AttackLossDb','RecoveryDb','ResidualLossDb', ...
    'RecoveryPercent','ThroughputMbps', ...
    'OWGTPackets','RISCPackets','InvalidOWGT','InvalidRISC', ...
    'ORUStateChanges','RISStateChanges', ...
    'UniqueORUCommands','UniqueRISCommands', ...
    'PostAttackRestoredFrame','PostAttackS1ErrorDb'});

writetable(summaryTable, ...
    fullfile(outputDirectory,"summary.csv"));

save(fullfile(outputDirectory,"matlab_results.mat"), ...
    "results","frameTable","summaryTable","-v7.3");

fprintf("\nResults saved to:\n%s\n",outputDirectory);

end



function [startedHere,message] = startMockPerRISStack(projectRoot,cfg)

script = ...
    fullfile( ...
    projectRoot, ...
    "scripts", ...
    "start_mock_per_ris_stack.sh");

assert( ...
    isfile(script), ...
    "oranRIS:MissingStartScript", ...
    "Missing mock-stack launcher: %s", ...
    script);

command = ...
    sprintf( ...
    'bash "%s"', ...
    script);

[status,output] = ...
    system(command);

if status ~= 0
    error( ...
        "oranRIS:MockStackStartFailed", ...
        "Unable to start mock per-RIS stack." + newline + ...
        "Launcher output:" + newline + ...
        "%s", ...
        output);
end

startedHere = ...
    contains( ...
    output, ...
    "STACK_STARTED=1");

alreadyRunning = ...
    contains( ...
    output, ...
    "STACK_ALREADY_RUNNING=1");

launcherReady = ...
    contains( ...
    output, ...
    "STACK_READY=1");

% Do not trust process existence alone.  Verify that the receive-side UDP
% sockets are actually bound before entering the MATLAB frame loop.
[portsReady,readinessMessage] = ...
    waitForMockStackReady(cfg);

ready = launcherReady && portsReady;

% Some launcher versions may not print STACK_READY=1 even though the stack is
% genuinely ready.  Live socket readiness is authoritative in that case.
if portsReady
    ready = true;
end

if ~ready

    message = ...
        "Mock per-RIS processes were launched but the control stack did " + ...
        "not become ready." + newline + ...
        readinessMessage + newline + ...
        "Launcher output:" + newline + ...
        string(output);

    error( ...
        "oranRIS:MockStackNotReady", ...
        "%s", ...
        message);

end

if alreadyRunning

    % The existing stack is externally owned from this MATLAB invocation.
    % Prevent cleanup from terminating it.
    startedHere = false;

    message = ...
        "Mock per-RIS stack was already running and its UDP sockets are ready.";

elseif startedHere

    message = ...
        "Mock per-RIS stack started by MATLAB and is control-ready.";

else

    % Conservative ownership rule.  If the launcher did not explicitly say
    % that this MATLAB invocation started the stack, do not claim ownership.
    startedHere = false;

    message = ...
        "Mock per-RIS stack is control-ready; MATLAB does not own its lifecycle.";

end

end


function stopMockPerRISStack(projectRoot)

script = fullfile(projectRoot,"scripts","stop_mock_per_ris_stack.sh");
if ~isfile(script)
    return
end

system(sprintf('bash "%s"',script));

end



function [ready,message] = waitForMockStackReady(cfg)
%WAITFORMOCKSTACKREADY Wait until all required mock UDP receivers are bound.
%
% This function is intentionally read-only: it never kills or starts a
% process.  It is therefore safe in externally-managed/manual mode.

timeoutSeconds = ...
    double(cfg.network.externalStackReadyTimeoutSeconds);

pollSeconds = ...
    double(cfg.network.externalStackPollSeconds);

required = [ ...
    double(cfg.network.mockODUKpmPort), ...
    double(cfg.network.mockOCUF1Port), ...
    double(cfg.network.mockODUE2ControlPort), ...
    double(cfg.network.mockXAppKpmPort), ...
    double(cfg.network.mockXAppCsiPort), ...
    double(cfg.network.servingSyncPort)];

labels = [ ...
    "O-DU KPM", ...
    "O-CU F1-like", ...
    "O-DU E2 control", ...
    "xApp KPM", ...
    "xApp CSI", ...
    "xApp SERV"];

tStart = tic;

lastBound = false(size(required));

while toc(tStart) <= timeoutSeconds

    for k = 1:numel(required)
        lastBound(k) = isUdpPortBound(required(k));
    end

    if all(lastBound)

        ready = true;

        message = ...
            "Mock per-RIS stack is control-ready. Bound UDP ports: " + ...
            strjoin(string(required),", ");

        return

    end

    pause(pollSeconds);

end

ready = false;

missing = required(~lastBound);
missingLabels = labels(~lastBound);

parts = strings(1,numel(missing));

for k = 1:numel(missing)
    parts(k) = ...
        missingLabels(k) + "=" + string(missing(k));
end

message = ...
    "Mock per-RIS stack did not become ready within " + ...
    string(timeoutSeconds) + " s. Missing UDP receivers: " + ...
    strjoin(parts,", ") + "." + newline + ...
    "For manual mode, start oran_odu_mock, oran_ocu_mock, and " + ...
    "oran_ris_xapp --mock --per-ris, then rerun the experiment.";

end


function bound = isUdpPortBound(port)
%ISUDPPORTBOUND Return true when a local process owns the UDP port.
%
% Primary implementation uses lsof, which is available on macOS.
% A netstat fallback is included for environments where lsof is unavailable.

port = double(port);

[hasLsof,~] = ...
    system("command -v lsof >/dev/null 2>&1");

if hasLsof == 0

    command = ...
        sprintf( ...
        'lsof -nP -iUDP:%d 2>/dev/null', ...
        port);

    [status,output] = ...
        system(command);

    bound = ...
        status == 0 && ...
        strlength(strtrim(string(output))) > 0;

    return

end

% Portable fallback.  We only use it if lsof is unavailable.
command = ...
    sprintf( ...
    'netstat -an 2>/dev/null | grep -E "[\\.:]%d([[:space:]]|$)"', ...
    port);

[status,output] = ...
    system(command);

bound = ...
    status == 0 && ...
    strlength(strtrim(string(output))) > 0;

end


function out = mergeStructRecursive(base,override)
%MERGESTRUCTRECURSIVE Recursively overlay override fields onto base.

if ~isstruct(base) || ~isstruct(override)
    out = override;
    return
end

out = base;

names = fieldnames(override);

for k = 1:numel(names)

    name = names{k};

    if isfield(out,name) && ...
            isstruct(out.(name)) && ...
            isstruct(override.(name))

        out.(name) = ...
            mergeStructRecursive( ...
            out.(name), ...
            override.(name));

    else

        out.(name) = ...
            override.(name);

    end

end

end


function value = localPercentile(x,p)

x = sort(double(x(:)));
x = x(isfinite(x));

if isempty(x)
    value = NaN;
    return
end

if numel(x)==1
    value = x(1);
    return
end

position = 1 + (numel(x)-1)*p/100;
lo = floor(position);
hi = ceil(position);

if lo==hi
    value = x(lo);
else
    a = position-lo;
    value = x(lo)+a*(x(hi)-x(lo));
end

end
