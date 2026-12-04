# SFP-Master - Windows build wrapper (MSYS2 UCRT64 / MINGW64)
#
# The upstream sources stay untouched. At configure time this project:
#   1. copies the sources from the parent folder into <build>/src
#   2. applies every windows/patches/*.patch to that copy
#   3. builds libusb341 (a libusb-1.0.dll that drives a CH341A through WCH's own
#      driver) and links SFP-Master against it instead of MSYS2's libusb
#   4. builds SFP-Master from the copy, adding the Windows icon and version info
#   5. target "deploy" (part of the default build) assembles a portable folder with
#      every DLL it needs, and a .zip of it
#
# Usage, from the MSYS2 UCRT64 shell:
#   cd windows/build
#   cmake .. -G Ninja
#   cmake --build .
# or just run windows/build.sh.
#
# Options:
#   -DLIBUSB341_DIR=<path>   libusb341 checkout (default: ../../libusb341 next to SFP-Master)
#   -DUSE_LIBUSB341=OFF      link MSYS2's libusb instead (CH341A then needs libusbK/WinUSB)
#   -DSFP_CONSOLE=ON         keep the console window (shows the debug output)
#   -DWIN_BUILD=<n>          4th number of the file version (default 0)
#   -DSFP_DEPLOY=OFF         do not deploy on every build (target "deploy" still exists)

cmake_minimum_required(VERSION 3.16)

if(NOT CMAKE_BUILD_TYPE AND NOT CMAKE_CONFIGURATION_TYPES)
    set(CMAKE_BUILD_TYPE Release CACHE STRING "Build type" FORCE)
endif()

project(SFP-Master-Windows LANGUAGES C CXX RC)

if(NOT WIN32)
    message(FATAL_ERROR "This folder is for the Windows build only; use the top-level CMakeLists.txt elsewhere.")
endif()

get_filename_component(SFP_ROOT "${CMAKE_CURRENT_SOURCE_DIR}/.." ABSOLUTE)
get_filename_component(MINGW_BIN "${CMAKE_CXX_COMPILER}" DIRECTORY)
get_filename_component(MSYS_ROOT "${MINGW_BIN}/../.." ABSOLUTE)

option(USE_LIBUSB341 "Use libusb341 (CH341A through the WCH driver) as libusb-1.0.dll" ON)
option(SFP_CONSOLE "Build SFP-Master as a console program" OFF)
option(SFP_DEPLOY "Assemble the portable folder on every build" ON)
set(WIN_BUILD 0 CACHE STRING "Fourth number of the Windows file version")
set(LIBUSB341_DIR "${SFP_ROOT}/../libusb341" CACHE PATH "libusb341 source folder")
set(SFP_DIST_NAME "SFP-Master_win-amd64" CACHE STRING "Name of the portable folder")

# ---------------------------------------------------------------------------
# 1. Copy the sources

set(SFP_SRC "${CMAKE_BINARY_DIR}/src")
file(GLOB _entries LIST_DIRECTORIES true RELATIVE "${SFP_ROOT}" "${SFP_ROOT}/*")
set(_copy "")
foreach(_e IN LISTS _entries)
    if(NOT _e MATCHES "^(windows|build|\\.git|\\.github|\\.circleci)$")
        list(APPEND _copy "${SFP_ROOT}/${_e}")
    endif()
endforeach()
file(REMOVE_RECURSE "${SFP_SRC}")
file(COPY ${_copy} DESTINATION "${SFP_SRC}")

# Re-run configure when any upstream source or a patch changes
file(GLOB_RECURSE _watch LIST_DIRECTORIES false
    "${SFP_ROOT}/*.c" "${SFP_ROOT}/*.cpp" "${SFP_ROOT}/*.h" "${SFP_ROOT}/*.ui"
    "${SFP_ROOT}/*.qrc" "${SFP_ROOT}/*.ts" "${SFP_ROOT}/CMakeLists.txt"
    "${CMAKE_CURRENT_SOURCE_DIR}/patches/*.patch")
list(FILTER _watch EXCLUDE REGEX "^${SFP_ROOT}/(windows|build)/")
set_property(DIRECTORY APPEND PROPERTY CMAKE_CONFIGURE_DEPENDS ${_watch})

# ---------------------------------------------------------------------------
# 2. Apply the Windows patches

