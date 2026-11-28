cmake_minimum_required(VERSION 3.18)
project(lodos_fg C)
include(GNUInstallDirs)
set(CMAKE_C_STANDARD 11)
find_path(VULKAN_INCLUDE_DIR vulkan/vulkan.h HINTS ${CMAKE_CURRENT_SOURCE_DIR}/../../third_party/src/Vulkan-Headers/include REQUIRED)
find_library(VULKAN_LIBRARY vulkan REQUIRED)
find_package(PNG REQUIRED)
find_program(GLSLANG_VALIDATOR glslangValidator REQUIRED)
find_package(Python3 COMPONENTS Interpreter REQUIRED)
set(SHADER_OUT ${CMAKE_CURRENT_BINARY_DIR}/shaders)
file(MAKE_DIRECTORY ${SHADER_OUT})
foreach(shader easu rcas blend)
 add_custom_command(OUTPUT ${SHADER_OUT}/${shader}.spv
  COMMAND ${GLSLANG_VALIDATOR} -V --target-env vulkan1.1 -I${CMAKE_CURRENT_SOURCE_DIR}/third_party/amd-fsr1 -o ${SHADER_OUT}/${shader}.spv ${CMAKE_CURRENT_SOURCE_DIR}/shaders/${shader}.comp
  DEPENDS shaders/${shader}.comp third_party/amd-fsr1/ffx_a.h third_party/amd-fsr1/ffx_fsr1.h VERBATIM)
 list(APPEND SPV ${SHADER_OUT}/${shader}.spv)
endforeach()
set(SHADER_HEADER ${SHADER_OUT}/fsr1_spv.h)
add_custom_command(OUTPUT ${SHADER_HEADER}
 COMMAND ${Python3_EXECUTABLE} ${CMAKE_CURRENT_SOURCE_DIR}/tools/embed_spv.py ${SHADER_HEADER} ${SHADER_OUT}/easu.spv ${SHADER_OUT}/rcas.spv ${SHADER_OUT}/blend.spv
 DEPENDS ${SPV} tools/embed_spv.py VERBATIM)
add_custom_target(fsr1_shaders DEPENDS ${SHADER_HEADER})
add_library(lodos-fg STATIC src/fsr1_core.c src/fg_blend.c)
add_dependencies(lodos-fg fsr1_shaders)
target_include_directories(lodos-fg PUBLIC include ${VULKAN_INCLUDE_DIR} PRIVATE third_party/amd-fsr1)
target_link_libraries(lodos-fg PUBLIC ${VULKAN_LIBRARY})
add_executable(fsr1_offscreen test/fsr1_offscreen.c)
add_dependencies(fsr1_offscreen fsr1_shaders)
target_compile_definitions(fsr1_offscreen PRIVATE FSR_EASU_SPV="${SHADER_OUT}/easu.spv" FSR_RCAS_SPV="${SHADER_OUT}/rcas.spv" OUTPUT_PNG="${CMAKE_SOURCE_DIR}/../../docs/screens/T068-fsr1.png")
target_link_libraries(fsr1_offscreen PRIVATE lodos-fg PNG::PNG m)

