function stateIndex = buildURISRandomSearchStateMatrix( ...
    randomSeed,attackOrdinal,numberOfURIS,phaseBits,numberOfCandidates)
%BUILDURISRANDOMSEARCHSTATEMATRIX Reproducible RQ1/RQ2 random-search states.
%
% The returned M-by-N matrix reproduces the phase-state draw that would be
% obtained by seeding MATLAB's Twister RNG once and then executing one
% M-by-N randi draw per preceding attack frame. This lets every defense
% candidate in the same frame see the same random-search candidate set while
% preserving the attack-investigation random sequence.

validateattributes(randomSeed,{'numeric'},{'scalar','integer','nonnegative'});
validateattributes(attackOrdinal,{'numeric'},{'scalar','integer','positive'});
validateattributes(numberOfURIS,{'numeric'},{'scalar','integer','positive'});
validateattributes(phaseBits,{'numeric'},{'scalar','integer','positive'});
validateattributes(numberOfCandidates,{'numeric'},{'scalar','integer','positive'});

numberOfStates = 2^double(phaseBits);
stream = RandStream('mt19937ar','Seed',double(randomSeed));
allStates = randi(stream,numberOfStates, ...
    double(numberOfURIS),double(numberOfCandidates)*double(attackOrdinal));
firstColumn = (double(attackOrdinal)-1)*double(numberOfCandidates)+1;
lastColumn = firstColumn+double(numberOfCandidates)-1;
stateIndex = allStates(:,firstColumn:lastColumn);
end
