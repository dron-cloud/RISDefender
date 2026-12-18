clc

projectRoot = fileparts(fileparts(fileparts(mfilename("fullpath"))));
addpath(genpath(fullfile(projectRoot,"matlab")));

cfg = defaultConfig;
cfg.cdrl.enabled = true;
cfg.untrustedRIS.enabled = true;
cfg.untrustedRIS.positions = [62;38;14];
cfg.untrustedRIS.orientationsDeg = [-120;25;15];
cfg.untrustedRIS.numElements = 400;
cfg.untrustedRIS.amplitudeEfficiency = 0.8;
cfg.untrustedRIS.reflectionGainLinear = 1;
cfg.untrustedRIS.mode = "destructive";
cfg.untrustedRIS.startFrame = 1;
cfg.untrustedRIS.stopFrame = cfg.numFrames;

agentFile = fullfile(projectRoot,"models","constrained_dqn_agent.mat");
agent = trainConstrainedDQN(cfg,agentFile); %#ok<NASGU>

cfg.numFrames = 100;
cfg.untrustedRIS.stopFrame = cfg.numFrames;
logCDRL = runConstrainedDRLClosedLoop(cfg,agentFile); %#ok<NASGU>
