#include "ai_beam_policy.hpp"
#include "joint_optimizer.hpp"

#include <cassert>
#include <cstdio>
#include <fstream>

int main() {
    const char* path="test_ai_beam_model.txt";
    {
        std::ofstream output(path);
        output << "ORAN_RIS_LINEAR_V1 16 24\n";
        for (int i=0;i<24;++i) output << "0 ";
        output << '\n';
        for (int i=0;i<24;++i) output << "1 ";
        output << '\n';
        for (int beam=0;beam<16;++beam) {
            for (int feature=0;feature<24;++feature)
                output << ((feature==6+beam) ? 10.0 : 0.0) << ' ';
            output << '\n';
        }
        for (int beam=0;beam<16;++beam) output << "0 ";
        output << '\n';
    }

    oranris::AiBeamPolicy policy(0.60);
    assert(policy.load(path));
    oranris::KpmReport kpm{};
    kpm.csi_valid=true;
    oranris::MeasuredChannels channels{};
    channels.valid=true;
    channels.hd[3]={1.0,0.0};
    oranris::ControlState previous{};
    const auto prediction=policy.predict(kpm,channels,previous);
    assert(prediction.accepted);
    assert(prediction.beam_id==3);

    oranris::JointOptimizer optimizer;
    const auto decision=optimizer.optimize_for_beam(channels,3,previous);
    assert(decision.beam_id==3);
    std::remove(path);
    return 0;
}
