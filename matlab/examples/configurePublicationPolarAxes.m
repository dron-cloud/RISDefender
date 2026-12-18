function configurePublicationPolarAxes(ax,backgroundColor)

ax.Color = backgroundColor;

ax.ThetaZeroLocation = "right";
ax.ThetaDir = "counterclockwise";

ax.ThetaLim = [0 360];

ax.ThetaTick = ...
    0:30:330;

ax.FontSize = 9;
ax.FontName = "Helvetica";

ax.RLim = [0 40];

ax.RTick = ...
    [0 10 20 30 40];

ax.RTickLabel = { ...
    "-40", ...
    "-30", ...
    "-20", ...
    "-10", ...
    "0 dB"};

ax.RGrid = "on";
ax.ThetaGrid = "on";

ax.GridAlpha = 0.18;
ax.MinorGridAlpha = 0.08;

ax.LineWidth = 0.8;

end