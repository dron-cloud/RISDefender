#include "e2_adapter.hpp"

#include <stdexcept>

namespace oranris {

std::unique_ptr<E2Adapter> make_vendor_e2_adapter() {
    throw std::runtime_error(
        "Vendor E2 adapter is not configured. Bind this factory to the "
        "selected near-RT RIC SDK and its E2SM-KPM/E2SM-RC generated types.");
}

}  // namespace oranris

