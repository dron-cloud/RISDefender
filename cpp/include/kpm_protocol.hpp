#pragma once

#include <arpa/inet.h>

#include <array>
#include <cstdint>
#include <cstring>
#include <stdexcept>
#include <string>
#include <vector>

namespace kpm
{

constexpr std::size_t PACKET_SIZE = 45;
constexpr uint8_t VERSION = 1;

struct Report
{
    uint32_t sequence = 0;
    uint32_t ue_id = 0;

    float rsrp_dbm = 0.0f;
    float sinr_db = 0.0f;
    float cqi = 0.0f;
    float bler = 0.0f;
    float throughput_mbps = 0.0f;
    float latency_ms = 0.0f;

    uint64_t timestamp_us = 0;
};

inline uint64_t hostToNetwork64(uint64_t value)
{
#if __BYTE_ORDER__ == __ORDER_LITTLE_ENDIAN__
    return
        (static_cast<uint64_t>(htonl(
             static_cast<uint32_t>(value & 0xFFFFFFFFULL)))
         << 32) |
        htonl(
            static_cast<uint32_t>(value >> 32));
#else
    return value;
#endif
}

inline uint64_t networkToHost64(uint64_t value)
{
#if __BYTE_ORDER__ == __ORDER_LITTLE_ENDIAN__
    return
        (static_cast<uint64_t>(ntohl(
             static_cast<uint32_t>(value & 0xFFFFFFFFULL)))
         << 32) |
        ntohl(
            static_cast<uint32_t>(value >> 32));
#else
    return value;
#endif
}

inline void writeUint32(
    uint8_t* dst,
    uint32_t value)
{
    const uint32_t net =
        htonl(value);

    std::memcpy(
        dst,
        &net,
        sizeof(net));
}

inline uint32_t readUint32(
    const uint8_t* src)
{
    uint32_t net = 0;

    std::memcpy(
        &net,
        src,
        sizeof(net));

    return ntohl(net);
}

inline void writeUint64(
    uint8_t* dst,
    uint64_t value)
{
    const uint64_t net =
        hostToNetwork64(value);

    std::memcpy(
        dst,
        &net,
        sizeof(net));
}

inline uint64_t readUint64(
    const uint8_t* src)
{
    uint64_t net = 0;

    std::memcpy(
        &net,
        src,
        sizeof(net));

    return networkToHost64(net);
}

inline void writeFloat32(
    uint8_t* dst,
    float value)
{
    static_assert(
        sizeof(float) == sizeof(uint32_t),
        "float must be 32 bits");

    uint32_t bits = 0;

    std::memcpy(
        &bits,
        &value,
        sizeof(bits));

    bits = htonl(bits);

    std::memcpy(
        dst,
        &bits,
        sizeof(bits));
}

inline float readFloat32(
    const uint8_t* src)
{
    uint32_t bits = 0;

    std::memcpy(
        &bits,
        src,
        sizeof(bits));

    bits = ntohl(bits);

    float value = 0.0f;

    std::memcpy(
        &value,
        &bits,
        sizeof(value));

    return value;
}

inline std::array<uint8_t,PACKET_SIZE>
encode(const Report& report)
{
    std::array<uint8_t,PACKET_SIZE> packet{};

    packet[0] = 'K';
    packet[1] = 'P';
    packet[2] = 'M';
    packet[3] = '1';

    packet[4] = VERSION;

    writeUint32(
        packet.data()+5,
        report.sequence);

    writeUint32(
        packet.data()+9,
        report.ue_id);

    writeFloat32(
        packet.data()+13,
        report.rsrp_dbm);

    writeFloat32(
        packet.data()+17,
        report.sinr_db);

    writeFloat32(
        packet.data()+21,
        report.cqi);

    writeFloat32(
        packet.data()+25,
        report.bler);

    writeFloat32(
        packet.data()+29,
        report.throughput_mbps);

    writeFloat32(
        packet.data()+33,
        report.latency_ms);

    writeUint64(
        packet.data()+37,
        report.timestamp_us);

    return packet;
}

inline bool decode(
    const uint8_t* data,
    std::size_t length,
    Report& report,
    std::string* error = nullptr)
{
    if (length != PACKET_SIZE)
    {
        if (error)
        {
            *error =
                "Expected 45-byte KPM1 packet, received " +
                std::to_string(length);
        }

        return false;
    }

    if (data[0] != 'K' ||
        data[1] != 'P' ||
        data[2] != 'M' ||
        data[3] != '1')
    {
        if (error)
            *error = "Invalid KPM1 magic";

        return false;
    }

    if (data[4] != VERSION)
    {
        if (error)
        {
            *error =
                "Unsupported KPM version " +
                std::to_string(data[4]);
        }

        return false;
    }

    report.sequence =
        readUint32(data+5);

    report.ue_id =
        readUint32(data+9);

    report.rsrp_dbm =
        readFloat32(data+13);

    report.sinr_db =
        readFloat32(data+17);

    report.cqi =
        readFloat32(data+21);

    report.bler =
        readFloat32(data+25);

    report.throughput_mbps =
        readFloat32(data+29);

    report.latency_ms =
        readFloat32(data+33);

    report.timestamp_us =
        readUint64(data+37);

    return true;
}

} // namespace kpm
