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

constexpr int INPUT_PORT = 39005;
constexpr int RIC_PORT   = 39001;

const char* RIC_HOST = "127.0.0.1";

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
            << "socket() failed\n";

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

        return 1;
    }

    sockaddr_in ricAddress{};

    ricAddress.sin_family =
        AF_INET;

    ricAddress.sin_port =
        htons(RIC_PORT);

    inet_pton(
        AF_INET,
        RIC_HOST,
        &ricAddress.sin_addr);

    std::cout
        << "====================================================\n"
        << " MOCK O-CU LIVE KPM FORWARDER\n"
        << "====================================================\n"
        << "F1-like input : UDP " << INPUT_PORT << "\n"
        << "E2-like output: UDP " << RIC_PORT << "\n"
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
                << "recvfrom failed\n";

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
                << "[O-CU] Drop packet: "
                << error
                << "\n";

            continue;
        }

        std::cout
            << std::fixed
            << std::setprecision(2)
            << "[O-CU] RX F1-like"
            << " seq=" << report.sequence
            << " UE=" << report.ue_id
            << " RSRP=" << report.rsrp_dbm
            << " dBm"
            << " SINR=" << report.sinr_db
            << " dB"
            << "\n";

        const ssize_t sent =
            ::sendto(
                txSocket,
                buffer.data(),
                received,
                0,
                reinterpret_cast<sockaddr*>(
                    &ricAddress),
                sizeof(ricAddress));

        if (sent != received)
        {
            std::cerr
                << "[O-CU] E2 forwarding failure\n";

            continue;
        }

        std::cout
            << "[O-CU] E2-like report"
            << " seq=" << report.sequence
            << " UE=" << report.ue_id
            << " -> near-RT RIC:"
            << RIC_PORT
            << "\n";
    }

    return 0;
}
