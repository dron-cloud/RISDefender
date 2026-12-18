//
// Academic License - for use in teaching, academic research, and meeting
// course requirements at degree granting institutions only.  Not for
// government, commercial, or other organizational use.
//
// mean.cpp
//
// Code generation for function 'mean'
//

// Include files
#include "mean.h"
#include "rt_nonfinite.h"

// Function Definitions
namespace coder {
double mean(const boolean_T x[400])
{
  int accumulatedData;
  accumulatedData = x[0];
  for (int k{0}; k < 399; k++) {
    accumulatedData += x[k + 1];
  }
  return static_cast<double>(accumulatedData) / 400.0;
}

} // namespace coder

// End of code generation (mean.cpp)
