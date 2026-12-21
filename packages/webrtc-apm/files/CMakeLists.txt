cmake_minimum_required(VERSION 3.10)
project(webrtc_apm CXX C ASM)

set(CMAKE_CXX_STANDARD 17)
set(CMAKE_CXX_STANDARD_REQUIRED ON)
set(CMAKE_C_FLAGS "${CMAKE_C_FLAGS} -include stddef.h")
set(CMAKE_CXX_FLAGS "${CMAKE_CXX_FLAGS} -Wno-deprecated-declarations")

# Добавлены WEBRTC_APM_DEBUG_DUMP=0 и WEBRTC_ENABLE_PROTOBUF=0
add_definitions(
    -DWEBRTC_POSIX
    -DWEBRTC_LINUX
    -DWEBRTC_HAS_NEON
    -DWEBRTC_NS_FLOAT
    -DWEBRTC_APM_DEBUG_DUMP=0
    -DWEBRTC_ENABLE_PROTOBUF=0
    -DNDEBUG
)

set(ABSL_PROPAGATE_CXX_STD ON CACHE BOOL "" FORCE)
set(ABSL_BUILD_TESTING OFF CACHE BOOL "" FORCE)
add_subdirectory(webrtc/third_party/abseil)

file(GLOB_RECURSE APM_SOURCES
    ${CMAKE_CURRENT_SOURCE_DIR}/webrtc/api/*.cc
    ${CMAKE_CURRENT_SOURCE_DIR}/webrtc/api/*.c
    ${CMAKE_CURRENT_SOURCE_DIR}/webrtc/rtc_base/*.cc
    ${CMAKE_CURRENT_SOURCE_DIR}/webrtc/rtc_base/*.c
    ${CMAKE_CURRENT_SOURCE_DIR}/webrtc/system_wrappers/source/*.cc
    ${CMAKE_CURRENT_SOURCE_DIR}/webrtc/system_wrappers/source/*.c
    ${CMAKE_CURRENT_SOURCE_DIR}/webrtc/common_audio/*.cc
    ${CMAKE_CURRENT_SOURCE_DIR}/webrtc/common_audio/*.c
    ${CMAKE_CURRENT_SOURCE_DIR}/webrtc/modules/audio_coding/*.cc
    ${CMAKE_CURRENT_SOURCE_DIR}/webrtc/modules/audio_coding/*.c
    ${CMAKE_CURRENT_SOURCE_DIR}/webrtc/modules/audio_processing/*.cc
    ${CMAKE_CURRENT_SOURCE_DIR}/webrtc/modules/audio_processing/*.c
    ${CMAKE_CURRENT_SOURCE_DIR}/webrtc/third_party/pffft/*.c
    ${CMAKE_CURRENT_SOURCE_DIR}/webrtc/third_party/pffft/*.cc
    ${CMAKE_CURRENT_SOURCE_DIR}/webrtc/third_party/rnnoise/*.cc
)

# Исключаем тесты, моки и protobuf
list(FILTER APM_SOURCES EXCLUDE REGEX ".*_test\\.(c|cc)$")
list(FILTER APM_SOURCES EXCLUDE REGEX ".*_unittest\\.(c|cc)$")
list(FILTER APM_SOURCES EXCLUDE REGEX ".*mock.*\\.(c|cc)$")
list(FILTER APM_SOURCES EXCLUDE REGEX ".*protobuf.*\\.(c|cc)$")
list(FILTER APM_SOURCES EXCLUDE REGEX ".*test_utils.*\\.(c|cc)$")
list(FILTER APM_SOURCES EXCLUDE REGEX ".*/test/.*")
list(FILTER APM_SOURCES EXCLUDE REGEX ".*/fake_.*\\.(c|cc)$")
list(FILTER APM_SOURCES EXCLUDE REGEX ".*/warn_current_thread_is_deadlocked\\.cc$")

# Исключаем все x86 и MIPS оптимизации
list(FILTER APM_SOURCES EXCLUDE REGEX ".*_(sse|sse2|ssse3|sse4_1|avx2|fma|mips)\\.(c|cc)$")

# Исключаем файлы других ОС
list(FILTER APM_SOURCES EXCLUDE REGEX ".*_(win|mac|ios|android|fuchsia)\\.(c|cc)$")

# Исключаем специфичные неиспользуемые модули WebRTC
list(FILTER APM_SOURCES EXCLUDE REGEX ".*/ns/nsx.*")
list(FILTER APM_SOURCES EXCLUDE REGEX ".*/condition_variable\\.cc$")
list(FILTER APM_SOURCES EXCLUDE REGEX ".*/click_annotate\\.cc$")
list(FILTER APM_SOURCES EXCLUDE REGEX ".*/noise_suppression_x\\.c$")
list(FILTER APM_SOURCES EXCLUDE REGEX ".*/rw_lock_generic\\.cc$")
list(FILTER APM_SOURCES EXCLUDE REGEX ".*/filter_ar_fast_q12\\.c$")

add_executable(apm_cmdline
    ${CMAKE_CURRENT_SOURCE_DIR}/apm_cmdline.cc
    ${APM_SOURCES}
)

target_include_directories(apm_cmdline PRIVATE
    ${CMAKE_CURRENT_SOURCE_DIR}
    ${CMAKE_CURRENT_SOURCE_DIR}/webrtc
    ${CMAKE_CURRENT_SOURCE_DIR}/webrtc/third_party/abseil
    ${CMAKE_CURRENT_SOURCE_DIR}/webrtc/third_party/pffft/src
)

target_link_libraries(apm_cmdline PRIVATE
    absl::base
    absl::strings
    absl::memory
    absl::utility
    absl::synchronization
    absl::time
    absl::flags
    absl::flags_parse
    absl::cleanup
    absl::numeric
    absl::algorithm
    absl::hash
    absl::log
    absl::status
    pthread
    dl
)
