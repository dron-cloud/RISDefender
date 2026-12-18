#include <arpa/inet.h>
#include <algorithm>
#include <array>
#include <atomic>
#include <csignal>
#include <cstdint>
#include <cstring>
#include <iostream>
#include <stdexcept>
#include <sys/select.h>
#include <sys/socket.h>
#include <unistd.h>

namespace {
std::atomic<bool> running{true};
void stop(int) { running = false; }

int bind_udp(std::uint16_t port) {
    const int socket = ::socket(AF_INET,SOCK_DGRAM,0);
    if (socket < 0) throw std::runtime_error("cannot create O-DU UDP socket");
    sockaddr_in address{};
    address.sin_family = AF_INET;
    address.sin_addr.s_addr = htonl(INADDR_ANY);
    address.sin_port = htons(port);
    if (::bind(socket,reinterpret_cast<sockaddr*>(&address),sizeof(address)) < 0) {
        ::close(socket);
        throw std::runtime_error("cannot bind O-DU UDP port");
    }
    return socket;
}

bool forward_packet(int socket, const std::uint8_t* data, std::size_t size,
                    std::uint16_t port) {
    sockaddr_in address{};
    address.sin_family = AF_INET;
    address.sin_port = htons(port);
    ::inet_pton(AF_INET,"127.0.0.1",&address.sin_addr);
    return ::sendto(socket,data,size,0,reinterpret_cast<sockaddr*>(&address),
                    sizeof(address)) == static_cast<ssize_t>(size);
}

std::uint32_t read_u32(const std::uint8_t* data) {
    std::uint32_t value{};
    std::memcpy(&value,data,sizeof(value));
    return ntohl(value);
}

std::uint16_t read_u16(const std::uint8_t* data) {
    std::uint16_t value{};
    std::memcpy(&value,data,sizeof(value));
    return ntohs(value);
}
}

int main() {
    constexpr std::uint16_t oru_kpm_port = 39000;
    constexpr std::uint16_t ric_control_port = 39004;
    constexpr std::uint16_t ocu_f1_port = 39005;
    int kpm_socket{-1};
    int control_socket{-1};
    int forward_socket{-1};
    try {
        std::signal(SIGINT,stop);
        kpm_socket = bind_udp(oru_kpm_port);
        control_socket = bind_udp(ric_control_port);
        forward_socket = ::socket(AF_INET,SOCK_DGRAM,0);
        if (forward_socket < 0) throw std::runtime_error("cannot create F1 socket");
        std::cout << "O-DU mock started: O-RU KPM=" << oru_kpm_port
                  << " E2 control=" << ric_control_port
                  << " F1->O-CU=" << ocu_f1_port << '\n';

        while (running) {
            fd_set descriptors;
            FD_ZERO(&descriptors);
            FD_SET(kpm_socket,&descriptors);
            FD_SET(control_socket,&descriptors);
            timeval timeout{0,500000};
            const int maximum = std::max(kpm_socket,control_socket);
            const int ready = ::select(maximum+1,&descriptors,nullptr,nullptr,&timeout);
            if (ready <= 0) continue;

            if (FD_ISSET(kpm_socket,&descriptors)) {
                std::array<std::uint8_t,45> packet{};
                const auto count = ::recv(kpm_socket,packet.data(),packet.size(),0);
                if (count != static_cast<ssize_t>(packet.size()) ||
                    std::memcmp(packet.data(),"KPM1",4) != 0) {
                    std::cerr << "O-DU rejected invalid O-RU KPM packet\n";
                } else {
                    const auto sequence = read_u32(packet.data()+4);
                    const auto ue = read_u32(packet.data()+16);
                    if (!forward_packet(forward_socket,packet.data(),packet.size(),
                                        ocu_f1_port)) {
                        std::cerr << "O-DU failed to forward KPM over mock F1\n";
                    } else {
                        std::cout << "O-DU F1 report: seq=" << sequence
                                  << " UE=" << ue << " -> O-CU\n";
                    }
                }
            }

            if (FD_ISSET(control_socket,&descriptors)) {
                std::array<std::uint8_t,24> packet{};
                const auto count = ::recv(control_socket,packet.data(),packet.size(),0);
                if (count != static_cast<ssize_t>(packet.size()) ||
                    std::memcmp(packet.data(),"BCTL",4) != 0 || packet[4] != 1) {
                    std::cerr << "O-DU rejected invalid beam-control packet\n";
                } else {
                    const auto beam = read_u16(packet.data()+6);
                    const auto ue = read_u32(packet.data()+8);
                    const auto sequence = read_u32(packet.data()+12);
                    std::cout << "O-DU applied E2 beam control: seq=" << sequence
                              << " UE=" << ue << " beam=" << beam << '\n';
                }
            }
        }
    } catch (const std::exception& exception) {
        std::cerr << "O-DU fatal: " << exception.what() << '\n';
        if (kpm_socket >= 0) ::close(kpm_socket);
        if (control_socket >= 0) ::close(control_socket);
        if (forward_socket >= 0) ::close(forward_socket);
        return 1;
    }
    if (kpm_socket >= 0) ::close(kpm_socket);
    if (control_socket >= 0) ::close(control_socket);
    if (forward_socket >= 0) ::close(forward_socket);
    return 0;
}
