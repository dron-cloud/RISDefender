#include <arpa/inet.h>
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

std::uint32_t read_u32(const std::uint8_t* data) {
    std::uint32_t value{};
    std::memcpy(&value,data,sizeof(value));
    return ntohl(value);
}
}

int main() {
    constexpr std::uint16_t f1_port = 39005;
    constexpr std::uint16_t ric_e2_port = 39001;
    int receive_socket{-1};
    int forward_socket{-1};
    try {
        std::signal(SIGINT,stop);
        receive_socket = ::socket(AF_INET,SOCK_DGRAM,0);
        forward_socket = ::socket(AF_INET,SOCK_DGRAM,0);
        if (receive_socket < 0 || forward_socket < 0) {
            throw std::runtime_error("cannot create O-CU UDP socket");
        }
        sockaddr_in local{};
        local.sin_family = AF_INET;
        local.sin_addr.s_addr = htonl(INADDR_ANY);
        local.sin_port = htons(f1_port);
        if (::bind(receive_socket,reinterpret_cast<sockaddr*>(&local),sizeof(local)) < 0) {
            throw std::runtime_error("cannot bind O-CU mock F1 port");
        }
        sockaddr_in ric{};
        ric.sin_family = AF_INET;
        ric.sin_port = htons(ric_e2_port);
        ::inet_pton(AF_INET,"127.0.0.1",&ric.sin_addr);
        std::cout << "O-CU mock started: F1 input=" << f1_port
                  << " E2 KPM->near-RT RIC=" << ric_e2_port << '\n';

        while (running) {
            fd_set descriptors;
            FD_ZERO(&descriptors);
            FD_SET(receive_socket,&descriptors);
            timeval timeout{0,500000};
            const int ready = ::select(receive_socket+1,&descriptors,nullptr,nullptr,&timeout);
            if (ready <= 0) continue;
            std::array<std::uint8_t,45> packet{};
            const auto count = ::recv(receive_socket,packet.data(),packet.size(),0);
            if (count != static_cast<ssize_t>(packet.size()) ||
                std::memcmp(packet.data(),"KPM1",4) != 0) {
                std::cerr << "O-CU rejected invalid mock F1 KPM packet\n";
                continue;
            }
            const auto sent = ::sendto(forward_socket,packet.data(),packet.size(),0,
                reinterpret_cast<sockaddr*>(&ric),sizeof(ric));
            if (sent != static_cast<ssize_t>(packet.size())) {
                std::cerr << "O-CU failed to forward KPM over mock E2\n";
            } else {
                std::cout << "O-CU E2 report: seq=" << read_u32(packet.data()+4)
                          << " UE=" << read_u32(packet.data()+16)
                          << " -> near-RT RIC\n";
            }
        }
    } catch (const std::exception& exception) {
        std::cerr << "O-CU fatal: " << exception.what() << '\n';
        if (receive_socket >= 0) ::close(receive_socket);
        if (forward_socket >= 0) ::close(forward_socket);
        return 1;
    }
    if (receive_socket >= 0) ::close(receive_socket);
    if (forward_socket >= 0) ::close(forward_socket);
    return 0;
}
