cmake_minimum_required(VERSION 3.22...3.24)
set(ANDROID_SUPPORT_FLEXIBLE_PAGE_SIZES ON)
project(RemoteControlQR LANGUAGES C CXX)

# Build the JNI wrapper matching the 2.3.0 Android AAR, including its Unicode/ECI decoder.
include(FetchContent)
# FetchContent patches in place. A changed patch needs a fresh source tree on incremental builds.
set(patch "${CMAKE_CURRENT_SOURCE_DIR}/qr-only.patch")
set_property(DIRECTORY APPEND PROPERTY CMAKE_CONFIGURE_DEPENDS "${patch}")
file(SHA256 "${patch}" patch_hash)
string(SUBSTRING "${patch_hash}" 0 12 patch_id)
FetchContent_Declare(zxing
    URL https://codeload.github.com/zxing-cpp/zxing-cpp/zip/d6068bcebeb8fd9f0d35a99b00d202be86a14dbe
    URL_HASH SHA256=41ee4d0338a9bfc3729238cc5e09a69f56fc376d105d5d124793eaf857c0b3c5
    SOURCE_DIR "${CMAKE_BINARY_DIR}/_deps/zxing-${patch_id}"
    PATCH_COMMAND git apply --ignore-space-change "${patch}"
    SOURCE_SUBDIR wrappers/android/zxingcpp/src/main/cpp
)

set(CMAKE_LIBRARY_OUTPUT_DIRECTORY "${CMAKE_BINARY_DIR}")
set(CMAKE_CXX_VISIBILITY_PRESET hidden)
set(CMAKE_VISIBILITY_INLINES_HIDDEN ON)
set(CMAKE_INTERPROCEDURAL_OPTIMIZATION ON)
FetchContent_MakeAvailable(zxing)

# MultiFormatReader registers only QR. Omit the unused decoder translation units as well.
get_target_property(sources ZXing SOURCES)
list(FILTER sources EXCLUDE REGEX "/(aztec|datamatrix|maxicode|oned|pdf417)/")
set_property(TARGET ZXing PROPERTY SOURCES "${sources}")

set(exports "${CMAKE_CURRENT_SOURCE_DIR}/jni.map")
set_property(TARGET zxingcpp_android APPEND PROPERTY LINK_DEPENDS "${exports}")
target_link_options(zxingcpp_android PRIVATE
    "-Wl,--version-script=${exports}" -Wl,--no-undefined-version -Wl,--icf=safe -Wl,-s)
