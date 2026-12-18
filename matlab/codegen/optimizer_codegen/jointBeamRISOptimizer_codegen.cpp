//
// Academic License - for use in teaching, academic research, and meeting
// course requirements at degree granting institutions only.  Not for
// government, commercial, or other organizational use.
//
// jointBeamRISOptimizer_codegen.cpp
//
// Code generation for function 'jointBeamRISOptimizer_codegen'
//

// Include files
#include "jointBeamRISOptimizer_codegen.h"
#include "abs.h"
#include "allOrAny.h"
#include "angle.h"
#include "exp.h"
#include "mean.h"
#include "mod.h"
#include "rt_nonfinite.h"
#include <algorithm>
#include <cmath>

// Function Definitions
void jointBeamRISOptimizer_codegen(
    const creal_T gMeasured[6400], const creal_T hMeasured[400],
    const creal_T hdMeasured[16], const double kpmVector[6],
    unsigned short previousBeamIndex,
    const unsigned char previousPhaseIndex[400], boolean_T csiValid,
    unsigned short *beamIndex, unsigned char phaseIndex[400],
    double *predictedPower, double diagnostics[5])
{
  double b_predictedPower;
  double bestObjective;
  unsigned short b_beamIndex;
  boolean_T guard1;
  //  Fixed 400-element, 16-beam entry point for portable code generation.
  // JOINTBEAMRISOPTIMIZER Select an O-RU beam and quantized RIS phases.
  //  gMeasured is Nris-by-Nbeam, hMeasured is Nris-by-1, and hdMeasured is
  //  Nbeam-by-1. The optimizer uses measured inputs only.
  b_beamIndex = static_cast<unsigned short>(
      std::fmax(1.0, std::fmin(16.0, static_cast<double>(previousBeamIndex))));
  std::copy(&previousPhaseIndex[0], &previousPhaseIndex[400], &phaseIndex[0]);
  b_predictedPower = 0.0;
  bestObjective = -1.7976931348623157E+308;
  guard1 = false;
  if (!csiValid) {
    guard1 = true;
  } else {
    double targetPhase;
    boolean_T tmp_data[6400];
    for (int i{0}; i < 6400; i++) {
      targetPhase = gMeasured[i].re;
      tmp_data[i] = (std::isinf(targetPhase) || std::isnan(targetPhase));
    }
    if (coder::internal::vectorAny(tmp_data, 6400)) {
      guard1 = true;
    } else {
      for (int i{0}; i < 6400; i++) {
        targetPhase = gMeasured[i].im;
        tmp_data[i] = (std::isinf(targetPhase) || std::isnan(targetPhase));
      }
      if (coder::internal::vectorAny(tmp_data, 6400)) {
        guard1 = true;
      } else {
        for (int i{0}; i < 400; i++) {
          targetPhase = hMeasured[i].re;
          tmp_data[i] = (std::isinf(targetPhase) || std::isnan(targetPhase));
        }
        if (coder::internal::vectorAny(tmp_data, 400)) {
          guard1 = true;
        } else {
          for (int i{0}; i < 400; i++) {
            targetPhase = hMeasured[i].im;
            tmp_data[i] = (std::isinf(targetPhase) || std::isnan(targetPhase));
          }
          if (coder::internal::vectorAny(tmp_data, 400)) {
            guard1 = true;
          } else {
            boolean_T candidateIndex[400];
            for (int beam{0}; beam < 16; beam++) {
              creal_T cascaded[400];
              creal_T dcv[400];
              creal_T b_hdMeasured;
              double b_candidateIndex[400];
              double x[400];
              double b_re_tmp;
              double candidatePower;
              double re_tmp;
              targetPhase = coder::internal::scalar::angle(hdMeasured[beam]);
              for (int i{0}; i < 400; i++) {
                double d;
                int b_i;
                b_i = i + 400 * beam;
                re_tmp = hMeasured[i].re;
                b_re_tmp = gMeasured[b_i].im;
                candidatePower = hMeasured[i].im;
                d = gMeasured[b_i].re;
                b_hdMeasured.re = re_tmp * d - candidatePower * b_re_tmp;
                b_hdMeasured.im = re_tmp * b_re_tmp + candidatePower * d;
                cascaded[i] = b_hdMeasured;
                x[i] = std::round((targetPhase - coder::internal::scalar::angle(
                                                     b_hdMeasured)) /
                                  1.5707963267948966);
              }
              coder::b_mod(x, b_candidateIndex);
              for (int i{0}; i < 400; i++) {
                targetPhase = b_candidateIndex[i];
                dcv[i].re = targetPhase * 0.0;
                dcv[i].im = targetPhase * 1.5707963267948966;
              }
              coder::b_exp(dcv);
              for (int i{0}; i < 400; i++) {
                candidatePower = cascaded[i].re;
                targetPhase = dcv[i].im;
                re_tmp = cascaded[i].im;
                b_re_tmp = dcv[i].re;
                cascaded[i].re =
                    candidatePower * b_re_tmp - re_tmp * targetPhase;
                cascaded[i].im =
                    candidatePower * targetPhase + re_tmp * b_re_tmp;
              }
              targetPhase = cascaded[0].re;
              candidatePower = cascaded[0].im;
              for (int i{0}; i < 399; i++) {
                targetPhase += cascaded[i + 1].re;
                candidatePower += cascaded[i + 1].im;
              }
              b_hdMeasured.re = hdMeasured[beam].re + targetPhase;
              b_hdMeasured.im = hdMeasured[beam].im + candidatePower;
              targetPhase = coder::b_abs(b_hdMeasured);
              candidatePower = targetPhase * targetPhase;
              targetPhase = std::fmax(candidatePower, 2.2204460492503131E-16);
              for (int i{0}; i < 400; i++) {
                candidateIndex[i] =
                    (b_candidateIndex[i] != previousPhaseIndex[i]);
              }
              targetPhase =
                  (candidatePower -
                   0.02 * static_cast<double>(beam + 1 != previousBeamIndex) *
                       targetPhase) -
                  0.002 * coder::mean(candidateIndex) * targetPhase;
              if (targetPhase > bestObjective) {
                bestObjective = targetPhase;
                b_beamIndex = static_cast<unsigned short>(beam + 1);
                for (int i{0}; i < 400; i++) {
                  unsigned char u;
                  targetPhase = std::round(b_candidateIndex[i]);
                  if (targetPhase < 256.0) {
                    if (targetPhase >= 0.0) {
                      u = static_cast<unsigned char>(targetPhase);
                    } else {
                      u = 0U;
                    }
                  } else if (targetPhase >= 256.0) {
                    u = MAX_uint8_T;
                  } else {
                    u = 0U;
                  }
                  phaseIndex[i] = u;
                }
                b_predictedPower = candidatePower;
              }
            }
            for (int i{0}; i < 400; i++) {
              candidateIndex[i] = (phaseIndex[i] != previousPhaseIndex[i]);
            }
            diagnostics[0] = bestObjective;
            diagnostics[1] = b_predictedPower;
            diagnostics[2] = b_beamIndex;
            diagnostics[3] = coder::mean(candidateIndex);
            diagnostics[4] = kpmVector[1];
          }
        }
      }
    }
  }
  if (guard1) {
    diagnostics[0] = 0.0;
    diagnostics[1] = 0.0;
    diagnostics[2] = b_beamIndex;
    diagnostics[3] = 0.0;
    diagnostics[4] = kpmVector[1];
  }
  *beamIndex = b_beamIndex;
  *predictedPower = b_predictedPower;
}

// End of code generation (jointBeamRISOptimizer_codegen.cpp)
