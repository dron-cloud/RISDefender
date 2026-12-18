#include "e2_adapter.hpp"

#include <arpa/inet.h>

#include <array>
#include <chrono>
#include <complex>
#include <cstdint>
#include <cstring>
#include <iostream>
#include <memory>
#include <netinet/in.h>
#include <optional>
#include <stdexcept>
#include <string>
#include <sys/select.h>
#include <sys/socket.h>
#include <unistd.h>

namespace oranris {

namespace {

constexpr std::size_t kKpmBytes = 45;

constexpr std::size_t kCsiHeaderBytes = 30;

constexpr std::size_t kCsiPayloadBytes =
    8 * (
        kRisElements * kNumBeams +
        kRisElements +
        kNumBeams);

constexpr std::size_t kCsiBytes =
    kCsiHeaderBytes +
    kCsiPayloadBytes +
    4;


/* ========================================================================
 * Endian / packet decoding helpers
 * ======================================================================== */

std::uint64_t swap64(std::uint64_t value)
{
#if __BYTE_ORDER__ == __ORDER_LITTLE_ENDIAN__

    return
        (static_cast<std::uint64_t>(
             ntohl(
                 static_cast<std::uint32_t>(
                     value & 0xffffffffULL)))
         << 32) |
        ntohl(
            static_cast<std::uint32_t>(
                value >> 32));

#else

    return value;

#endif
}


std::uint16_t u16(const std::uint8_t* p)
{
    return
        static_cast<std::uint16_t>(
            (static_cast<std::uint16_t>(p[0]) << 8) |
            static_cast<std::uint16_t>(p[1]));
}


std::uint32_t u32(const std::uint8_t* p)
{
    return
        (static_cast<std::uint32_t>(p[0]) << 24) |
        (static_cast<std::uint32_t>(p[1]) << 16) |
        (static_cast<std::uint32_t>(p[2]) << 8) |
        static_cast<std::uint32_t>(p[3]);
}


std::uint64_t u64(const std::uint8_t* p)
{
    std::uint64_t value = 0;

    for (int i = 0; i < 8; ++i) {

        value =
            (value << 8) |
            static_cast<std::uint64_t>(p[i]);
    }

    return value;
}


float f32(const std::uint8_t* p)
{
    const std::uint32_t bits =
        u32(p);

    float value = 0.0F;

    std::memcpy(
        &value,
        &bits,
        sizeof(value));

    return value;
}


/* ========================================================================
 * UDP helpers
 * ======================================================================== */

int bind_udp(std::uint16_t port)
{
    const int fd =
        ::socket(
            AF_INET,
            SOCK_DGRAM,
            0);

    if (fd < 0) {

        throw std::runtime_error(
            "cannot create UDP socket");
    }


    sockaddr_in address{};

    address.sin_family =
        AF_INET;

    address.sin_addr.s_addr =
        htonl(INADDR_ANY);

    address.sin_port =
        htons(port);


    if (::bind(
            fd,
            reinterpret_cast<sockaddr*>(&address),
            sizeof(address)) < 0) {

        ::close(fd);

        throw std::runtime_error(
            "cannot bind UDP port " +
            std::to_string(port));
    }


    return fd;
}


bool wait_readable(
    int fd,
    int milliseconds)
{
    fd_set descriptors;

    FD_ZERO(&descriptors);
    FD_SET(fd, &descriptors);


    timeval timeout{};

    timeout.tv_sec =
        milliseconds / 1000;

    timeout.tv_usec =
        (milliseconds % 1000) * 1000;


    return
        ::select(
            fd + 1,
            &descriptors,
            nullptr,
            nullptr,
            &timeout) > 0;
}


/* ========================================================================
 * Mock E2 adapter
 * ======================================================================== */

class MockE2AdapterV2 final :
    public E2Adapter
{
public:

    MockE2AdapterV2(
        std::uint16_t kpm_port,
        std::string host,
        std::uint16_t control_port,
        std::uint16_t csi_port,
        std::uint32_t configuration_id,
        double maximum_age)
        :
        kpm_(bind_udp(kpm_port)),
        csi_(bind_udp(csi_port)),
        host_(std::move(host)),
        control_port_(control_port),
        configuration_id_(configuration_id),
        maximum_age_seconds_(maximum_age)
    {
        control_ =
            ::socket(
                AF_INET,
                SOCK_DGRAM,
                0);

        if (control_ < 0) {

            throw std::runtime_error(
                "cannot create control socket");
        }
    }


    ~MockE2AdapterV2() override
    {
        if (kpm_ >= 0) {

            ::close(kpm_);
        }

        if (csi_ >= 0) {

            ::close(csi_);
        }

        if (control_ >= 0) {

            ::close(control_);
        }
    }


    /* ====================================================================
     * Receive KPM1 report
     *
     * Packet layout, 45 bytes:
     *
     *   0  -  3 : magic "KPM1"
     *   4  -  7 : sequence
     *   8  - 15 : timestamp_us
     *   16 - 19 : UE ID
     *   20 - 23 : RSRP [dBm]
     *   24 - 27 : SINR [dB]
     *   28 - 31 : CQI
     *   32 - 35 : BLER
     *   36 - 39 : throughput [Mbps]
     *   40 - 43 : reported processing latency [ms]
     *   44      : CSI-valid flag
     * ==================================================================== */

    std::optional<KpmReport> receive_kpm(
        int timeout_ms) override
    {
        if (!wait_readable(
                kpm_,
                timeout_ms)) {

            return std::nullopt;
        }


        std::array<
            std::uint8_t,
            kKpmBytes> packet{};


        const auto count =
            ::recv(
                kpm_,
                packet.data(),
                packet.size(),
                0);


        if (count !=
            static_cast<ssize_t>(
                packet.size())) {

            std::cerr
                << "KPM1 reject: length="
                << count
                << " expected="
                << packet.size()
                << '\n';

            return std::nullopt;
        }


        if (std::memcmp(
                packet.data(),
                "KPM1",
                4) != 0) {

            std::cerr
                << "KPM1 reject: magic mismatch\n";

            return std::nullopt;
        }


        KpmReport report{};


        report.sequence =
            u32(
                packet.data() + 4);


        report.timestamp_us =
            u64(
                packet.data() + 8);


        report.ue_id =
            u32(
                packet.data() + 16);


        report.rsrp_dbm =
            f32(
                packet.data() + 20);


        report.sinr_db =
            f32(
                packet.data() + 24);


        report.cqi =
            f32(
                packet.data() + 28);


        report.bler =
            f32(
                packet.data() + 32);


        report.throughput_mbps =
            f32(
                packet.data() + 36);


        report.latency_ms =
            f32(
                packet.data() + 40);


        report.csi_valid =
            packet[44] != 0;


        return report;
    }


    /* ====================================================================
     * Receive CSI2 report
     *
     * CSI and KPM use independent UDP paths. Therefore, the first queued CSI
     * datagram is not assumed to belong to the KPM that was just received.
     *
     * Stale or out-of-order CSI packets are discarded until the requested
     * (UE, sequence) packet is found or the pairing deadline expires.
     * ==================================================================== */

    std::optional<MeasuredChannels> receive_csi(
        std::uint32_t ue,
        std::uint32_t sequence) override
    {
        const auto deadline =
            std::chrono::steady_clock::now() +
            std::chrono::milliseconds(500);


        while (
            std::chrono::steady_clock::now() <
            deadline) {

            const auto remaining =
                std::chrono::duration_cast<
                    std::chrono::milliseconds>(
                        deadline -
                        std::chrono::steady_clock::now())
                    .count();


            if (remaining <= 0) {

                return std::nullopt;
            }


            if (!wait_readable(
                    csi_,
                    static_cast<int>(remaining))) {

                return std::nullopt;
            }


            std::array<
                std::uint8_t,
                kCsiBytes> packet{};


            const auto count =
                ::recv(
                    csi_,
                    packet.data(),
                    packet.size(),
                    0);


            /* ------------------------------------------------------------
             * Packet length
             * ------------------------------------------------------------ */

            if (count !=
                static_cast<ssize_t>(
                    packet.size())) {

                std::cerr
                    << "CSI2 reject: length="
                    << count
                    << " expected="
                    << packet.size()
                    << '\n';

                continue;
            }


            /* ------------------------------------------------------------
             * Magic and version
             * ------------------------------------------------------------ */

            if (
                std::memcmp(
                    packet.data(),
                    "CSI2",
                    4) != 0 ||
                packet[4] != 2) {

                std::cerr
                    << "CSI2 reject: magic/version mismatch\n";

                continue;
            }


            /* ------------------------------------------------------------
             * Checksum
             * ------------------------------------------------------------ */

            std::uint32_t checksum = 0;


            for (
                std::size_t i = 0;
                i < packet.size() - 4;
                ++i) {

                checksum +=
                    packet[i];
            }


            const std::uint32_t packet_checksum =
                u32(
                    packet.data() +
                    packet.size() -
                    4);


            if (checksum !=
                packet_checksum) {

                std::cerr
                    << "CSI2 reject: checksum mismatch\n";

                continue;
            }


            /* ------------------------------------------------------------
             * Dimensions and configuration ID
             * ------------------------------------------------------------ */

            const auto packet_num_beams =
                u16(
                    packet.data() + 6);


            const auto packet_num_ris_elements =
                u16(
                    packet.data() + 8);


            const auto packet_configuration_id =
                u32(
                    packet.data() + 10);


            if (
                packet_num_beams !=
                    kNumBeams ||
                packet_num_ris_elements !=
                    kRisElements ||
                packet_configuration_id !=
                    configuration_id_) {

                std::cerr
                    << "CSI2 reject: dimensions/config mismatch"
                    << " beams="
                    << packet_num_beams
                    << " ris="
                    << packet_num_ris_elements
                    << " config="
                    << packet_configuration_id
                    << '\n';

                continue;
            }


            /* ------------------------------------------------------------
             * Sequence / UE pairing
             * ------------------------------------------------------------ */

            const auto packet_sequence =
                u32(
                    packet.data() + 14);


            const auto packet_ue =
                u32(
                    packet.data() + 26);


            if (
                packet_sequence !=
                    sequence ||
                packet_ue !=
                    ue) {

                std::cerr
                    << "CSI2 skip:"
                    << " expected seq="
                    << sequence
                    << " UE="
                    << ue
                    << " got seq="
                    << packet_sequence
                    << " UE="
                    << packet_ue
                    << '\n';

                continue;
            }


            /* ------------------------------------------------------------
             * Timestamp / freshness
             * ------------------------------------------------------------ */

            const auto timestamp_us =
                u64(
                    packet.data() + 18);


            const auto now_us =
                std::chrono::duration_cast<
                    std::chrono::microseconds>(
                        std::chrono::system_clock::
                            now()
                                .time_since_epoch())
                    .count();


            const double age_seconds =
                1e-6 *
                (
                    static_cast<double>(
                        now_us) -
                    static_cast<double>(
                        timestamp_us));


            if (
                age_seconds < 0.0 ||
                age_seconds >
                    maximum_age_seconds_) {

                std::cerr
                    << "CSI2 reject: age="
                    << age_seconds
                    << " s limit="
                    << maximum_age_seconds_
                    << " s\n";

                continue;
            }


            /* ------------------------------------------------------------
             * Decode measured channels
             * ------------------------------------------------------------ */

            MeasuredChannels channels{};


            channels.valid =
                (packet[5] & 1) != 0;


            channels.sequence =
                packet_sequence;


            channels.timestamp_us =
                timestamp_us;


            channels.ue_id =
                packet_ue;


            channels.configuration_id =
                configuration_id_;


            std::size_t offset =
                kCsiHeaderBytes;


            auto read_complex =
                [&]() -> std::complex<double>
            {
                const float real =
                    f32(
                        packet.data() +
                        offset);

                offset +=
                    sizeof(float);


                const float imag =
                    f32(
                        packet.data() +
                        offset);

                offset +=
                    sizeof(float);


                return
                    std::complex<double>(
                        static_cast<double>(real),
                        static_cast<double>(imag));
            };


            /* ------------------------------------------------------------
             * g: authorized-RIS / O-RU beam-domain CSI
             *
             * MATLAB/C++ layout:
             *
             *   c.g[element * kNumBeams + beam]
             * ------------------------------------------------------------ */

            for (
                std::size_t beam = 0;
                beam < kNumBeams;
                ++beam) {

                for (
                    std::size_t element = 0;
                    element < kRisElements;
                    ++element) {

                    channels.g[
                        element *
                            kNumBeams +
                        beam] =
                            read_complex();
                }
            }


            /* ------------------------------------------------------------
             * h: authorized RIS -> UE
             * ------------------------------------------------------------ */

            for (
                auto& value :
                channels.h) {

                value =
                    read_complex();
            }


            /* ------------------------------------------------------------
             * hd: direct O-RU -> UE
             * ------------------------------------------------------------ */

            for (
                auto& value :
                channels.hd) {

                value =
                    read_complex();
            }


            return channels;
        }


        return std::nullopt;
    }


    /* ====================================================================
     * Send near-RT RIC beam control to mock O-DU
     *
     * BCTL packet:
     *
     *   0  -  3 : magic "BCTL"
     *   4       : version
     *   5       : reserved
     *   6  -  7 : network beam ID
     *   8  - 11 : UE ID
     *   12 - 15 : control-command sequence
     *   16 - 23 : timestamp_us
     * ==================================================================== */

    bool send_beam_control(
        std::uint32_t ue,
        std::uint16_t beam) override
    {
        std::array<
            std::uint8_t,
            24> packet{};


        std::memcpy(
            packet.data(),
            "BCTL",
            4);


        packet[4] =
            1;


        const std::uint16_t network_beam =
            htons(
                beam);


        const std::uint32_t network_ue =
            htonl(
                ue);


        const std::uint32_t command_sequence =
            htonl(
                ++control_sequence_);


        const auto now_us =
            std::chrono::duration_cast<
                std::chrono::microseconds>(
                    std::chrono::system_clock::
                        now()
                            .time_since_epoch())
                .count();


        const std::uint64_t network_timestamp =
            swap64(
                static_cast<std::uint64_t>(
                    now_us));


        std::memcpy(
            packet.data() + 6,
            &network_beam,
            sizeof(network_beam));


        std::memcpy(
            packet.data() + 8,
            &network_ue,
            sizeof(network_ue));


        std::memcpy(
            packet.data() + 12,
            &command_sequence,
            sizeof(command_sequence));


        std::memcpy(
            packet.data() + 16,
            &network_timestamp,
            sizeof(network_timestamp));


        sockaddr_in address{};

        address.sin_family =
            AF_INET;

        address.sin_port =
            htons(
                control_port_);


        if (
            ::inet_pton(
                AF_INET,
                host_.c_str(),
                &address.sin_addr) != 1) {

            return false;
        }


        const auto sent =
            ::sendto(
                control_,
                packet.data(),
                packet.size(),
                0,
                reinterpret_cast<sockaddr*>(
                    &address),
                sizeof(address));


        return
            sent ==
            static_cast<ssize_t>(
                packet.size());
    }


private:

    int kpm_{-1};

    int csi_{-1};

    int control_{-1};


    std::string host_;


    std::uint16_t control_port_{};


    std::uint32_t configuration_id_{};


    std::uint32_t control_sequence_{};


    double maximum_age_seconds_{};
};

} // namespace


/* =========================================================================
 * Factory
 * ========================================================================= */

std::unique_ptr<E2Adapter> make_mock_e2_adapter(
    std::uint16_t port,
    const std::string& host,
    std::uint16_t control_port,
    std::uint16_t csi_port,
    std::uint32_t configuration_id,
    double maximum_age)
{
    return
        std::make_unique<
            MockE2AdapterV2>(
                port,
                host,
                control_port,
                csi_port,
                configuration_id,
                maximum_age);
}

} // namespace oranris