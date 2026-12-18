clc

% This check does not start RF transmission or require a connected radio.
cfg = defaultConfig;

fprintf("B210 readiness check\n");
cfg.usrp.model = "B210";
b210Report = validateUSRPConfiguration(cfg,false);
disp(struct2table(b210Report,"AsArray",true));

fprintf("X310 readiness check\n");
cfg.usrp.model = "X310";
x310Report = validateUSRPConfiguration(cfg,false);
disp(struct2table(x310Report,"AsArray",true));

fprintf(["No RF transmission was started. Configure the radio identifier " ...
    "and call validateUSRPConfiguration(cfg,true) before OTA execution.\n"]);
