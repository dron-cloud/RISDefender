clear
clc
close all

matlabRoot = fileparts(fileparts(mfilename("fullpath")));
addpath(genpath(matlabRoot));

cfg = defaultConfig;
cfg.channel.backend = "raytracing-osm";
cfg.osm.file = fullfile(matlabRoot,"map.osm");

% The included map covers Lower Manhattan. These local coordinates are
% converted to geographic sites around cfg.osm.referenceLatitude/Longitude.
cfg.position.oru = [0;0;12];
cfg.position.ris = [45;22;10];
cfg.position.ue = [88;10;1.5];

cfg.osm.method = "sbr";
cfg.osm.maxNumReflections = 2;
cfg.osm.maxNumDiffractions = 1;
cfg.osm.maxRelativePathLossDb = 50;
cfg.osm.maxAbsolutePathLossDb = 170;
cfg.osm.additionalDirectBlockageDb = 0;

% Ray tracing is computationally expensive. Start with one frame.
cfg.numFrames = 1;

log = runDigitalTwin(cfg); %#ok<NASGU>
