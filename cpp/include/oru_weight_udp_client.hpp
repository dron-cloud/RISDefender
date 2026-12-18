#pragma once

#include <array>
#include <cstdint>
#include <string>
#include <vector>

namespace oranris {

constexpr std::size_t kOruElements = 64;

class OruWeightUdpClient {
public:
    OruWeightUdpClient(std::string host, std::uint16_t port,
                       std::uint8_t phase_bits = 5);
    ~OruWeightUdpClient();
    OruWeightUdpClient(const OruWeightUdpClient&) = delete;
    OruWeightUdpClient& operator=(const OruWeightUdpClient&) = delete;

    // Backward-compatible send. Origin-KPM metadata is set to zero.
    bool send(std::uint32_t sequence,
              const std::array<std::uint8_t,kOruElements>& phase_index);

    // Version-2 command carrying the KPM sequence/timestamp that triggered it.
    bool send(std::uint32_t sequence,
              const std::array<std::uint8_t,kOruElements>& phase_index,
              std::uint32_t origin_kpm_sequence,
              std::uint64_t origin_kpm_timestamp_us);

    std::vector<std::uint8_t> encode(
        std::uint32_t sequence,
        const std::array<std::uint8_t,kOruElements>& phase_index) const;

    std::vector<std::uint8_t> encode(
        std::uint32_t sequence,
        const std::array<std::uint8_t,kOruElements>& phase_index,
        std::uint32_t origin_kpm_sequence,
        std::uint64_t origin_kpm_timestamp_us) const;

private:
    int socket_{-1};
    std::string host_;
    std::uint16_t port_{};
    std::uint8_t phase_bits_{};
};

}  // namespace oranris
