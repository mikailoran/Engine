cmake_minimum_required(VERSION 3.25)
project(engine LANGUAGES C CXX)

# Build build/compile_commands.json for clangd and clang-tidy.
set(CMAKE_EXPORT_COMPILE_COMMANDS ON)

# No RTTI anywhere; directory-wide so every dependency below inherits it
add_compile_options($<$<COMPILE_LANGUAGE:CXX>:-fno-rtti>)

# --- Build scope -------------------------------------------------------------
# Off: ECS and math only, all vendored. On: also cmake/runtime.cmake, which
# needs the bgfx.cmake submodule and network access (Jolt)
option(ENGINE_BUILD_RUNTIME
  "Build the renderer, game, launcher and editor (needs bgfx and network)" OFF)

# --- bx ---------------------------------------------------------------------
# One bx for both scopes: the vendored copy (bgfx.cmake submodule's commit)
set(BX_DIR ${CMAKE_CURRENT_SOURCE_DIR}/third_party/bx CACHE STRING "" FORCE)
if(NOT ENGINE_BUILD_RUNTIME)
  # bgfx.cmake's bx script, vendored; the runtime gets bx from bgfx.cmake
  include(third_party/cmake/bx.cmake)
  # Consumers see bx's headers as system ones, as under add_subdirectory(SYSTEM)
  set_target_properties(bx PROPERTIES SYSTEM ON)
endif()

# --- ECS core ---------------------------------------------------------------
add_library(ecs_core STATIC
  src/engine/ecs/core/ecs.cpp
  src/engine/ecs/core/entity_manager.cpp
  src/engine/ecs/core/component_array.h
  src/engine/ecs/core/component_manager.h
  src/engine/ecs/core/ecs.h
  src/engine/ecs/core/entity_manager.h
  src/engine/ecs/core/types.h
  src/engine/ecs/core/view.h)

# PUBLIC so both engine and the tests can #include "ecs/core/ecs.h".
target_include_directories(ecs_core PUBLIC ${CMAKE_CURRENT_SOURCE_DIR}/src)

target_compile_options(ecs_core PRIVATE -Wall -Wextra -Wpedantic)

set_target_properties(ecs_core PROPERTIES
  CXX_STANDARD 20
  CXX_STANDARD_REQUIRED ON
  CXX_EXTENSIONS OFF
)

# --- Math -------------------------------------------------------------------
# Rotation conventions shared by rendering, scenes and physics, and shadow
# fitting. A library so
# math_tests can link it without the engine.
add_library(engine_math STATIC
  src/engine/math/rotation.cpp
  src/engine/math/rotation.h
  src/engine/math/shadow_fit.cpp
  src/engine/math/shadow_fit.h
  src/engine/math/vector.h)

target_include_directories(engine_math PUBLIC ${CMAKE_CURRENT_SOURCE_DIR}/src)
target_link_libraries(engine_math PUBLIC bx)
target_compile_options(engine_math PRIVATE -Wall -Wextra -Wpedantic)

set_target_properties(engine_math PROPERTIES
  CXX_STANDARD 20
  CXX_STANDARD_REQUIRED ON
  CXX_EXTENSIONS OFF
)

# --- Comparison ECS libraries ----------------------------------------------
# Vendored EnTT v4.0.0 (headers) and flecs v4.2.0 (amalgamated C), as baselines
add_library(entt INTERFACE)
target_include_directories(entt SYSTEM INTERFACE
  ${CMAKE_CURRENT_SOURCE_DIR}/third_party/entt/src)
target_compile_features(entt INTERFACE cxx_std_20)

# Built only when something links it
add_library(flecs STATIC EXCLUDE_FROM_ALL
  third_party/flecs/distr/flecs.c)
target_include_directories(flecs SYSTEM PUBLIC
  ${CMAKE_CURRENT_SOURCE_DIR}/third_party/flecs/distr)
