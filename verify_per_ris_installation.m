function verify_per_ris_installation(projectRoot)
if nargin < 1
    projectRoot = "/Users/dron/Downloads/oran_ris_twin_gptoss_testbed";
end
restoredefaultpath;
addpath(genpath(fullfile(projectRoot,"matlab")));
rehash toolboxcache;

fprintf("Experiment wrapper:\n");
disp(which("runMockPerRISXAppExperiment","-all"));
fprintf("Plant implementation:\n");
disp(which("runMockPerRISXAppPlant","-all"));

expectedExperiment = fullfile(projectRoot,"matlab","examples","runMockPerRISXAppExperiment.m");
expectedPlant = fullfile(projectRoot,"matlab","interfaces","runMockPerRISXAppPlant.m");
actualExperiment = which("runMockPerRISXAppExperiment");
actualPlant = which("runMockPerRISXAppPlant");
assert(strcmp(actualExperiment,expectedExperiment), ...
    "Wrong runMockPerRISXAppExperiment resolved: %s", actualExperiment);
assert(strcmp(actualPlant,expectedPlant), ...
    "Wrong runMockPerRISXAppPlant resolved: %s", actualPlant);

fprintf("MATLAB path is using the intended per-RIS v6.1 files.\n");
end
