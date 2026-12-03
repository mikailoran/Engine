# Runtime targets: renderer, physics, assets, scenes, game, launcher, editor.
# Included only with ENGINE_BUILD_RUNTIME; needs the bgfx.cmake submodule and
# network access (Jolt). Paths resolve against the top-level source directory.

# --- bgfx -------------------------------------------------------------------
# Fail explicitly on unfetched submodules.
if(NOT EXISTS ${CMAKE_CURRENT_SOURCE_DIR}/third_party/bgfx.cmake/CMakeLists.txt)
  message(FATAL_ERROR
    "third_party/bgfx.cmake is empty. Run:\n"
    "  git submodule update --init --recursive")
endif()
# The eval branch drops assets/ (kept in history)
if(NOT EXISTS ${CMAKE_CURRENT_SOURCE_DIR}/assets)
  message(FATAL_ERROR
    "assets/ is absent on this branch. Restore it with:\n"
    "  git checkout \"$(git rev-list -n 1 HEAD -- assets)~1\" -- assets")
endif()

# Opt-in bgfx samples; each builds only by name (e.g. example-01-cubes)
option(ENGINE_BGFX_EXAMPLES "Define bgfx's example targets (built only on request)" OFF)
set(BGFX_BUILD_EXAMPLES ${ENGINE_BGFX_EXAMPLES} CACHE BOOL "" FORCE)
# example-common builds only for bgfx's own tools (texturev); the
# engine compiles the few helpers it uses itself (bgfx_helpers below)
set(BGFX_BUILD_EXAMPLE_COMMON ON CACHE BOOL "" FORCE)
# Tools stay ON for shaderc, and the wrapper ties example-common to them
set(BGFX_BUILD_TOOLS ON CACHE BOOL "" FORCE)
# Meshes load as glTF at runtime (ADR 0010), so geometryc is unused
set(BGFX_BUILD_TOOLS_GEOMETRY OFF CACHE BOOL "" FORCE)
# bin2c is unused, and the vendored bx omits its tools/
set(BGFX_BUILD_TOOLS_BIN2C OFF CACHE BOOL "" FORCE)
# Also defines bx, from BX_DIR (set by the top-level CMakeLists.txt)
add_subdirectory(third_party/bgfx.cmake SYSTEM)

# --- nlohmann/json ----------------------------------------------------------
# Vendored v3.12.0 single header
add_library(nlohmann_json INTERFACE)
target_include_directories(nlohmann_json SYSTEM INTERFACE
  ${CMAKE_CURRENT_SOURCE_DIR}/third_party/nlohmann_json/include)
add_library(nlohmann_json::nlohmann_json ALIAS nlohmann_json)

# --- Jolt Physics -----------------------------------------------------------
include(FetchContent)
FetchContent_Declare(JoltPhysics
  URL https://github.com/jrouwe/JoltPhysics/archive/refs/tags/v5.6.0.tar.gz
  URL_HASH SHA256=6e069ee0172478cc78182047aac87e5310ba14a67a53348ae14cc37801fd3f8e
  DOWNLOAD_EXTRACT_TIMESTAMP TRUE
  SOURCE_SUBDIR Build
  SYSTEM)
# LTO on Jolt alone breaks the Release link of a non-LTO engine
set(INTERPROCEDURAL_OPTIMIZATION OFF CACHE BOOL "" FORCE)
# GPU/CPU compute only serves Jolt's hair simulation
set(JPH_USE_VK OFF CACHE BOOL "" FORCE)
set(JPH_USE_CPU_COMPUTE OFF CACHE BOOL "" FORCE)
FetchContent_MakeAvailable(JoltPhysics)

# --- Physics ----------------------------------------------------------------
# PhysicsWorld's headers are Jolt-free; PRIVATE keeps Jolt's include paths and
# JPH_* defines out of every target that links this.
add_library(engine_physics STATIC
  src/engine/util/handle.h
  src/engine/physics/body_handle.h
  src/engine/physics/character_handle.h
  src/engine/physics/collision_mesh_handle.h
  src/engine/physics/hitbox_handle.h
  src/engine/physics/jolt_runtime.h
  src/engine/physics/jolt_runtime.cpp
  src/engine/physics/layers.h
  src/engine/physics/layers.cpp
  src/engine/physics/physics_world.h
  src/engine/physics/shape.h
  src/engine/physics/physics_world.cpp)

