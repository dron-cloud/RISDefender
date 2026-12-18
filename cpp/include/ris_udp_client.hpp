#pragma once

#include "types.hpp"

#include <cstdint>
#include <string>
#include <vector>

namespace oranris {

class RisUdpClient {
public:
    RisUdpClient(std::string host, std::uint16_t port,
                 std::uint16_t rows = 20, std::uint16_t columns = 20,
                 std::uint8_t phase_bits = 2);
    ~RisUdpClient();
    RisUdpClient(const RisUdpClient&) = delete;
    RisUdpClient& operator=(const RisUdpClient&) = delete;

    // Backward-compatible send. Origin-KPM metadata is set to zero.
    bool send(std::uint32_t sequence, const ControlDecision& decision);

    // Version-2 command carrying the KPM sequence/timestamp that triggered it.
    bool send(std::uint32_t sequence, const ControlDecision& decision,
              std::uint32_t origin_kpm_sequence,
              std::uint64_t origin_kpm_timestamp_us);

    std::vector<std::uint8_t> encode(std::uint32_t sequence,
                                     const ControlDecision& decision) const;

    std::vector<std::uint8_t> encode(std::uint32_t sequence,
                                     const ControlDecision& decision,
                                     std::uint32_t origin_kpm_sequence,
                                     std::uint64_t origin_kpm_timestamp_us) const;

private:
    int socket_{-1};
    std::string host_;
    std::uint16_t port_;
    std::uint16_t rows_;
    std::uint16_t columns_;
    std::uint8_t phase_bits_;
};

}  // namespace oranris
