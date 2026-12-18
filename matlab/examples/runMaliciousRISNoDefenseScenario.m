function log = runMaliciousRISNoDefenseScenario(cfg,logS1)
%RUNMALICIOUSRISNODEFENSESCENARIO
% S2 malicious-RIS attack with no defense.
%
% S2:
%   Legitimate RIS : ON
%   Malicious RIS  : ON
%   Defense        : NONE
%
% Exact S1 O-RU beam and legitimate-RIS phase commands are replayed.
% No beam optimization, RIS optimization, LLM, nulling, or defensive
% adaptation is performed during S2.

arguments
    cfg (1,1) struct
    logS1 (1,1) struct
end

fprintf('\n');
fprintf('============================================================\n');
fprintf('S2: MALICIOUS RIS, NO DEFENSE\n');
fprintf('============================================================\n');

%% Force S2 configuration

cfg.ris.enabled = true;
cfg.untrustedRIS.enabled = true;

if isfield(cfg,'llm')
    cfg.llm.enabled = false;
end

if isfield(cfg,'network')
    cfg.network.sendRISPackets = false;
end

%% Verify replay implementation

assert(~isempty(which('runReplayControlScenario')), ...
    ['runReplayControlScenario is required for S2 but cannot ' ...
     'be found on the MATLAB path.']);

%% Verify S1 command log

assert(isfield(logS1,'beam'), ...
    'S1 log does not contain logS1.beam.');

assert(isfield(logS1,'phaseIndex'), ...
    'S1 log does not contain logS1.phaseIndex.');

beamSequence = double(logS1.beam(:));

risPhaseIndexSequence = ...
    double(logS1.phaseIndex);

assert(numel(beamSequence)==cfg.numFrames, ...
    ['S1 beam sequence contains %d frames, but S2 expects ' ...
     '%d frames.'], ...
    numel(beamSequence), ...
    cfg.numFrames);

if isequal(size(risPhaseIndexSequence), ...
        [cfg.numFrames cfg.ris.numElements])

    risPhaseIndexSequence = ...
        risPhaseIndexSequence.';

end

assert(isequal( ...
    size(risPhaseIndexSequence), ...
    [cfg.ris.numElements cfg.numFrames]), ...
    ['S1 RIS phase sequence must be %d x %d. ' ...
     'Actual size is %d x %d.'], ...
    cfg.ris.numElements, ...
    cfg.numFrames, ...
    size(risPhaseIndexSequence,1), ...
    size(risPhaseIndexSequence,2));

%% Reproducibility

rng(cfg.randomSeed,"twister");

%% Exact S1 replay under malicious-RIS attack

log = runReplayControlScenario( ...
    cfg, ...
    beamSequence, ...
    risPhaseIndexSequence);

%% Scenario metadata

log.scenario = "S2";

log.method = "malicious-ris-no-defense";

log.description = ...
    "Exact replay of S1 commands under malicious-RIS attack";

log.replaySource = "S1";

log.optimizationEnabled = false;

%% Verify exact replay

assert(isequal( ...
    double(log.beam(:)), ...
    beamSequence), ...
    'S2 did not exactly replay the S1 beam sequence.');

assert(isequal( ...
    double(log.phaseIndex), ...
    risPhaseIndexSequence), ...
    'S2 did not exactly replay the S1 RIS phase sequence.');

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

fprintf('\nExact S1 command replay verified.\n');
fprintf('Replayed frames : %d\n',cfg.numFrames);

if isfield(log,'untrustedRISActive')

    fprintf('Attack frames   : %d\n', ...
        nnz(log.untrustedRISActive));

end

fprintf('============================================================\n');

end