target_include_directories(engine_physics PUBLIC ${CMAKE_CURRENT_SOURCE_DIR}/src)
target_link_libraries(engine_physics PUBLIC bx PRIVATE Jolt)
target_compile_options(engine_physics PRIVATE -Wall -Wextra -Wpedantic)

set_target_properties(engine_physics PROPERTIES
  CXX_STANDARD 20
  CXX_STANDARD_REQUIRED ON
  CXX_EXTENSIONS OFF
)

# --- Physics system ---------------------------------------------------------
# The ECS side of physics. Needs no bgfx, so physics_tests can link it without
# example-common.
add_library(engine_physics_system STATIC
  src/engine/ecs/systems/physics_system.h
  src/engine/ecs/systems/physics_system.cpp
  src/engine/ecs/systems/physics_query.h
  src/engine/ecs/systems/physics_query.cpp)

target_link_libraries(engine_physics_system PUBLIC ecs_core engine_physics)
target_compile_options(engine_physics_system PRIVATE -Wall -Wextra -Wpedantic)

set_target_properties(engine_physics_system PROPERTIES
  CXX_STANDARD 20
  CXX_STANDARD_REQUIRED ON
  CXX_EXTENSIONS OFF
)

# --- Assets -----------------------------------------------------------------
# cgltf's implementation, from a file generated outside src/ so linting never
# analyzes vendored code.
file(CONFIGURE OUTPUT ${CMAKE_CURRENT_BINARY_DIR}/cgltf_impl.cpp
  CONTENT "#define CGLTF_IMPLEMENTATION\n#include <cgltf/cgltf.h>\n")
add_library(engine_cgltf STATIC ${CMAKE_CURRENT_BINARY_DIR}/cgltf_impl.cpp)
target_include_directories(engine_cgltf SYSTEM PUBLIC ${BGFX_DIR}/3rdparty)

# glTF read into CPU-side mesh data. Needs no bgfx, so asset_tests can load
# every asset. cgltf stays PRIVATE: its types never leave the reader.
add_library(engine_assets STATIC
  src/engine/resource/cpu_mesh.h
  src/engine/resource/gltf_reader.h
  src/engine/resource/gltf_reader.cpp
  src/engine/resource/gltf_document.h
  src/engine/resource/gltf_document.cpp
  src/engine/resource/gltf_geometry.h
  src/engine/resource/gltf_geometry.cpp
  src/engine/resource/gltf_materials.h
  src/engine/resource/gltf_materials.cpp
  src/engine/resource/gltf_skin.h
  src/engine/resource/gltf_skin.cpp
  src/engine/resource/bone_parts.h
  src/engine/resource/bone_parts.cpp)

target_include_directories(engine_assets PUBLIC ${CMAKE_CURRENT_SOURCE_DIR}/src)
# bimg decodes PNG/JPEG; bimg_encode only for imageGenerateMips
target_link_libraries(engine_assets PUBLIC bx
  PRIVATE engine_cgltf bimg bimg_decode bimg_encode)
target_compile_options(engine_assets PRIVATE -Wall -Wextra -Wpedantic)

set_target_properties(engine_assets PROPERTIES
  CXX_STANDARD 20
  CXX_STANDARD_REQUIRED ON
  CXX_EXTENSIONS OFF
)

# --- Runtime layout ---------------------------------------------------------
# Everything loaded at runtime is generated, and it is emitted here, beside the
# executable. The app then derives its asset root from its own location
# (src/engine/platform/asset_root.cpp) instead of a path fixed at build time,
# so the build tree is relocatable and the working directory does not matter.
#
# Pinned explicitly rather than relying on the default being
# CMAKE_CURRENT_BINARY_DIR: the shader and mesh outputs below have to name the
# same directory, and a single-config generator is assumed (a multi-config one
# would put the executable in a per-config subdirectory).
set(ENGINE_RUNTIME_DIR ${CMAKE_BINARY_DIR})

