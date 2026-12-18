function cfg = configureRQ4URISDeployment(cfg,pool,M,attackMode)
%CONFIGURERQ4URISDEPLOYMENT Configure exactly M nested U-RISs for RQ4.
%
% The RQ4 deployment is nested:
%
%   M = 1  -> pool(:,1)
%   M = 2  -> pool(:,1:2)
%   M = 4  -> pool(:,1:4)
%   ...
%
% Thus, increasing M adds U-RISs without changing the previously active
% surfaces. All per-U-RIS attack parameters are sliced from the same fixed
% pool to ensure a paired scalability experiment.
%
% This helper is aligned with the canonical U-RIS attack model used in the
% calibrated RQ2/RQ3 experiments.

arguments
    cfg (1,1) struct
    pool (1,1) struct
    M (1,1) double {mustBeInteger,mustBePositive}
    attackMode (1,1) string
end

%% ========================================================================
% 1. Validate requested U-RIS count
% ========================================================================

requiredPoolFields = [ ...
    "positions"
    "orientationsDeg"
    "numElements"
    "amplitudeEfficiency"
    "reflectionGainLinear"
    "targetAmplitudeRatio"];

for k = 1:numel(requiredPoolFields)

    fieldName = requiredPoolFields(k);

    assert(isfield(pool,fieldName), ...
        "oranRIS:RQ4MissingPoolField", ...
        "RQ4 U-RIS pool is missing required field: %s", ...
        fieldName);

end

numberOfPoolSurfaces = size(pool.positions,2);

assert(M<=numberOfPoolSurfaces, ...
    "oranRIS:RQ4TooManySurfaces", ...
    "Requested M=%d but the fixed RQ4 pool contains only %d surfaces.", ...
    M,numberOfPoolSurfaces);

%% ========================================================================
% 2. Validate fixed pool dimensions
% ========================================================================

assert(size(pool.positions,1)==3, ...
    "oranRIS:RQ4InvalidPoolPositions", ...
    "pool.positions must have size 3 x N.");

assert(size(pool.orientationsDeg,1)==3, ...
    "oranRIS:RQ4InvalidPoolOrientations", ...
    "pool.orientationsDeg must have size 3 x N.");

assert(size(pool.orientationsDeg,2)>=M, ...
    "oranRIS:RQ4InsufficientOrientations", ...
    "Not enough U-RIS orientations for M=%d.",M);

vectorFields = [ ...
    "numElements"
    "amplitudeEfficiency"
    "reflectionGainLinear"
    "targetAmplitudeRatio"];

for k = 1:numel(vectorFields)

    fieldName = vectorFields(k);

    assert(numel(pool.(fieldName))>=M, ...
        "oranRIS:RQ4InsufficientPoolValues", ...
        "pool.%s contains fewer than M=%d values.", ...
        fieldName,M);

end

%% ========================================================================
% 3. Canonical attack mode
% ========================================================================

canonicalModes = [ ...
    "destructive"
    "coherent-destructive"
    "random-search"
    "fast-switching"];

attackMode = lower(strtrim(attackMode));

assert(ismember(attackMode,canonicalModes), ...
    "oranRIS:RQ4InvalidAttackMode", ...
    "Unsupported RQ4 attack mode: %s", ...
    attackMode);

%% ========================================================================
% 4. Enable U-RIS attack and expose geometry to RISDefender
% ========================================================================

if ~isfield(cfg,"untrustedRIS") || ...
        ~isstruct(cfg.untrustedRIS)

    cfg.untrustedRIS = struct();

end

cfg.untrustedRIS.enabled = true;

% RISDefender knows estimated U-RIS geometry but never receives the
% instantaneous attacker-controlled reflection phases.
cfg.untrustedRIS.controllerKnowsGeometry = true;

%% ========================================================================
% 5. Nested U-RIS deployment
% ========================================================================

% IMPORTANT:
% Always use the first M entries of the fixed pool. This ensures:
%
% U_1 subset U_2 subset U_4 subset U_6 subset U_8.
%
% Existing U-RIS geometry is therefore unchanged when M increases.

cfg.untrustedRIS.positions = ...
    pool.positions(:,1:M);

cfg.untrustedRIS.orientationsDeg = ...
    pool.orientationsDeg(:,1:M);

cfg.untrustedRIS.numElements = ...
    reshape(pool.numElements(1:M),1,[]);

cfg.untrustedRIS.amplitudeEfficiency = ...
    reshape(pool.amplitudeEfficiency(1:M),1,[]);

