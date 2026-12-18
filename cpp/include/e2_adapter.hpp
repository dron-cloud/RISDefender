#pragma once

#include "types.hpp"

#include <memory>
#include <optional>
#include <string>

namespace oranris {

class E2Adapter {
public:
    virtual ~E2Adapter() = default;
    virtual std::optional<KpmReport> receive_kpm(int timeout_ms) = 0;
    virtual std::optional<MeasuredChannels> receive_csi(
        std::uint32_t ue_id, std::uint32_t kpm_sequence) = 0;
    virtual bool send_beam_control(std::uint32_t ue_id,
                                   std::uint16_t beam_id) = 0;
};

std::unique_ptr<E2Adapter> make_mock_e2_adapter(
    std::uint16_t listen_port,
    const std::string& odu_host = "127.0.0.1",
    std::uint16_t odu_control_port = 39004,
    std::uint16_t csi_port = 39003,
    std::uint32_t configuration_id = 1,
    double maximum_csi_age_seconds = 2.0);
std::unique_ptr<E2Adapter> make_vendor_e2_adapter();

}  // namespace oranris
