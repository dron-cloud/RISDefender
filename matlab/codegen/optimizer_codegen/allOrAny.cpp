//
// Academic License - for use in teaching, academic research, and meeting
// course requirements at degree granting institutions only.  Not for
// government, commercial, or other organizational use.
//
// allOrAny.cpp
//
// Code generation for function 'allOrAny'
//

// Include files
#include "allOrAny.h"
#include "rt_nonfinite.h"

// Function Definitions
namespace coder {
namespace internal {
boolean_T vectorAny(const boolean_T x_data[], int x_size)
{
  int k;
  boolean_T exitg1;
  boolean_T y;
  y = false;
  k = 0;
  exitg1 = false;
  while ((!exitg1) && (k <= x_size - 1)) {
    if (x_data[k]) {
      y = true;
      exitg1 = true;
    } else {
      k++;
    }
  }
  return y;
}

} // namespace internal
} // namespace coder

// End of code generation (allOrAny.cpp)
