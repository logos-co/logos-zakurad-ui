cmake_minimum_required(VERSION 3.14)
project(ZakuradUiPlugin LANGUAGES CXX)

if(DEFINED ENV{LOGOS_MODULE_BUILDER_ROOT})
    include($ENV{LOGOS_MODULE_BUILDER_ROOT}/cmake/LogosModule.cmake)
else()
    message(FATAL_ERROR "LogosModule.cmake not found. Set LOGOS_MODULE_BUILDER_ROOT.")
endif()

logos_module(
    NAME zakurad_ui
    REP_FILE src/ZakuradBackend.rep
    SOURCES
        src/ZakuradBackend.h
        src/ZakuradBackend.cpp
    INCLUDE_DIRS
        src
)
