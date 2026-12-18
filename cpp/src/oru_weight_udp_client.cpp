#include "oru_weight_udp_client.hpp"

#include <arpa/inet.h>
#include <chrono>
#include <netinet/in.h>
#include <stdexcept>
#include <sys/socket.h>
#include <unistd.h>

namespace oranris {
namespace {

void append_u16(std::vector<std::uint8_t>& out,std::uint16_t v) {
    out.push_back(static_cast<std::uint8_t>(v>>8));
    out.push_back(static_cast<std::uint8_t>(v));
}

void append_u32(std::vector<std::uint8_t>& out,std::uint32_t v) {
    for(int s=24;s>=0;s-=8) out.push_back(static_cast<std::uint8_t>(v>>s));
}

void append_u64(std::vector<std::uint8_t>& out,std::uint64_t v) {
    for(int s=56;s>=0;s-=8) out.push_back(static_cast<std::uint8_t>(v>>s));
}

std::uint64_t now_system_us() {
    const auto now = std::chrono::duration_cast<std::chrono::microseconds>(
        std::chrono::system_clock::now().time_since_epoch()).count();
    return static_cast<std::uint64_t>(now);
}

} // namespace

OruWeightUdpClient::OruWeightUdpClient(std::string host,std::uint16_t port,
                                       std::uint8_t phase_bits)
    : host_(std::move(host)),port_(port),phase_bits_(phase_bits) {
    socket_=::socket(AF_INET,SOCK_DGRAM,0);
    if(socket_<0) throw std::runtime_error("cannot create O-RU weight UDP socket");
}

OruWeightUdpClient::~OruWeightUdpClient(){
    if(socket_>=0) ::close(socket_);
}

std::vector<std::uint8_t> OruWeightUdpClient::encode(
    std::uint32_t sequence,
    const std::array<std::uint8_t,kOruElements>& phases) const {
    return encode(sequence,phases,0,0);
}

std::vector<std::uint8_t> OruWeightUdpClient::encode(
    std::uint32_t sequence,
    const std::array<std::uint8_t,kOruElements>& phases,
    std::uint32_t origin_kpm_sequence,
    std::uint64_t origin_kpm_timestamp_us) const {

    // OWGT version 2 layout:
    //   0..3   magic "OWGT"
    //   4      version = 2
    //   5      O-RU phase bits
    //   6..7   element count
    //   8..11  control-command sequence
    //   12..19 command-send timestamp [us since Unix epoch]
    //   20..23 origin KPM sequence
    //   24..31 origin KPM timestamp [us since Unix epoch]
    //   32..   64 O-RU phase indices
    //   tail   uint32 additive checksum
    std::vector<std::uint8_t> p{'O','W','G','T',2,phase_bits_};
    append_u16(p,static_cast<std::uint16_t>(kOruElements));
    append_u32(p,sequence);
    append_u64(p,now_system_us());
    append_u32(p,origin_kpm_sequence);
    append_u64(p,origin_kpm_timestamp_us);

    const auto states=static_cast<unsigned>(1u<<phase_bits_);
    for(auto v:phases) {
        if(v>=states) throw std::invalid_argument("O-RU phase index exceeds resolution");
        p.push_back(v);
    }

    std::uint32_t checksum{};
    for(auto b:p) checksum+=b;
    append_u32(p,checksum);
    return p;
}

bool OruWeightUdpClient::send(
    std::uint32_t sequence,
    const std::array<std::uint8_t,kOruElements>& phases) {
    return send(sequence,phases,0,0);
}

bool OruWeightUdpClient::send(
    std::uint32_t sequence,
    const std::array<std::uint8_t,kOruElements>& phases,
    std::uint32_t origin_kpm_sequence,
    std::uint64_t origin_kpm_timestamp_us) {

    const auto p=encode(sequence,phases,origin_kpm_sequence,
                        origin_kpm_timestamp_us);

    sockaddr_in a{};
    a.sin_family=AF_INET;
    a.sin_port=htons(port_);
    if(::inet_pton(AF_INET,host_.c_str(),&a.sin_addr)!=1) return false;

    return ::sendto(socket_,p.data(),p.size(),0,
        reinterpret_cast<sockaddr*>(&a),sizeof(a))==static_cast<ssize_t>(p.size());
}

}  // namespace oranris
