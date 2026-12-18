function cfg = setRQ6PhaseResolution(cfg,BO,BL)
%SETRQ6PHASERESOLUTION Configure finite phase resolution for RQ6.
%
%   cfg = setRQ6PhaseResolution(cfg,BO,BL)
%
%   BO : O-RU beamforming phase resolution in bits.
%   BL : authorized-RIS phase resolution in bits.
%
% RQ6 varies only:
%   cfg.oru.phaseBits
%   cfg.ris.phaseBits
%
% The U-RIS attack-side phase resolution must remain unchanged.
%
% If cfg.cdrl.phaseBits exists, it is synchronized with the O-RU
% resolution to avoid inconsistent configuration state.

arguments
    cfg (1,1) struct
    BO (1,1) double {mustBeInteger,mustBePositive}
    BL (1,1) double {mustBeInteger,mustBePositive}
end

%% ========================================================================
% Validate required configuration fields
% ========================================================================

assert(isfield(cfg,"oru") && ...
       isfield(cfg.oru,"phaseBits"), ...
    "RQ6:MissingORUPhaseBits", ...
    "Expected cfg.oru.phaseBits in the project configuration.");

assert(isfield(cfg,"ris") && ...
       isfield(cfg.ris,"phaseBits"), ...
    "RQ6:MissingRISPhaseBits", ...
    "Expected cfg.ris.phaseBits in the project configuration.");

% RQ6 currently evaluates:
%   B_O in {2,3,4,5}
%   B_L in {1,2,3}
assert(BO>=1 && BO<=8, ...
    "RQ6:InvalidORUPhaseResolution", ...
    "O-RU phase resolution must be between 1 and 8 bits.");

assert(BL>=1 && BL<=8, ...
    "RQ6:InvalidRISPhaseResolution", ...
    "Authorized-RIS phase resolution must be between 1 and 8 bits.");

%% ========================================================================
% Preserve attack-side hardware state for audit
% ========================================================================

hasURISPhaseBits = ...
    isfield(cfg,"untrustedRIS") && ...
    isfield(cfg.untrustedRIS,"phaseBits");

hasAttackPhaseBits = ...
    isfield(cfg,"untrustedRIS") && ...
    isfield(cfg.untrustedRIS,"attackPhaseBits");

if hasURISPhaseBits
    originalURISPhaseBits = ...
        cfg.untrustedRIS.phaseBits;
else
    originalURISPhaseBits = [];
end

if hasAttackPhaseBits
    originalAttackPhaseBits = ...
        cfg.untrustedRIS.attackPhaseBits;
else
    originalAttackPhaseBits = [];
end

%% ========================================================================
% Apply O-RU and authorized-RIS hardware resolutions
% ========================================================================

cfg.oru.phaseBits = BO;
cfg.ris.phaseBits = BL;

%% ========================================================================
% Keep mirrored O-RU resolution synchronized
% ========================================================================

if isfield(cfg,"cdrl") && ...
        isfield(cfg.cdrl,"phaseBits")

    cfg.cdrl.phaseBits = BO;

end

%% ========================================================================
% Validate requested changes
% ========================================================================

assert(cfg.oru.phaseBits==BO, ...
    "RQ6:ORUPhaseBitsNotApplied", ...
    "Failed to apply O-RU phase resolution.");

assert(cfg.ris.phaseBits==BL, ...
    "RQ6:RISPhaseBitsNotApplied", ...
    "Failed to apply authorized-RIS phase resolution.");

if isfield(cfg,"cdrl") && ...
        isfield(cfg.cdrl,"phaseBits")

    assert(cfg.cdrl.phaseBits==BO, ...
        "RQ6:CDRLPhaseBitsNotSynchronized", ...
        "cfg.cdrl.phaseBits was not synchronized with cfg.oru.phaseBits.");

end

%% ========================================================================
% Verify that U-RIS attack hardware was not modified
% ========================================================================

if hasURISPhaseBits

    assert(isequal( ...
        cfg.untrustedRIS.phaseBits, ...
        originalURISPhaseBits), ...
        "RQ6:URISPhaseBitsChanged", ...
        "RQ6 phase-resolution helper must not modify U-RIS phase bits.");

end

if hasAttackPhaseBits

    assert(isequal( ...
        cfg.untrustedRIS.attackPhaseBits, ...
        originalAttackPhaseBits), ...
        "RQ6:AttackPhaseBitsChanged", ...
        "RQ6 phase-resolution helper must not modify attack phase bits.");

end

%% ========================================================================
% Console audit
% ========================================================================

fprintf( ...
    "Configured hardware resolution: B_O=%d bits, B_L=%d bits\n", ...
    BO,BL);

if hasAttackPhaseBits
    fprintf( ...
        "U-RIS attack phase resolution preserved: %g bits\n", ...
        cfg.untrustedRIS.attackPhaseBits);
elseif hasURISPhaseBits
    fprintf( ...
        "U-RIS phase resolution preserved: %g bits\n", ...
        cfg.untrustedRIS.phaseBits);
end

end
