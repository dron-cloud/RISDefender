function [attackChannel,details] = computeCanonicalURISAttackChannel( ...
    legitimateChannel,surfaceAmplitude,propagationPhase,mode,varargin)
%COMPUTECANONICALURISATTACKCHANNEL Canonical U-RIS attack model used in paper.
%
% This helper implements the same four attack definitions used by
% runURISMultiUserImpactValidation:
%   destructive            realizable B-bit phase-quantized cancellation
%   coherent-destructive   ideal continuous-phase coordinated cancellation
%   random-search          search N realizable phase states and retain the
%                          configuration minimizing received useful power
%   fast-switching         exhaustive instantaneous worst realizable state
%
% Inputs are scalar legitimate aggregate channel h_L (direct + authorized
% RIS), per-U-RIS amplitudes, and physical two-hop propagation phases.
%
% Name-value options:
%   'PhaseBits'              U-RIS phase resolution, default 2
%   'RandomSearchCandidates' number of random candidates, default 16
%   'RandomStateIndex'       optional M-by-N matrix of one-based phase-state
%                            indices. Supplying this makes random-search
%                            deterministic across repeated candidate probes.
%
% The function returns a single signal-domain reflected channel. It does not
% reinterpret random/coherent modes as additive interference.

parser = inputParser;
parser.addParameter('PhaseBits',2,@(x) isnumeric(x) && isscalar(x) && x>=1);
parser.addParameter('RandomSearchCandidates',16, ...
    @(x) isnumeric(x) && isscalar(x) && x>=1 && mod(x,1)==0);
parser.addParameter('RandomStateIndex',[],@(x) isempty(x) || isnumeric(x));
parser.parse(varargin{:});
options = parser.Results;

legitimateChannel = complex(double(legitimateChannel));
surfaceAmplitude = double(surfaceAmplitude(:));
propagationPhase = double(propagationPhase(:));
assert(numel(surfaceAmplitude)==numel(propagationPhase), ...
    'oranRIS:CanonicalAttackDimensionMismatch', ...
    'surfaceAmplitude and propagationPhase must have equal length.');

numberOfURIS = numel(surfaceAmplitude);
phaseBits = double(options.PhaseBits);
numberOfStates = 2^phaseBits;
phaseStep = 2*pi/numberOfStates;
phaseCodebook = (0:numberOfStates-1).' * phaseStep;
mode = canonicalModeName(mode);

attackChannel = complex(0);
details = struct();
details.mode = mode;
details.controlPhase = zeros(numberOfURIS,1);
details.physicalPhase = zeros(numberOfURIS,1);
details.effectivePower = abs(legitimateChannel)^2;
details.numberOfCandidatesEvaluated = 0;

if numberOfURIS==0 || all(surfaceAmplitude==0)
    return
end

