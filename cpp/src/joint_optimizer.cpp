#include "joint_optimizer.hpp"

#include <algorithm>
#include <cmath>
#include <limits>
#include <stdexcept>

namespace oranris {

JointOptimizer::JointOptimizer(std::uint8_t phase_bits,
                               double switch_penalty,
                               double phase_change_penalty)
    : phase_bits_(phase_bits),
      switch_penalty_(switch_penalty),
      phase_change_penalty_(phase_change_penalty) {
    if (phase_bits == 0 || phase_bits > 8) {
        throw std::invalid_argument("phase_bits must be between 1 and 8");
    }
}

ControlDecision JointOptimizer::optimize(const MeasuredChannels& channels,
                                         const KpmReport&,
                                         const ControlState& previous) const {
    ControlDecision best{};
    best.beam_id = std::min<std::uint16_t>(previous.beam_id, kNumBeams - 1);
    best.phase_index = previous.phase_index;
    if (!channels.valid) {
        return best;
    }

    const auto states = static_cast<std::uint32_t>(1U << phase_bits_);
    const double step = 2.0 * std::acos(-1.0) / static_cast<double>(states);
    double best_objective = -std::numeric_limits<double>::infinity();

    for (std::size_t beam = 0; beam < kNumBeams; ++beam) {
        std::array<std::uint8_t, kRisElements> phase{};
        std::complex<double> combined = channels.hd[beam];
        std::size_t changes = 0;
        const double target = std::arg(channels.hd[beam]);

        for (std::size_t element = 0; element < kRisElements; ++element) {
            const auto cascaded = channels.h[element] *
                channels.g[element * kNumBeams + beam];
            const double desired = target - std::arg(cascaded);
            long index = std::lround(desired / step);
            index %= static_cast<long>(states);
            if (index < 0) index += states;
            phase[element] = static_cast<std::uint8_t>(index);
            const auto coefficient = std::polar(1.0, step * index);
            combined += cascaded * coefficient;
            changes += phase[element] != previous.phase_index[element];
        }

        const double power = std::norm(combined);
        const double change_fraction = static_cast<double>(changes) / kRisElements;
        const double beam_changed = beam != previous.beam_id ? 1.0 : 0.0;
        const double objective = power - switch_penalty_ * beam_changed * power
            - phase_change_penalty_ * change_fraction * power;

        if (objective > best_objective) {
            best_objective = objective;
            best.beam_id = static_cast<std::uint16_t>(beam);
            best.phase_index = phase;
            best.predicted_power = power;
            best.phase_change_fraction = change_fraction;
        }
    }
    return best;
}

ControlDecision JointOptimizer::optimize_for_beam(
        const MeasuredChannels& channels,
        std::uint16_t beam_id,
        const ControlState& previous) const {
    ControlDecision decision{};
    decision.beam_id = std::min<std::uint16_t>(beam_id,kNumBeams-1);
    decision.phase_index = previous.phase_index;
    if (!channels.valid) return decision;

    const auto states = static_cast<std::uint32_t>(1U << phase_bits_);
    const double step = 2.0*std::acos(-1.0)/static_cast<double>(states);
    std::complex<double> combined = channels.hd[decision.beam_id];
    std::size_t changes{};
    const double target = std::arg(channels.hd[decision.beam_id]);

    for (std::size_t element=0;element<kRisElements;++element) {
        const auto cascaded = channels.h[element]*
            channels.g[element*kNumBeams+decision.beam_id];
        long index = std::lround((target-std::arg(cascaded))/step);
        index %= static_cast<long>(states);
        if (index<0) index += states;
        decision.phase_index[element] = static_cast<std::uint8_t>(index);
        combined += cascaded*std::polar(1.0,step*index);
        changes += decision.phase_index[element] != previous.phase_index[element];
    }
    decision.predicted_power = std::norm(combined);
    decision.phase_change_fraction =
        static_cast<double>(changes)/kRisElements;
    return decision;
}

}  // namespace oranris
