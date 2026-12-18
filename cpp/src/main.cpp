#include "e2_adapter.hpp"
#include "ai_beam_policy.hpp"
#include "generated_optimizer.hpp"
#include "joint_optimizer.hpp"
#include "ris_udp_client.hpp"
#include "oru_weight_udp_client.hpp"
#include "deterministic_per_ris_defense.hpp"

#include <algorithm>
#include <array>
#include <atomic>
#include <chrono>
#include <cmath>
#include <csignal>
#include <cstdint>
#include <cstring>
#include <filesystem>
#include <fstream>
#include <iomanip>
#include <iostream>
#include <limits>
#include <memory>
#include <optional>
#include <sstream>
#include <stdexcept>
#include <string>

#include <arpa/inet.h>
#include <fcntl.h>
#include <netinet/in.h>
#include <sys/socket.h>
#include <unistd.h>


namespace {

/* =========================================================================
 * Global run state
 * ========================================================================= */

std::atomic<bool> running{true};


void stop(int)
{
    running = false;
}


/* =========================================================================
 * CSV helpers
 * ========================================================================= */

std::string csv_escape(
    const std::string& value)
{
    std::string out;

    out.reserve(
        value.size() + 2);

    out.push_back('"');

    for (char ch : value) {

        if (ch == '"') {

            out.push_back('"');
        }

        out.push_back(ch);
    }

    out.push_back('"');

    return out;
}


void csv_number(
    std::ostream& os,
    double value)
{
    if (std::isfinite(value)) {

        os
            << std::fixed
            << std::setprecision(6)
            << value;
    }
}


/* =========================================================================
 * Per-RIS CSV header
 * ========================================================================= */

void write_per_ris_header(
    std::ostream& os,
    std::size_t number_of_untrusted_ris)
{
    os
        << "sequence,"
        << "kpm_timestamp_us,"
        << "ue_id,"
        << "rsrp_dbm,"
        << "sinr_db,"
        << "cqi,"
        << "throughput_mbps,"
        << "bler,"
        << "reported_latency_ms,"
        << "state,"
        << "action,"
        << "accepted,"
        << "feasible_count,"
        << "shortlist_count,"
        << "candidate_id,"
        << "beam,"
        << "strategy,"
        << "variant,"
        << "score,"
        << "serving_loss_db,"
        << "authorized_ris_loss_db,"
        << "worst_margin_db,"
        << "selection_mean_db,"
        << "validation_serving_mean_db,"
        << "validation_candidate_mean_db,"
        << "validated_improvement_db,"
        << "algorithm_latency_ms,"
        << "xapp_latency_ms,"
        << "message";


    for (
        std::size_t i = 0;
        i < number_of_untrusted_ris;
        ++i) {

        const auto n =
            i + 1;

        os
            << ",ris" << n << "_serving_gain_db"
            << ",ris" << n << "_candidate_gain_db"
            << ",ris" << n << "_reduction_db"
            << ",ris" << n << "_margin_db";
    }

    os << '\n';
}


/* =========================================================================
 * Per-RIS CSV row
 * ========================================================================= */

void write_per_ris_row(
    std::ostream& os,
    const oranris::KpmReport& kpm,
    const oranris::PerRisStepResult& result,
    double algorithm_latency_ms,
    double xapp_latency_ms,
    std::size_t untrusted_ris_count)
{
    const auto& metrics =
        result.candidate_metrics;


    std::string candidate_id;


    if (metrics.valid) {

        std::ostringstream id;

        id
            << "b"
            << metrics.beam
            << "_k"
            << metrics.strategy
            << "_"
            << (
                metrics.projected
                    ? "proj"
                    : "opt");

        candidate_id =
            id.str();
    }


    os
        << kpm.sequence
        << ','
        << kpm.timestamp_us
        << ','
        << kpm.ue_id
        << ',';


    csv_number(
        os,
        kpm.rsrp_dbm);

    os << ',';


    csv_number(
        os,
        kpm.sinr_db);

    os << ',';


    csv_number(
        os,
        kpm.cqi);

    os << ',';


    csv_number(
        os,
        kpm.throughput_mbps);

    os << ',';


    csv_number(
        os,
        kpm.bler);

    os << ',';


    csv_number(
        os,
        kpm.latency_ms);

    os
        << ','
        << csv_escape(result.state)
        << ','
        << (
            result.send_command
                ? "send"
                : "hold")
        << ','
        << (
            result.accepted
                ? 1
                : 0)
        << ','
        << result.feasible_count
        << ','
        << result.shortlist_count
        << ','
        << csv_escape(candidate_id)
        << ',';


    if (metrics.valid) {

        os << metrics.beam;
    }

    os << ',';


    if (metrics.valid) {

        os << metrics.strategy;
    }

    os << ',';


    os
        << csv_escape(
            metrics.valid
                ? (
                    metrics.projected
                        ? "proj"
                        : "opt")
                : "")
        << ',';


    if (metrics.valid) {

        csv_number(
            os,
            metrics.score);
    }

    os << ',';


    if (metrics.valid) {

        csv_number(
            os,
            metrics.serving_loss_db);
    }

    os << ',';


    if (metrics.valid) {

        csv_number(
            os,
            metrics.authorized_loss_db);
    }

    os << ',';


    if (metrics.valid) {

        csv_number(
            os,
            metrics.worst_margin_db);
    }

    os << ',';


    csv_number(
        os,
        result.selection_mean_db);

    os << ',';


    csv_number(
        os,
        result.validation_serving_mean_db);

    os << ',';


    csv_number(
        os,
        result.validation_candidate_mean_db);

    os << ',';


    csv_number(
        os,
        result.validated_improvement_db);

    os << ',';


    csv_number(
        os,
        algorithm_latency_ms);

    os << ',';


    csv_number(
        os,
        xapp_latency_ms);

    os
        << ','
        << csv_escape(result.message);


    for (
        std::size_t i = 0;
        i < untrusted_ris_count;
        ++i) {

        os << ',';

        if (
            i <
            metrics.serving_untrusted_gain_db.size()) {

            csv_number(
                os,
                metrics.serving_untrusted_gain_db[i]);
        }


        os << ',';

        if (
            i <
            metrics.candidate_untrusted_gain_db.size()) {

            csv_number(
                os,
                metrics.candidate_untrusted_gain_db[i]);
        }


        os << ',';

        if (
            i <
            metrics.reduction_db.size()) {

            csv_number(
                os,
                metrics.reduction_db[i]);
        }


        os << ',';

        if (
            i <
            metrics.margin_db.size()) {

            csv_number(
                os,
                metrics.margin_db[i]);
        }
    }


    os << '\n';

    os.flush();
}


/* =========================================================================
 * Serving-command synchronization
 * ========================================================================= */

struct ServingSyncPacket
{
    std::uint32_t sequence{};