find_package(Threads REQUIRED)
target_link_libraries(flecs PRIVATE Threads::Threads m)
# Vendored C: its warnings aren't ours to fix (SYSTEM covers headers only)
target_compile_options(flecs PRIVATE -w)

# --- Runtime ----------------------------------------------------------------
if(ENGINE_BUILD_RUNTIME)
  include(cmake/runtime.cmake)
endif()

# --- Tests ------------------------------------------------------------------
option(ENGINE_BUILD_TESTS "Build the unit tests" ON)
if(ENGINE_BUILD_TESTS)
  enable_testing()
  # Vendored googletest v1.15.2, gtest only
  set(BUILD_GMOCK OFF CACHE BOOL "" FORCE)
  set(INSTALL_GTEST OFF CACHE BOOL "" FORCE)
  add_subdirectory(third_party/googletest SYSTEM)
  add_subdirectory(tests)
endif()

# --- Benchmarks -------------------------------------------------------------
option(ENGINE_BUILD_BENCHMARKS "Build the benchmarks" ON)
if(ENGINE_BUILD_BENCHMARKS)
  # Vendored Google Benchmark v1.10.0, library only
  set(BENCHMARK_ENABLE_TESTING OFF CACHE BOOL "" FORCE)
  set(BENCHMARK_ENABLE_INSTALL OFF CACHE BOOL "" FORCE)
  set(BENCHMARK_ENABLE_WERROR OFF CACHE BOOL "" FORCE)
  add_subdirectory(third_party/benchmark SYSTEM)
  add_subdirectory(bench)
endif()

# --- Git hooks --------------------------------------------------------------
option(ENGINE_INSTALL_GIT_HOOKS "Point git's core.hooksPath at .githooks" ON)

# Skipped outside a git checkout (a tarball export, say) and when this project
# is consumed as a subproject -- neither has hooks to install. The top-level
# test is spelled out rather than using PROJECT_IS_TOP_LEVEL, which needs 3.21.
if(ENGINE_INSTALL_GIT_HOOKS
  AND EXISTS ${CMAKE_CURRENT_SOURCE_DIR}/.git
  AND CMAKE_SOURCE_DIR STREQUAL CMAKE_CURRENT_SOURCE_DIR)
  find_package(Git QUIET)
  if(NOT GIT_FOUND)
    message(STATUS "git not found -- leaving core.hooksPath unset")
  else()
    # Read the current hooksPath value first so an explicit local override is not 
    # rewritten on every reconfigure.
    execute_process(
      COMMAND ${GIT_EXECUTABLE} config --get core.hooksPath
      WORKING_DIRECTORY ${CMAKE_CURRENT_SOURCE_DIR}
      OUTPUT_VARIABLE ENGINE_CURRENT_HOOKS_PATH
      OUTPUT_STRIP_TRAILING_WHITESPACE
      ERROR_QUIET)

    if(ENGINE_CURRENT_HOOKS_PATH STREQUAL ".githooks")
      message(STATUS "git hooks already active (core.hooksPath=.githooks)")
    elseif(NOT ENGINE_CURRENT_HOOKS_PATH STREQUAL "")
      message(WARNING
        "core.hooksPath is set to '${ENGINE_CURRENT_HOOKS_PATH}', not "
        ".githooks -- leaving it alone. The unit-test hooks will not run. "
        "Set it manually or configure with -DENGINE_INSTALL_GIT_HOOKS=OFF to "
        "silence this.")
    else()
      execute_process(
        COMMAND ${GIT_EXECUTABLE} config core.hooksPath .githooks
        WORKING_DIRECTORY ${CMAKE_CURRENT_SOURCE_DIR}
        RESULT_VARIABLE ENGINE_HOOKS_RESULT)
      if(ENGINE_HOOKS_RESULT EQUAL 0)
        message(STATUS "git hooks installed: core.hooksPath=.githooks")
      else()
        message(WARNING "failed to set core.hooksPath -- hooks will not run")
      endif()
    endif()
  endif()
endif()