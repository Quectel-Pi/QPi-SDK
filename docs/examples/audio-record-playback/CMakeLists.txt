cmake_minimum_required(VERSION 3.16)
project(audio_live_loopback VERSION 1.0.0 LANGUAGES C)

set(CMAKE_C_STANDARD 11)
set(CMAKE_C_STANDARD_REQUIRED ON)
set(CMAKE_C_EXTENSIONS OFF)

find_package(Threads REQUIRED)
find_package(PkgConfig REQUIRED)
pkg_check_modules(PULSE_SIMPLE REQUIRED IMPORTED_TARGET libpulse-simple)

add_executable(audio_live_loopback
    src/main.c
    src/config.c
    src/audio_io.c)
target_include_directories(audio_live_loopback PRIVATE include)
target_compile_options(audio_live_loopback PRIVATE -Wall -Wextra -Wpedantic)
target_link_libraries(audio_live_loopback PRIVATE PkgConfig::PULSE_SIMPLE Threads::Threads m)