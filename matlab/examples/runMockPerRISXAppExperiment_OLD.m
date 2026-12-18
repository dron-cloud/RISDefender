function results = runMockPerRISXAppExperiment(projectRoot,cfgOverride)
%RUNMOCKPERRISXAPPEXPERIMENT Close-RIS software-in-the-loop xApp experiment.
if nargin<1 || strlength(string(projectRoot))==0
    projectRoot = fileparts(fileparts(fileparts(mfilename("fullpath"))));
end
addpath(genpath(fullfile(projectRoot,"matlab")));

if nargin>=2 && ~isempty(cfgOverride)
    cfg = cfgOverride;
else
    cfg = defaultConfig;
end
cfg.channel.backend = "analytic";
cfg.numFrames = 500;
cfg.controlPeriodSeconds = 0.10;
cfg.randomSeed = 31;
cfg.measurement.dropoutProbability = 0; % deterministic CSI/KPM pairing
cfg.kpi.mapping = "mock-adaptive-link-v1";

cfg.position.oru = [0;0;12];
cfg.position.ris = [20;8;6];
cfg.position.ue = [38;4;1.5];

az = 30; horizontalRange = 25; height = 7;
malicious1 = [horizontalRange*cosd(az);horizontalRange*sind(az);height];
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

cfg.network.sendRISPackets = false;
cfg.network.sendCSIPackets = false; % full CSI2 is optional for the proposed per-RIS controller

fprintf("Mock attack configuration: amplitudeEfficiency=[%.2f %.2f], reflectionGainLinear=[%.2f %.2f]\n", ...
    cfg.untrustedRIS.amplitudeEfficiency(1),cfg.untrustedRIS.amplitudeEfficiency(2), ...
    cfg.untrustedRIS.reflectionGainLinear(1),cfg.untrustedRIS.reflectionGainLinear(2));

fprintf("Using runMockPerRISXAppPlant from: %s\n", which("runMockPerRISXAppPlant"));
results = runMockPerRISXAppPlant(cfg);

assert(isfield(results,"plantVersion") && ...
    string(results.plantVersion)=="per-ris-plant-v6.3-latency", ...
    "oranRIS:MixedMATLABInstallation", ...
    ["The experiment wrapper requires the latency-instrumented v6.3 plant but MATLAB resolved an older " + ...
     "runMockPerRISXAppPlant.m. Run `which runMockPerRISXAppPlant -all`, " + ...
     "remove the older copy from the MATLAB path, then rerun."]);
assert(isfield(results,"oruCommandUpdated") && isfield(results,"risCommandUpdated"), ...
    "oranRIS:MissingCommandUpdateFields", ...
    "The loaded plant is missing v6.2 command-update fields.");

attackMask = false(cfg.numFrames,1);
attackMask(51:450) = true;
fprintf("\nMock per-RIS xApp experiment complete.\n");
fprintf("Attack-active mean SINR: %.3f dB\n",mean(results.sinrDb(attackMask),"omitnan"));
fprintf("Attack-active mean throughput: %.3f Mbps\n", ...
    mean(results.throughputMbps(attackMask),"omitnan"));
fprintf("Frames receiving a new xApp command: %d\n",sum(results.commandUpdated));
fprintf("OWGT packets received: %d\n",results.reliability.oruPacketCount);
fprintf("RISC packets received: %d\n",results.reliability.risPacketCount);
fprintf("O-RU state changes: %d\n",results.reliability.oruStateChangeCount);
fprintf("RIS state changes: %d\n",results.reliability.risStateChangeCount);
fprintf("Unique O-RU commands: %d\n",results.reliability.uniqueORUCommands);
fprintf("Unique RIS commands: %d\n",results.reliability.uniqueRISCommands);
fprintf("RIS common correction quantized to no change: %d\n", ...
    results.reliability.risQuantizedNoChange);
fprintf("Post-attack nominal O-RU restore: %d\n",results.reliability.postAttackORURestored);
fprintf("Post-attack nominal RIS restore: %d\n",results.reliability.postAttackRISRestored);
fprintf("Post-attack same-frame S1 SINR error: %.6g dB\n", ...
    results.reliability.postAttackSameFrameS1ErrorDb);
attackRecovery = results.sinrRecoveryDb(attackMask);
attackResidual = results.residualLossDb(attackMask);
attackMitigation = results.mitigationPercent(attackMask);
fprintf("Attack-active mean S1 SINR: %.3f dB\n",mean(results.s1SinrDb(attackMask),"omitnan"));
fprintf("Attack-active mean S2 SINR: %.3f dB\n",mean(results.s2SinrDb(attackMask),"omitnan"));
fprintf("Attack-active mean SINR recovery vs S2: %.3f dB\n",mean(attackRecovery,"omitnan"));
fprintf("Attack-active mean residual loss vs S1: %.3f dB\n",mean(attackResidual,"omitnan"));
fprintf("Attack-active mean mitigation: %.2f%%\n",mean(attackMitigation,"omitnan"));

loop = results.closedLoopLatencyMs;
loop = loop(isfinite(loop) & loop>=0);
if ~isempty(loop)
    fprintf("Closed-loop latency samples: %d\n",numel(loop));
    fprintf("Closed-loop latency mean: %.3f ms\n",mean(loop));
    fprintf("Closed-loop latency median: %.3f ms\n",median(loop));
    fprintf("Closed-loop latency p95: %.3f ms\n",prctile(loop,95));
    fprintf("Closed-loop latency p99: %.3f ms\n",prctile(loop,99));
    fprintf("Closed-loop latency max: %.3f ms\n",max(loop));
else
    warning("oranRIS:NoClosedLoopLatency", ...
        ["No version-2 paired OWGT/RISC command produced a closed-loop " + ...
         "latency sample. Rebuild the C++ xApp with the latency update."]);
end

save(fullfile(projectRoot,"results","mock_per_ris_stack_logs","matlab_results.mat"), ...
    "results","-v7.3");
end
