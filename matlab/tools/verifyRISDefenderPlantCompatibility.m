function verifyRISDefenderPlantCompatibility(projectRoot)
%VERIFYRISDEFENDERPLANTCOMPATIBILITY Check the active plant before running.
%
% This file deliberately does not overwrite runMockPerRISXAppPlant.m.
% Your repository already had a v2-compatible active interface plant that
% successfully decoded originKPM and produced O-RU state changes. Overwriting
% that file with the older v1-only implementation caused the regression.

if nargin < 1 || strlength(string(projectRoot))==0
    error("Provide projectRoot.");
end

projectRoot = string(projectRoot);

restoredefaultpath
addpath(genpath(fullfile(projectRoot,"matlab")));
clear functions
rehash toolboxcache

plants = string(which("runMockPerRISXAppPlant","-all"));
plants = plants(strlength(plants)>0);

fprintf("runMockPerRISXAppPlant resolution:\n");
disp(plants)

assert(numel(plants)==1, ...
    "Multiple plant implementations remain.");

plant = plants(1);
txt = fileread(plant);

mustContain = [ ...
    "originKPM"
    "closedLoop"
    "OWGT"
    "RISC"];

for k = 1:numel(mustContain)
    if ~contains(txt,mustContain(k),"IgnoreCase",true)
        warning("oranRIS:PlantFeatureMissing", ...
            "Active plant source does not visibly contain '%s'.", ...
            mustContain(k));
    end
end

if contains(txt,'expectedLength = 20+cfg.oru.numElements+4') || ...
   contains(txt,'expectedLength=20+cfg.oru.numElements+4')
    error("oranRIS:LegacyOWGTDecoder", ...
        ["The active plant contains the old v1-only OWGT length check. " + ...
         "Restore the v2-compatible interface plant before running."]);
end

fprintf("Active plant compatibility check completed.\n");

end
