# Prototype Wire Protocol

This protocol is for laboratory integration. It is not E2AP, E2SM-KPM,
E2SM-RC, Open Fronthaul, F1AP, or Y1. Multi-byte integers use network byte
order. Control packets use an additive uint32 checksum over all bytes before
the checksum field.

## O-RU weight command (`OWGT`), version 2

| Field | Bytes | Meaning |
|---|---:|---|
| Magic | 4 | ASCII `OWGT` |
| Version | 1 | `2` |
| Phase bits | 1 | O-RU phase resolution, default `5` |
| Element count | 2 | Network-order uint16, default `64` |
| Command sequence | 4 | Network-order uint32 |
| Command timestamp | 8 | Unix epoch microseconds, uint64 |
| Origin KPM sequence | 4 | KPM that triggered this command |
| Origin KPM timestamp | 8 | Unix epoch microseconds, uint64 |
| Phase indices | N | Each value in `[0,2^bits-1]` |
| Checksum | 4 | Network-order additive uint32 checksum |

For the default 8x8 O-RU (`N=64`), the packet is 100 bytes.
The xApp sends OWGT to UDP port **39006**, where the MATLAB plant listens.

## RIS command (`RISC`), version 2

| Field | Bytes | Meaning |
|---|---:|---|
| Magic | 4 | ASCII `RISC` |
| Version | 1 | `2` |
| Phase bits | 1 | Authorized-RIS phase resolution, default `2` |
| Rows | 2 | Network-order uint16, default `20` |
| Columns | 2 | Network-order uint16, default `20` |
| Beam ID | 2 | Zero-based source O-RU beam ID |
| Command sequence | 4 | Network-order uint32 |
| Command timestamp | 8 | Unix epoch microseconds, uint64 |
| Origin KPM sequence | 4 | KPM that triggered this command |
| Origin KPM timestamp | 8 | Unix epoch microseconds, uint64 |
| Phase indices | rows*columns | Each value in `[0,2^bits-1]` |
| Checksum | 4 | Network-order additive uint32 checksum |

For the default 20x20 authorized RIS, the packet is 440 bytes.
The xApp sends RISC to UDP port **39002**, where the MATLAB plant listens.

## Serving-state synchronization (`SERV`), version 1

The MATLAB plant sends its nominal S1 command to the xApp before the first KPM.

| Field | Bytes | Meaning |
|---|---:|---|
| Magic | 4 | ASCII `SERV` |
| Version | 1 | `1` |
| O-RU phase bits | 1 | Default `5` |
| RIS phase bits | 1 | Default `2` |
| Reserved | 1 | `0` |
| Beam ID | 2 | Zero-based nominal serving beam |
| O-RU element count | 2 | Default `64` |
| RIS element count | 2 | Default `400` |
| Sequence | 4 | Network-order uint32 |
| O-RU phase indices | 64 | Nominal O-RU command |
| RIS phase indices | 400 | Nominal authorized-RIS command |
| Checksum | 4 | Network-order additive uint32 checksum |

Default packet length is 486 bytes. The xApp listens on UDP port **39008**.

## Mock KPM (`KPM1`)

The runnable mock E2 adapter uses a fixed binary message:

| Field | Type |
|---|---|
| Magic | 4-byte ASCII `KPM1` |
| Sequence | uint32 network order |
| Timestamp microseconds | uint64 network order |
| UE ID | uint32 network order |
| RSRP | float32 network order |
| SINR | float32 network order |
| CQI | float32 network order |
| BLER | float32 network order |
| Throughput Mbps | float32 network order |
| Latency ms | float32 network order |
| CSI-valid flag | uint8 |

The MATLAB plant sends KPM1 to the mock O-DU on UDP **39000**. The O-DU
forwards it to the mock O-CU on UDP **39005**, and the O-CU forwards it to the
near-RT RIC xApp on UDP **39001**.

## Paired measured CSI (`CSI2`)

`CSI2` is a laboratory datagram paired with `KPM1` by sequence, UE ID,
configuration ID, and timestamp. The deterministic `--per-ris` controller does
not require the full instantaneous CSI vector for candidate construction; it
uses geometry for candidate generation and KPM link measurements for probing
and validation. The xApp's mock adapter can receive CSI2 on UDP **39003**.

## Mock beam control (`BCTL`)

The mock O-DU control port is UDP **39004**. This is separate from OWGT, which
applies quantized O-RU element weights directly in the MATLAB plant.
