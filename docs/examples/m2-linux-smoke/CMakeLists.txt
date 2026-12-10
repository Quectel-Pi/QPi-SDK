cmake_minimum_required(VERSION 3.16)
project(m2_linux_smoke C)

add_executable(m2_linux_smoke main.c)
target_compile_options(m2_linux_smoke PRIVATE -Wall -Wextra -O2)
