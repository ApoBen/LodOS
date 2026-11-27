cmake_minimum_required(VERSION 3.16)
project(lodos_fg_flow C)

set(CMAKE_C_STANDARD 11)
set(CMAKE_C_STANDARD_REQUIRED ON)
set(CMAKE_C_EXTENSIONS OFF)

add_library(flow_ref flow_ref.c mid_ref.c)
target_include_directories(flow_ref PUBLIC ${CMAKE_CURRENT_SOURCE_DIR})
target_compile_options(flow_ref PRIVATE -Wall -Wextra -Wpedantic)

add_executable(test_flow test_flow.c)
target_link_libraries(test_flow PRIVATE flow_ref m)
target_compile_options(test_flow PRIVATE -Wall -Wextra -Wpedantic)

add_executable(test_mid test_mid.c)
target_link_libraries(test_mid PRIVATE flow_ref m)
target_compile_options(test_mid PRIVATE -Wall -Wextra -Wpedantic)
