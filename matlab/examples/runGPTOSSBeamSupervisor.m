%RUNGPTOSSBEAMSUPERVISOR Frozen GPT-OSS plus mathematical beamforming demo.

cfg = defaultConfig;
cfg.llm.enabled = true;
cfg.llm.model = "gpt-oss:20b";
cfg.llm.decisionPeriodFrames = 10;
cfg.llm.minimumConfidence = 0.60;
cfg.llm.fallbackOnAPIError = true;

cfg.channel.backend = "analytic";
cfg.untrustedRIS.enabled = true;
cfg.untrustedRIS.positions = [62;38;14];
cfg.untrustedRIS.orientationsDeg = [-120;25;15];
cfg.untrustedRIS.numElements = 400;
cfg.untrustedRIS.amplitudeEfficiency = 0.8;
cfg.untrustedRIS.reflectionGainLinear = 1.0;
cfg.untrustedRIS.mode = "destructive";
cfg.untrustedRIS.startFrame = 1;
cfg.untrustedRIS.stopFrame = 100;
cfg.numFrames = 100;

assert(strlength(string(getenv("OLLAMA_API_KEY")))>0, ...
    "Set OLLAMA_API_KEY before running this example.");
logLLM = runGPTOSSSupervisedClosedLoop(cfg); %#ok<NASGU>
