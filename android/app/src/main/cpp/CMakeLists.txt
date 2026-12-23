cmake_minimum_required(VERSION 3.22.1)
project("lodos_native" C)

add_library(
    lodos_native
    SHARED
    lodos_native.c
)

find_library(log-lib log)

target_link_libraries(
    lodos_native
    ${log-lib}
)

# Preloaded into the games' Wine: exec through linker64 and execmod fallback (targetSdk 29+).
add_library(lodos_exec SHARED lodos_exec.c)
target_compile_options(lodos_exec PRIVATE -fvisibility=hidden)
target_link_libraries(lodos_exec dl)

# Vulkan layer for games on GPUs with a single viewport (Mali), see GameViewportLayer.kt.
add_library(lodos_viewport SHARED lodos_viewport.c)
target_compile_options(lodos_viewport PRIVATE -fvisibility=hidden -Wno-misleading-indentation)
target_link_libraries(lodos_viewport ${log-lib})
