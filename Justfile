set shell := ["bash", "-euo", "pipefail", "-c"]

image := "cppdev:latest"
repo  := "seerich/cppdev"

default:
    just --list

# Build the cppdev Docker image for the host architecture (extra args pass to docker build)
docker-build *args:
    docker build --progress=plain {{args}} -t {{image}} . 2>&1 | tee build.log

# Open an interactive shell in the container with ./example mounted at /work
docker-run:
    docker run --rm -it \
      --cap-add=SYS_PTRACE \
      --security-opt seccomp=unconfined \
      -v "{{justfile_directory()}}/example:/work" \
      -w /work \
      {{image}}

# Build, run, and verify the C++26 example (GCC + Clang + linters + Valgrind + CMake/Ninja/mold)
docker-test:
    docker run --rm \
      --cap-add=SYS_PTRACE \
      --security-opt seccomp=unconfined \
      -v "{{justfile_directory()}}/example:/work" \
      -w /work \
      {{image}} \
      bash -euxc '\
        make clean && make run && make check && make clean && \
        mkdir -p /tmp/cmake-smoke && \
        printf "cmake_minimum_required(VERSION 4.0)\nproject(smoke LANGUAGES CXX)\nset(CMAKE_CXX_STANDARD 26)\nadd_executable(smoke /work/main.cpp)\n" > /tmp/cmake-smoke/CMakeLists.txt && \
        cmake -S /tmp/cmake-smoke -B /tmp/cmake-smoke/build -G Ninja -DCMAKE_EXE_LINKER_FLAGS=-fuse-ld=mold && \
        cmake --build /tmp/cmake-smoke/build && \
        /tmp/cmake-smoke/build/smoke && \
        rm -rf /tmp/cmake-smoke \
      '

# Tag and push the locally built image to Docker Hub (single-arch, e.g. just docker-push 20261204)
docker-push tagname:
    docker tag {{image}} {{repo}}:{{tagname}}
    docker push {{repo}}:{{tagname}}

# Tag and push the locally built image with a host-arch suffix (-amd64 or -arm64) for multi-arch merge
docker-push-arch tagname:
    #!/usr/bin/env bash
    set -euo pipefail
    case "$(uname -m)" in
      x86_64|amd64)  arch=amd64 ;;
      aarch64|arm64) arch=arm64 ;;
      *) echo "unsupported host architecture: $(uname -m)" >&2; exit 1 ;;
    esac
    docker tag "{{image}}" "{{repo}}:{{tagname}}-${arch}"
    docker push "{{repo}}:{{tagname}}-${arch}"

# Merge pushed -amd64 and -arm64 images into a multi-arch manifest list (:tagname and :latest)
docker-manifest tagname:
    docker buildx imagetools create \
      -t "{{repo}}:{{tagname}}" \
      -t "{{repo}}:latest" \
      "{{repo}}:{{tagname}}-amd64" \
      "{{repo}}:{{tagname}}-arm64"
    docker buildx imagetools inspect "{{repo}}:{{tagname}}"

# Build and push a multi-arch (linux/amd64, linux/arm64) image directly via a multi-arch buildx builder
docker-build-multiarch tagname *args:
    docker buildx build \
      --platform linux/amd64,linux/arm64 \
      --progress=plain \
      {{args}} \
      -t {{repo}}:{{tagname}} \
      -t {{repo}}:latest \
      --push .
