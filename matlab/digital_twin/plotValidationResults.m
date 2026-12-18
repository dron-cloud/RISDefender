function plotValidationResults(log,cfg)
%PLOTVALIDATIONRESULTS Plot closed-loop KPM and stability traces.

time = (log.frame-1)*cfg.controlPeriodSeconds;
figure(Name="O-RAN RIS Closed-Loop Validation");
tiledlayout(3,2);

nexttile;
plot(time,log.sinrDb,"LineWidth",1.2); hold on;
plot(time,log.directSinrDb,"--","LineWidth",1.0); grid on;
ylabel("SINR (dB)"); title("UE SINR");
legend("RIS assisted","Direct only",Location="best");

nexttile;
plot(time,log.throughputMbps,"LineWidth",1.2); grid on;
ylabel("Throughput (Mbps)"); title("Shannon Upper Bound");

nexttile;
stairs(time,log.beam,"LineWidth",1.2); grid on;
ylabel("Beam index"); title("O-RU Beam Stability");

nexttile;
plot(time,log.phaseChangeFraction,"LineWidth",1.2); grid on;
ylabel("Changed fraction"); title("RIS Reconfiguration Stability");

nexttile;
plot(time,log.latencyMs,"LineWidth",1.2); grid on;
ylabel("Latency (ms)"); xlabel("Time (s)"); title("Control Latency");

nexttile;
yyaxis left;
stairs(time,double(log.attack),"LineWidth",1.2); grid on;
ylim([-0.1 1.1]); ylabel("Attack active");
yyaxis right;
if isfield(log,"untrustedRISDegradationDb")
    plot(time,log.untrustedRISDegradationDb,"LineWidth",1.1);
end
ylabel("Untrusted-RIS degradation (dB)"); xlabel("Time (s)");
title("Attack and Hidden-RIS Impact");
end
