cmake_minimum_required(VERSION 3.24)
project(VRally3Recomp VERSION 1.0.4 LANGUAGES C CXX)
set(GBARECOMP_ROOT "${CMAKE_CURRENT_SOURCE_DIR}/gbarecomp" CACHE PATH "Shared engine")
include("${GBARECOMP_ROOT}/cmake/GbaGame.cmake")
if(ANDROID)
    set(VRALLY_TARGET main)
    set(_runtime_config variants/vrally3/game.toml)
else()
    set(VRALLY_TARGET VRally3Recomp)
    set(_runtime_config game.toml)
endif()
gbarecomp_add_game(${VRALLY_TARGET}
    CONFIG game.toml RUNTIME_CONFIG "${_runtime_config}"
    DEBUG_PORT 19843 WINDOW_TITLE "V-Rally 3"
    SOURCES src/main.cpp)
