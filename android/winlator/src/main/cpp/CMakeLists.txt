cmake_minimum_required(VERSION 3.22.1)
project(winlator)
add_subdirectory(xconnectorpatch)
add_library(vulkan_renderer SHARED IMPORTED)
set_target_properties(vulkan_renderer PROPERTIES IMPORTED_LOCATION ${CMAKE_SOURCE_DIR}/../../jniLibs/arm64-v8a/libvulkan_renderer.so)
add_library(extras SHARED extras/gpu_image.c)
target_link_libraries(extras log android EGL GLESv2)
add_library(winlator SHARED
    asurfacerenderer/drawable.c
    winlator/sysvshared_memory.c
    winlator/xconnector_epoll.c
    winlator/alsa_client.c
    winlator/patchelf_wrapper.cpp)
target_link_libraries(winlator log android jnigraphics aaudio EGL GLESv2 GLESv3 vulkan_renderer)
target_link_options(winlator PRIVATE -Wl,-z,max-page-size=16384)
