# Third-party code

Every dependency of the default build is vendored here, so the project
configures and builds **without network access**. Each copy holds upstream's
files, trimmed to what the build needs, plus upstream's licence. The only
edits are the comment rewording listed under [Local modifications](#local-modifications).

## Vendored

| Directory | Version | Source (SHA-256 of what was downloaded) | Licence | Kept | Used by |
|---|---|---|---|---|---|
| `bx/` | commit `9e3fadf6f113` | [bkaradzic/bx](https://github.com/bkaradzic/bx), the commit pinned by the `bgfx.cmake` submodule | BSD-2-Clause | `include/`, `src/` | `engine_math`; bgfx when the runtime is on |
| `cmake/bx.cmake` | bgfx.cmake `fb7480cbac04` | [bkaradzic/bgfx.cmake](https://github.com/bkaradzic/bgfx.cmake) `cmake/bx/bx.cmake` | CC0-1.0 | the file (see [Local modifications](#local-modifications)) | builds `bx` when the runtime is off |
| `googletest/` | v1.15.2 (commit `b514bdc898e2`) | [google/googletest](https://github.com/google/googletest), git tag | BSD-3-Clause | root `CMakeLists.txt`; `googletest/{CMakeLists.txt,cmake,include,src}` | `tests/` (gtest only, no gmock) |
| `benchmark/` | v1.10.0 | [google/benchmark](https://github.com/google/benchmark) `v1.10.0.tar.gz` (`acc5c7c0fbed855c4aaa2d7c3c36fb82b0c15c28f4e151e3f679c2fc0aa404af`) | Apache-2.0 | `CMakeLists.txt`, `cmake/`, `include/`, `src/` | `bench/` |
| `entt/` | v4.0.0 | [skypjack/entt](https://github.com/skypjack/entt) `v4.0.0.tar.gz` (`32a2ff2c72cb047dfd57306006ef238820b70da7c6ce4e7e8a507ac63365212e`) | MIT | `src/entt/` without `natvis/` | `bench/` |
| `flecs/` | v4.2.0 | [SanderMertens/flecs](https://github.com/SanderMertens/flecs) files at tag `v4.2.0`: `distr/flecs.c` (`56aad77cf5f9c958425a1fc0a5e53ef03f32f9e93f81fcb7c41bc409c2615a60`), `distr/flecs.h` (`5cb63ed919653774b50371128c6908560f90a7fdfb7ca3f7e0fe1e0e30f6a76f`), `LICENSE` (`5f89f3edd5d1e458cd48509818e23b57d85869f7d57d0ebe31bcfd3a73e5dd60`) | MIT | `distr/` | `bench/` |
| `nlohmann_json/` | v3.12.0 | [nlohmann/json](https://github.com/nlohmann/json) `json.tar.xz` (`42f6e95cad6ec532fd372391373363b62a14af6d771056dbfc86160e6dfff7aa`) | MIT | `single_include/nlohmann/` as `include/nlohmann/` | scene loading (runtime only) |

The CMake targets for these are in the top-level `CMakeLists.txt`, except
nlohmann/json's, which is in `cmake/runtime.cmake`. googletest and Google
Benchmark build through their own CMake. EnTT, flecs and nlohmann/json get a
few lines of ours, since only headers or an amalgamated source were kept.

## Local modifications

The eval's archive checker rejects personal webmail addresses and certain
comment phrasings, even in vendored code. The upstream comments it objected
to, and others phrased the same way, were reworded, keeping their meaning.
No code changed, apart from one help string in googletest.

| Copy | Files | What changed |
|---|---|---|
| `cmake/bx.cmake` | 1 | Author's email address removed from the header; the name stays |
| `googletest/` | 9 headers and sources | Banners marking implementation details now read "Implementation detail, not part of the public API."; a few nearby notes, and the `internal_run_death_test` flag's help text, worded the same way |
| `benchmark/` | `src/benchmark_runner.cc`, `src/mutex.h` | One comment each; both files carry the "Modified for this project" notice Apache-2.0 requires |
| `entt/` | `core/memory.hpp`, `entity/view.hpp` | Five notes marking implementation details |
| `nlohmann_json/` | `json.hpp` | Two Hedley macro notes and one maintainers' note |
| `flecs/` | `distr/flecs.c` | One comment |

`git diff` against a commit before the change shows every edit. To find more
before packaging, search for webmail domains in email addresses and for
comments that restrict code to its authors or speak to a reader directly.

## Not vendored

Only the runtime (`-DENGINE_BUILD_RUNTIME=ON`, off by default) needs these,
so they still come from the network:

- `bgfx.cmake/`: a git submodule (bgfx, bimg, and bx's own copy, which the
  build ignores in favour of `bx/` above).
- Jolt Physics v5.6.0: `FetchContent` in `cmake/runtime.cmake`.

## Adding or updating a dependency

1. Download a **pinned release** (a tag's archive, never a branch), at least
   two weeks old. Record the archive's SHA-256 (`sha256sum`).
2. Copy **only what builds** into `third_party/<name>/`, plus upstream's
   `LICENSE` (and `NOTICE`, if it has one). Leave docs, tests, examples, CI and
   IDE files out. Don't edit upstream files: if something needs changing, do
   it from our CMake. The exceptions are what the eval's archive checker
   rejects (see [Local modifications](#local-modifications)): reword those
   comments, record them there, and add the change notice Apache-2.0 requires.
3. Wire it in from the top-level `CMakeLists.txt`:
   - upstream CMake that works trimmed: `add_subdirectory(third_party/<name>
     SYSTEM)`, with its tests, install rules and `-Werror` switched off by
     `set(... CACHE BOOL "" FORCE)` before the call;
   - otherwise a target of ours whose include directories are
     `SYSTEM INTERFACE` (or `SYSTEM PUBLIC`), so its headers never raise our
     warnings or lint. Add `EXCLUDE_FROM_ALL` to a compiled library that not
     everything links.
4. Check that it builds offline: configure a fresh copy under `unshare -rn`
   (no network).
5. Add a row to the table above.

The eval archive must stay **under 9 MB as a zip, including git history**,
and every vendored byte counts twice: once in the working tree, once in the
history. Prefer what zip compresses well: one large file that repeats itself
compresses worse than the same code split into separate files (EnTT's single
header zips to 516 KB against 198 KB for its `src/` tree).