cfg.untrustedRIS.reflectionGainLinear = ...
    reshape(pool.reflectionGainLinear(1:M),1,[]);

cfg.untrustedRIS.targetAmplitudeRatio = ...
    reshape(pool.targetAmplitudeRatio(1:M),1,[]);

%% ========================================================================
% 6. Attack configuration
% ========================================================================

cfg.untrustedRIS.mode = ...
    repmat(attackMode,1,M);

cfg.untrustedRIS.startFrame = ...
    repmat(51,1,M);

cfg.untrustedRIS.stopFrame = ...
    repmat(450,1,M);

%% ========================================================================
% 7. Canonical calibrated attack parameters
% ========================================================================

% Target-relative calibration:
% each U-RIS contribution is calibrated relative to the legitimate target
% field and scales with its current O-RU illumination.

cfg.untrustedRIS.calibrationMode = ...
    "target-relative";

% Finite-resolution attacker phase control.
cfg.untrustedRIS.attackPhaseBits = 2;

% Compatibility alias used by older attack helpers.
cfg.untrustedRIS.phaseBits = ...
    cfg.untrustedRIS.attackPhaseBits;

% Random-search attacker evaluates 16 realizable configurations.
cfg.untrustedRIS.randomSearchTrials = 16;

% Compatibility alias used by older attack helpers.
cfg.untrustedRIS.randomSearchCandidates = ...
    cfg.untrustedRIS.randomSearchTrials;

% Reference O-RU codebook beam used for target-relative calibration.
cfg.untrustedRIS.referenceBeamIndex = 10;

%% ========================================================================
% 8. Basic physical sanity checks
% ========================================================================

assert(all(isfinite(cfg.untrustedRIS.positions),"all"), ...
    "oranRIS:RQ4NonfinitePosition", ...
    "U-RIS positions must be finite.");

assert(all(isfinite(cfg.untrustedRIS.orientationsDeg),"all"), ...
    "oranRIS:RQ4NonfiniteOrientation", ...
    "U-RIS orientations must be finite.");

assert(all(cfg.untrustedRIS.numElements>0), ...
    "oranRIS:RQ4InvalidElementCount", ...
    "Every U-RIS must contain at least one element.");

assert(all(cfg.untrustedRIS.amplitudeEfficiency>0 & ...
           cfg.untrustedRIS.amplitudeEfficiency<=1), ...
    "oranRIS:RQ4InvalidEfficiency", ...
    "U-RIS amplitude efficiencies must lie in (0,1].");

assert(all(cfg.untrustedRIS.reflectionGainLinear>=0), ...
    "oranRIS:RQ4InvalidReflectionGain", ...
    "U-RIS reflection gains must be nonnegative.");

assert(all(cfg.untrustedRIS.targetAmplitudeRatio>=0), ...
    "oranRIS:RQ4InvalidTargetRatio", ...
    "U-RIS target amplitude ratios must be nonnegative.");

assert(all(cfg.untrustedRIS.startFrame>=1), ...
    "oranRIS:RQ4InvalidStartFrame", ...
    "U-RIS start frames must be >= 1.");

assert(all(cfg.untrustedRIS.stopFrame<=cfg.numFrames), ...
    "oranRIS:RQ4InvalidStopFrame", ...
    "U-RIS stop frames exceed cfg.numFrames.");

assert(all(cfg.untrustedRIS.stopFrame >= ...
           cfg.untrustedRIS.startFrame), ...
    "oranRIS:RQ4InvalidAttackInterval", ...
    "Every U-RIS stop frame must be >= its start frame.");

%% ========================================================================
% 9. Verify exactly M surfaces are configured
% ========================================================================

assert(size(cfg.untrustedRIS.positions,2)==M);
assert(size(cfg.untrustedRIS.orientationsDeg,2)==M);

perRISFields = [ ...
    "numElements"
    "amplitudeEfficiency"
    "reflectionGainLinear"
    "targetAmplitudeRatio"
    "mode"
    "startFrame"
    "stopFrame"];

for k = 1:numel(perRISFields)

    fieldName = perRISFields(k);

    assert(numel(cfg.untrustedRIS.(fieldName))==M, ...
        "oranRIS:RQ4PerRISSizeMismatch", ...
        "cfg.untrustedRIS.%s must contain exactly M=%d values.", ...
        fieldName,M);

end

%% ========================================================================
% 10. Verify full RQ4 attack configuration
% ========================================================================

validateRQ4URISConfiguration(cfg,M);

end