clc

projectRoot = fileparts(fileparts(fileparts(mfilename("fullpath"))));
addpath(genpath(fullfile(projectRoot,"matlab")));

cfg = defaultConfig;
cfg.untrustedRIS.enabled = true;
cfg.attack.enabled = true;
cfg.attack.type = "csi-bias";
cfg.measurement.dropoutProbability = 0;

dataset = generateAIBeamDataset(cfg,5000);
modelFile = fullfile(projectRoot,"models","ai_beam_model.txt");
if ~isfolder(fileparts(modelFile))
    mkdir(fileparts(modelFile));
end
model = trainAIBeamPolicy(dataset,modelFile); %#ok<NASGU>
