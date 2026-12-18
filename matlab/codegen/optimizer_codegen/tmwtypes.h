#ifndef ORAN_RIS_PORTABLE_TMWTYPES_H
#define ORAN_RIS_PORTABLE_TMWTYPES_H

// Minimal standalone type shim required by this generated optimizer. It
// avoids a runtime dependency on MATLAB headers when building the research
// static library on the xApp host.
#include <cstdint>

using real_T = double;
using real32_T = float;
using boolean_T = bool;
using int64_T = std::int64_t;
using uint64_T = std::uint64_t;
struct creal_T { double re; double im; };

#ifndef MAX_uint8_T
#define MAX_uint8_T (static_cast<unsigned char>(255U))
#endif

#endif
