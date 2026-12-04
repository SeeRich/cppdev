# cppdev

A slim, multi-stage, multi-arch (`linux/amd64` + `linux/arm64`) C++26 development toolchain Docker image based on `ubuntu:24.04`.

Published on Docker Hub as [`seerich/cppdev`](https://hub.docker.com/r/seerich/cppdev).

## Included Tools

| Component | Version | Details |
| --- | --- | --- |
| **GCC / G++** | `16.2.0` | C/C++, C++26 with P2996 `-freflection`, `libstdc++` (modules, sanitizers, GDB pretty-printers) |
| **LLVM / Clang** | `23.1.7` | Shared `libLLVM.so` + `libclang-cpp.so`; defaults to `lld`, `libc++` (with modules), `compiler-rt` (builtins + sanitizers), `libunwind`, `openmp` |
| **Clang / LLVM Tools** | `23.1.7` | `clang-tidy`, `clang-format`, `clangd`, `clang-scan-deps`, `lld`, `llvm-ar`, `llvm-ranlib`, `llvm-cov`, `llvm-cxxfilt`, `llvm-nm`, `llvm-objcopy`, `llvm-strip`, `llvm-objdump`, `llvm-profdata`, `llvm-symbolizer` |
| **include-what-you-use** | `clang_23` | Header analysis tool built against Clang 23 |
| **CMake** | `4.5.1` | `cmake`, `ctest`, `cpack` |
| **Ninja** | `1.13.2` | Fast build generator |
| **mold** | `3.0.0` | High-speed linker (`-fuse-ld=mold`) |
| **Valgrind** | `3.28.0` | Memory checker paired with `libc6-dbg` |
| **Cppcheck** | `2.22.0` | Static analyzer built with matchcompiler enabled |
| **Base utilities** | Ubuntu 24.04 | `make`, `git`, `binutils`, `libc6-dev`, `libc6-dbg`, `ca-certificates` |

`CC` and `CXX` default to `/usr/local/bin/clang` and `/usr/local/bin/clang++` (`cc`/`c++` symlinked accordingly). Use `gcc`/`g++` explicitly to select GCC 16.

## Quick Start

### Pull from Docker Hub

```sh
docker pull seerich/cppdev:latest
docker run --rm -it \
  --cap-add=SYS_PTRACE --security-opt seccomp=unconfined \
  -v "$PWD:/work" -w /work \
  seerich/cppdev:latest
```

### Build and Run Locally

Prerequisites: Docker (with BuildKit) and [`just`](https://github.com/casey/just).

```sh
just docker-build   # build cppdev:latest for your host architecture (logs to build.log)
just docker-run     # start an interactive shell in /work with ./example mounted
just docker-test    # non-interactive build, run, linter, Valgrind, and CMake/Ninja/mold check
```

### Building the C++26 Example Inside the Container

[`example/main.cpp`](example/main.cpp) exercises C++26 features on both GCC 16 and Clang 23 (pack indexing, unnamed placeholders, `= delete("reason")`, user-generated `static_assert`, `<numeric>` saturating math, `<print>`, and P2996 reflection on GCC 16 via `-freflection` + `<meta>`).

Run `just docker-run` to enter `/work` (mounted from [`example/`](example/)), then use `make`:

```sh
make            # build both build/main-gcc and build/main-clang
make gcc        # build with g++ -std=c++26 -freflection
make clang      # build with clang++ -std=c++26
make run        # build and run both GCC and Clang binaries
make run-gcc    # build and run GCC binary only
make run-clang  # build and run Clang binary only
make check      # run clang-format --dry-run, clang-tidy, cppcheck, and valgrind
make format     # format main.cpp in-place with clang-format
make clean      # remove build/
```

## Publishing Releases

See [docs/publishing.md](docs/publishing.md) for multi-arch (`linux/amd64` + `linux/arm64`) publishing via GitHub Actions or local two-machine manifest merges.
