cmake_minimum_required(VERSION 3.16)
project(oran_ris_xapp LANGUAGES CXX)

set(CMAKE_CXX_STANDARD 17)
set(CMAKE_CXX_STANDARD_REQUIRED ON)
set(CMAKE_CXX_EXTENSIONS OFF)

file(GLOB MATLAB_CODEGEN_SOURCES CONFIGURE_DEPENDS
    "${CMAKE_CURRENT_SOURCE_DIR}/../matlab/codegen/optimizer_codegen/*.cpp")
if(NOT MATLAB_CODEGEN_SOURCES)
    message(FATAL_ERROR "MATLAB Coder optimizer sources are missing")
endif()

add_library(matlab_optimizer_codegen ${MATLAB_CODEGEN_SOURCES})
target_include_directories(matlab_optimizer_codegen PUBLIC
    "${CMAKE_CURRENT_SOURCE_DIR}/../matlab/codegen/optimizer_codegen")

add_library(ris_core
    src/ai_beam_policy.cpp
    src/generated_optimizer.cpp
    src/joint_optimizer.cpp
    src/ris_udp_client.cpp
    src/oru_weight_udp_client.cpp
    src/deterministic_per_ris_defense.cpp
    src/mock_e2_adapter_v2.cpp
    src/vendor_e2_adapter.cpp)
target_include_directories(ris_core PUBLIC include
    "${CMAKE_CURRENT_SOURCE_DIR}/../matlab/codegen/optimizer_codegen")
target_link_libraries(ris_core PUBLIC matlab_optimizer_codegen)
target_compile_options(ris_core PRIVATE -Wall -Wextra -Wpedantic)

add_executable(oran_ris_xapp src/main.cpp)
target_link_libraries(oran_ris_xapp PRIVATE ris_core)

add_executable(oran_odu_mock src/odu_mock.cpp)
target_compile_options(oran_odu_mock PRIVATE -Wall -Wextra -Wpedantic)

add_executable(oran_ocu_mock src/ocu_mock.cpp)
target_compile_options(oran_ocu_mock PRIVATE -Wall -Wextra -Wpedantic)

enable_testing()
add_executable(test_optimizer tests/test_optimizer.cpp)
target_link_libraries(test_optimizer PRIVATE ris_core)
add_test(NAME optimizer COMMAND test_optimizer)

add_executable(test_ai_policy tests/test_ai_policy.cpp)
target_link_libraries(test_ai_policy PRIVATE ris_core)
add_test(NAME ai_policy COMMAND test_ai_policy)

add_executable(test_generated_equivalence tests/test_generated_equivalence.cpp)
target_link_libraries(test_generated_equivalence PRIVATE ris_core)
add_test(NAME generated_equivalence COMMAND test_generated_equivalence)

add_executable(test_per_ris_restore tests/test_per_ris_restore.cpp)
target_link_libraries(test_per_ris_restore PRIVATE ris_core)
add_test(NAME per_ris_restore COMMAND test_per_ris_restore)


cmake_minimum_required(VERSION 3.16)

project(oran_live_kpm_demo LANGUAGES CXX)

set(CMAKE_CXX_STANDARD 17)
set(CMAKE_CXX_STANDARD_REQUIRED ON)

include_directories(
    ${CMAKE_CURRENT_SOURCE_DIR}/include
)

add_executable(
    oran_odu_kpm_live
    src/odu_kpm_live.cpp
)

add_executable(
    oran_ocu_kpm_live
    src/ocu_kpm_live.cpp
)

add_executable(
    near_rt_ric_kpm_monitor
    src/near_rt_ric_kpm_monitor.cpp
)