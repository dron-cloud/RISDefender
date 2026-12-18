//
// Academic License - for use in teaching, academic research, and meeting
// course requirements at degree granting institutions only.  Not for
// government, commercial, or other organizational use.
//
// mod.cpp
//
// Code generation for function 'mod'
//

// Include files
#include "mod.h"
#include "rt_nonfinite.h"
#include <cmath>

// Function Definitions
namespace coder {
void b_mod(const double x[400], double r[400])
{
  for (int k{0}; k < 400; k++) {
    double b_r;
    b_r = x[k];
    if (std::isnan(b_r) || std::isinf(b_r)) {
      b_r = rtNaN;
    } else {
      b_r = std::fmod(b_r, 4.0);
      if (b_r == 0.0) {
        b_r = 0.0;
      } else if (b_r < 0.0) {
        b_r += 4.0;
      }
    }
    r[k] = b_r;
  }
}

} // namespace coder

// End of code generation (mod.cpp)
