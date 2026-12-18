function [waveform,reference] = createUSRPProbeWaveform(cfg)
%CREATEUSRPPROBEWAVEFORM Deterministic repeated QPSK probe with guard samples.

numSamples = cfg.usrp.samplesPerFrame;
guardLength = max(64,round(0.05*numSamples));
payloadLength = numSamples-guardLength;
if payloadLength<256
    error("oranRIS:ProbeTooShort", ...
        "cfg.usrp.samplesPerFrame must leave at least 256 payload samples.");
end

stream = RandStream("mt19937ar","Seed",cfg.randomSeed);
bits = randi(stream,[0 1],2*payloadLength,1);
qpsk = ((1-2*bits(1:2:end))+1j*(1-2*bits(2:2:end)))/sqrt(2);
reference = complex([zeros(guardLength,1);qpsk]);
waveform = cfg.usrp.maxTransmitAmplitude*reference;
end