    std::uint16_t beam{};

    std::array<
        std::uint8_t,
        oranris::kOruElements> oru{};

    std::array<
        std::uint8_t,
        oranris::kRisElements> ris{};
};


class ServingSyncReceiver
{
public:

    explicit ServingSyncReceiver(
        std::uint16_t port)
    {
        socket_ =
            ::socket(
                AF_INET,
                SOCK_DGRAM,
                0);


        if (socket_ < 0) {

            throw std::runtime_error(
                "cannot create serving-sync UDP socket");
        }


        const int flags =
            fcntl(
                socket_,
                F_GETFL,
                0);


        fcntl(
            socket_,
            F_SETFL,
            flags | O_NONBLOCK);


        sockaddr_in address{};

        address.sin_family =
            AF_INET;

        address.sin_addr.s_addr =
            htonl(INADDR_ANY);

        address.sin_port =
            htons(port);


        if (
            ::bind(
                socket_,
                reinterpret_cast<sockaddr*>(
                    &address),
                sizeof(address)) < 0) {

            throw std::runtime_error(
                "cannot bind serving-sync UDP port");
        }
    }


    ~ServingSyncReceiver()
    {
        if (socket_ >= 0) {

            ::close(socket_);
        }
    }


    std::optional<ServingSyncPacket>
    receive_latest()
    {
        std::optional<
            ServingSyncPacket> latest;


        for (;;) {

            std::array<
                std::uint8_t,
                486> packet{};


            const auto count =
                ::recv(
                    socket_,
                    packet.data(),
                    packet.size(),
                    0);


            if (count < 0) {

                break;
            }


            if (
                count !=
                static_cast<ssize_t>(
                    packet.size())) {

                continue;
            }


            if (
                std::memcmp(
                    packet.data(),
                    "SERV",
                    4) != 0 ||
                packet[4] != 1) {

                continue;
            }


            const auto u16 =
                [&](std::size_t offset)
                {
                    return
                        static_cast<std::uint16_t>(
                            (
                                std::uint16_t(
                                    packet[offset])
                                << 8) |
                            packet[
                                offset + 1]);
                };


            const auto u32 =
                [&](std::size_t offset)
                {
                    return
                        (
                            std::uint32_t(
                                packet[offset])
                            << 24) |
                        (
                            std::uint32_t(
                                packet[offset + 1])
                            << 16) |
                        (
                            std::uint32_t(
                                packet[offset + 2])
                            << 8) |
                        std::uint32_t(
                            packet[offset + 3]);
                };


            if (
                u16(10) !=
                    oranris::kOruElements ||
                u16(12) !=
                    oranris::kRisElements) {

                continue;
            }


            std::uint32_t checksum{};


            for (
                std::size_t i = 0;
                i < packet.size() - 4;
                ++i) {

                checksum +=
                    packet[i];
            }


            if (
                checksum !=
                u32(
                    packet.size() - 4)) {

                continue;
            }


            ServingSyncPacket decoded{};


            decoded.beam =
                u16(8);


            decoded.sequence =
                u32(14);


            std::copy_n(
                packet.begin() + 18,
                oranris::kOruElements,
                decoded.oru.begin());


            std::copy_n(
                packet.begin() +
                    18 +
                    oranris::kOruElements,
                oranris::kRisElements,
                decoded.ris.begin());


            if (
                decoded.sequence >
                last_sequence_) {

                latest =
                    decoded;

                last_sequence_ =
                    decoded.sequence;
            }
        }


        return latest;
    }


private:

