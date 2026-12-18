classdef TestConstrainedDRL < matlab.unittest.TestCase
    methods(Test)
        function stateHasFixedSize(testCase)
            state = buildCDRLState(zeros(6,1),ones(16,1),uint16(8), ...
                [10;0],[20;0],[-30;5],5);
            testCase.verifySize(state,[30 1]);
            testCase.verifyTrue(all(isfinite(state)));
        end

        function constrainedWeightsHaveHardwareShape(testCase)
            cfg = defaultConfig;
            twin = createDigitalTwin(cfg);
            [weights,diagnostics] = designConstrainedORUWeights( ...
                twin,cfg,8,[10;0],twin.angleORUToRIS,[-30;5]);
            testCase.verifySize(weights,[cfg.oru.numElements 1]);
            testCase.verifyEqual(norm(weights),1,AbsTol=1e-12);
            testCase.verifyTrue(all(isfinite(weights)));
            testCase.verifyTrue(isfinite(diagnostics.maxMaliciousGainDb));
            testCase.verifySize(diagnostics.phaseIndex, ...
                [cfg.oru.numElements 1]);
        end

        function fixedBeamRISHasValidPhases(testCase)
            cfg = defaultConfig;
            twin = createDigitalTwin(cfg);
            channels = getTrueChannels(twin,cfg,1);
            [phase,coeff,power] = optimizeRISForBeam(channels,8,cfg);
            testCase.verifySize(phase,[cfg.ris.numElements 1]);
            testCase.verifySize(coeff,[cfg.ris.numElements 1]);
            testCase.verifyLessThanOrEqual(max(phase), ...
                uint8(2^cfg.ris.phaseBits-1));
            testCase.verifyGreaterThanOrEqual(power,0);
        end


        function oruWeightPacketHasExpectedShape(testCase)
            cfg = defaultConfig;
            phase = uint8(mod((0:cfg.oru.numElements-1).', ...
                2^cfg.cdrl.phaseBits));
            packet = encodeORUWeightCommand(uint32(3),phase,cfg);
            testCase.verifySize(packet,[1 20+cfg.oru.numElements+4]);
            testCase.verifyEqual(char(packet(1:4)),'OWGT');
        end

        function replayBufferStoresRewardAndCost(testCase)
            buffer = createCDRLReplayBuffer(8,30);
            buffer = storeCDRLTransition(buffer,zeros(30,1),2,1.5, ...
                0.25,ones(30,1),false);
            testCase.verifyEqual(buffer.count,1);
            testCase.verifyEqual(buffer.action(1),uint16(2));
            testCase.verifyEqual(buffer.reward(1),single(1.5));
            testCase.verifyEqual(buffer.cost(1),single(0.25));
        end

        function weightedEvaluationUsesPhysicalWeightVector(testCase)
            cfg = defaultConfig;
            twin = createDigitalTwin(cfg);
            channels = getTrueChannels(twin,cfg,1);
            [phase,risCoeff] = optimizeRISForBeam(channels,8,cfg); %#ok<ASGLU>
            weightsA = twin.beamWeights(:,8);
            weightsB = twin.beamWeights(:,1);
            metricsA = evaluateWeightedAction(channels,weightsA,risCoeff,twin,cfg);
            metricsB = evaluateWeightedAction(channels,weightsB,risCoeff,twin,cfg);
            testCase.verifyTrue(isfinite(metricsA.sinrDb));
            testCase.verifyNotEqual(metricsA.receivedPowerW,metricsB.receivedPowerW);
        end
    end
end
