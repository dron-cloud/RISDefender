#pragma once

#include "types.hpp"

namespace oranris {

class JointOptimizer {
public:
    JointOptimizer(std::uint8_t phase_bits = 2,
                   double switch_penalty = 0.02,
                   double phase_change_penalty = 0.002);

    ControlDecision optimize(const MeasuredChannels& channels,
                             const KpmReport& kpm,
                             const ControlState& previous) const;

    ControlDecision optimize_for_beam(const MeasuredChannels& channels,
                                      std::uint16_t beam_id,
                                      const ControlState& previous) const;

private:
    std::uint8_t phase_bits_;
    double switch_penalty_;
    double phase_change_penalty_;
};

}  // namespace oranris
