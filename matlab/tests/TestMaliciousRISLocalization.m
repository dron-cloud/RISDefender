classdef TestMaliciousRISLocalization < matlab.unittest.TestCase
    methods(Test)
        function thrust2EstimateProducesExpectedDirection(testCase)
            cfg = defaultConfig;
            cfg.localization.enabled = true;
            cfg.localization.maliciousRISPositionEstimateM = [62;38;14];
            cfg.localization.positionCovarianceM2 = diag([4 4 1]);
            cfg.localization.confidence = 0.90;
            cfg.localization.timestampUtc = ...
                string(datetime('now','TimeZone','UTC'));

            records = buildMaliciousRISLocalization(cfg);
            testCase.verifyNumElements(records,1);
            testCase.verifyEqual(records(1).source, ...
                "thrust2-localization");
            testCase.verifyEqual(records(1).confidence,0.90);
            testCase.verifyEqual( ...
                records(1).direction_estimate_deg(1), ...
                atan2d(38,62),'AbsTol',1e-10);
            testCase.verifyEqual( ...
                records(1).direction_estimate_deg(2), ...
                atan2d(2,hypot(62,38)),'AbsTol',1e-10);
        end

        function hiddenTruthIsNotExposedByDefault(testCase)
            cfg = defaultConfig;
            cfg.untrustedRIS.enabled = true;
            cfg.untrustedRIS.positions = [62;38;14];
            records = buildMaliciousRISLocalization(cfg);
            testCase.verifyEmpty(records);
        end

        function explicitOracleIsLabelled(testCase)
            cfg = defaultConfig;
            cfg.untrustedRIS.enabled = true;
            cfg.untrustedRIS.positions = [62;38;14];
            cfg.localization.allowDigitalTwinOracle = true;
            records = buildMaliciousRISLocalization(cfg);
            testCase.verifyEqual(records(1).source,"digital-twin-oracle");
        end
    end
end
