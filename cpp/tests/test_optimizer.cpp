#include "joint_optimizer.hpp"
#include "ris_udp_client.hpp"
#include "oru_weight_udp_client.hpp"

#include <cassert>
#include <complex>
#include <iostream>

int main() {
    oranris::MeasuredChannels channels{};
    channels.valid = true;
    for (std::size_t element = 0; element < oranris::kRisElements; ++element) {
        channels.h[element] = std::polar(1e-5,0.01*element);
        for (std::size_t beam = 0; beam < oranris::kNumBeams; ++beam) {
            const double gain = beam == 7 ? 1e-5 : 1e-6;
            channels.g[element*oranris::kNumBeams+beam] =
                std::polar(gain,0.02*element);
        }
    }
    for (auto& value : channels.hd) value = {1e-9,0};
    oranris::KpmReport kpm{};
    kpm.csi_valid = true;
    oranris::ControlState previous{};
    oranris::JointOptimizer optimizer;
    const auto decision = optimizer.optimize(channels,kpm,previous);
    assert(decision.beam_id == 7);
    for (const auto phase : decision.phase_index) assert(phase < 4);
    assert(decision.predicted_power > 0);

    oranris::RisUdpClient client("127.0.0.1",39002);
    const auto packet = client.encode(1,decision,17,123456789ULL);
    assert(packet.size() == 440);
    assert(packet[0] == 'R' && packet[1] == 'I' &&
           packet[2] == 'S' && packet[3] == 'C');
    assert(packet[4] == 2);
    assert(packet[6] == 0 && packet[7] == 20);
    assert(packet[8] == 0 && packet[9] == 20);

    std::array<std::uint8_t,oranris::kOruElements> oru_phases{};
    for (std::size_t i = 0; i < oru_phases.size(); ++i)
        oru_phases[i] = static_cast<std::uint8_t>(i % 32);
    oranris::OruWeightUdpClient oru_client("127.0.0.1",39006,5);
    const auto owgt = oru_client.encode(2,oru_phases,18,987654321ULL);
    assert(owgt.size() == 100);
    assert(owgt[0] == 'O' && owgt[1] == 'W' &&
           owgt[2] == 'G' && owgt[3] == 'T');
    assert(owgt[4] == 2);
    assert(owgt[6] == 0 && owgt[7] == 64);

    std::cout << "optimizer and v2 control-protocol tests passed\n";
    return 0;
}
