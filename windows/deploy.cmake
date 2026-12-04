# Assemble the portable SFP-Master folder (run by the "deploy" target).
# Inputs: DIST ZIP EXE QM_DIR SHIM PROBE LIBUSB_ORIG WINDEPLOYQT MINGW_BIN OBJDUMP

cmake_minimum_required(VERSION 3.16)
if(POLICY CMP0207)
    cmake_policy(SET CMP0207 NEW)   # normalize paths before matching
endif()

file(REMOVE_RECURSE "${DIST}")
file(MAKE_DIRECTORY "${DIST}")

file(COPY "${EXE}" DESTINATION "${DIST}")
get_filename_component(_exe_name "${EXE}" NAME)
set(_exes "${DIST}/${_exe_name}")

# Translations: main.cpp also looks in the program's own folder
file(GLOB _qm "${QM_DIR}/*.qm")
if(_qm)
    file(COPY ${_qm} DESTINATION "${DIST}")
endif()

# libusb: the shim answers as libusb-1.0.dll; MSYS2's libusb stays available to it
# as libusb-1.0.orig.dll for a CH341A that is still on libusbK/WinUSB.
if(SHIM)
    file(COPY "${SHIM}" DESTINATION "${DIST}")
    file(COPY "${PROBE}" DESTINATION "${DIST}")
    get_filename_component(_probe_name "${PROBE}" NAME)
    list(APPEND _exes "${DIST}/${_probe_name}")
    if(LIBUSB_ORIG)
        file(COPY_FILE "${LIBUSB_ORIG}" "${DIST}/libusb-1.0.orig.dll")
    else()
        message(WARNING "MSYS2 libusb not installed: no libusb-1.0.orig.dll, so only a CH341A "
            "on the WCH driver will work (pacman -S \${MINGW_PACKAGE_PREFIX}-libusb)")
    endif()
endif()

execute_process(
    COMMAND "${WINDEPLOYQT}" --release --no-translations --no-system-d3d-compiler
            --no-opengl-sw --dir "${DIST}" "${DIST}/${_exe_name}"
    RESULT_VARIABLE _rc OUTPUT_QUIET)
if(NOT _rc EQUAL 0)
    message(FATAL_ERROR "windeployqt failed (${_rc})")
endif()

# Copy every MinGW DLL that the programs, Qt and its plugins load
set(CMAKE_GET_RUNTIME_DEPENDENCIES_PLATFORM "windows+pe")
set(CMAKE_GET_RUNTIME_DEPENDENCIES_TOOL "objdump")
set(CMAKE_GET_RUNTIME_DEPENDENCIES_COMMAND "${OBJDUMP}")
file(GLOB_RECURSE _dlls "${DIST}/*.dll")
file(GET_RUNTIME_DEPENDENCIES
    EXECUTABLES ${_exes}
    LIBRARIES ${_dlls}
    DIRECTORIES "${DIST}" "${MINGW_BIN}"
    PRE_EXCLUDE_REGEXES "^api-ms-" "^ext-ms-"
    RESOLVED_DEPENDENCIES_VAR _resolved
    UNRESOLVED_DEPENDENCIES_VAR _unresolved)

file(TO_CMAKE_PATH "${MINGW_BIN}" _bin)
string(TOLOWER "${_bin}/" _bin)
set(_copied "")
foreach(_d IN LISTS _resolved)
    file(TO_CMAKE_PATH "${_d}" _d)
    string(TOLOWER "${_d}" _dl)
    string(FIND "${_dl}" "${_bin}" _pos)
    get_filename_component(_name "${_d}" NAME)
    if(_pos EQUAL 0 AND NOT EXISTS "${DIST}/${_name}")
        file(COPY "${_d}" DESTINATION "${DIST}")
        list(APPEND _copied "${_name}")
    endif()
endforeach()
list(SORT _copied)
list(JOIN _copied " " _copied)
message(STATUS "MinGW runtime DLLs: ${_copied}")

if(ZIP)
    get_filename_component(_parent "${DIST}" DIRECTORY)
    get_filename_component(_dist_name "${DIST}" NAME)
    file(REMOVE "${ZIP}")
    execute_process(
        COMMAND "${CMAKE_COMMAND}" -E tar cf "${ZIP}" --format=zip "${_dist_name}"
        WORKING_DIRECTORY "${_parent}" RESULT_VARIABLE _rc)
    if(NOT _rc EQUAL 0)
        message(FATAL_ERROR "Creating ${ZIP} failed")
    endif()
endif()

message(STATUS "Portable folder: ${DIST}")
if(ZIP)
    message(STATUS "Archive: ${ZIP}")
endif()
