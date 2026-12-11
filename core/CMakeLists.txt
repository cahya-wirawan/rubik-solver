cmake_minimum_required(VERSION 3.20)
project(rubik_core LANGUAGES C CXX)

set(CMAKE_CXX_STANDARD 17)
set(CMAKE_CXX_STANDARD_REQUIRED ON)
set(CMAKE_CXX_EXTENSIONS OFF)
set(CMAKE_EXPORT_COMPILE_COMMANDS ON)

option(RUBIK_SANITIZE "Build with AddressSanitizer and UndefinedBehaviorSanitizer" OFF)
option(RUBIK_WERROR "Treat compiler warnings as errors" ON)
option(RUBIK_BUILD_TESTS "Build the core tests" ON)

add_library(rubik_warnings INTERFACE)
target_compile_options(rubik_warnings INTERFACE -Wall -Wextra -Wpedantic -Wshadow -Wconversion
                                                $<$<BOOL:${RUBIK_WERROR}>:-Werror>)

if(RUBIK_SANITIZE)
  add_compile_options(-fsanitize=address,undefined -fno-omit-frame-pointer -fno-sanitize-recover=all)
  add_link_options(-fsanitize=address,undefined)
endif()

# The library. Sources are also compiled by the Swift package (Package.swift at the
# repository root), so keep them free of platform code and build-system tricks.
file(GLOB RUBIK_CORE_SOURCES CONFIGURE_DEPENDS ${CMAKE_CURRENT_SOURCE_DIR}/src/*.cpp)
add_library(rubik_core STATIC ${RUBIK_CORE_SOURCES})
target_include_directories(rubik_core PUBLIC ${CMAKE_CURRENT_SOURCE_DIR}/include)
# The solver shares its tables across threads (std::mutex, std::thread in the tests).
find_package(Threads REQUIRED)
# OpenCV for the scanner (D-017): the pinned minimal build from scripts/build_opencv.py host
# (make opencv). Imported targets put its headers on the system include path, so its code is
# not held to our warning flags.
set(OpenCV_DIR "${CMAKE_CURRENT_SOURCE_DIR}/../deps/opencv/host/lib/cmake/opencv4"
    CACHE PATH "OpenCV CMake package (default: the build from scripts/build_opencv.py host)")
find_package(OpenCV 4.14.0 EXACT REQUIRED COMPONENTS core imgproc)
target_link_libraries(rubik_core PRIVATE rubik_warnings PUBLIC Threads::Threads opencv_core opencv_imgproc)

add_executable(rubik tools/rubik_cli.cpp)
target_link_libraries(rubik PRIVATE rubik_core rubik_warnings)
target_include_directories(rubik PRIVATE ${CMAKE_CURRENT_SOURCE_DIR}/src)  # internal model, for debugging subcommands

if(RUBIK_BUILD_TESTS)
  enable_testing()
  file(GLOB RUBIK_TEST_SOURCES CONFIGURE_DEPENDS ${CMAKE_CURRENT_SOURCE_DIR}/tests/test_*.cpp)
  add_executable(rubik_core_tests tests/check_main.cpp ${RUBIK_TEST_SOURCES})
  target_link_libraries(rubik_core_tests PRIVATE rubik_core rubik_warnings)
  # Tests may use internal headers from src/ and read the fixtures in spec/.
  target_include_directories(rubik_core_tests PRIVATE ${CMAKE_CURRENT_SOURCE_DIR}/src)
  target_compile_definitions(rubik_core_tests PRIVATE
                             RUBIK_SPEC_DIR="${CMAKE_CURRENT_SOURCE_DIR}/../spec")
  add_test(NAME rubik_core_tests COMMAND rubik_core_tests)

  # The public header must stay strict C (TDD §5): compile it as C11 with pedantic errors.
  add_library(rubik_c_header_check OBJECT tests/c_header_check.c)
  target_include_directories(rubik_c_header_check PRIVATE ${CMAKE_CURRENT_SOURCE_DIR}/include)
  set_target_properties(rubik_c_header_check PROPERTIES C_STANDARD 11 C_STANDARD_REQUIRED ON C_EXTENSIONS OFF)
  target_compile_options(rubik_c_header_check PRIVATE -Wall -Wextra -Wpedantic -Werror)
endif()
