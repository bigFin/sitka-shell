cmake_minimum_required(VERSION 3.19)
project(sitka_cpp_plugin_tests LANGUAGES CXX)

find_package(Qt6 REQUIRED COMPONENTS Core Gui Qml Quick Concurrent Test)
find_package(PkgConfig REQUIRED)
pkg_check_modules(Pipewire IMPORTED_TARGET libpipewire-0.3 REQUIRED)
find_path(Cava_INCLUDE_DIR NAMES cava/cavacore.h REQUIRED)
find_library(Cava_LIBRARY NAMES cava REQUIRED)

set(CMAKE_AUTOMOC ON)
set(CMAKE_CXX_STANDARD 20)
set(CMAKE_CXX_STANDARD_REQUIRED ON)
set(CMAKE_CXX_EXTENSIONS OFF)

set(plugin_src "${CMAKE_CURRENT_SOURCE_DIR}/../../plugin/src/Sitka")

add_executable(sitka-cpp-plugin-tests
    test_plugin.cpp
    "${plugin_src}/service.cpp"
    "${plugin_src}/filesystemmodel.cpp"
    "${plugin_src}/audiocollector.cpp"
    "${plugin_src}/audioprovider.cpp"
    "${plugin_src}/cavaprovider.cpp"
    "${plugin_src}/wallpaperfeed.cpp"
    "${plugin_src}/cutils.cpp"
    "${plugin_src}/desktopdatabase.cpp"
    "${plugin_src}/cachingimagemanager.cpp"
)

target_include_directories(sitka-cpp-plugin-tests PRIVATE "${plugin_src}")
target_include_directories(sitka-cpp-plugin-tests SYSTEM PRIVATE "${Cava_INCLUDE_DIR}")

target_compile_options(sitka-cpp-plugin-tests PRIVATE
    -Wall -Wextra -Wpedantic -Wshadow -Wconversion
    -Wold-style-cast -Wnull-dereference -Wdouble-promotion
    -Wformat=2 -Wfloat-equal -Woverloaded-virtual
    -Wsign-conversion -Wredundant-decls -Wswitch
    -Wunreachable-code
)

if(CMAKE_CXX_COMPILER_ID MATCHES "Clang")
    target_compile_options(sitka-cpp-plugin-tests PRIVATE -Wunused-lambda-capture)
endif()

target_link_libraries(sitka-cpp-plugin-tests PRIVATE
    Qt6::Core Qt6::Gui Qt6::Qml Qt6::Quick Qt6::Concurrent Qt6::Test
    PkgConfig::Pipewire "${Cava_LIBRARY}"
)

enable_testing()
add_test(NAME sitka-cpp-plugin-tests COMMAND sitka-cpp-plugin-tests)
set_tests_properties(sitka-cpp-plugin-tests PROPERTIES
    ENVIRONMENT "QT_QPA_PLATFORM=offscreen;QT_QPA_PLATFORMTHEME=generic;QT_QUICK_BACKEND=software;QSG_RENDER_LOOP=basic"
    TIMEOUT 60
)
