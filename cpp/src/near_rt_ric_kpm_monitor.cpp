#include "kpm_protocol.hpp"

#include <arpa/inet.h>
#include <netinet/in.h>
#include <sys/socket.h>
#include <unistd.h>

#include <algorithm>
#include <array>
#include <cerrno>
#include <chrono>
#include <cmath>
#include <cstring>
#include <deque>
#include <iomanip>
#include <iostream>
#include <sstream>
#include <string>

namespace
{

constexpr int RIC_PORT = 39001;
constexpr std::size_t HISTORY_SIZE = 50;

std::string bar(
    double value,
    double minimum,
    double maximum,
    int width = 32)
{
    if (maximum <= minimum)
        return "";

    value =
        std::clamp(
            value,
            minimum,
            maximum);

    const double normalized =
        (value-minimum) /
        (maximum-minimum);

    const int active =
        static_cast<int>(
            std::round(
                normalized*width));

    std::string result;

    result.reserve(width+2);

    result.push_back('[');

    for (int i=0; i<width; ++i)
    {
        result +=
            (i < active)
            ? '#'
            : '.';
    }

    result.push_back(']');

    return result;
}

std::string sparkline(
    const std::deque<double>& data,
    double minimum,
    double maximum)
{
    static constexpr char chars[] =
        " .:-=+*#%@";

    std::string result;

    for (const auto value : data)
    {
        double x =
            (value-minimum) /
            (maximum-minimum);

        x =
            std::clamp(
                x,
                0.0,
                1.0);

        const int index =
            static_cast<int>(
                std::round(
                    x*9.0));

        result += chars[index];
    }

    return result;
}

void clearScreen()
{
    std::cout
        << "\033[2J"
        << "\033[H";
}

}

