#pragma once

#include "types.hpp"

#include <array>
#include <cstdint>
#include <string>

namespace oranris {

constexpr std::size_t kBeamFeatureCount = 24;

struct BeamPrediction {
    std::uint16_t beam_id{};
    double confidence{};
    bool accepted{};
};

class AiBeamPolicy {
public:
    explicit AiBeamPolicy(double minimum_confidence = 0.60);
    bool load(const std::string& path);
    BeamPrediction predict(const KpmReport& kpm,
                           const MeasuredChannels& channels,
                           const ControlState& previous) const;
    bool loaded() const noexcept { return loaded_; }

private:
    std::array<double,kBeamFeatureCount> build_features(
        const KpmReport&,const MeasuredChannels&,const ControlState&) const;
    std::array<double,kBeamFeatureCount> mean_{};
    std::array<double,kBeamFeatureCount> scale_{};
    std::array<double,kNumBeams*kBeamFeatureCount> weights_{};
    std::array<double,kNumBeams> bias_{};
    double minimum_confidence_;
    bool loaded_{};
};

}  // namespace oranris
