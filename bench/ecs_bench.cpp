// Smoke benchmarks: integrate velocity into position through an ECS view.

#include <benchmark/registration.h>
#include <benchmark/state.h>
#include <benchmark/utils.h>

#include <cstdint>

#include "engine/ecs/core/ecs.h"
#include "engine/ecs/core/types.h"

namespace engine {

namespace {

/// Benchmark component: a position, in metres.
struct Position {
  float x{0.0F};
  float y{0.0F};
  float z{0.0F};
};

/// Benchmark component: a velocity, in metres per second.
struct Velocity {
  float x{1.0F};
  float y{1.0F};
  float z{1.0F};
};

/// Time step of one integration pass, in seconds.
constexpr float kDt = 1.0F / 60.0F;

/**
 * @brief Times one `View<Position, Velocity>` pass over `range(0)` entities.
 *
 * Every entity has both components, so the view visits all of them. The
 * count must stay below kMaxEntities.
 */
auto IterateEngineEcs(benchmark::State& state) -> void {
  Ecs ecs;
  ecs.RegisterComponent<Position>();
  ecs.RegisterComponent<Velocity>();
  const int64_t count = state.range(0);
  for (int64_t i = 0; i < count; ++i) {
    const Entity entity = ecs.CreateEntity();
    ecs.AddComponent(entity, Position{});
    ecs.AddComponent(entity, Velocity{});
  }

  for ([[maybe_unused]] auto iteration : state) {
    ecs.View<Position, Velocity>().ForEach(
        [](Entity /*entity*/, Position& position,
           const Velocity& velocity) -> void {
          position.x += velocity.x * kDt;
          position.y += velocity.y * kDt;
          position.z += velocity.z * kDt;
        });
    benchmark::ClobberMemory();
  }
  state.SetItemsProcessed(state.iterations() * count);
}

}  // namespace

// NOLINTNEXTLINE(cppcoreguidelines-avoid-non-const-global-variables,cert-err58-cpp)
BENCHMARK(IterateEngineEcs)->Arg(1024)->Arg(4096);

}  // namespace engine
