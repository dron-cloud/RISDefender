function buildOptimizerCodegen
%BUILDOPTIMIZERCODEGEN Generate a portable C++ static library.

hasCoderLicense = license('test','MATLAB_Coder');
coderConfigPath = which('coder.config');
codegenPath = which('codegen');

if ~hasCoderLicense
    error("oranRIS:MissingMATLABCoderLicense", ...
        "A MATLAB Coder license is unavailable.");
end

if isempty(coderConfigPath) || isempty(codegenPath)
    error("oranRIS:MissingMATLABCoderInstallation", ...
        "MATLAB Coder is licensed, but its product files are unavailable.");
end

entryPoint = 'jointBeamRISOptimizer_codegen';
entryPointPath = which(entryPoint);

if isempty(entryPointPath)
    error("oranRIS:MissingOptimizerEntryPoint", ...
        "Cannot find %s.m on the MATLAB path.",entryPoint);
end

fprintf("MATLAB Coder configuration: %s\n",coderConfigPath);
fprintf("MATLAB codegen command: %s\n",codegenPath);
fprintf("Optimizer entry point: %s\n",entryPointPath);

gType = coder.typeof( ...
    complex(0),[400 16],[false false]);

hType = coder.typeof( ...
    complex(0),[400 1],[false false]);

hdType = coder.typeof( ...
    complex(0),[16 1],[false false]);

kpmType = coder.typeof( ...
    0,[6 1],[false false]);

beamType = coder.typeof(uint16(1));

phaseType = coder.typeof( ...
    uint8(0),[400 1],[false false]);

validType = coder.typeof(true);

configuration = coder.config('lib');
configuration.TargetLang = 'C++';
configuration.GenerateReport = true;
configuration.EnableOpenMP = false;

scriptDirectory = fileparts(mfilename("fullpath"));
outputDirectory = fullfile( ...
    scriptDirectory,'optimizer_codegen');

inputTypes = { ...
    gType, ...
    hType, ...
    hdType, ...
    kpmType, ...
    beamType, ...
    phaseType, ...
    validType};

fprintf("Generating C++ static library in:\n%s\n", ...
    outputDirectory);

codegen( ...
    '-config',configuration, ...
    'jointBeamRISOptimizer_codegen', ...
    '-args',inputTypes, ...
    '-d',char(outputDirectory));

fprintf("MATLAB Coder build completed successfully.\n");
fprintf("Generated files: %s\n",outputDirectory);
end
