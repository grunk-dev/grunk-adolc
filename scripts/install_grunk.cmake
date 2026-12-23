# SPDX-FileCopyrightText: 2026 Jan Kleinert <jan.kleinert@dlr.de>
#
# SPDX-License-Identifier: MPL-2.0

# Clones, builds, and installs grunk into .deps/grunk - run via `cmake -P
# scripts/install_grunk.cmake` (see pixi.toml's own install_grunk task). A plain
# CMake script (`cmake -P`), not a shell script - matches grunk-occt's own
# identical script (adopted from there for consistency, and so this repo is ready
# if its own currently Linux-only platform scope (see pixi.toml's own comment) ever
# widens to macOS/Windows without needing a rewrite - bash isn't available on
# Windows by default, but cmake itself is already a hard dependency everywhere this
# script runs. Idempotent: skips the whole build if that prefix already looks
# populated from the pinned GRUNK_REV, so re-running this after a partial failure elsewhere doesn't rebuild
# grunk from scratch every time - matches scripts/install_adolc.sh's own pattern
# (see its own comment for why .deps/, not build/_deps/).
#
# CMakeLists.txt used to FetchContent+add_subdirectory grunk's source directly,
# statically linking its compiled libraries into adolc_plugin - replaced with this
# bootstrap + find_package(grunk REQUIRED) so adolc_plugin instead dynamically links
# grunk's own SHARED libraries (grunk's own CMakeLists.txt builds grunk_recipe/
# grunk_plugin as SHARED - see its own top-level CMakeLists.txt comment). A plugin
# that statically embeds its own private copy of grunk's dispatch code, loaded into
# the same process as anything else that does the same (this project's own Python
# bindings, or a sibling plugin like grunk-occt's), is a real, confirmed hazard -
# see DESIGN.md's "A related hazard, found outside the AD case" (grunk-occt's own
# copy of that finding). Every consumer of grunk pointed at the *same* install
# (this one, or another - see grunk_DIR/CMAKE_PREFIX_PATH) shares one physical set
# of shared libraries instead.

cmake_minimum_required(VERSION 3.15)

# grunk v0.6.0 (plugin manifests, loading by name, ABI fingerprint). The plugin
# must be built against the same grunk the Python package in pixi.toml was built
# from (same pin there), or the ABI fingerprint check refuses to load it.
# Bumped 2026-12-22 from 6bf642412c7d501101585a41370050386551f759.
set(GRUNK_REV "2e244fdd087508e97ac059c70121b91a62d86958") # v0.6.1

get_filename_component(PROJECT_ROOT "${CMAKE_CURRENT_LIST_DIR}/.." ABSOLUTE)
set(GRUNK_PREFIX "${PROJECT_ROOT}/.deps/grunk")
set(GRUNK_CHECKOUT "${PROJECT_ROOT}/build/_deps/grunk")

# The stamp records which GRUNK_REV the prefix was built from, so bumping the pin
# rebuilds grunk instead of silently keeping an older install.
set(GRUNK_STAMP "${GRUNK_PREFIX}/grunk_rev.txt")
if(EXISTS "${GRUNK_STAMP}")
    file(READ "${GRUNK_STAMP}" _installed_rev)
    string(STRIP "${_installed_rev}" _installed_rev)
    if(_installed_rev STREQUAL GRUNK_REV)
        message(STATUS "grunk ${GRUNK_REV} already installed at ${GRUNK_PREFIX} - skipping (delete this directory to force a rebuild).")
        return()
    endif()
endif()
if(EXISTS "${GRUNK_PREFIX}")
    message(STATUS "Removing ${GRUNK_PREFIX} (built from a different grunk revision)")
    file(REMOVE_RECURSE "${GRUNK_PREFIX}")
endif()

# A small helper so every step below fails loudly (and stops the script) the same
# way, instead of silently continuing past a broken clone/configure/build/install.
function(run_or_die)
    # ${ARGV} already starts with COMMAND (every call site below spells it out for
    # readability, matching execute_process's own keyword syntax) - do not prepend
    # a second COMMAND here, or execute_process sees "COMMAND COMMAND ..." and
    # fails with "given COMMAND argument with no value".
    execute_process(${ARGV} RESULT_VARIABLE _result)
    if(NOT _result EQUAL 0)
        message(FATAL_ERROR "Command failed (exit ${_result}): ${ARGV}")
    endif()
endfunction()

if(NOT EXISTS "${GRUNK_CHECKOUT}/.git")
    file(MAKE_DIRECTORY "${PROJECT_ROOT}/build/_deps")
    run_or_die(COMMAND git clone https://github.com/grunk-dev/grunk.git grunk
        WORKING_DIRECTORY "${PROJECT_ROOT}/build/_deps")
endif()

run_or_die(COMMAND git fetch origin "${GRUNK_REV}" WORKING_DIRECTORY "${GRUNK_CHECKOUT}")
run_or_die(COMMAND git checkout "${GRUNK_REV}" WORKING_DIRECTORY "${GRUNK_CHECKOUT}")

# GRUNK_PYTHON=OFF - this bootstrap only ever needs to satisfy adolc_plugin's own
# C++ find_package(grunk REQUIRED); grunk's own Python bindings are a separate,
# pip-managed dependency (see pixi.toml's [pypi-dependencies]).
run_or_die(COMMAND "${CMAKE_COMMAND}" -G Ninja -S . -B build
        -D CMAKE_BUILD_TYPE=Release
        -D CMAKE_INSTALL_PREFIX=${GRUNK_PREFIX}
        -D GRUNK_WITH_TASKFLOW=OFF
        -D GRUNK_WITH_DYNAMIC=ON
        -D GRUNK_WITH_RECIPE=ON
        -D GRUNK_WITH_PLUGIN=ON
        -D GRUNK_TESTS=OFF
        -D GRUNK_PYTHON=OFF
    WORKING_DIRECTORY "${GRUNK_CHECKOUT}")
run_or_die(COMMAND "${CMAKE_COMMAND}" --build build --parallel WORKING_DIRECTORY "${GRUNK_CHECKOUT}")
run_or_die(COMMAND "${CMAKE_COMMAND}" --install build WORKING_DIRECTORY "${GRUNK_CHECKOUT}")

file(WRITE "${GRUNK_STAMP}" "${GRUNK_REV}\n")
message(STATUS "grunk installed to ${GRUNK_PREFIX}")
