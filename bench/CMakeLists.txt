# Time with a Release build: Debug numbers say little about optimisations
add_executable(ecs_bench
  ecs_bench.cpp)

target_link_libraries(ecs_bench PRIVATE ecs_core entt flecs
  benchmark::benchmark_main)

target_compile_options(ecs_bench PRIVATE -Wall -Wextra -Wpedantic)

set_target_properties(ecs_bench PROPERTIES
  CXX_STANDARD 20
  CXX_STANDARD_REQUIRED ON
  CXX_EXTENSIONS OFF
)
