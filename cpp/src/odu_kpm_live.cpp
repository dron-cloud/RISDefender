#include "kpm_protocol.hpp"

#include <arpa/inet.h>
#include <netinet/in.h>
#include <sys/socket.h>
#include <unistd.h>

#include <cerrno>
#include <cstring>
#include <iomanip>
#include <iostream>

namespace
{

constexpr int INPUT_PORT = 39000;
constexpr int OCU_PORT   = 39005;

const char* OCU_HOST = "127.0.0.1";

}

int main()
{
    const int rxSocket =
        ::socket(
            AF_INET,
            SOCK_DGRAM,
            0);

    if (rxSocket < 0)
    {
        std::cerr
            << "socket() failed: "
            << std::strerror(errno)
            << "\n";

        return 1;
    }

    int reuse = 1;

    setsockopt(
        rxSocket,
        SOL_SOCKET,
        SO_REUSEADDR,
        &reuse,
        sizeof(reuse));

    sockaddr_in rxAddress{};

    rxAddress.sin_family =
        AF_INET;

    rxAddress.sin_addr.s_addr =
        htonl(INADDR_ANY);

    rxAddress.sin_port =
        htons(INPUT_PORT);

    if (::bind(
            rxSocket,
            reinterpret_cast<sockaddr*>(
                &rxAddress),
            sizeof(rxAddress)) < 0)
    {
        std::cerr
            << "bind(" << INPUT_PORT
            << ") failed: "
            << std::strerror(errno)
            << "\n";

        ::close(rxSocket);

        return 1;
    }

    const int txSocket =
        ::socket(
            AF_INET,
            SOCK_DGRAM,
            0);

    if (txSocket < 0)
    {
        std::cerr
            << "TX socket() failed\n";

        ::close(rxSocket);

        return 1;
    }

    sockaddr_in ocuAddress{};

    ocuAddress.sin_family =
        AF_INET;

    ocuAddress.sin_port =
        htons(OCU_PORT);

    inet_pton(
        AF_INET,
        OCU_HOST,
        &ocuAddress.sin_addr);

    std::cout
        << "====================================================\n"
        << " MOCK O-DU LIVE KPM FORWARDER\n"
        << "====================================================\n"
        << "O-RU KPM input : UDP " << INPUT_PORT << "\n"
        << "O-CU output    : UDP " << OCU_PORT << "\n"
        << "====================================================\n";

    std::array<uint8_t,2048> buffer{};

    while (true)
    {
        sockaddr_in sourceAddress{};

        socklen_t sourceLength =
            sizeof(sourceAddress);

        const ssize_t received =
            ::recvfrom(
                rxSocket,
                buffer.data(),
                buffer.size(),
                0,
                reinterpret_cast<sockaddr*>(
                    &sourceAddress),
                &sourceLength);

        if (received < 0)
        {
            if (errno == EINTR)
                continue;

            std::cerr
                << "recvfrom failed: "
                << std::strerror(errno)
                << "\n";

            continue;
        }

        kpm::Report report;

        std::string error;

        if (!kpm::decode(
                buffer.data(),
                static_cast<std::size_t>(
                    received),
                report,
                &error))
        {
            std::cerr
                << "[O-DU] Drop packet: "
                << error
                << "\n";

            continue;
        }

        std::cout
            << std::fixed
            << std::setprecision(2)
            << "[O-DU] RX KPM"
            << " seq=" << report.sequence
            << " UE=" << report.ue_id
            << " SINR=" << report.sinr_db
            << " dB"
            << " TP=" << report.throughput_mbps
            << " Mbps"
            << "\n";

        const ssize_t sent =
            ::sendto(
                txSocket,
                buffer.data(),
                received,
                0,
                reinterpret_cast<sockaddr*>(
                    &ocuAddress),
                sizeof(ocuAddress));

        if (sent != received)
        {
            std::cerr
                << "[O-DU] Forwarding failure\n";

            continue;
        }

        std::cout
            << "[O-DU] F1-like forward"
            << " seq=" << report.sequence
            << " UE=" << report.ue_id
            << " -> O-CU:"
            << OCU_PORT
            << "\n";
    }

    ::close(txSocket);
    ::close(rxSocket);

    return 0;
}
