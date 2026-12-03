// Smoke benchmarks: integrate velocity into position through each ECS's view.

#include <benchmark/registration.h>
#include <benchmark/state.h>
#include <benchmark/utils.h>
#include <flecs.h>

#include <cstdint>
#include <entt/entity/fwd.hpp>
#include <entt/entity/registry.hpp>  // IWYU pragma: keep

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

/// Entity counts every benchmark runs at; below the engine's kMaxEntities.
constexpr int64_t kSmallCount = 1024;
constexpr int64_t kLargeCount = 4096;

/** @brief Advances @p position by one kDt step of @p velocity. */
auto Integrate(Position& position, const Velocity& velocity) -> void {
  position.x += velocity.x * kDt;
  position.y += velocity.y * kDt;
  position.z += velocity.z * kDt;
}

/**
 * @brief Times one engine `View<Position, Velocity>` pass over `range(0)`
 * entities, each with both components.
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
          Integrate(position, velocity);
        });
    benchmark::ClobberMemory();
  }
  state.SetItemsProcessed(state.iterations() * count);
}

/**
 * @brief Times one EnTT `view<Position, const Velocity>` pass over `range(0)`
 * entities, each with both components.
 */
auto IterateEntt(benchmark::State& state) -> void {
  entt::registry registry;
  const int64_t count = state.range(0);
  for (int64_t i = 0; i < count; ++i) {
    const entt::entity entity = registry.create();
    registry.emplace<Position>(entity);
    registry.emplace<Velocity>(entity);
  }

  auto view = registry.view<Position, const Velocity>();
  for ([[maybe_unused]] auto iteration : state) {
    view.each([](Position& position, const Velocity& velocity) -> void {
      Integrate(position, velocity);
    });
    benchmark::ClobberMemory();
  }
  state.SetItemsProcessed(state.iterations() * count);
}

/**
 * @brief Times one flecs `query<Position, const Velocity>` pass over
 * `range(0)` entities, each with both components.
 */
auto IterateFlecs(benchmark::State& state) -> void {
  const flecs::world world;
  const int64_t count = state.range(0);
  for (int64_t i = 0; i < count; ++i) {
    world.entity().set<Position>({}).set<Velocity>({});
  }

  const auto query = world.query<Position, const Velocity>();
  for ([[maybe_unused]] auto iteration : state) {
    query.each([](Position& position, const Velocity& velocity) -> void {
      Integrate(position, velocity);
    });
    benchmark::ClobberMemory();
  }
  state.SetItemsProcessed(state.iterations() * count);
}

}  // namespace

// NOLINTBEGIN(cppcoreguidelines-avoid-non-const-global-variables,cert-err58-cpp)
BENCHMARK(IterateEngineEcs)->Arg(kSmallCount)->Arg(kLargeCount);
BENCHMARK(IterateEntt)->Arg(kSmallCount)->Arg(kLargeCount);
BENCHMARK(IterateFlecs)->Arg(kSmallCount)->Arg(kLargeCount);
// NOLINTEND(cppcoreguidelines-avoid-non-const-global-variables,cert-err58-cpp)

}  // namespace engine