int main()
{
    const int socketFd =
        ::socket(
            AF_INET,
            SOCK_DGRAM,
            0);

    if (socketFd < 0)
    {
        std::cerr
            << "socket() failed: "
            << std::strerror(errno)
            << "\n";

        return 1;
    }

    int reuse = 1;

    setsockopt(
        socketFd,
        SOL_SOCKET,
        SO_REUSEADDR,
        &reuse,
        sizeof(reuse));

    sockaddr_in address{};

    address.sin_family =
        AF_INET;

    address.sin_addr.s_addr =
        htonl(INADDR_ANY);

    address.sin_port =
        htons(RIC_PORT);

    if (::bind(
            socketFd,
            reinterpret_cast<sockaddr*>(
                &address),
            sizeof(address)) < 0)
    {
        std::cerr
            << "bind(" << RIC_PORT
            << ") failed: "
            << std::strerror(errno)
            << "\n";

        ::close(socketFd);

        return 1;
    }

    const auto startTime =
        std::chrono::steady_clock::now();

    auto previousArrival =
        startTime;

    uint64_t receivedReports = 0;

    double reportRateHz = 0.0;

    std::deque<double> sinrHistory;
    std::deque<double> throughputHistory;
    std::deque<double> rsrpHistory;

    std::array<uint8_t,2048> buffer{};

    std::cout
        << "near-RT RIC KPM monitor listening on UDP "
        << RIC_PORT
        << "\n";

    while (true)
    {
        sockaddr_in source{};

        socklen_t sourceLength =
            sizeof(source);

        const ssize_t received =
            ::recvfrom(
                socketFd,
                buffer.data(),
                buffer.size(),
                0,
                reinterpret_cast<sockaddr*>(
                    &source),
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
                << "[RIC] Invalid packet: "
                << error
                << "\n";

            continue;
        }

        const auto now =
            std::chrono::steady_clock::now();

        double intervalMs = 0.0;

        if (receivedReports > 0)
        {
            intervalMs =
                std::chrono::duration<
                    double,
                    std::milli>(
                        now-previousArrival)
                    .count();

            if (intervalMs > 0.0)
            {
                const double instantaneousRate =
                    1000.0/intervalMs;

                if (reportRateHz <= 0.0)
                {
                    reportRateHz =
                        instantaneousRate;
                }
                else
                {
                    reportRateHz =
                        0.90*reportRateHz +
                        0.10*instantaneousRate;
                }
            }
        }

        previousArrival = now;

        ++receivedReports;

        sinrHistory.push_back(
            report.sinr_db);

        throughputHistory.push_back(
            report.throughput_mbps);

        rsrpHistory.push_back(
            report.rsrp_dbm);

        while (
            sinrHistory.size() >
            HISTORY_SIZE)
        {
            sinrHistory.pop_front();
        }

        while (
            throughputHistory.size() >
            HISTORY_SIZE)
        {
            throughputHistory.pop_front();
        }

        while (
            rsrpHistory.size() >
            HISTORY_SIZE)
        {
            rsrpHistory.pop_front();
        }

        const double runtime =
            std::chrono::duration<double>(
                now-startTime)
                .count();

        clearScreen();

        std::cout
            << "====================================================================\n"
            << "                MOCK NEAR-RT RIC LIVE KPM MONITOR\n"
            << "====================================================================\n\n";

        std::cout
            << " Measurement path\n\n"
            << " MATLAB PHY/O-RU"
            << " --UDP 39000--> O-DU"
            << " --UDP 39005--> O-CU"
            << " --UDP 39001--> near-RT RIC\n\n";

        std::cout
            << "--------------------------------------------------------------------\n";

        std::cout
            << "KPM1 packet           : "
            << received
            << " bytes\n";

        std::cout
            << "Sequence              : "
            << report.sequence
            << "\n";

        std::cout
            << "UE ID                 : "
            << report.ue_id
            << "\n";

        std::cout
            << "Reports received      : "
            << receivedReports
            << "\n";

        std::cout
            << std::fixed
            << std::setprecision(2)
            << "Runtime               : "
            << runtime
            << " s\n";

        std::cout
            << "Inter-arrival         : "
            << intervalMs
            << " ms\n";

        std::cout
            << "Estimated report rate : "
            << reportRateHz
            << " Hz\n";

        std::cout
            << "--------------------------------------------------------------------\n\n";

        std::cout
            << std::fixed
            << std::setprecision(2);

        std::cout
            << " RSRP       "
            << std::setw(8)
            << report.rsrp_dbm
            << " dBm   "
            << bar(
                report.rsrp_dbm,
                -120.0,
                -50.0)
            << "\n";

        std::cout
            << " SINR       "
            << std::setw(8)
            << report.sinr_db
            << " dB    "
            << bar(
                report.sinr_db,
                -10.0,
                30.0)
            << "\n";

        std::cout
            << " CQI        "
            << std::setw(8)
            << report.cqi
            << "       "
            << bar(
                report.cqi,
                0.0,
                15.0)
            << "\n";

        std::cout
            << " BLER       "
            << std::setw(8)
            << report.bler*100.0
            << " %     "
            << bar(
                report.bler,
                0.0,
                1.0)
            << "\n";

        std::cout
            << " Throughput "
            << std::setw(8)
            << report.throughput_mbps
            << " Mbps  "
            << bar(
                report.throughput_mbps,
                0.0,
                100.0)
            << "\n";

        std::cout
            << " KPM latency"
            << std::setw(8)
            << report.latency_ms
            << " ms    "
            << bar(
                report.latency_ms,
                0.0,
                20.0)
            << "\n";

        std::cout
            << "\n--------------------------------------------------------------------\n";

        std::cout
            << "SINR history       : "
            << sparkline(
                sinrHistory,
                -10.0,
                30.0)
            << "\n";

        std::cout
            << "Throughput history : "
            << sparkline(
                throughputHistory,
                0.0,
                100.0)
            << "\n";

        std::cout
            << "RSRP history       : "
            << sparkline(
                rsrpHistory,
                -120.0,
                -50.0)
            << "\n";

        std::cout
            << "--------------------------------------------------------------------\n"
            << "Listening for O-CU E2-like KPM reports on UDP "
            << RIC_PORT
            << "\n"
            << "====================================================================\n";

        std::cout.flush();
    }

    return 0;
}
