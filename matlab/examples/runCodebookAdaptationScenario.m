function log = runCodebookAdaptationScenario(cfg)
%RUNCODEBOOKADAPTATIONSCENARIO
% S3 conventional codebook adaptation under malicious-RIS attack.
%
% S3:
%   Legitimate RIS : ON
%   Malicious RIS  : ON
%   Controller     : ordinary codebook beam + RIS optimization
%   Explicit nulls : OFF
%   LLM            : OFF
%
% The controller reacts through the ordinary measured CSI/KPM path.
% Malicious-RIS geometry is not provided to the controller.

arguments
    cfg (1,1) struct
end

fprintf('\n');
fprintf('============================================================\n');
fprintf('S3: CODEBOOK ADAPTATION\n');
fprintf('============================================================\n');

%% Force S3 configuration

cfg.ris.enabled = true;
cfg.untrustedRIS.enabled = true;

cfg.untrustedRIS.controllerKnowsGeometry = false;

if isfield(cfg,'llm')
    cfg.llm.enabled = false;
end

if isfield(cfg,'network')
    cfg.network.sendRISPackets = false;
end

%% Explicit localization is not used by S3

if isfield(cfg,'localization')
    cfg.localization.enabled = false;
end

%% Verify implementation

assert(~isempty(which('runClosedLoop')), ...
    ['runClosedLoop is required for S3 but cannot be found ' ...
     'on the MATLAB path.']);

%% Reproducibility

rng(cfg.randomSeed,"twister");

%% Conventional adaptive controller

log = runClosedLoop(cfg);

%% Scenario metadata

log.scenario = "S3";

log.method = "codebook-adaptation";

log.description = ...
    "16-beam O-RU codebook adaptation plus legitimate-RIS optimization";

log.explicitMaliciousRISDefense = false;

%% Verify codebook nature of the O-RU commands

assert(isfield(log,'beam'), ...
    'S3 did not record O-RU beam indices.');

assert(all(log.beam>=1 & ...
           log.beam<=cfg.oru.numBeams), ...
    'S3 generated an invalid O-RU codebook beam.');

assert(isfield(log,'oruWeights'), ...
    'S3 did not record O-RU beam weights.');

assert(isfield(log,'phaseIndex'), ...
    'S3 did not record legitimate-RIS commands.');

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

fprintf('\nS3 conventional adaptation complete.\n');

fprintf('Unique O-RU beams used: %d\n', ...
    numel(unique(log.beam)));

if isfield(log,'untrustedRISActive')

    fprintf('Attack frames         : %d\n', ...
        nnz(log.untrustedRISActive));

end

fprintf('============================================================\n');

end
