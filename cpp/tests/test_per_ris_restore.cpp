#include "deterministic_per_ris_defense.hpp"

#include <cassert>
#include <iostream>

int main() {
    oranris::PerRisDefenseConfig cfg{};
    cfg.initial_serving_beam = 9;
    cfg.attack_start_sequence = 51;
    cfg.attack_stop_sequence = 450;
    oranris::DeterministicPerRisDefense defense(cfg);
    std::array<std::uint8_t,oranris::kOruElements> nominal_oru{};
    std::array<std::uint8_t,oranris::kRisElements> nominal_ris{};
    for(std::size_t i=0;i<nominal_oru.size();++i) nominal_oru[i]=static_cast<std::uint8_t>(i%32);
    for(std::size_t i=0;i<nominal_ris.size();++i) nominal_ris[i]=static_cast<std::uint8_t>(i%4);
    defense.set_nominal_serving_command(nominal_oru,nominal_ris,9);

    oranris::KpmReport kpm{};
    kpm.ue_id = 1;
    kpm.csi_valid = true;
    kpm.sinr_db = 10.0f;

    kpm.sequence = 1;
    auto bootstrap = defense.on_measurement(kpm);
    assert(bootstrap.send_command);
    assert(bootstrap.state == "BOOTSTRAP");
    assert(bootstrap.command.source_beam == 9);
    assert(bootstrap.command.oru_phase_index == nominal_oru);
    assert(bootstrap.command.ris_phase_index == nominal_ris);

    kpm.sequence = 51;
    auto active = defense.on_measurement(kpm);
    assert(active.state == "PROBE_SELECTION" || active.state == "FALLBACK");

    kpm.sequence = 451;
    auto restore = defense.on_measurement(kpm);
    assert(restore.send_command);
    assert(restore.state == "RESTORE_NOMINAL");
    assert(restore.command.source_beam == 9);
    assert(restore.command.strategy_index == -1);
    assert(restore.command.oru_phase_index == nominal_oru);
    assert(restore.command.ris_phase_index == nominal_ris);

    kpm.sequence = 452;
    auto idle = defense.on_measurement(kpm);
    assert(!idle.send_command);
    assert(idle.state == "IDLE");

    std::cout << "per-RIS nominal restore test passed\n";
    return 0;
}
