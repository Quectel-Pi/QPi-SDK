cmake_minimum_required(VERSION 3.16)
project(hello_demo LANGUAGES C CXX)

add_executable(${PROJECT_NAME}
    main.cpp
    hello_c.c
)
