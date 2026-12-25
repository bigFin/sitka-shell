cmake_minimum_required(VERSION 3.19)
project(wallpaper_feed_lifecycle LANGUAGES CXX)

find_package(Qt6 REQUIRED COMPONENTS Quick Test)
set(CMAKE_AUTOMOC ON)
set(CMAKE_CXX_STANDARD 20)
set(CMAKE_CXX_STANDARD_REQUIRED ON)
set(feed_src "${CMAKE_CURRENT_SOURCE_DIR}/../../plugin/src/Sitka")
add_executable(wallpaper-feed-lifecycle lifecycle.cpp "${feed_src}/wallpaperfeed.cpp")
target_include_directories(wallpaper-feed-lifecycle PRIVATE "${feed_src}")
target_link_libraries(wallpaper-feed-lifecycle PRIVATE Qt6::Quick Qt6::Test)

# For genuine threaded rendering, run -L threaded under a private display with
# QT_QUICK_BACKEND unset and QSG_RENDER_LOOP=threaded (see lifecycle.cpp).
enable_testing()
add_test(NAME wallpaper-feed-offscreen COMMAND wallpaper-feed-lifecycle)
set_tests_properties(wallpaper-feed-offscreen PROPERTIES
    ENVIRONMENT "QT_QPA_PLATFORM=offscreen;QT_QPA_PLATFORMTHEME=generic;QT_QUICK_BACKEND=software;QSG_RENDER_LOOP=basic;SITKA_EXPECT_THREADED_RENDER=0"
    TIMEOUT 45)
option(SITKA_TEST_THREADED_RENDER "Exercise Qt Quick in a private display with a threaded render loop" OFF)
if(SITKA_TEST_THREADED_RENDER)
    add_test(NAME wallpaper-feed-threaded COMMAND wallpaper-feed-lifecycle renderLifecycle)
    set_tests_properties(wallpaper-feed-threaded PROPERTIES
        ENVIRONMENT "QSG_RENDER_LOOP=threaded;QSG_RHI_DISABLE_DISK_CACHE=1;SITKA_EXPECT_THREADED_RENDER=1"
        LABELS threaded TIMEOUT 45)
endif()
