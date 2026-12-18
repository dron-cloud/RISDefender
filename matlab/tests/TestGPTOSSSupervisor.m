classdef TestGPTOSSSupervisor < matlab.unittest.TestCase
    methods(Test)
        function validIntentIsBounded(testCase)
            cfg = defaultConfig;
            decoded = struct( ...
                "mode","attack_resilient", ...
                "candidate_beams",[8 9 99], ...
                "null_azimuth_deg",-30, ...
                "null_elevation_deg",5, ...
                "null_half_width_deg",100, ...
                "maximum_malicious_gain_db",-28, ...
                "minimum_sinr_db",5, ...
                "allow_online_learning",false, ...
                "confidence",0.9, ...
                "rationale","test");
            intent = validateGPTOSSIntent(decoded,cfg);
            testCase.verifyEqual(intent.candidateBeams,[8 9]);
            testCase.verifyEqual(intent.nullHalfWidthDeg, ...
                cfg.llm.maximumNullWidthDeg);
            testCase.verifyTrue(intent.accepted);
        end

        function fallbackIntentSolvesWithoutAPI(testCase)
            cfg = defaultConfig;
            cfg.untrustedRIS.enabled = true;
            cfg.untrustedRIS.positions = [62;38;14];
            cfg.untrustedRIS.orientationsDeg = zeros(3,1);
            cfg.untrustedRIS.numElements = 400;
            cfg.untrustedRIS.amplitudeEfficiency = 0.8;
            cfg.untrustedRIS.reflectionGainLinear = 1;
            cfg.untrustedRIS.mode = "destructive";
            cfg.untrustedRIS.startFrame = 1;
            cfg.untrustedRIS.stopFrame = 10;
            twin = createDigitalTwin(cfg);
            channels = getTrueChannels(twin,cfg,1);
            measured = mockMeasuredInputs(channels,[-100;0;5;.2;5;1],cfg,1);
            measured.csiValid = true;
            [~,angle] = rangeangle(cfg.untrustedRIS.positions,cfg.position.oru);
            intent = createFallbackLLMIntent(cfg,angle,"unit test");
            decision = solveLLMBeamIntent(intent,measured,channels,twin,cfg);
            testCase.verifySize(decision.oruWeights,[64 1]);
            testCase.verifySize(decision.phaseIndex,[400 1]);
            testCase.verifyTrue(isfinite(decision.metrics.sinrDb));
        end
    end
end
