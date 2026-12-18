function out = buildRQ5AngularPerturbation( ...
    truePositionsM,oruPositionM,errorDeg, ...
    realizationIndex,numberOfRealizations)
%BUILDRQ5ANGULARPERTURBATION Construct controller-side U-RIS estimates.
%
% For each U-RIS, the estimated O-RU-to-U-RIS direction is placed exactly
% errorDeg away from the true direction while preserving the true
% O-RU-to-U-RIS range.
%
% For nonzero angular error, different realizations sample different
% azimuthal directions around the cone of angular radius errorDeg.
% A deterministic per-U-RIS angular offset prevents all U-RISs from being
% perturbed in exactly the same tangent direction.
%
% IMPORTANT:
%   - truePositionsM is never modified.
%   - The attack plant continues to use the true U-RIS positions.
%   - Only the controller-side U-RIS position estimates are generated here.
%
% Inputs:
%   truePositionsM       : 3-by-M true U-RIS positions [m]
%   oruPositionM         : 3-by-1 O-RU position [m]
%   errorDeg             : requested angular error [deg], 0 <= error <= 90
%   realizationIndex     : realization index
%   numberOfRealizations : total number of cone-direction realizations
%
% Output fields:
%   estimatedPositionsM
%   requestedAngularErrorDeg
%   actualAngularErrorDeg
%   meanActualAngularErrorDeg
%   maximumActualAngularErrorDeg
%   positionErrorM
%   meanPositionErrorM
%   maximumPositionErrorM
%   trueRangeM
%   estimatedRangeM
%   rangeErrorM
%   coneAzimuthRad
%   realizationIndex
%   numberOfRealizations

arguments
    truePositionsM (3,:) double {mustBeFinite}
    oruPositionM (3,1) double {mustBeFinite}

    errorDeg (1,1) double ...
        {mustBeFinite,mustBeNonnegative, ...
         mustBeLessThanOrEqual(errorDeg,90)}

    realizationIndex (1,1) double ...
        {mustBeFinite,mustBeInteger,mustBePositive}

    numberOfRealizations (1,1) double ...
        {mustBeFinite,mustBeInteger,mustBePositive}
end

%% ========================================================================
% 1. Basic validation
% ========================================================================

numberOfURIS = size(truePositionsM,2);

assert(numberOfURIS>=1, ...
    "RQ5:NoURIS", ...
    "At least one U-RIS position must be supplied.");

assert(realizationIndex<=numberOfRealizations, ...
    "RQ5:InvalidRealizationIndex", ...
    ["realizationIndex=%d exceeds numberOfRealizations=%d."], ...
    realizationIndex,numberOfRealizations);

%% ========================================================================
% 2. Allocate outputs
% ========================================================================

estimatedPositionsM = zeros(3,numberOfURIS);

actualAngularErrorDeg = zeros(1,numberOfURIS);

positionErrorM = zeros(1,numberOfURIS);

trueRangeM = zeros(1,numberOfURIS);

estimatedRangeM = zeros(1,numberOfURIS);

rangeErrorM = zeros(1,numberOfURIS);

coneAzimuthRad = zeros(1,numberOfURIS);

%% ========================================================================
% 3. Construct perturbed controller-side geometry
% ========================================================================

