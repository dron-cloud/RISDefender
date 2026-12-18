//
// Academic License - for use in teaching, academic research, and meeting
// course requirements at degree granting institutions only.  Not for
// government, commercial, or other organizational use.
//
// exp.cpp
//
// Code generation for function 'exp'
//

// Include files
#include "exp.h"
#include "rt_nonfinite.h"
#include <cmath>

// Function Definitions
namespace coder {
void b_exp(creal_T x[400])
{
  for (int k{0}; k < 400; k++) {
    double im;
    double re;
    re = x[k].re;
    im = x[k].im;
    if (re == 0.0) {
      re = std::cos(im);
      im = std::sin(im);
      x[k].re = re;
      x[k].im = im;
    } else if (im == 0.0) {
      re = std::exp(re);
      x[k].re = re;
      x[k].im = 0.0;
    } else if (std::isinf(im) && std::isinf(re) && (re < 0.0)) {
      x[k].re = 0.0;
      x[k].im = 0.0;
    } else {
      double r;
      r = std::exp(re / 2.0);
      re = r * (r * std::cos(im));
      im = r * (r * std::sin(im));
      x[k].re = re;
      x[k].im = im;
    }
  }
}

} // namespace coder

// End of code generation (exp.cpp)
