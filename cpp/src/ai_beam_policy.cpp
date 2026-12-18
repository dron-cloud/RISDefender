#include "ai_beam_policy.hpp"

#include <algorithm>
#include <cmath>
#include <fstream>
#include <numeric>

namespace oranris {

AiBeamPolicy::AiBeamPolicy(double minimum_confidence)
    : minimum_confidence_(minimum_confidence) {
    scale_.fill(1.0);
}

bool AiBeamPolicy::load(const std::string& path) {
    std::ifstream input(path);
    std::string magic;
    std::size_t beams{},features{};
    if (!(input>>magic>>beams>>features) ||
        magic!="ORAN_RIS_LINEAR_V1" || beams!=kNumBeams ||
        features!=kBeamFeatureCount) return false;
    for (auto& value:mean_) if (!(input>>value)) return false;
    for (auto& value:scale_) {
        if (!(input>>value) || !std::isfinite(value) || value<=0.0) return false;
    }
    for (auto& value:weights_) if (!(input>>value)) return false;
    for (auto& value:bias_) if (!(input>>value)) return false;
    loaded_ = true;
    return true;
}

std::array<double,kBeamFeatureCount> AiBeamPolicy::build_features(
        const KpmReport& kpm,const MeasuredChannels& channels,
        const ControlState& previous) const {
    std::array<double,kBeamFeatureCount> x{};
    x[0]=kpm.rsrp_dbm; x[1]=kpm.sinr_db; x[2]=kpm.cqi;
    x[3]=kpm.bler; x[4]=kpm.throughput_mbps; x[5]=kpm.latency_ms;
    for (std::size_t beam=0;beam<kNumBeams;++beam)
        x[6+beam]=std::abs(channels.hd[beam]);
    x[22]=static_cast<double>(previous.beam_id)/
        static_cast<double>(kNumBeams-1);
    double sum{};
    for (const auto& value:channels.g) sum+=std::abs(value);
    x[23]=sum/static_cast<double>(channels.g.size());
    for (std::size_t i=0;i<x.size();++i) x[i]=(x[i]-mean_[i])/scale_[i];
    return x;
}

BeamPrediction AiBeamPolicy::predict(const KpmReport& kpm,
        const MeasuredChannels& channels,const ControlState& previous) const {
    BeamPrediction result{previous.beam_id,0.0,false};
    if (!loaded_ || !channels.valid || !kpm.csi_valid) return result;
    const auto x=build_features(kpm,channels,previous);
    std::array<double,kNumBeams> score{};
    for (std::size_t beam=0;beam<kNumBeams;++beam) {
        score[beam]=bias_[beam];
        for (std::size_t feature=0;feature<kBeamFeatureCount;++feature)
            score[beam]+=weights_[beam*kBeamFeatureCount+feature]*x[feature];
    }
    const double maximum=*std::max_element(score.begin(),score.end());
    double denominator{};
    for (auto& value:score) { value=std::exp(value-maximum); denominator+=value; }
    const auto best=static_cast<std::size_t>(
        std::distance(score.begin(),std::max_element(score.begin(),score.end())));
    result.beam_id=static_cast<std::uint16_t>(best);
    result.confidence=score[best]/std::max(denominator,1e-12);
    result.accepted=result.confidence>=minimum_confidence_;
    return result;
}

}  // namespace oranris