    int socket_{-1};

    std::uint32_t last_sequence_{};
};

} // namespace


/* =========================================================================
 * Main
 * ========================================================================= */

int main(
    int argc,
    char** argv)
{
    bool mock =
        false;

    bool per_ris =
        false;


    std::string per_ris_config;

    std::string per_ris_csv;

    std::string ai_model_path;


    /* =====================================================================
     * Parse arguments
     * ===================================================================== */

    for (
        int index = 1;
        index < argc;
        ++index) {

        const std::string argument(
            argv[index]);


        if (
            argument ==
            "--mock") {

            mock =
                true;
        }


        else if (
            argument ==
            "--per-ris") {

            per_ris =
                true;
        }


        else if (
            argument ==
                "--per-ris-config" &&
            index + 1 < argc) {

            per_ris_config =
                argv[
                    ++index];
        }


        else if (
            argument ==
                "--per-ris-csv" &&
            index + 1 < argc) {

            per_ris_csv =
                argv[
                    ++index];
        }


        else if (
            argument ==
                "--ai-model" &&
            index + 1 < argc) {

            ai_model_path =
                argv[
                    ++index];
        }


        else {

            std::cerr
                << "Usage: oran_ris_xapp "
                << "[--mock] "
                << "[--per-ris] "
                << "[--per-ris-config file] "
                << "[--per-ris-csv file] "
                << "[--ai-model model.txt]\n";

            return 2;
        }
    }


    try {

        std::signal(
            SIGINT,
            stop);


        auto e2 =
            mock
                ? oranris::make_mock_e2_adapter(
                    39001)
                : oranris::make_vendor_e2_adapter();


        oranris::RisUdpClient ris(
            "127.0.0.1",
            39002);


        oranris::OruWeightUdpClient
            oru_weights(
                "127.0.0.1",
                39006,
                5);


        std::uint32_t
            command_sequence{};


        /* =================================================================
         * Deterministic per-RIS mode
         * ================================================================= */

        if (per_ris) {

            auto cfg =
                oranris::load_per_ris_config(
                    per_ris_config);


            oranris::DeterministicPerRisDefense
                defense(cfg);


            ServingSyncReceiver
                serving_sync(
                    39008);


            std::ofstream
                per_ris_log;


            if (
                !per_ris_csv.empty()) {

                const std::filesystem::path
                    csv_path(
                        per_ris_csv);


                if (
                    csv_path
                        .has_parent_path()) {

                    std::filesystem::
                        create_directories(
                            csv_path
                                .parent_path());
                }


                per_ris_log.open(
                    csv_path,
                    std::ios::out |
                    std::ios::trunc);


                if (
                    !per_ris_log) {

                    throw
                        std::runtime_error(
                            "Unable to open per-RIS CSV log: " +
                            per_ris_csv);
                }


                write_per_ris_header(
                    per_ris_log,
                    cfg.untrusted_ris.size());
            }


            std::cout
                << "O-RAN RIS xApp started in "
                << "deterministic per-RIS mode\n"
                << "Candidate pool: "
                << defense.candidate_count()
                << " beams\n"
                << "KPM input: UDP 39001\n"
                << "CSI input: UDP 39003 (optional in --per-ris)\n"
                << "OWGT output: UDP 39006\n"
                << "RISC output: UDP 39002\n"
                << "SERV input: UDP 39008\n";


            if (per_ris_log) {

                std::cout
                    << "CSV log: "
                    << per_ris_csv
                    << '\n';
            }


            while (running) {

                const auto kpm =
                    e2->receive_kpm(
                        500);


                if (!kpm) {

                    continue;
                }


                /*
                 * The deterministic per-RIS controller does not require
                 * the full instantaneous CSI vector.
                 *
                 * Candidate generation is geometry based, while candidate
                 * selection and validation use UE link-quality KPMs.
                 *
                 * CSI2 therefore remains optional in --per-ris mode.
                 */


                if (
                    !kpm->csi_valid) {

                    std::cerr
                        << "Holding per-RIS controller: "
                        << "KPM measurement-valid flag "
                        << "is false for seq="
                        << kpm->sequence
                        << '\n';

                    continue;
                }


                if (
                    const auto sync =
                        serving_sync
                            .receive_latest()) {

                    defense
                        .set_nominal_serving_command(
                            sync->oru,
                            sync->ris,
                            sync->beam);


                    std::cout
                        << "Synchronized nominal S1 "
                        << "command from plant:"
                        << " seq="
                        << sync->sequence
                        << " beam="
                        << sync->beam
                        << '\n';
                }


                /* =========================================================
                 * Latency instrumentation
                 *
                 * algorithm_latency_ms:
                 *   Time spent only inside RISDefender::on_measurement().
                 *
                 * xapp_latency_ms:
                 *   Algorithm time plus local OWGT/RISC serialization and
                 *   UDP send calls. It does not include O-DU/O-CU transport
                 *   before the xApp or PHY-side command application after it.
                 * ========================================================= */

                const auto algorithm_start =
                    std::chrono::
                        steady_clock::now();


                const auto result =
                    defense
                        .on_measurement(
                            *kpm);


                const auto algorithm_end =
                    std::chrono::
                        steady_clock::now();


                const double algorithm_latency_ms =
                    std::chrono::
                        duration<
                            double,
                            std::milli>(
                                algorithm_end -
                                algorithm_start)
                            .count();


                if (
                    result.send_command) {

                    ++command_sequence;


                    if (
                        !oru_weights.send(
                            command_sequence,
                            result.command
                                .oru_phase_index,
                            kpm->sequence,
                            kpm->timestamp_us)) {

                        std::cerr
                            << "OWGT command failed\n";

                        continue;
                    }


                    oranris::ControlDecision
                        ris_decision{};


                    ris_decision.beam_id =
                        result.command
                            .source_beam;


                    ris_decision.phase_index =
                        result.command
                            .ris_phase_index;


                    if (
                        !ris.send(
                            command_sequence,
                            ris_decision,
                            kpm->sequence,
                            kpm->timestamp_us)) {

                        std::cerr
                            << "RISC command failed\n";

                        continue;
                    }
                }


                const double xapp_latency_ms =
                    std::chrono::
                        duration<
                            double,
                            std::milli>(
                                std::chrono::
                                    steady_clock::
                                        now() -
                                algorithm_start)
                            .count();


                if (per_ris_log) {

                    write_per_ris_row(
                        per_ris_log,
                        *kpm,
                        result,
                        algorithm_latency_ms,
                        xapp_latency_ms,
                        cfg.untrusted_ris
                            .size());
                }


                /* =========================================================
                 * Live per-RIS KPM + control display
                 * ========================================================= */

                std::cout
                    << std::fixed
                    << std::setprecision(3)

                    << "KPM"
                    << " seq="
                    << kpm->sequence

                    << " UE="
                    << kpm->ue_id

                    << " RSRP="
                    << kpm->rsrp_dbm
                    << " dBm"

                    << " SINR="
                    << kpm->sinr_db
                    << " dB"

                    << " CQI="
                    << kpm->cqi

                    << " BLER="
                    << kpm->bler

                    << " TP="
                    << kpm->throughput_mbps
                    << " Mbps"

                    << " reported_latency="
                    << kpm->latency_ms
                    << " ms"

                    << '\n'

                    << "CONTROL"
                    << " policy=deterministic-per-ris"

                    << " state="
                    << result.state

                    << " action="
                    << (
                        result.send_command
                            ? "send"
                            : "hold")

                    << " accepted="
                    << (
                        result.accepted
                            ? "yes"
                            : "no")

                    << " beam=";


                if (
                    result.candidate_metrics
                        .valid) {

                    std::cout
                        << result
                               .candidate_metrics
                               .beam;
                }

                else {

                    std::cout
                        << "NA";
                }


                std::cout
                    << " algorithm_latency="
                    << algorithm_latency_ms
                    << " ms"

                    << " xApp_latency="
                    << xapp_latency_ms
                    << " ms"

                    << " message=\""
                    << result.message
                    << "\""

                    << std::endl;
            }


            return 0;
        }


        /* =================================================================
         * Legacy deterministic / optional AI mode
         * ================================================================= */

        oranris::GeneratedOptimizer
            optimizer;


        oranris::JointOptimizer
            beam_locked_optimizer;


        oranris::AiBeamPolicy
            ai_policy(
                0.60);


        const bool ai_enabled =
            !ai_model_path.empty();


        if (
            ai_enabled &&
            !ai_policy.load(
                ai_model_path)) {

            throw
                std::runtime_error(
                    "Unable to load AI beam model: " +
                    ai_model_path);
        }


        oranris::ControlState
            state{};


        std::uint64_t
            decisions{};


        std::uint64_t
            beam_switches{};


        bool have_previous_decision =
            false;


        bool baseline_ready =
            false;


        double baseline_sinr_db =
            0.0;


        double baseline_throughput_mbps =
            0.0;


        double baseline_bler =
            0.0;


        std::cout
            << "O-RAN RIS xApp started in "
            << (
                mock
                    ? "mock"
                    : "vendor")
            << " legacy mode\n";


        while (running) {

            const auto kpm =
                e2->receive_kpm(
                    500);


            if (!kpm) {

                continue;
            }


            const auto control_start =
                std::chrono::
                    steady_clock::now();


            /* -------------------------------------------------------------
             * Pair the current KPM with the matching CSI report.
             * ------------------------------------------------------------- */

            const auto channels =
                e2->receive_csi(
                    kpm->ue_id,
                    kpm->sequence);


            if (
                !channels ||
                !channels->valid ||
                !kpm->csi_valid) {

                std::cerr
                    << "Holding control state because "
                    << "CSI is invalid"
                    << " seq="
                    << kpm->sequence
                    << " UE="
                    << kpm->ue_id
                    << '\n';

                continue;
            }


            /* -------------------------------------------------------------
             * Deterministic optimization
             * ------------------------------------------------------------- */

            oranris::BeamPrediction
                prediction{};


            auto decision =
                optimizer.optimize(
                    *channels,
                    *kpm,
                    state);


            std::string policy_name =
                "deterministic";


            /* -------------------------------------------------------------
             * Optional AI beam policy
             * ------------------------------------------------------------- */

            if (ai_enabled) {

                prediction =
                    ai_policy.predict(
                        *kpm,
                        *channels,
                        state);


                if (
                    prediction.accepted) {

                    decision =
                        beam_locked_optimizer
                            .optimize_for_beam(
                                *channels,
                                prediction.beam_id,
                                state);


                    policy_name =
                        "ai";
                }

                else {

                    policy_name =
                        "fallback";
                }
            }


            /* -------------------------------------------------------------
             * Send beam command through mock E2 path
             * ------------------------------------------------------------- */

            if (
                !e2->send_beam_control(
                    kpm->ue_id,
                    decision.beam_id)) {

                std::cerr
                    << "E2 beam control failed\n";

                continue;
            }


            /* -------------------------------------------------------------
             * Send authorized-RIS command
             * ------------------------------------------------------------- */

            if (
                !ris.send(
                    ++command_sequence,
                    decision)) {

                std::cerr
                    << "RIS command failed\n";

                continue;
            }


            /* -------------------------------------------------------------
             * Beam stability
             * ------------------------------------------------------------- */

            if (
                have_previous_decision &&
                decision.beam_id !=
                    state.beam_id) {

                ++beam_switches;
            }


            ++decisions;


            const double beam_stability =
                decisions <= 1
                    ? 1.0
                    : 1.0 -
                        static_cast<double>(
                            beam_switches) /
                        static_cast<double>(
                            decisions - 1);


            /* -------------------------------------------------------------
             * Baseline-relative degradation
             * ------------------------------------------------------------- */

            double sinr_drop_db =
                0.0;


            double throughput_drop_percent =
                0.0;


            double bler_increase =
                0.0;


            if (baseline_ready) {

                sinr_drop_db =
                    std::max(
                        0.0,
                        baseline_sinr_db -
                        static_cast<double>(
                            kpm->sinr_db));


                throughput_drop_percent =
                    baseline_throughput_mbps >
                            0.0
                        ? 100.0 *
                            std::max(
                                0.0,
                                baseline_throughput_mbps -
                                    static_cast<double>(
                                        kpm->
                                            throughput_mbps)) /
                            baseline_throughput_mbps
                        : 0.0;


                bler_increase =
                    std::max(
                        0.0,
                        static_cast<double>(
                            kpm->bler) -
                        baseline_bler);
            }


            const bool suspected_attack =
                baseline_ready &&
                (
                    sinr_drop_db >=
                        3.0 ||
                    throughput_drop_percent >=
                        30.0 ||
                    bler_increase >=
                        0.20);


            /* -------------------------------------------------------------
             * Adaptive clean baseline
             * ------------------------------------------------------------- */

            if (!baseline_ready) {

                baseline_sinr_db =
                    kpm->sinr_db;


                baseline_throughput_mbps =
                    kpm->throughput_mbps;


                baseline_bler =
                    kpm->bler;


                baseline_ready =
                    true;
            }


            else if (
                !suspected_attack) {

                constexpr double alpha =
                    0.05;


                baseline_sinr_db =
                    (
                        1.0 -
                        alpha) *
                        baseline_sinr_db +
                    alpha *
                        kpm->sinr_db;


                baseline_throughput_mbps =
                    (
                        1.0 -
                        alpha) *
                        baseline_throughput_mbps +
                    alpha *
                        kpm->throughput_mbps;


                baseline_bler =
                    (
                        1.0 -
                        alpha) *
                        baseline_bler +
                    alpha *
                        kpm->bler;
            }


            /* -------------------------------------------------------------
             * Control latency
             * ------------------------------------------------------------- */

            const double control_latency_ms =
                std::chrono::
                    duration<
                        double,
                        std::milli>(
                            std::chrono::
                                steady_clock::
                                    now() -
                            control_start)
                        .count();


            /* -------------------------------------------------------------
             * Update controller state
             * ------------------------------------------------------------- */

            state.beam_id =
                decision.beam_id;


            state.phase_index =
                decision.phase_index;


            have_previous_decision =
                true;


            /* =============================================================
             * Full live KPM display
             * ============================================================= */

            std::cout
                << std::fixed
                << std::setprecision(3)

                << "KPM"
                << " seq="
                << kpm->sequence

                << " UE="
                << kpm->ue_id

                << " RSRP="
                << kpm->rsrp_dbm
                << " dBm"

                << " SINR="
                << kpm->sinr_db
                << " dB"

                << " CQI="
                << kpm->cqi

                << " BLER="
                << kpm->bler

                << " TP="
                << kpm->throughput_mbps
                << " Mbps"

                << " reported_latency="
                << kpm->latency_ms
                << " ms"

                << '\n'


                << "CONTROL"
                << " policy="
                << policy_name

                << " beam="
                << decision.beam_id

                << " stability="
                << beam_stability

                << " control_latency="
                << control_latency_ms
                << " ms"

                << '\n'


                << "RESILIENCE"
                << " suspected_attack="
                << (
                    suspected_attack
                        ? "yes"
                        : "no")

                << " SINR_drop="
                << sinr_drop_db
                << " dB"

                << " throughput_drop="
                << throughput_drop_percent
                << "%"

                << " BLER_increase="
                << bler_increase

                << std::endl;
        }
    }


    catch (
        const std::exception& exception) {

        std::cerr
            << "Fatal: "
            << exception.what()
            << '\n';

        return 1;
    }


    return 0;
}
