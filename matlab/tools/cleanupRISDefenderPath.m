function cleanupRISDefenderPath(projectRoot)
%CLEANUPRISDEFENDERPATH Remove the duplicate shadowed plant implementation.
%
% Keeps:
%   matlab/interfaces/runMockPerRISXAppPlant.m
%
% Renames:
%   matlab/examples/runMockPerRISXAppPlant.m
% to:
%   matlab/examples/runMockPerRISXAppPlant_old.m

if nargin < 1 || strlength(string(projectRoot))==0
    error("Provide projectRoot.");
end

projectRoot = string(projectRoot);

keepPlant = fullfile(projectRoot,"matlab","interfaces", ...
    "runMockPerRISXAppPlant.m");

duplicatePlant = fullfile(projectRoot,"matlab","examples", ...
    "runMockPerRISXAppPlant.m");

backupPlant = fullfile(projectRoot,"matlab","examples", ...
    "runMockPerRISXAppPlant_old.m");

assert(isfile(keepPlant), ...
    "Expected active plant does not exist: %s",keepPlant);

if isfile(duplicatePlant)
    if isfile(backupPlant)
        delete(backupPlant);
    end
    movefile(duplicatePlant,backupPlant);
    fprintf("Renamed duplicate plant:\n  %s\n->%s\n", ...
        duplicatePlant,backupPlant);
end

restoredefaultpath
addpath(genpath(fullfile(projectRoot,"matlab")));
clear functions
rehash toolboxcache

resolved = string(which("runMockPerRISXAppPlant","-all"));
resolved = resolved(strlength(resolved)>0);

fprintf("\nResolved runMockPerRISXAppPlant:\n");
disp(resolved)

assert(numel(resolved)==1, ...
    "More than one runMockPerRISXAppPlant remains on the path.");

fprintf("Path cleanup complete.\n");

end