# --- bgfx helpers -----------------------------------------------------------
# The parts of bgfx's example code the engine uses. bgfx_utils.cpp still calls
# entry::getFileReader/getAllocator; src/engine/platform/bgfx_file_access.cpp
# defines them. The source lists bgfx.cmake builds are scoped to its
# directory, so they are globbed again here.
set(BGFX_EXAMPLES_COMMON_DIR ${BGFX_DIR}/examples/common)
file(GLOB MESHOPTIMIZER_SOURCES ${BGFX_DIR}/3rdparty/meshoptimizer/src/*.cpp)
file(GLOB DEAR_IMGUI_SOURCES ${BGFX_DIR}/3rdparty/dear-imgui/*.cpp)

add_library(bgfx_helpers STATIC
  ${BGFX_EXAMPLES_COMMON_DIR}/bgfx_utils.cpp
  ${BGFX_EXAMPLES_COMMON_DIR}/debugdraw/debugdraw.cpp
  ${MESHOPTIMIZER_SOURCES})
target_include_directories(bgfx_helpers SYSTEM PUBLIC
  ${BGFX_EXAMPLES_COMMON_DIR} ${BGFX_DIR}/3rdparty)
target_link_libraries(bgfx_helpers PUBLIC bgfx bx bimg bimg_decode)

# bgfx's ImGui renderer and Dear ImGui, for the game's devtools only
add_library(bgfx_imgui STATIC
  ${BGFX_EXAMPLES_COMMON_DIR}/imgui/imgui.cpp
  ${DEAR_IMGUI_SOURCES})
target_link_libraries(bgfx_imgui PUBLIC bgfx_helpers)

# --- Engine runtime ---------------------------------------------------------
# Everything in src/engine/ that the smaller libraries above don't cover:
# rendering, assets, scenes and the Engine class hosts drive.
add_library(engine_runtime STATIC
  src/engine/engine.h
  src/engine/engine.cpp
  src/engine/bgfx_context.h
  src/engine/bgfx_context.cpp
  src/engine/ecs/components/camera.h
  src/engine/ecs/components/character_body.h
  src/engine/ecs/components/character_link.h
  src/engine/ecs/components/collider.h
  src/engine/ecs/components/lifetime.h
  src/engine/ecs/components/name.h
  src/engine/ecs/components/physics_link.h
  src/engine/ecs/components/renderable.h
  src/engine/ecs/components/directional_light.h
  src/engine/ecs/components/rigid_body.h
  src/engine/ecs/components/sky.h
  src/engine/ecs/components/transform.h
  src/engine/ecs/systems/debug_draw_system.h
  src/engine/ecs/systems/debug_draw_system.cpp
  src/engine/ecs/systems/hud_system.h
  src/engine/ecs/systems/hud_system.cpp
  src/engine/hud/crosshair.h
  src/engine/ecs/systems/lifetime_system.h
  src/engine/ecs/systems/lifetime_system.cpp
  src/engine/ecs/systems/lighting_system.h
  src/engine/ecs/systems/lighting_system.cpp
  src/engine/ecs/systems/render_system.h
  src/engine/ecs/systems/render_system.cpp
  src/engine/ecs/systems/shadow_system.h
  src/engine/ecs/systems/shadow_system.cpp
  src/engine/ecs/systems/sky_system.h
  src/engine/ecs/systems/sky_system.cpp
  src/engine/resource/gpu_mesh.h
  src/engine/resource/gpu_mesh.cpp
  src/engine/resource/mesh_handle.h
  src/engine/resource/asset_registry.h
  src/engine/resource/asset_registry.cpp
  src/engine/platform/asset_root.h
  src/engine/platform/asset_root.cpp
  src/engine/platform/bgfx_file_access.h
  src/engine/platform/bgfx_file_access.cpp
  src/engine/platform/frame_context.h
  src/engine/platform/input.h
  src/engine/platform/native_surface.h
  src/engine/platform/screen.h
  src/engine/scene/scene_loader.h
  src/engine/scene/scene_loader.cpp
  src/engine/scene/builtin_loaders.h
  src/engine/scene/builtin_loaders.cpp
  src/engine/scene/json_read.h
  src/engine/scene/picking.h
  src/engine/scene/picking.cpp)

# bgfx_helpers publicly carries bgfx, bx and bimg with their include
# directories, which engine headers need.
target_link_libraries(engine_runtime PUBLIC bgfx_helpers ecs_core engine_math
  engine_physics engine_physics_system engine_assets
  nlohmann_json::nlohmann_json)

target_compile_options(engine_runtime PRIVATE -Wall -Wextra -Wpedantic)

set_target_properties(engine_runtime PROPERTIES
  CXX_STANDARD 20
  CXX_STANDARD_REQUIRED ON
  CXX_EXTENSIONS OFF
)

# --- Game logic -------------------------------------------------------------
# Gameplay components and systems, shared by the game and later the editor.
# Never SDL, ImGui or devtools.
add_library(game_logic STATIC
  src/game/health.h
  src/game/game_logic.h
  src/game/game_logic.cpp
  src/game/game_session.h
  src/game/game_session.cpp
  src/game/player.h
  src/game/player_system.h
  src/game/player_system.cpp
  src/game/weapon.h
  src/game/shooting_system.h
  src/game/shooting_system.cpp
  src/game/enemy_spawning.h
  src/game/enemy_spawning.cpp)

target_link_libraries(game_logic PUBLIC engine_runtime)

target_compile_options(game_logic PRIVATE -Wall -Wextra -Wpedantic)

set_target_properties(game_logic PROPERTIES
  CXX_STANDARD 20
  CXX_STANDARD_REQUIRED ON
  CXX_EXTENSIONS OFF
)

# --- Launcher ---------------------------------------------------------------
# The host: window, input, devtools and the frame loop around Engine.
add_executable(launcher src/launcher/main.cpp
  src/launcher/standalone_host.h
  src/launcher/standalone_host.cpp
  src/launcher/window.h
  src/launcher/window.cpp
  src/devtools/selected.h
  src/devtools/fly_camera_system.cpp
  src/devtools/fly_camera_system.h
  src/devtools/selection_system.h
  src/devtools/selection_system.cpp
  src/devtools/ui.h
  src/devtools/ui.cpp)

find_package(SDL3 CONFIG REQUIRED)
target_link_libraries(launcher PRIVATE game_logic engine_runtime bgfx_imgui
  SDL3::SDL3)

target_compile_options(launcher PRIVATE -Wall -Wextra -Wpedantic)

# Set as target properties rather than directory-level CMAKE_CXX_* variables, so
# the choice cannot reach anything add_subdirectory() pulls in. bgfx.cmake sets
# its own standard regardless, but this keeps the two independent.
#
# Not target_compile_features(cxx_std_20): that only requires a *minimum*, and
# GCC 16 already defaults to C++20, so CMake emitted no -std flag at all and
# CXX_EXTENSIONS OFF was silently ignored. CXX_STANDARD with STANDARD_REQUIRED
# emits the flag unconditionally, which is what turns extensions off.
set_target_properties(launcher PROPERTIES
  CXX_STANDARD 20
  CXX_STANDARD_REQUIRED ON
  CXX_EXTENSIONS OFF
  RUNTIME_OUTPUT_DIRECTORY ${ENGINE_RUNTIME_DIR}
)

# --- Shaders ----------------------------------------------------------------
# bgfxToolUtils.cmake defines bgfx_compile_shaders(). Included explicitly rather
# than relying on the wrapper having pulled it in; the file is guarded against
# double inclusion.
include(${CMAKE_CURRENT_SOURCE_DIR}/third_party/bgfx.cmake/cmake/bgfxToolUtils.cmake)

# INCLUDE_DIRS is mandatory here: bgfx_compile_shaders passes an undefined
# BGFX_SHADER_INCLUDE_PATH, so bgfx/src -- which holds bgfx_shader.sh -- has to
# be named or #include <bgfx_shader.sh> cannot resolve.
set(BGFX_SHADER_DIR ${CMAKE_CURRENT_SOURCE_DIR}/third_party/bgfx.cmake/bgfx/src)

# Output lands in <OUTPUT_DIR>/<profile>/<name>.sc.bin, matching the layout
# loadShader expects: shaders/spirv/, shaders/glsl/, shaders/essl/. Emitted under
# ENGINE_RUNTIME_DIR so it sits beside the executable, which is where the app's
# asset root points. bgfx_compile_shaders mkdirs each profile directory itself.
bgfx_compile_shaders(
  TYPE VERTEX
  SHADERS ${CMAKE_CURRENT_SOURCE_DIR}/src/engine/shaders/vs_mesh.sc
  ${CMAKE_CURRENT_SOURCE_DIR}/src/engine/shaders/vs_sky.sc
  ${CMAKE_CURRENT_SOURCE_DIR}/src/engine/shaders/vs_shadow.sc
  ${CMAKE_CURRENT_SOURCE_DIR}/src/engine/shaders/vs_hud.sc
  VARYING_DEF ${CMAKE_CURRENT_SOURCE_DIR}/src/engine/shaders/varying.def.sc
  OUTPUT_DIR ${ENGINE_RUNTIME_DIR}/shaders
  INCLUDE_DIRS ${BGFX_SHADER_DIR}
  OUT_FILES_VAR VS_OUTPUTS
)

bgfx_compile_shaders(
  TYPE FRAGMENT
  SHADERS ${CMAKE_CURRENT_SOURCE_DIR}/src/engine/shaders/fs_mesh.sc
  ${CMAKE_CURRENT_SOURCE_DIR}/src/engine/shaders/fs_sky.sc
  ${CMAKE_CURRENT_SOURCE_DIR}/src/engine/shaders/fs_shadow.sc
  ${CMAKE_CURRENT_SOURCE_DIR}/src/engine/shaders/fs_hud.sc
  VARYING_DEF ${CMAKE_CURRENT_SOURCE_DIR}/src/engine/shaders/varying.def.sc
  OUTPUT_DIR ${ENGINE_RUNTIME_DIR}/shaders
  INCLUDE_DIRS ${BGFX_SHADER_DIR}
  OUT_FILES_VAR FS_OUTPUTS
)

# add_custom_command outputs are only built when a target depends on them.
# bgfx_compile_shaders tracks only each source, so add the includes
foreach(SHADER_OUTPUT IN LISTS FS_OUTPUTS)
  # The first profile's output names each shader's command
  if(SHADER_OUTPUT MATCHES "/spirv/fs_mesh\\.sc\\.bin$")
    add_custom_command(OUTPUT ${SHADER_OUTPUT} APPEND
      DEPENDS ${CMAKE_CURRENT_SOURCE_DIR}/src/engine/shaders/shadow.sh
      ${CMAKE_CURRENT_SOURCE_DIR}/src/engine/shaders/tonemap.sh)
  elseif(SHADER_OUTPUT MATCHES "/spirv/fs_sky\\.sc\\.bin$")
    add_custom_command(OUTPUT ${SHADER_OUTPUT} APPEND
      DEPENDS ${CMAKE_CURRENT_SOURCE_DIR}/src/engine/shaders/tonemap.sh)
  endif()
endforeach()

add_custom_target(shaders DEPENDS ${VS_OUTPUTS} ${FS_OUTPUTS})
add_dependencies(launcher shaders)

# --- Meshes and levels ------------------------------------------------------
# glTF loads as authored (ADR 0010), so the files are only copied beside the
# executable; edits recopy on build.
set(ENGINE_GLTF_ASSETS
  meshes/plane.glb
  meshes/cube.glb
  meshes/sphere.glb
  meshes/cylinder.glb
  meshes/beam.glb
  meshes/cone.glb
  meshes/torus.glb
  meshes/bunny.glb
  meshes/uv_cube.glb
  meshes/characters/Male_Casual.glb
  levels/level01.glb
  levels/level02.glb
  levels/kenney_prototype_01.glb
)

set(ENGINE_GLTF_OUTPUTS "")
foreach(asset IN LISTS ENGINE_GLTF_ASSETS)
  set(asset_src ${CMAKE_CURRENT_SOURCE_DIR}/assets/${asset})
  set(asset_out ${ENGINE_RUNTIME_DIR}/assets/${asset})
  get_filename_component(asset_dir ${asset_out} DIRECTORY)
  add_custom_command(
    OUTPUT ${asset_out}
    COMMAND ${CMAKE_COMMAND} -E make_directory ${asset_dir}
    COMMAND ${CMAKE_COMMAND} -E copy_if_different ${asset_src} ${asset_out}
    MAIN_DEPENDENCY ${asset_src}
  )
  list(APPEND ENGINE_GLTF_OUTPUTS ${asset_out})
endforeach()
add_custom_target(meshes DEPENDS ${ENGINE_GLTF_OUTPUTS})
add_dependencies(launcher meshes)

# --- Scenes -----------------------------------------------------------------
# Scene files are copied beside the executable; edits recopy on build.
set(ENGINE_SCENE_DIR ${ENGINE_RUNTIME_DIR}/assets/scenes)

# Base names of the scene files to copy
set(ENGINE_SCENES
  debug
  level01
  level02
  kenney_prototype_01
)

set(ENGINE_SCENE_OUTPUTS "")
foreach(scene IN LISTS ENGINE_SCENES)
  set(scene_src ${CMAKE_CURRENT_SOURCE_DIR}/assets/scenes/${scene}.json)
  set(scene_out ${ENGINE_SCENE_DIR}/${scene}.json)
  add_custom_command(
    OUTPUT ${scene_out}
    COMMAND ${CMAKE_COMMAND} -E make_directory ${ENGINE_SCENE_DIR}
    COMMAND ${CMAKE_COMMAND} -E copy_if_different ${scene_src} ${scene_out}
    MAIN_DEPENDENCY ${scene_src}
  )
  list(APPEND ENGINE_SCENE_OUTPUTS ${scene_out})
endforeach()

# Prefab files, relative to assets/prefabs/, copied the same way
set(ENGINE_PREFABS
  enemy.json
  player.json
)

foreach(prefab IN LISTS ENGINE_PREFABS)
  set(prefab_src ${CMAKE_CURRENT_SOURCE_DIR}/assets/prefabs/${prefab})
  set(prefab_out ${ENGINE_RUNTIME_DIR}/assets/prefabs/${prefab})
  get_filename_component(prefab_dir ${prefab_out} DIRECTORY)
  add_custom_command(
    OUTPUT ${prefab_out}
    COMMAND ${CMAKE_COMMAND} -E make_directory ${prefab_dir}
    COMMAND ${CMAKE_COMMAND} -E copy_if_different ${prefab_src} ${prefab_out}
    MAIN_DEPENDENCY ${prefab_src}
  )
  list(APPEND ENGINE_SCENE_OUTPUTS ${prefab_out})
endforeach()
add_custom_target(scenes DEPENDS ${ENGINE_SCENE_OUTPUTS})
add_dependencies(launcher scenes)

# --- Qt Editor --------------------------------------------------------------
option(ENGINE_BUILD_EDITOR "Build the Qt scene editor" ON)
if(ENGINE_BUILD_EDITOR)
  # Widgets brings in Core and Gui
  find_package(Qt6 6.9 REQUIRED COMPONENTS Widgets)

  add_executable(editor
    src/editor/main.cpp
    src/editor/main_window.h
    src/editor/main_window.cpp
    src/editor/viewport_window.h
    src/editor/viewport_window.cpp
    src/editor/entity_list_model.h
    src/editor/entity_list_model.cpp
    src/editor/inspector_widget.h
    src/editor/inspector_widget.cpp
    src/editor/transform_panel.h
    src/editor/transform_panel.cpp)
  target_link_libraries(editor PRIVATE game_logic engine_runtime Qt6::Widgets)

  target_compile_options(editor PRIVATE -Wall -Wextra -Wpedantic)
  # Scenes open from the source tree, so edits show without a rebuild
  target_compile_definitions(editor PRIVATE
    EDITOR_SCENE_DIR="${CMAKE_CURRENT_SOURCE_DIR}/assets/scenes")
  set_target_properties(editor PROPERTIES
    CXX_STANDARD 20
    CXX_STANDARD_REQUIRED ON
    CXX_EXTENSIONS OFF
    AUTOMOC ON
    RUNTIME_OUTPUT_DIRECTORY ${ENGINE_RUNTIME_DIR}
  )
  add_dependencies(editor shaders meshes scenes)
endif()

