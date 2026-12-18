classdef TestOptimizer < matlab.unittest.TestCase
    methods(Test)
        function dimensionsAndRanges(testCase)
            cfg = defaultConfig;
            twin = createDigitalTwin(cfg);
            channels = getTrueChannels(twin,cfg,1);
            previousPhase = zeros(cfg.ris.numElements,1,"uint8");
            [beam,phase,coeff,power] = jointBeamRISOptimizer( ...
                channels.g,channels.h,channels.hd,zeros(6,1),uint16(1), ...
                previousPhase,uint8(2),0.02,0.002,true);
            testCase.verifyGreaterThanOrEqual(double(beam),1);
            testCase.verifyLessThanOrEqual(double(beam),cfg.oru.numBeams);
            testCase.verifySize(phase,[cfg.ris.numElements 1]);
            testCase.verifyLessThanOrEqual(max(phase),uint8(3));
            testCase.verifySize(coeff,[cfg.ris.numElements 1]);
            testCase.verifyGreaterThanOrEqual(power,0);
        end

        function holdsOnInvalidCSI(testCase)
            cfg = defaultConfig;
            previousPhase = uint8(randi([0 3],cfg.ris.numElements,1));
            [beam,phase] = jointBeamRISOptimizer( ...
                complex(zeros(cfg.ris.numElements,cfg.oru.numBeams)), ...
                complex(zeros(cfg.ris.numElements,1)), ...
                complex(zeros(cfg.oru.numBeams,1)),zeros(6,1),uint16(4), ...
                previousPhase,uint8(2),0.02,0.002,false);
            testCase.verifyEqual(beam,uint16(4));
            testCase.verifyEqual(phase,previousPhase);
        end

        function packetRoundTrip(testCase)
            cfg = defaultConfig;
            phase = uint8(randi([0 3],cfg.ris.numElements,1));
            packet = encodeRISCommand(uint32(9),uint16(3),phase,cfg);
            command = decodeRISCommand(packet,cfg);
            testCase.verifyEqual(command.sequence,uint32(9));
            testCase.verifyEqual(command.beamIndex,3);
            testCase.verifyEqual(command.phaseIndex,phase);
        end

        function measuredCSIHasCompatibleDimensions(testCase)
            cfg = defaultConfig;
            twin = createDigitalTwin(cfg);
            channels = getTrueChannels(twin,cfg,1);
            measured = mockMeasuredInputs( ...
                channels,[-120;-20;0;1;0;0],cfg,1);
            testCase.verifySize(measured.g, ...
                [cfg.ris.numElements cfg.oru.numBeams]);
            testCase.verifySize(measured.h,[cfg.ris.numElements 1]);
            testCase.verifySize(measured.hd,[cfg.oru.numBeams 1]);
        end
    end
end
