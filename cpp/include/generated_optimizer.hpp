#pragma once

#include "types.hpp"

namespace oranris {

// Thin layout/index adapter around the MATLAB Coder generated implementation.
// Wire/C++ beam IDs are zero based; the generated MATLAB entry point is one
// based. MeasuredChannels stores g row-major while codegen expects MATLAB
// column-major g[element + 400*beam].
class GeneratedOptimizer {
public:
    ControlDecision optimize(const MeasuredChannels& channels,
                             const KpmReport& kpm,
                             const ControlState& previous) const;
};

}  // namespace oranris
