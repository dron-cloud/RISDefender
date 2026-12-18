//
// Academic License - for use in teaching, academic research, and meeting
// course requirements at degree granting institutions only.  Not for
// government, commercial, or other organizational use.
//
// jointBeamRISOptimizer_codegen.h
//
// Code generation for function 'jointBeamRISOptimizer_codegen'
//

#ifndef JOINTBEAMRISOPTIMIZER_CODEGEN_H
#define JOINTBEAMRISOPTIMIZER_CODEGEN_H

// Include files
#include "rtwtypes.h"
#include <cstddef>
#include <cstdlib>

// Function Declarations
extern void jointBeamRISOptimizer_codegen(
    const creal_T gMeasured[6400], const creal_T hMeasured[400],
    const creal_T hdMeasured[16], const double kpmVector[6],
    unsigned short previousBeamIndex,
    const unsigned char previousPhaseIndex[400], boolean_T csiValid,
    unsigned short *beamIndex, unsigned char phaseIndex[400],
    double *predictedPower, double diagnostics[5]);

#endif
// End of code generation (jointBeamRISOptimizer_codegen.h)
