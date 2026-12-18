#include "ris_udp_client.hpp"

#include <arpa/inet.h>
#include <chrono>
#include <netinet/in.h>
#include <stdexcept>
#include <sys/socket.h>
#include <unistd.h>

namespace oranris {
namespace {

void append_u16(std::vector<std::uint8_t>& output, std::uint16_t value) {
    output.push_back(static_cast<std::uint8_t>(value >> 8));
    output.push_back(static_cast<std::uint8_t>(value));
}

void append_u32(std::vector<std::uint8_t>& output, std::uint32_t value) {
    for (int shift = 24; shift >= 0; shift -= 8)
        output.push_back(static_cast<std::uint8_t>(value >> shift));
}

void append_u64(std::vector<std::uint8_t>& output, std::uint64_t value) {
    for (int shift = 56; shift >= 0; shift -= 8)
        output.push_back(static_cast<std::uint8_t>(value >> shift));
}

std::uint64_t now_system_us() {
    const auto now = std::chrono::duration_cast<std::chrono::microseconds>(
        std::chrono::system_clock::now().time_since_epoch()).count();
    return static_cast<std::uint64_t>(now);
}

}  // namespace

RisUdpClient::RisUdpClient(std::string host, std::uint16_t port,
                           std::uint16_t rows, std::uint16_t columns,
                           std::uint8_t phase_bits)
    : host_(std::move(host)), port_(port), rows_(rows), columns_(columns),
      phase_bits_(phase_bits) {
    if (static_cast<std::size_t>(rows_)*columns_ != kRisElements)
        throw std::invalid_argument("RIS dimensions must equal 400 elements");
    socket_ = ::socket(AF_INET, SOCK_DGRAM, 0);
    if (socket_ < 0) throw std::runtime_error("cannot create RIS UDP socket");
}

RisUdpClient::~RisUdpClient() {
    if (socket_ >= 0) ::close(socket_);
}

std::vector<std::uint8_t> RisUdpClient::encode(
    std::uint32_t sequence, const ControlDecision& decision) const {
    return encode(sequence,decision,0,0);
}

std::vector<std::uint8_t> RisUdpClient::encode(
    std::uint32_t sequence,
    const ControlDecision& decision,
    std::uint32_t origin_kpm_sequence,
    std::uint64_t origin_kpm_timestamp_us) const {

    // RISC version 2 layout:
    //   0..3   magic "RISC"
    //   4      version = 2
    //   5      RIS phase bits
    //   6..7   rows
    //   8..9   columns
    //   10..11 zero-based beam ID
    //   12..15 control-command sequence
    //   16..23 command-send timestamp [us since Unix epoch]
    //   24..27 origin KPM sequence
    //   28..35 origin KPM timestamp [us since Unix epoch]
    //   36..   400 RIS phase indices
    //   tail   uint32 additive checksum
    std::vector<std::uint8_t> packet{'R','I','S','C',2,phase_bits_};
    append_u16(packet,rows_);
    append_u16(packet,columns_);
    append_u16(packet,decision.beam_id);
    append_u32(packet,sequence);
    append_u64(packet,now_system_us());
    append_u32(packet,origin_kpm_sequence);
    append_u64(packet,origin_kpm_timestamp_us);
    packet.insert(packet.end(),decision.phase_index.begin(),decision.phase_index.end());

    std::uint32_t checksum{};
    for (const auto byte : packet) checksum += byte;
    append_u32(packet,checksum);
    return packet;
}

bool RisUdpClient::send(std::uint32_t sequence,
                        const ControlDecision& decision) {
    return send(sequence,decision,0,0);
}

bool RisUdpClient::send(std::uint32_t sequence,
                        const ControlDecision& decision,
                        std::uint32_t origin_kpm_sequence,
                        std::uint64_t origin_kpm_timestamp_us) {
    const auto packet = encode(sequence,decision,origin_kpm_sequence,
                               origin_kpm_timestamp_us);
    sockaddr_in address{};
    address.sin_family = AF_INET;
    address.sin_port = htons(port_);
    if (::inet_pton(AF_INET,host_.c_str(),&address.sin_addr) != 1) return false;
    const auto sent = ::sendto(socket_,packet.data(),packet.size(),0,
        reinterpret_cast<sockaddr*>(&address),sizeof(address));
    return sent == static_cast<ssize_t>(packet.size());
}

}  // namespace oranris
