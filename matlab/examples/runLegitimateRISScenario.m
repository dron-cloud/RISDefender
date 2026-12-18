function log = runLegitimateRISScenario(cfg)
%RUNLEGITIMATERISSCENARIO S1 legitimate-RIS baseline.
%
% S1:
%   Legitimate RIS : ON
%   Malicious RIS  : OFF
%   Controller     : O-RU codebook beam + legitimate-RIS optimization
%
% The existing runClosedLoop implementation performs the joint
% codebook-beam and legitimate-RIS optimization and records the complete
% command sequence required later by S2.

arguments
    cfg (1,1) struct
end

fprintf('\n');
fprintf('============================================================\n');
fprintf('S1: LEGITIMATE RIS\n');
fprintf('============================================================\n');

%% Force S1 configuration

cfg.ris.enabled = true;
cfg.untrustedRIS.enabled = false;

if isfield(cfg,'llm')
    cfg.llm.enabled = false;
end

if isfield(cfg,'network')
    cfg.network.sendRISPackets = false;
end

%% Verify required implementation

assert(~isempty(which('runClosedLoop')), ...
    ['runClosedLoop is required for S1 but cannot be found ' ...
     'on the MATLAB path.']);

%% Reproducibility

rng(cfg.randomSeed,"twister");

%% Run existing joint beam/RIS controller

log = runClosedLoop(cfg);

%% Add scenario metadata

log.scenario = "S1";

log.method = "legitimate-ris";

log.description = ...
    "O-RU codebook beam plus legitimate-RIS optimization";

%% Verify that S1 produced commands required by S2

assert(isfield(log,'beam') && ...
       numel(log.beam)==cfg.numFrames, ...
       'S1 did not produce the required beam command sequence.');

assert(isfield(log,'phaseIndex') && ...
       isequal(size(log.phaseIndex), ...
       [cfg.ris.numElements cfg.numFrames]), ...
       ['S1 did not produce the required legitimate-RIS ' ...
        'phase-index sequence.']);

assert(isfield(log,'oruWeights'), ...
    'S1 did not record O-RU beam weights.');

assert(isfield(log,'risCoeff'), ...
    'S1 did not record legitimate-RIS coefficients.');

%% Compatibility fields for S0-S6 comparison

if ~isfield(log,'llmPublishedContextCount')
    log.llmPublishedContextCount = 0;
end

if ~isfield(log,'llmAcceptedIntentFrameCount')
    log.llmAcceptedIntentFrameCount = 0;
end

if ~isfield(log,'llmFallbackFrameCount')
    log.llmFallbackFrameCount = 0;
end

fprintf('\nS1 command sequence generated successfully.\n');
fprintf('Frames             : %d\n',cfg.numFrames);
fprintf('O-RU beam commands : %d\n',numel(log.beam));
fprintf('RIS command matrix : %d x %d\n', ...
    size(log.phaseIndex,1), ...
    size(log.phaseIndex,2));

fprintf('============================================================\n');

end
