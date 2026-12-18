classdef TestRANConfiguration < matlab.unittest.TestCase
    methods (Test)
        function mockPortsAreDistinct(testCase)
            cfg = defaultConfig;
            ports = [cfg.network.oruToODUPort, ...
                cfg.network.oduToOCUPort, ...
                cfg.network.ocuToRICPort, ...
                cfg.network.ricToODUPort, ...
                cfg.network.risPort];
            testCase.verifyEqual(numel(unique(ports)),numel(ports));
        end

        function integratedKPMSourceExists(testCase)
            testCase.verifyNotEmpty(which("runMockORANKPMSource"));
        end
    end
end
