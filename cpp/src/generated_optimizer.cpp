#include "generated_optimizer.hpp"

#include "jointBeamRISOptimizer_codegen.h"
#include "jointBeamRISOptimizer_codegen_initialize.h"

#include <algorithm>
#include <array>

namespace oranris {

ControlDecision GeneratedOptimizer::optimize(
        const MeasuredChannels& channels,
        const KpmReport& kpm,
        const ControlState& previous) const {
    ControlDecision decision{};
    decision.beam_id = std::min<std::uint16_t>(previous.beam_id,kNumBeams-1);
    decision.phase_index = previous.phase_index;
    if (!channels.valid || !kpm.csi_valid) return decision;

    std::array<creal_T,kRisElements*kNumBeams> g_column_major{};
    std::array<creal_T,kRisElements> h{};
    std::array<creal_T,kNumBeams> hd{};
    for (std::size_t element=0;element<kRisElements;++element) {
        h[element].re=channels.h[element].real();
        h[element].im=channels.h[element].imag();
        for (std::size_t beam=0;beam<kNumBeams;++beam) {
            const auto value=channels.g[element*kNumBeams+beam];
            auto& output=g_column_major[element+kRisElements*beam];
            output.re=value.real(); output.im=value.imag();
        }
    }
    for (std::size_t beam=0;beam<kNumBeams;++beam) {
        hd[beam].re=channels.hd[beam].real();
        hd[beam].im=channels.hd[beam].imag();
    }
    const double kpm_vector[6]{kpm.rsrp_dbm,kpm.sinr_db,kpm.cqi,kpm.bler,
                               kpm.throughput_mbps,kpm.latency_ms};
    unsigned short matlab_beam{};
    double diagnostics[5]{};
    jointBeamRISOptimizer_codegen_initialize();
    jointBeamRISOptimizer_codegen(g_column_major.data(),h.data(),hd.data(),
        kpm_vector,static_cast<unsigned short>(previous.beam_id+1),
        previous.phase_index.data(),channels.valid,&matlab_beam,
        decision.phase_index.data(),&decision.predicted_power,diagnostics);
    decision.beam_id = matlab_beam>0 ?
        static_cast<std::uint16_t>(matlab_beam-1) : 0;
    decision.phase_change_fraction=diagnostics[3];
    return decision;
}

}  // namespace oranris
