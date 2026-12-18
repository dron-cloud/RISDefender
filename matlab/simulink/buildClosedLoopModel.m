function modelName = buildClosedLoopModel(cfg)
%BUILDCLOSEDLOOPMODEL Generate a Simulink optimizer validation harness.

modelName = "oran_ris_closed_loop";
if bdIsLoaded(modelName)
    close_system(modelName,0);
end
if isfile(modelName+".slx")
    delete(modelName+".slx");
end

rng(cfg.randomSeed);
twin = createDigitalTwin(cfg);
channels = getTrueChannels(twin,cfg,1);
measured = mockMeasuredInputs(channels,[-120;-20;0;1;0;0],cfg,1);

assignin("base","sim_gReal",real(measured.g));
assignin("base","sim_gImag",imag(measured.g));
assignin("base","sim_hReal",real(measured.h));
assignin("base","sim_hImag",imag(measured.h));
assignin("base","sim_hdReal",real(measured.hd));
assignin("base","sim_hdImag",imag(measured.hd));
assignin("base","sim_kpm",measured.kpm);
assignin("base","sim_previousBeam",uint16(8));
assignin("base","sim_previousPhase",zeros(cfg.ris.numElements,1,"uint8"));
assignin("base","sim_csiValid",true);

new_system(modelName);
open_system(modelName);
set_param(modelName,Solver="FixedStepDiscrete",FixedStep="0.1", ...
    StopTime="2",SignalLogging="on");

names = ["gReal","gImag","hReal","hImag","hdReal","hdImag", ...
    "kpm","previousBeam","previousPhase","csiValid"];
variables = ["sim_gReal","sim_gImag","sim_hReal","sim_hImag", ...
    "sim_hdReal","sim_hdImag","sim_kpm","sim_previousBeam", ...
    "sim_previousPhase","sim_csiValid"];

for k = 1:numel(names)
    y = 35+55*(k-1);
    add_block("simulink/Sources/Constant",modelName+"/"+names(k), ...
        Value=variables(k),Position=[30 y 150 y+25]);
end

blockPath = modelName+"/Joint Beam RIS Optimizer";
add_block("simulink/User-Defined Functions/MATLAB Function",blockPath, ...
    Position=[260 150 520 430]);

root = sfroot;
chart = find(root,"-isa","Stateflow.EMChart","Path",blockPath);
if isempty(chart)
    error("Unable to locate the generated MATLAB Function block: %s",blockPath);
end

scriptLines = [ ...
    "function [beamIndex,phaseIndex,predictedPower] = f(gReal,gImag,hReal,hImag,hdReal,hdImag,kpm,previousBeam,previousPhase,csiValid)"
    "%#codegen"
    "[beamIndex,phaseIndex,predictedPower] = simulinkOptimizerStep(gReal,gImag,hReal,hImag,hdReal,hdImag,kpm,previousBeam,previousPhase,csiValid);"
    "end"];
chart.Script = char(strjoin(scriptLines,newline));

for k = 1:numel(names)
    sourcePort = names(k)+"/1";
    destinationPort = "Joint Beam RIS Optimizer/"+string(k);
    add_line(modelName,sourcePort,destinationPort,Autorouting="on");
end

outputs = ["beamIndex","phaseIndex","predictedPower"];
for k = 1:numel(outputs)
    y = 180+80*(k-1);
    add_block("simulink/Sinks/To Workspace",modelName+"/"+outputs(k), ...
        VariableName="simout_"+outputs(k),SaveFormat="Timeseries", ...
        Position=[650 y 790 y+30]);
    sourcePort = "Joint Beam RIS Optimizer/"+string(k);
    destinationPort = outputs(k)+"/1";
    add_line(modelName,sourcePort,destinationPort,Autorouting="on");
end

save_system(modelName);
fprintf("Created %s.slx\n",modelName);
end