file(GLOB SFP_PATCHES "${CMAKE_CURRENT_SOURCE_DIR}/patches/*.patch")
list(SORT SFP_PATCHES)
if(SFP_PATCHES)
    # MSYS2's "patch" package, or the patch.exe that comes with Git for Windows
    set(_hints "${MSYS_ROOT}/usr/bin")
    find_package(Git QUIET)
    if(GIT_EXECUTABLE)
        get_filename_component(_git_dir "${GIT_EXECUTABLE}" DIRECTORY)
        list(APPEND _hints "${_git_dir}/../usr/bin")
    endif()
    foreach(_pf "$ENV{ProgramW6432}" "$ENV{ProgramFiles}" "C:/Program Files")
        if(_pf)
            file(TO_CMAKE_PATH "${_pf}" _pf)
            list(APPEND _hints "${_pf}/Git/usr/bin")
        endif()
    endforeach()
    find_program(PATCH_EXECUTABLE patch HINTS ${_hints})
    if(NOT PATCH_EXECUTABLE)
        message(FATAL_ERROR "patch not found: run \"pacman -S patch\" or install Git for Windows")
    endif()
endif()
foreach(_orig_patch IN LISTS SFP_PATCHES)
    get_filename_component(_pn "${_orig_patch}" NAME)
    # Line endings depend on the checkout (core.autocrlf): use LF for the patch and
    # for the files it touches, so it applies the same way everywhere.
    file(READ "${_orig_patch}" _text)
    string(REPLACE "\r\n" "\n" _text "${_text}")
    set(_p "${CMAKE_BINARY_DIR}/patches/${_pn}")
    file(WRITE "${_p}" "${_text}")
    string(REGEX MATCHALL "\n\\+\\+\\+ b/[^\n]+" _targets "${_text}")
    foreach(_t IN LISTS _targets)
        string(REGEX REPLACE "^\n\\+\\+\\+ b/" "" _t "${_t}")
        if(EXISTS "${SFP_SRC}/${_t}")
            file(READ "${SFP_SRC}/${_t}" _src)
            string(REPLACE "\r\n" "\n" _src "${_src}")
            file(WRITE "${SFP_SRC}/${_t}" "${_src}")
        endif()
    endforeach()
    execute_process(COMMAND "${PATCH_EXECUTABLE}" -p1 --binary --forward --dry-run --silent -i "${_p}"
        WORKING_DIRECTORY "${SFP_SRC}" RESULT_VARIABLE _rc OUTPUT_QUIET ERROR_QUIET)
    if(_rc EQUAL 0)
        execute_process(COMMAND "${PATCH_EXECUTABLE}" -p1 --binary --forward --silent -i "${_p}"
            WORKING_DIRECTORY "${SFP_SRC}" RESULT_VARIABLE _rc)
        if(NOT _rc EQUAL 0)
            message(FATAL_ERROR "Applying ${_pn} failed")
        endif()
        message(STATUS "Patch applied: ${_pn}")
    else()
        execute_process(COMMAND "${PATCH_EXECUTABLE}" -p1 --binary --reverse --dry-run --silent -i "${_p}"
            WORKING_DIRECTORY "${SFP_SRC}" RESULT_VARIABLE _rc OUTPUT_QUIET ERROR_QUIET)
        if(_rc EQUAL 0)
            message(STATUS "Patch already in the sources, skipped: ${_pn}")
        else()
            message(FATAL_ERROR "${_pn} does not apply to the current sources; update it in windows/patches/")
        endif()
    endif()
endforeach()

# ---------------------------------------------------------------------------
# 3. libusb341