for m = 1:numberOfURIS

    % --------------------------------------------------------------------
    % True O-RU-to-U-RIS direction and range
    % --------------------------------------------------------------------

    displacement = ...
        truePositionsM(:,m) - oruPositionM;

    rangeM = norm(displacement,2);

    assert(isfinite(rangeM) && rangeM>0, ...
        "RQ5:InvalidURISRange", ...
        "U-RIS %d cannot coincide with the O-RU position.",m);

    trueRangeM(m) = rangeM;

    uTrue = displacement/rangeM;

    % --------------------------------------------------------------------
    % Numerically stable orthonormal tangent basis
    %
    % tangent1 and tangent2 span the plane perpendicular to uTrue.
    % --------------------------------------------------------------------

    referenceAxis = [0;0;1];

    if abs(dot(uTrue,referenceAxis))>0.90
        referenceAxis = [0;1;0];
    end

    tangent1 = cross(uTrue,referenceAxis);

    tangent1Norm = norm(tangent1,2);

    assert(tangent1Norm>sqrt(eps), ...
        "RQ5:DegenerateTangentBasis", ...
        "Unable to construct tangent basis for U-RIS %d.",m);

    tangent1 = tangent1/tangent1Norm;

    tangent2 = cross(uTrue,tangent1);
    tangent2 = tangent2/norm(tangent2,2);

    % Numerical orthogonality audit.
    assert(abs(dot(uTrue,tangent1))<1e-12 && ...
           abs(dot(uTrue,tangent2))<1e-12 && ...
           abs(dot(tangent1,tangent2))<1e-12, ...
        "RQ5:InvalidTangentBasis", ...
        "Constructed tangent basis is not orthogonal for U-RIS %d.",m);

    % --------------------------------------------------------------------
    % Construct estimated direction
    % --------------------------------------------------------------------

    if errorDeg==0

        % Perfect controller-side localization.
        psi = 0;
        uEstimated = uTrue;

    else

        % Uniformly sample directions around the angular-error cone.
        %
        % Across realizations, each individual U-RIS samples the full cone.
        % The second term introduces a deterministic per-U-RIS offset so
        % that all U-RIS estimates are not perturbed along the same tangent
        % direction within a realization.

        psi = ...
            2*pi*(realizationIndex-1)/numberOfRealizations + ...
            2*pi*(m-1)/(numberOfURIS*numberOfRealizations);

        tangentDirection = ...
            cos(psi)*tangent1 + ...
            sin(psi)*tangent2;

        % Point exactly errorDeg away from uTrue on the unit sphere.
        uEstimated = ...
            cosd(errorDeg)*uTrue + ...
            sind(errorDeg)*tangentDirection;

        % Normalize only to remove floating-point accumulation.
        uEstimated = uEstimated/norm(uEstimated,2);

    end

    coneAzimuthRad(m) = psi;

    % --------------------------------------------------------------------
    % Preserve the true O-RU-to-U-RIS range
    % --------------------------------------------------------------------

    estimatedPositionsM(:,m) = ...
        oruPositionM + rangeM*uEstimated;

    estimatedDisplacement = ...
        estimatedPositionsM(:,m) - oruPositionM;

    estimatedRangeM(m) = ...
        norm(estimatedDisplacement,2);

    rangeErrorM(m) = ...
        estimatedRangeM(m) - rangeM;

    % --------------------------------------------------------------------
    % Measure the realized angular error
    % --------------------------------------------------------------------

    cosineValue = real(dot(uTrue,uEstimated));

    % Protect acosd against floating-point excursions outside [-1,1].
    cosineValue = max(-1,min(1,cosineValue));

    actualAngularErrorDeg(m) = ...
        acosd(cosineValue);

    % --------------------------------------------------------------------
    % Euclidean position error
    %
    % For equal ranges r and angular separation DeltaOmega:
    %
    % ||p_hat-p|| = 2*r*sin(DeltaOmega/2).
    % --------------------------------------------------------------------

    positionErrorM(m) = norm( ...
        estimatedPositionsM(:,m) - ...
        truePositionsM(:,m),2);

end

%% ========================================================================
% 4. Numerical validation
% ========================================================================

angularToleranceDeg = 1e-8;

assert(max(abs( ...
        actualAngularErrorDeg-errorDeg)) < angularToleranceDeg, ...
    "RQ5:AngularPerturbationMismatch", ...
    ["Generated U-RIS angular error does not match the requested " ...
     "error of %.12g degrees."], ...
    errorDeg);

% The estimated geometry must preserve every O-RU-to-U-RIS range.
rangeToleranceM = ...
    1e-10*max(1,max(trueRangeM));

assert(max(abs(rangeErrorM)) < rangeToleranceM, ...
    "RQ5:RangeNotPreserved", ...
    ["Angular perturbation changed an O-RU-to-U-RIS range. " ...
     "Maximum range error = %.3e m."], ...
    max(abs(rangeErrorM)));

% Independent geometric check using the chord-length identity:
%
%   d = 2 r sin(DeltaOmega/2).
%
expectedPositionErrorM = ...
    2*trueRangeM*sind(errorDeg/2);

positionToleranceM = ...
    1e-9*max(1,max(trueRangeM));

assert(max(abs( ...
        positionErrorM-expectedPositionErrorM)) < positionToleranceM, ...
    "RQ5:PositionErrorMismatch", ...
    ["Measured position error is inconsistent with the requested " ...
     "angular perturbation."]);

% At zero angular error, the estimated positions must reproduce the true
% positions to floating-point precision.
if errorDeg==0

    zeroErrorToleranceM = ...
        1e-12*max(1,max(trueRangeM));

    assert(max(abs( ...
            estimatedPositionsM(:)-truePositionsM(:))) < ...
            zeroErrorToleranceM, ...
        "RQ5:ZeroErrorMismatch", ...
        ["At zero angular error, estimated and true U-RIS positions " ...
         "must coincide."]);

end

%% ========================================================================
% 5. Output
% ========================================================================

out = struct();

out.estimatedPositionsM = ...
    estimatedPositionsM;

out.requestedAngularErrorDeg = ...
    errorDeg;

out.actualAngularErrorDeg = ...
    actualAngularErrorDeg;

out.meanActualAngularErrorDeg = ...
    mean(actualAngularErrorDeg);

out.maximumActualAngularErrorDeg = ...
    max(actualAngularErrorDeg);

out.positionErrorM = ...
    positionErrorM;

out.meanPositionErrorM = ...
    mean(positionErrorM);

out.maximumPositionErrorM = ...
    max(positionErrorM);

out.trueRangeM = ...
    trueRangeM;

out.estimatedRangeM = ...
    estimatedRangeM;

out.rangeErrorM = ...
    rangeErrorM;

out.coneAzimuthRad = ...
    coneAzimuthRad;

out.realizationIndex = ...
    realizationIndex;

out.numberOfRealizations = ...
    numberOfRealizations;

end
