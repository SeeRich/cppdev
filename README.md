# cppdev

Slim, multi-stage, multi-arch (`linux/amd64` + `linux/arm64`) C++26 development toolchain Docker image based on `ubuntu:24.04`.

## Included Toolchain

| Component | Version | Notes |
| --- | --- | --- |
| **GCC / G++** | `16.2.0` | C/C++, C++26 + P2996 `-freflection`, `libstdc++` + modules + sanitizers |
| **LLVM / Clang** | `23.1.7` | Shared `libLLVM.so` + `libclang-cpp.so`; defaults to `lld`, `libc++` (+ modules), `compiler-rt` (+ sanitizers), `libunwind`, `openmp` |
| **Clang Tools** | `23.1.7` | `clang-tidy`, `clang-format`, `clangd`, `clang-scan-deps`, `lld`, core `llvm-*` utilities |
| **include-what-you-use** | `clang_23` | Built against Clang 23 |
| **CMake** | `4.5.1` | Official multi-arch release |
| **Ninja** | `1.13.2` | Official multi-arch release |
| **mold** | `3.0.0` | Official multi-arch release |
| **Valgrind** | `3.28.0` | Paired with `libc6-dbg` |
| **Cppcheck** | `2.22.0` | Built with matchcompiler enabled |

## Prerequisites

- Docker (with BuildKit enabled)
- [`just`](https://github.com/casey/just)

## Commands

Run `just` to list all recipes:

```sh
just docker-build                         # build cppdev:latest for host arch (logs to build.log)
just docker-run                           # interactive shell in /work (mounts ./example)
just docker-test                          # verify GCC, Clang, reflection, linters, Valgrind, CMake/Ninja/mold
just docker-push 20261204                 # single-arch push: seerich/cppdev:20261204
just docker-push-arch 20261204            # arch-suffixed push: seerich/cppdev:20261204-{amd64,arm64}
just docker-manifest 20261204             # merge -amd64 and -arm64 into multi-arch :20261204 and :latest
just docker-build-multiarch 20261204      # buildx direct multi-arch push (requires multi-arch builder)
```

### Inside the Container (`example/Makefile`)

Running `just docker-run` drops you into `/work` (mounted from [`example/`](example/)) with `make` targets for both compilers:

```sh
make            # build both build/main-gcc and build/main-clang
make gcc        # build with g++ -std=c++26 -freflection
make clang      # build with clang++ -std=c++26
make run        # build and run both binaries
make check      # run clang-format check, clang-tidy, cppcheck, and valgrind
make format     # format main.cpp in-place with clang-format
make clean      # remove build/
```

## Multi-Arch Publishing (`linux/amd64` + `linux/arm64`)

Two native workflows are supported (both avoid slow QEMU emulation):

### Option A: Two-Machine Native Build + Manifest Merge

1. On your **x86_64** machine:
   ```sh
   just docker-build
   just docker-test
   just docker-push-arch 20261204     # pushes seerich/cppdev:20261204-amd64
   ```
2. On your **ARM64** machine (e.g., Apple Silicon Mac):
   ```sh
   just docker-build
   just docker-test
   just docker-push-arch 20261204     # pushes seerich/cppdev:20261204-arm64
   ```
3. From **either** machine, combine both into a multi-arch manifest list:
   ```sh
   just docker-manifest 20261204      # publishes seerich/cppdev:20261204 and :latest
   ```

### Option C: GitHub Actions Native CI (`.github/workflows/docker-publish.yml`)

The workflow builds `linux/amd64` natively on `ubuntu-24.04` and `linux/arm64` natively on `ubuntu-24.04-arm` in parallel, verifies each pushed digest natively with the C++26 example/linters/Valgrind/CMake suite, and merges both into a multi-arch manifest list on Docker Hub.

**One-time GitHub setup:**
1. Make `SeeRich/cppdev` **Public** (for free GitHub-hosted `ubuntu-24.04-arm` runners).
2. Add two repository secrets under **Settings -> Secrets and variables -> Actions**:
   - `DOCKERHUB_USERNAME` (`seerich`)
   - `DOCKERHUB_TOKEN` (Docker Hub Personal Access Token with Read/Write permissions)
3. Trigger a build either manually via **Actions -> Build & Publish Multi-Arch Docker Image -> Run workflow** or by pushing a version tag (`git tag v20261204 && git push origin v20261204`).

## Downstream Usage

This image serves as the base image for `../cppsandbox` (`ARG CPPDEV_IMAGE=cppdev:latest`, or override with `--build-arg CPPDEV_IMAGE=seerich/cppdev:<tag>`).
