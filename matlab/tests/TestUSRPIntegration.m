classdef TestUSRPIntegration < matlab.unittest.TestCase
    methods(Test)
        function probeHasConfiguredSizeAndAmplitude(testCase)
            cfg = defaultConfig;
            [waveform,reference] = createUSRPProbeWaveform(cfg);
            testCase.verifySize(waveform,[cfg.usrp.samplesPerFrame 1]);
            testCase.verifySize(reference,[cfg.usrp.samplesPerFrame 1]);
            testCase.verifyLessThanOrEqual(max(abs(waveform)), ...
                cfg.usrp.maxTransmitAmplitude+eps);
        end

        function idealProbeProducesValidMeasurement(testCase)
            cfg = defaultConfig;
            cfg.usrp.allowUncalibratedRSRP = true;
            [~,reference] = createUSRPProbeWaveform(cfg);
            samples = 0.2*exp(1j*0.4)*reference;
            measurement = estimateUSRPMeasurement( ...
                samples,reference,cfg,false);
            testCase.verifyTrue(measurement.valid);
            testCase.verifyEqual(measurement.channel, ...
                0.2*exp(1j*0.4),AbsTol=1e-12);
            testCase.verifyGreaterThan(measurement.sinrDb,100);
        end

        function rejectsDirect28GHzWithoutConverter(testCase)
            cfg = defaultConfig;
            cfg.usrp.centerFrequencyHz = 28e9;
            testCase.verifyError( ...
                @()validateUSRPConfiguration(cfg,false), ...
                "oranRIS:USRPFrequencyRange");
        end

        function beamPacketIsTwentyFourBytes(testCase)
            packet = encodeBeamControl(uint32(7),uint32(1),uint16(3));
            testCase.verifySize(packet,[1 24]);
            testCase.verifyEqual(char(packet(1:4)),'BCTL');
        end
    end
end