switch mode
    case "destructive"
        % Same implementation as the multi-user attack investigation:
        % each U-RIS quantizes its control phase so its physical reflected
        % field is as close as possible to the phase opposite h_legit.
        targetPhysicalPhase = wrapPhase(angle(legitimateChannel)+pi);
        controlPhase = zeros(numberOfURIS,1);
        physicalPhase = zeros(numberOfURIS,1);
        for m = 1:numberOfURIS
            idealControlPhase = wrapPhase( ...
                targetPhysicalPhase-propagationPhase(m));
            controlPhase(m) = quantizePhase(idealControlPhase,phaseCodebook);
            physicalPhase(m) = wrapPhase( ...
                propagationPhase(m)+controlPhase(m));
        end
        attackChannel = sum(surfaceAmplitude.*exp(1j*physicalPhase));
        details.controlPhase = controlPhase;
        details.physicalPhase = physicalPhase;
        details.numberOfCandidatesEvaluated = 1;

    case "coherent-destructive"
        % Ideal continuous-phase coordinated upper bound. All U-RIS fields
        % arrive exactly opposite to the aggregate legitimate channel.
        targetPhysicalPhase = wrapPhase(angle(legitimateChannel)+pi);
        physicalPhase = repmat(targetPhysicalPhase,numberOfURIS,1);
        attackChannel = sum(surfaceAmplitude).*exp(1j*targetPhysicalPhase);
        details.physicalPhase = physicalPhase;
        details.controlPhase = wrapPhase(physicalPhase-propagationPhase);
        details.numberOfCandidatesEvaluated = 1;

    case "random-search"
        numberOfCandidates = double(options.RandomSearchCandidates);
        randomStateIndex = options.RandomStateIndex;
        if isempty(randomStateIndex)
            randomStateIndex = randi( ...
                [1 numberOfStates],numberOfURIS,numberOfCandidates);
        else
            randomStateIndex = double(randomStateIndex);
            assert(size(randomStateIndex,1)==numberOfURIS, ...
                'oranRIS:InvalidRandomSearchStateRows', ...
                'RandomStateIndex must have one row per U-RIS.');
            assert(all(randomStateIndex(:)>=1 & ...
                randomStateIndex(:)<=numberOfStates & ...
                randomStateIndex(:)==round(randomStateIndex(:))), ...
                'oranRIS:InvalidRandomSearchState', ...
                'RandomStateIndex contains invalid phase-state indices.');
            numberOfCandidates = size(randomStateIndex,2);
        end

        bestPower = Inf;
        bestAttack = complex(0);
        bestControl = zeros(numberOfURIS,1);
        bestPhysical = zeros(numberOfURIS,1);
        for candidateIndex = 1:numberOfCandidates
            controlPhase = phaseCodebook(randomStateIndex(:,candidateIndex));
            physicalPhase = wrapPhase(propagationPhase+controlPhase);
            candidateAttack = sum(surfaceAmplitude.*exp(1j*physicalPhase));
            candidatePower = abs(legitimateChannel+candidateAttack)^2;
            if candidatePower<bestPower
                bestPower = candidatePower;
                bestAttack = candidateAttack;
                bestControl = controlPhase;
                bestPhysical = physicalPhase;
            end
        end
        attackChannel = bestAttack;
        details.controlPhase = bestControl;
        details.physicalPhase = bestPhysical;
        details.effectivePower = bestPower;
        details.numberOfCandidatesEvaluated = numberOfCandidates;

    case "fast-switching"
        % Same exhaustive frame-adaptive worst realizable B-bit state used
        % in the multi-user attack investigation.
        numberOfCombinations = numberOfStates^numberOfURIS;
        assert(numberOfCombinations<=1e6, ...
            'oranRIS:FastSwitchingSearchTooLarge', ...
            ['Fast-switching exhaustive search requires %d combinations; ' ...
             'reduce the number of U-RISs or phase states.'], ...
            numberOfCombinations);

        bestPower = Inf;
        bestAttack = complex(0);
        bestControl = zeros(numberOfURIS,1);
        bestPhysical = zeros(numberOfURIS,1);
        for combinationIndex = 0:numberOfCombinations-1
            stateIndex = decodeCombination( ...
                combinationIndex,numberOfStates,numberOfURIS);
            controlPhase = phaseCodebook(stateIndex+1);
            controlPhase = controlPhase(:);
            physicalPhase = wrapPhase(propagationPhase+controlPhase);
            candidateAttack = sum(surfaceAmplitude.*exp(1j*physicalPhase));
            candidatePower = abs(legitimateChannel+candidateAttack)^2;
            if candidatePower<bestPower
                bestPower = candidatePower;
                bestAttack = candidateAttack;
                bestControl = controlPhase;
                bestPhysical = physicalPhase;
            end
        end
        attackChannel = bestAttack;
        details.controlPhase = bestControl;
        details.physicalPhase = bestPhysical;
        details.effectivePower = bestPower;
        details.numberOfCandidatesEvaluated = numberOfCombinations;

    otherwise
        error('oranRIS:UnknownCanonicalURISMode', ...
            'Unknown canonical U-RIS attack mode: %s',mode);
end

if ~isfield(details,'effectivePower') || ~isfinite(details.effectivePower)
    details.effectivePower = abs(legitimateChannel+attackChannel)^2;
else
    details.effectivePower = abs(legitimateChannel+attackChannel)^2;
end
end

function mode = canonicalModeName(mode)
mode = lower(strtrim(string(mode)));
switch mode
    case {"destructive"}
        mode = "destructive";
    case {"coherent-destructive","coherent_destructive","coherent"}
        mode = "coherent-destructive";
    case {"random-search","random_search","random"}
        mode = "random-search";
    case {"fast-switching","fast_switching","fast"}
        mode = "fast-switching";
    otherwise
        error('oranRIS:UnknownCanonicalURISMode', ...
            'Unsupported U-RIS attack mode: %s',mode);
end
end

function phase = quantizePhase(desiredPhase,phaseCodebook)
desiredPhase = wrapPhase(desiredPhase);
candidateDifference = abs(angle(exp(1j*(phaseCodebook-desiredPhase))));
[~,bestIndex] = min(candidateDifference);
phase = phaseCodebook(bestIndex);
end

function stateIndex = decodeCombination(combinationIndex,numberOfStates,numberOfURIS)
stateIndex = zeros(numberOfURIS,1);
value = combinationIndex;
for m = 1:numberOfURIS
    stateIndex(m) = mod(value,numberOfStates);
    value = floor(value/numberOfStates);
end
end

function phase = wrapPhase(phase)
phase = angle(exp(1j*phase));
end