add_library(lodos_fg SHARED src/layer.c src/pace.c)
add_dependencies(lodos_fg fsr1_shaders)
target_include_directories(lodos_fg PRIVATE ${VULKAN_INCLUDE_DIR} ${SHADER_OUT})
target_include_directories(lodos_fg PRIVATE include third_party/amd-fsr1)
target_link_libraries(lodos_fg PRIVATE lodos-fg fg_flow ${VULKAN_LIBRARY})
# Keep the standalone optical-flow shaders available to the layer build. The
# layer consumes these embedded modules when its per-swapchain flow path is
# enabled; the separate flow-gpu target remains the bit-exact validation path.
set(FLOW_SHADER_OUT ${SHADER_OUT}/flow-gpu)
file(MAKE_DIRECTORY ${FLOW_SHADER_OUT})
foreach(shader luma_image pyramid flow)
 add_custom_command(OUTPUT ${FLOW_SHADER_OUT}/${shader}_spv.h
  COMMAND ${GLSLANG_VALIDATOR} -V --target-env vulkan1.1 -o ${FLOW_SHADER_OUT}/${shader}.spv ${CMAKE_CURRENT_SOURCE_DIR}/flow-gpu/${shader}.comp
  COMMAND ${Python3_EXECUTABLE} ${CMAKE_CURRENT_SOURCE_DIR}/flow-gpu/embed.py ${FLOW_SHADER_OUT}/${shader}_spv.h ${FLOW_SHADER_OUT}/${shader}.spv ${shader}
  DEPENDS flow-gpu/${shader}.comp flow-gpu/embed.py VERBATIM)
 list(APPEND FLOW_SHADER_HEADERS ${FLOW_SHADER_OUT}/${shader}_spv.h)
endforeach()
list(APPEND FLOW_SHADER_HEADERS ${FLOW_SHADER_OUT}/luma_spv.h)
add_custom_command(OUTPUT ${FLOW_SHADER_OUT}/luma_spv.h
 COMMAND ${GLSLANG_VALIDATOR} -V --target-env vulkan1.1 -o ${FLOW_SHADER_OUT}/luma.spv ${CMAKE_CURRENT_SOURCE_DIR}/flow-gpu/luma.comp
 COMMAND ${Python3_EXECUTABLE} ${CMAKE_CURRENT_SOURCE_DIR}/flow-gpu/embed.py ${FLOW_SHADER_OUT}/luma_spv.h ${FLOW_SHADER_OUT}/luma.spv luma
 DEPENDS flow-gpu/luma.comp flow-gpu/embed.py VERBATIM)
add_custom_target(flow_layer_shaders DEPENDS ${FLOW_SHADER_HEADERS})
add_dependencies(lodos_fg flow_layer_shaders)
target_include_directories(lodos_fg PRIVATE ${FLOW_SHADER_OUT})

add_library(fg_flow STATIC src/fg_flow.c)
add_dependencies(fg_flow flow_layer_shaders)
target_include_directories(fg_flow PUBLIC src ${VULKAN_INCLUDE_DIR} PRIVATE ${FLOW_SHADER_OUT})

add_executable(fg_flow_test test/fg_flow_test.c)
target_include_directories(fg_flow_test PRIVATE ${VULKAN_INCLUDE_DIR})
target_link_libraries(fg_flow_test PRIVATE fg_flow ${VULKAN_LIBRARY} m)
set_target_properties(lodos_fg PROPERTIES OUTPUT_NAME lodos_fg)
# layer exports vkGetInstanceProcAddr: bind own symbols locally, else they resolve to libvulkan trampolines (recursion via device_select)
target_link_options(lodos_fg PRIVATE -Wl,-Bsymbolic)
# Keep the build-tree manifest usable by tests and development runs.
set(LODOS_FG_LIBRARY_PATH "./liblodos_fg.so")
configure_file(lodos_fg.json.in lodos_fg.json @ONLY)
# Installed manifests use an absolute path so the Vulkan loader can find the
# layer regardless of its current working directory.
set(LODOS_FG_LIBRARY_PATH "${CMAKE_INSTALL_FULL_LIBDIR}/liblodos_fg.so")
configure_file(lodos_fg.json.in lodos_fg-install.json @ONLY)
install(TARGETS lodos_fg LIBRARY DESTINATION ${CMAKE_INSTALL_LIBDIR})
install(FILES ${CMAKE_CURRENT_BINARY_DIR}/lodos_fg-install.json
        DESTINATION ${CMAKE_INSTALL_DATADIR}/vulkan/explicit_layer.d
        RENAME lodos_fg.json)
add_executable(present_headless test/present_headless.c)
target_include_directories(present_headless PRIVATE ${VULKAN_INCLUDE_DIR})
target_link_libraries(present_headless PRIVATE ${VULKAN_LIBRARY} PNG::PNG)
