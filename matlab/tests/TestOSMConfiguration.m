classdef TestOSMConfiguration < matlab.unittest.TestCase
    methods(Test)
        function includedMapExists(testCase)
            cfg = defaultConfig;
            testCase.verifyTrue(isfile(cfg.osm.file));
            testCase.verifyGreaterThan(cfg.osm.referenceLatitude,40.70052);
            testCase.verifyLessThan(cfg.osm.referenceLatitude,40.70403);
            testCase.verifyGreaterThan(cfg.osm.referenceLongitude,-74.01794);
            testCase.verifyLessThan(cfg.osm.referenceLongitude,-74.00712);
        end


        function cacheResetFunctionExists(testCase)
            testCase.verifyNotEmpty(which("resetOSMRayTracingCache"));
        end

        function maliciousRISConfigurationHasTwoSites(testCase)
            cfg = defaultConfig;
            testCase.verifyEqual(size(cfg.untrustedRIS.positions,1),3);
            testCase.verifyEqual(size(cfg.untrustedRIS.positions,2),2);
            testCase.verifyEqual( ...
                size(cfg.untrustedRIS.orientationsDeg),[3 2]);
        end

        function multiUEDeploymentSelectsActiveUE(testCase)
            cfg = defaultConfig;
            cfg.position.ue = [88 72 58;10 28 -12;1.5 1.5 1.5];
            cfg.position.activeUEIndex = 2;
            twin = createDigitalTwin(cfg);
            channels = getTrueChannels(twin,cfg,1);
            testCase.verifyEqual(channels.uePosition, ...
                cfg.position.ue(:,2),AbsTol=1e-12);
            testCase.verifyEqual(channels.metadata.activeUEIndex,2);
            testCase.verifyEqual(channels.metadata.numUsers,3);
            testCase.verifySize(channels.hd,[cfg.oru.numBeams 1]);
        end

        function disabledRISRemainsDisabled(testCase)
            cfg = defaultConfig;
            twin = createDigitalTwin(cfg);
            channels = getTrueChannels(twin,cfg,1);
            beam = uint16(1);
            disabled = complex(zeros(cfg.ris.numElements,1));
            metric = evaluateAction(channels,beam,disabled,twin,cfg);
            expectedW = cfg.radio.transmitPowerW*abs(channels.hd(1))^2;
            testCase.verifyEqual(metric.receivedPowerW,expectedW, ...
                RelTol=1e-12);
        end
    end
end
