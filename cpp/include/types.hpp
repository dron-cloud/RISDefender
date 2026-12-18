#pragma once

#include <array>
#include <complex>
#include <cstddef>
#include <cstdint>


namespace oranris {

/* =========================================================================
 * System dimensions
 * ========================================================================= */

constexpr std::size_t kRisElements =
    400;

constexpr std::size_t kNumBeams =
    16;


/* =========================================================================
 * KPM report
 *
 * Decoded from the 45-byte KPM1 packet.
 *
 * KPM1 layout:
 *
 *   Bytes  0 -  3 : magic "KPM1"
 *   Bytes  4 -  7 : sequence
 *   Bytes  8 - 15 : timestamp_us
 *   Bytes 16 - 19 : UE ID
 *   Bytes 20 - 23 : RSRP [dBm]
 *   Bytes 24 - 27 : SINR [dB]
 *   Bytes 28 - 31 : CQI
 *   Bytes 32 - 35 : BLER
 *   Bytes 36 - 39 : throughput [Mbps]
 *   Bytes 40 - 43 : reported processing latency [ms]
 *   Byte  44      : CSI-valid flag
 * ========================================================================= */

struct KpmReport
{
    std::uint32_t sequence{};

    std::uint64_t timestamp_us{};

    std::uint32_t ue_id{};

    double rsrp_dbm{};

    double sinr_db{};

    double cqi{};

    double bler{};

    double throughput_mbps{};

    /*
     * Latency reported by the PHY/KPM source.
     *
     * This is different from xApp control latency, which is measured
     * locally by the near-RT RIC/xApp.
     */
    double latency_ms{};

    bool csi_valid{};
};


/* =========================================================================
 * Measured CSI
 *
 * g:
 *   O-RU -> authorized-RIS beam-domain channel
 *
 * h:
 *   authorized RIS -> UE channel
 *
 * hd:
 *   direct O-RU -> UE channel
 * ========================================================================= */

struct MeasuredChannels
{
    std::array<
        std::complex<double>,
        kRisElements * kNumBeams> g{};

    std::array<
        std::complex<double>,
        kRisElements> h{};

    std::array<
        std::complex<double>,
        kNumBeams> hd{};


    bool valid{};

    std::uint32_t sequence{};

    std::uint64_t timestamp_us{};

    std::uint32_t ue_id{};

    std::uint32_t configuration_id{};
};


/* =========================================================================
 * Current controller state
 * ========================================================================= */

struct ControlState
{
    /*
     * Network/xApp beam identifier.
     *
     * The C++ control plane uses zero-based beam IDs.
     */
    std::uint16_t beam_id{};


    /*
     * Authorized-RIS quantized phase indices.
     */
    std::array<
        std::uint8_t,
        kRisElements> phase_index{};
};


/* =========================================================================
 * Controller decision
 * ========================================================================= */

struct ControlDecision
{
    /*
     * Selected network/xApp beam identifier.
     */
    std::uint16_t beam_id{};


    /*
     * Authorized-RIS phase command.
     */
    std::array<
        std::uint8_t,
        kRisElements> phase_index{};


    /*
     * Optimizer-predicted received power.
     */
    double predicted_power{};


    /*
     * Fraction of authorized-RIS phase indices changed relative to
     * the previous/current serving configuration.
     */
    double phase_change_fraction{};
};


} // namespace oranris
