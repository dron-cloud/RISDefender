classdef TestUntrustedRIS < matlab.unittest.TestCase
    methods (Test)
        function hiddenSurfaceChangesPhysicalChannel(testCase)
            cfg = defaultConfig;
            cfg.channel.backend = "analytic";
            cfg.untrustedRIS.enabled = true;
            cfg.untrustedRIS.positions = [25;-18;8];
            cfg.untrustedRIS.orientationsDeg = [35;10;0];
            cfg.untrustedRIS.numElements = 256;
            cfg.untrustedRIS.amplitudeEfficiency = 0.7;
            cfg.untrustedRIS.reflectionGainLinear = 1;
            cfg.untrustedRIS.mode = "destructive";
            cfg.untrustedRIS.startFrame = 1;
            cfg.untrustedRIS.stopFrame = 10;

            twin = createDigitalTwin(cfg);
            channels = getTrueChannels(twin,cfg,1);

            testCase.verifyTrue(channels.metadata.untrustedRISActive);
            testCase.verifyEqual( ...
                channels.metadata.untrustedRISActiveCount,1);
            testCase.verifyGreaterThan( ...
                norm(channels.untrustedRISChannel),0);
            testCase.verifyNotEqual( ...
                channels.hd,channels.hdWithoutUntrustedRIS);
        end

        function disabledSurfaceLeavesChannelUnchanged(testCase)
            cfg = defaultConfig;
            cfg.untrustedRIS.enabled = false;
            twin = createDigitalTwin(cfg);
            channels = getTrueChannels(twin,cfg,1);
            testCase.verifyEqual( ...
                channels.hd,channels.hdWithoutUntrustedRIS);
            testCase.verifyFalse(channels.metadata.untrustedRISActive);
        end

        function randomizedDeploymentStaysWithinBounds(testCase)
            cfg = defaultConfig;
            bounds = [5 95;-40 60;2 20];
            cfg = randomizeUntrustedRISDeployment(cfg,4,bounds,31);
            testCase.verifySize(cfg.untrustedRIS.positions,[3 4]);
            testCase.verifyTrue(all( ...
                cfg.untrustedRIS.positions>=bounds(:,1),"all"));
            testCase.verifyTrue(all( ...
                cfg.untrustedRIS.positions<=bounds(:,2),"all"));
            testCase.verifyFalse( ...
                cfg.untrustedRIS.controllerKnowsGeometry);
        end
    end
end
