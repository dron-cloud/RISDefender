//
// Academic License - for use in teaching, academic research, and meeting
// course requirements at degree granting institutions only.  Not for
// government, commercial, or other organizational use.
//
// angle.cpp
//
// Code generation for function 'angle'
//

// Include files
#include "angle.h"
#include "rt_nonfinite.h"
#include "rt_defines.h"
#include <cmath>

// Function Definitions
namespace coder {
namespace internal {
namespace scalar {
double angle(const creal_T x)
{
  double y;
  if (std::isnan(x.im) || std::isnan(x.re)) {
    y = rtNaN;
  } else if (std::isinf(x.im) && std::isinf(x.re)) {
    int i;
    int i1;
    if (x.im > 0.0) {
      i = 1;
    } else {
      i = -1;
    }
    if (x.re > 0.0) {
      i1 = 1;
    } else {
      i1 = -1;
    }
    y = std::atan2(static_cast<double>(i), static_cast<double>(i1));
  } else if (x.re == 0.0) {
    if (x.im > 0.0) {
      y = RT_PI / 2.0;
    } else if (x.im < 0.0) {
      y = -(RT_PI / 2.0);
    } else {
      y = 0.0;
    }
  } else {
    y = std::atan2(x.im, x.re);
  }
  return y;
}

} // namespace scalar
} // namespace internal
} // namespace coder

// End of code generation (angle.cpp)
