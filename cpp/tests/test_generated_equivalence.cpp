#include "generated_optimizer.hpp"
#include "joint_optimizer.hpp"

#include <algorithm>
#include <cassert>
#include <cmath>
#include <complex>
#include <iostream>

int main() {
    oranris::MeasuredChannels channels{};
    channels.valid=true;
    for(std::size_t element=0;element<oranris::kRisElements;++element) {
        channels.h[element]=std::polar(1e-5,0.013*element);
        for(std::size_t beam=0;beam<oranris::kNumBeams;++beam) {
            const double gain=(1.0+beam)*1e-7;
            channels.g[element*oranris::kNumBeams+beam]=
                std::polar(gain,0.009*element+0.11*beam);
        }
    }
    for(std::size_t beam=0;beam<oranris::kNumBeams;++beam)
        channels.hd[beam]=std::polar(2e-9,0.17*beam);
    oranris::KpmReport kpm{}; kpm.csi_valid=true; kpm.sinr_db=4.0F;
    oranris::ControlState previous{}; previous.beam_id=7;
    oranris::JointOptimizer reference;
    oranris::GeneratedOptimizer generated;
    const auto a=reference.optimize(channels,kpm,previous);
    const auto b=generated.optimize(channels,kpm,previous);
    assert(a.beam_id==b.beam_id);
    assert(a.phase_index==b.phase_index);
    const double scale=std::max({1.0,std::abs(a.predicted_power),std::abs(b.predicted_power)});
    assert(std::abs(a.predicted_power-b.predicted_power)<=1e-12*scale);
    std::cout << "MATLAB-generated and reference optimizer outputs agree\n";
    return 0;
}
