function log = runRobustSectorNullDefenseScenario(cfg)
%RUNROBUSTSECTORNULLDEFENSESCENARIO
% S5 robust sector-null O-RU defense.
%
% S5:
%   Legitimate RIS : ON
%   Malicious RIS  : ON
%   O-RU control   : continuous weights
%   Defense        : robust sector nulling
%   Localization   : estimated malicious-RIS directions
%   LLM            : OFF
%
% This wrapper uses the project's existing robust sector-null
% implementation.

arguments
    cfg (1,1) struct
end

fprintf('\n');
fprintf('============================================================\n');
fprintf('S5: ROBUST SECTOR-NULL DEFENSE\n');
fprintf('============================================================\n');

%% Force S5 configuration

cfg.ris.enabled = true;
cfg.untrustedRIS.enabled = true;

cfg.untrustedRIS.controllerKnowsGeometry = false;

if isfield(cfg,'llm')
    cfg.llm.enabled = false;
end

if isfield(cfg,'network')
    cfg.network.sendRISPackets = false;
end

%% S5 requires localization

assert(isfield(cfg,'localization'), ...
    'S5 requires cfg.localization.');

assert(cfg.localization.enabled, ...
    'S5 requires cfg.localization.enabled=true.');

records = ...
    buildMaliciousRISLocalization(cfg);

assert(~isempty(records), ...
    'No malicious-RIS localization records are available for S5.');

%% Verify existing sector-null implementation

assert(~isempty(which('runRobustSectorNullScenario')), ...
    ['runRobustSectorNullScenario is required for S5 but ' ...
     'cannot be found on the MATLAB path.']);

assert(~isempty(which('runRISDefenseScenarioCore')), ...
    ['runRISDefenseScenarioCore is required for S5 but ' ...
     'cannot be found on the MATLAB path.']);

%% Reproducibility

rng(cfg.randomSeed,"twister");

%% Run actual sector-null implementation

log = runRobustSectorNullScenario(cfg);

%% Scenario metadata

log.scenario = "S5";

log.method = "robust-sector-null";

log.description = ...
    "Continuous O-RU suppression over uncertain malicious-RIS sectors";

%% Compatibility fields

if ~isfield(log,'llmPublishedContextCount')
    log.llmPublishedContextCount = 0;
end

if ~isfield(log,'llmAcceptedIntentFrameCount')
    log.llmAcceptedIntentFrameCount = 0;
end

if ~isfield(log,'llmFallbackFrameCount')
    log.llmFallbackFrameCount = 0;
end

fprintf('\nS5 robust sector-null defense complete.\n');
fprintf('Localization records : %d\n',numel(records));

if isfield(log,'untrustedRISActive')

    fprintf('Attack frames        : %d\n', ...
        nnz(log.untrustedRISActive));

end

fprintf('============================================================\n');

end
