function [beamIndex,phaseIndex,risCoeff,predictedPower,diagnostics] = ...
    jointBeamRISOptimizer(gMeasured,hMeasured,hdMeasured,kpmVector, ...
    previousBeamIndex,previousPhaseIndex,numPhaseBits,switchPenalty, ...
    phaseChangePenalty,csiValid)
%JOINTBEAMRISOPTIMIZER Select an O-RU beam and quantized RIS phases.
% gMeasured is Nris-by-Nbeam, hMeasured is Nris-by-1, and hdMeasured is
% Nbeam-by-1. The optimizer uses measured inputs only.

numRISElements = size(gMeasured,1);
numBeams = size(gMeasured,2);
numStates = 2^double(numPhaseBits);
phaseStep = 2*pi/numStates;

beamIndex = uint16(max(1,min(numBeams,double(previousBeamIndex))));
phaseIndex = uint8(previousPhaseIndex(:));
risCoeff = exp(1j*phaseStep*double(phaseIndex));
predictedPower = 0;
bestObjective = -realmax;

if ~csiValid || any(~isfinite(real(gMeasured(:)))) || ...
        any(~isfinite(imag(gMeasured(:)))) || ...
        any(~isfinite(real(hMeasured(:)))) || ...
        any(~isfinite(imag(hMeasured(:))))
    diagnostics = [0;0;double(beamIndex);0;double(kpmVector(2))];
    return
end

for beam = 1:numBeams
    cascaded = hMeasured .* gMeasured(:,beam);
    targetPhase = angle(hdMeasured(beam));
    desiredPhase = targetPhase-angle(cascaded);
    candidateIndex = mod(round(desiredPhase/phaseStep),numStates);
    candidateCoeff = exp(1j*phaseStep*candidateIndex);
    candidateChannel = hdMeasured(beam) + sum(cascaded.*candidateCoeff);
    candidatePower = abs(candidateChannel)^2;
    beamChanged = double(beam ~= double(previousBeamIndex));
    phaseChanges = mean(candidateIndex ~= double(previousPhaseIndex(:)));
    objective = candidatePower-switchPenalty*beamChanged*max(candidatePower,eps) ...
        -phaseChangePenalty*phaseChanges*max(candidatePower,eps);

    if objective > bestObjective
        bestObjective = objective;
        beamIndex = uint16(beam);
        phaseIndex = uint8(candidateIndex);
        risCoeff = candidateCoeff;
        predictedPower = candidatePower;
    end
end

phaseChangeFraction = mean(phaseIndex ~= uint8(previousPhaseIndex(:)));
diagnostics = [bestObjective;predictedPower;double(beamIndex); ...
    phaseChangeFraction;double(kpmVector(2))];

assert(numel(phaseIndex)==numRISElements);
end