if(USE_LIBUSB341)
    get_filename_component(LIBUSB341_DIR "${LIBUSB341_DIR}" ABSOLUTE)
    if(NOT EXISTS "${LIBUSB341_DIR}/src/libusb-1.0.def")
        message(FATAL_ERROR "libusb341 not found at ${LIBUSB341_DIR}\n"
            "Clone https://github.com/Anime4000/libusb341 next to SFP-Master, "
            "pass -DLIBUSB341_DIR=<path>, or use -DUSE_LIBUSB341=OFF.")
    endif()
    message(STATUS "libusb341: ${LIBUSB341_DIR}")

    set(_s "${LIBUSB341_DIR}/src")
    add_library(usb341 SHARED
        "${_s}/core.c" "${_s}/ch341.c" "${_s}/engine.c" "${_s}/descriptor.c" "${_s}/orig.c"
        "${_s}/version.rc" "${_s}/libusb-1.0.def")
    set_target_properties(usb341 PROPERTIES
        PREFIX "lib" OUTPUT_NAME "usb-1.0"
        C_STANDARD 11 C_EXTENSIONS ON)
    target_include_directories(usb341 PUBLIC "${_s}")
    target_compile_options(usb341 PRIVATE -O2 -Wall -Wextra -Wno-unused-parameter -Wno-cast-function-type)
    target_link_options(usb341 PRIVATE -static-libgcc -s -Wl,--enable-stdcall-fixup -Wl,--kill-at)
    target_link_libraries(usb341 PRIVATE setupapi)

    # Read-only hardware check tool from libusb341
    add_executable(ch341probe "${LIBUSB341_DIR}/tools/ch341probe.c")
    set_target_properties(ch341probe PROPERTIES C_STANDARD 11 C_EXTENSIONS ON)
    target_link_options(ch341probe PRIVATE -s)
    target_link_libraries(ch341probe PRIVATE usb341)

    # The upstream CMakeLists asks pkg-config for libusb-1.0: give it a .pc for the
    # shim, and an existing PkgConfig::LIBUSB target that FindPkgConfig keeps as is.
    set(_pc "${CMAKE_BINARY_DIR}/libusb341-pc")
    file(WRITE "${_pc}/libusb-1.0.pc"
        "Name: libusb-1.0\nDescription: libusb341 (CH341A through the WCH driver)\nVersion: 1.0.27\n"
        "Cflags: -I${_s}\nLibs:\n")
    if(DEFINED ENV{PKG_CONFIG_PATH} AND NOT "$ENV{PKG_CONFIG_PATH}" STREQUAL "")
        set(ENV{PKG_CONFIG_PATH} "${_pc};$ENV{PKG_CONFIG_PATH}")
    else()
        set(ENV{PKG_CONFIG_PATH} "${_pc}")
    endif()
    add_library(PkgConfig::LIBUSB INTERFACE IMPORTED GLOBAL)
    set_target_properties(PkgConfig::LIBUSB PROPERTIES INTERFACE_LINK_LIBRARIES usb341)
endif()

# ---------------------------------------------------------------------------
# 4. SFP-Master

add_subdirectory("${SFP_SRC}" sfp-master)

set(SFP_VERSION "${VERSION_MAJOR}.${VERSION_MINOR}.${VERSION_PATCH}")
set(SFP_ICON "${CMAKE_CURRENT_SOURCE_DIR}/IconGroup1.ico")
configure_file("${CMAKE_CURRENT_SOURCE_DIR}/SFP-Master.rc.in" "${CMAKE_BINARY_DIR}/SFP-Master.rc" @ONLY)
target_sources(SFP-Master PRIVATE "${CMAKE_BINARY_DIR}/SFP-Master.rc")
if(NOT SFP_CONSOLE)
    set_target_properties(SFP-Master PROPERTIES WIN32_EXECUTABLE ON)
endif()
target_link_options(SFP-Master PRIVATE -s)
message(STATUS "SFP-Master ${SFP_VERSION}.${WIN_BUILD} for Windows")

# ---------------------------------------------------------------------------
# 5. Portable folder

find_program(WINDEPLOYQT_EXECUTABLE NAMES windeployqt6 windeployqt windeployqt-qt5
    HINTS "${MINGW_BIN}" REQUIRED)
find_file(LIBUSB_ORIG_DLL libusb-1.0.dll HINTS "${MINGW_BIN}" NO_DEFAULT_PATH)

set(SFP_DIST "${CMAKE_BINARY_DIR}/${SFP_DIST_NAME}")
set(SFP_ZIP "${CMAKE_BINARY_DIR}/SFP-Master_v${SFP_VERSION}_win-amd64.zip")
if(SFP_DEPLOY)
    set(_all ALL)
endif()
add_custom_target(deploy ${_all}
    COMMAND "${CMAKE_COMMAND}"
        "-DDIST=${SFP_DIST}"
        "-DZIP=${SFP_ZIP}"
        "-DEXE=$<TARGET_FILE:SFP-Master>"
        "-DQM_DIR=$<TARGET_FILE_DIR:SFP-Master>"
        "-DSHIM=$<$<BOOL:${USE_LIBUSB341}>:$<TARGET_FILE:usb341>>"
        "-DPROBE=$<$<BOOL:${USE_LIBUSB341}>:$<TARGET_FILE:ch341probe>>"
        "-DLIBUSB_ORIG=${LIBUSB_ORIG_DLL}"
        "-DWINDEPLOYQT=${WINDEPLOYQT_EXECUTABLE}"
        "-DMINGW_BIN=${MINGW_BIN}"
        "-DOBJDUMP=${CMAKE_OBJDUMP}"
        -P "${CMAKE_CURRENT_SOURCE_DIR}/deploy.cmake"
    COMMENT "Deploying ${SFP_DIST_NAME}"
    VERBATIM)
add_dependencies(deploy SFP-Master translations)
if(USE_LIBUSB341)
    add_dependencies(deploy usb341 ch341probe)
endif()
