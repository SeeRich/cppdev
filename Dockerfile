# syntax=docker/dockerfile:1
#
# Slim multi-stage, multi-arch (amd64 + arm64) C++26 toolchain image.
#
# Ships:
#   - GCC 16.2.0 (C/C++, libstdc++ + modules + sanitizers, P2996 -freflection)
#   - LLVM/Clang 23.1.7 (clang, clang++, clang-tidy, clang-format, clangd,
#     clang-scan-deps, lld, llvm-* tools, libc++ + modules, compiler-rt,
#     libunwind, openmp) + include-what-you-use (clang_23)
#   - CMake 4.5.1, Ninja 1.13.2, mold 3.0.0
#   - Valgrind 3.28.0, Cppcheck 2.22.0
#
# Build:
#   docker build --progress=plain -t cppdev:latest .

ARG BASE_IMAGE=ubuntu:24.04

ARG CMAKE_VERSION=4.5.1
ARG NINJA_VERSION=1.13.2
ARG MOLD_VERSION=3.0.0
ARG GCC_VERSION=16.2.0
ARG GCC_MAJOR=16
ARG LLVM_VERSION=23.1.7
ARG IWYU_VERSION=clang_23
ARG VALGRIND_VERSION=3.28.0
ARG CPPCHECK_VERSION=2.22.0

######################## tools-fetch (prebuilt multi-arch) ########################
FROM ${BASE_IMAGE} AS tools-fetch
ARG TARGETARCH
ARG CMAKE_VERSION
ARG NINJA_VERSION
ARG MOLD_VERSION

RUN apt-get update && \
    DEBIAN_FRONTEND=noninteractive apt-get install -y --no-install-recommends \
        ca-certificates \
        curl \
        tar \
        unzip && \
    rm -rf /var/lib/apt/lists/*

RUN set -eux; \
    case "${TARGETARCH}" in \
      amd64) arch=x86_64;  ninja_archive=ninja-linux.zip ;; \
      arm64) arch=aarch64; ninja_archive=ninja-linux-aarch64.zip ;; \
      *) echo "unsupported TARGETARCH=${TARGETARCH}" >&2; exit 1 ;; \
    esac; \
    mkdir -p /staging/usr/local/bin; \
    \
    # CMake
    curl -fsSL --retry 3 \
      "https://github.com/Kitware/CMake/releases/download/v${CMAKE_VERSION}/cmake-${CMAKE_VERSION}-linux-${arch}.tar.gz" \
      | tar -xz -C /staging/usr/local --strip-components=1; \
    rm -rf /staging/usr/local/doc /staging/usr/local/man \
      /staging/usr/local/bin/cmake-gui /staging/usr/local/bin/ccmake; \
    \
    # Ninja
    curl -fsSL --retry 3 -o /tmp/ninja.zip \
      "https://github.com/ninja-build/ninja/releases/download/v${NINJA_VERSION}/${ninja_archive}"; \
    unzip -q /tmp/ninja.zip -d /tmp/ninja; \
    install -m 0755 /tmp/ninja/ninja /staging/usr/local/bin/ninja; \
    rm -rf /tmp/ninja.zip /tmp/ninja; \
    \
    # mold
    curl -fsSL --retry 3 \
      "https://github.com/rui314/mold/releases/download/v${MOLD_VERSION}/mold-${MOLD_VERSION}-${arch}-linux.tar.gz" \
      | tar -xz -C /staging/usr/local --strip-components=1; \
    rm -rf /staging/usr/local/share/doc /staging/usr/local/share/man

######################## builder (shared build environment) ########################
FROM ${BASE_IMAGE} AS builder

RUN apt-get update && \
    DEBIAN_FRONTEND=noninteractive apt-get install -y --no-install-recommends \
        autoconf \
        automake \
        binutils-dev \
        bison \
        bzip2 \
        ca-certificates \
        curl \
        file \
        flex \
        g++ \
        gcc \
        git \
        libc6-dev \
        libtool \
        libzstd-dev \
        make \
        python3 \
        xz-utils \
        zlib1g-dev \
        zstd && \
    rm -rf /var/lib/apt/lists/*

COPY --from=tools-fetch /staging/usr/local/ /usr/local/

######################## gcc-build ########################
FROM builder AS gcc-build
ARG GCC_VERSION
ARG GCC_MAJOR
ARG JOBS=

RUN set -eux; \
    git clone --depth 1 --branch "releases/gcc-${GCC_VERSION}" \
      https://github.com/gcc-mirror/gcc.git /src/gcc; \
    cd /src/gcc; \
    ./contrib/download_prerequisites; \
    \
    jobs="${JOBS:-$(nproc)}"; \
    mem_gb="$(awk '/MemTotal/ {print int($2/1024/1024)}' /proc/meminfo)"; \
    max_jobs=$(( mem_gb / 4 )); \
    [ "${max_jobs}" -lt 1 ] && max_jobs=1; \
    if [ -z "${JOBS}" ] && [ "${jobs}" -gt "${max_jobs}" ]; then jobs="${max_jobs}"; fi; \
    \
    mkdir -p /build/gcc; \
    cd /build/gcc; \
    CFLAGS="-O2" CXXFLAGS="-O2" /src/gcc/configure \
      --prefix=/usr/local \
      --program-suffix="-${GCC_MAJOR}" \
      --enable-languages=c,c++ \
      --enable-checking=release \
      --disable-bootstrap \
      --disable-multilib \
      --disable-nls; \
    make -j"${jobs}"; \
    make DESTDIR=/staging install-strip; \
    \
    for tool in gcc g++ cpp gcc-ar gcc-nm gcc-ranlib gcov gcov-dump gcov-tool; do \
      ln -sf "${tool}-${GCC_MAJOR}" "/staging/usr/local/bin/${tool}"; \
    done; \
    rm -rf /staging/usr/local/share/man /staging/usr/local/share/info; \
    find /staging/usr/local -name '*.la' -delete; \
    rm -rf /src/gcc /build/gcc

######################## llvm-build (LLVM/Clang + tools + IWYU) ########################
FROM builder AS llvm-build
ARG LLVM_VERSION
ARG IWYU_VERSION
ARG JOBS=

# Single RUN keeps intermediate /src and /build trees (~15+ GB) out of BuildKit
# layer snapshots so this stage fits comfortably on CI runners.
RUN set -eux; \
    git clone --depth 1 --branch "llvmorg-${LLVM_VERSION}" \
      https://github.com/llvm/llvm-project.git /src/llvm-project; \
    git clone --depth 1 --branch "${IWYU_VERSION}" \
      https://github.com/include-what-you-use/include-what-you-use.git /src/iwyu; \
    # Avoid libatomic probe failing when building libc++ with compiler-rt
    sed -i '/check_library_exists(atomic __atomic_fetch_add_8 "" LIBCXX_HAS_ATOMIC_LIB)/d' \
      /src/llvm-project/libcxx/cmake/config-ix.cmake; \
    \
    jobs="${JOBS:-$(nproc)}"; \
    mem_gb="$(awk '/MemTotal/ {print int($2/1024/1024)}' /proc/meminfo)"; \
    max_jobs=$(( mem_gb / 2 )); \
    [ "${max_jobs}" -lt 1 ] && max_jobs=1; \
    if [ -z "${JOBS}" ] && [ "${jobs}" -gt "${max_jobs}" ]; then jobs="${max_jobs}"; fi; \
    llvm_major="${LLVM_VERSION%%.*}"; \
    \
    cmake -B /build/llvm -S /src/llvm-project/llvm -G Ninja \
      -DCMAKE_BUILD_TYPE=Release \
      -DCMAKE_INSTALL_PREFIX=/usr/local \
      -DLLVM_USE_LINKER=mold \
      -DLLVM_PARALLEL_LINK_JOBS=2 \
      -DLLVM_TARGETS_TO_BUILD=host \
      -DLLVM_BUILD_LLVM_DYLIB=ON \
      -DLLVM_LINK_LLVM_DYLIB=ON \
      -DCLANG_LINK_CLANG_DYLIB=ON \
      -DLLVM_ENABLE_PROJECTS="clang;clang-tools-extra;lld" \
      -DLLVM_ENABLE_RUNTIMES="libcxx;libcxxabi;libunwind;compiler-rt;openmp" \
      -DLLVM_EXTERNAL_PROJECTS=iwyu \
      -DLLVM_EXTERNAL_IWYU_SOURCE_DIR=/src/iwyu \
      -DLLVM_ENABLE_ZLIB=ON \
      -DLLVM_ENABLE_ZSTD=ON \
      -DLLVM_BINUTILS_INCDIR=/usr/include \
      -DLLVM_INCLUDE_DOCS=OFF \
      -DLLVM_INCLUDE_TESTS=OFF \
      -DLLVM_INCLUDE_EXAMPLES=OFF \
      -DLLVM_INCLUDE_BENCHMARKS=OFF \
      -DCOMPILER_RT_BUILD_BUILTINS=ON \
      -DCOMPILER_RT_USE_BUILTINS_LIBRARY=ON \
      -DCOMPILER_RT_USE_ATOMIC_LIBRARY=ON \
      -DCOMPILER_RT_BUILD_SANITIZERS=ON \
      -DCOMPILER_RT_USE_LLVM_UNWINDER=ON \
      -DSANITIZER_USE_STATIC_LLVM_UNWINDER=ON \
      -DLIBUNWIND_ENABLE_SHARED=OFF \
      -DLIBUNWIND_ENABLE_STATIC=ON \
      -DLIBUNWIND_USE_COMPILER_RT=ON \
      -DLIBCXXABI_ENABLE_SHARED=OFF \
      -DLIBCXXABI_ENABLE_STATIC=ON \
      -DLIBCXXABI_USE_COMPILER_RT=ON \
      -DLIBCXXABI_USE_LLVM_UNWINDER=ON \
      -DLIBCXXABI_ENABLE_STATIC_UNWINDER=ON \
      -DLIBCXX_ENABLE_SHARED=ON \
      -DLIBCXX_ENABLE_STATIC=OFF \
      -DLIBCXX_ENABLE_STATIC_ABI_LIBRARY=ON \
      -DLIBCXX_USE_COMPILER_RT=ON \
      -DLIBCXX_INSTALL_MODULES=ON \
      -DLIBOMP_LDFLAGS=--unwindlib=none \
      -DLIBOMP_OMPD_SUPPORT=OFF \
      -DLIBOMP_INSTALL_ALIASES=OFF \
      -DOPENMP_ENABLE_OMPT_TOOLS=OFF \
      -DCLANG_DEFAULT_LINKER=lld \
      -DCLANG_DEFAULT_CXX_STDLIB=libc++ \
      -DCLANG_DEFAULT_RTLIB=compiler-rt \
      -DCLANG_DEFAULT_UNWINDLIB=libunwind \
      -DLLVM_DISTRIBUTION_COMPONENTS="LLVM;clang-cpp;clang;clang-resource-headers;clang-format;clang-scan-deps;clang-tidy;clangd;lld;llvm-ar;llvm-cov;llvm-cxxfilt;llvm-nm;llvm-objcopy;llvm-objdump;llvm-profdata;llvm-symbolizer;runtimes"; \
    \
    cmake --build /build/llvm --parallel "${jobs}" --target \
      LLVM clang-cpp clang clang-resource-headers clang-format clang-scan-deps \
      clang-tidy clangd lld llvm-ar llvm-cov llvm-cxxfilt llvm-nm llvm-objcopy \
      llvm-objdump llvm-profdata llvm-symbolizer include-what-you-use; \
    DESTDIR=/staging cmake --build /build/llvm --target install-distribution-stripped --parallel "${jobs}"; \
    DESTDIR=/staging cmake --install /build/llvm/runtimes/builtins-bins --strip; \
    DESTDIR=/staging cmake --install /build/llvm/runtimes/runtimes-bins --strip; \
    DESTDIR=/staging cmake --install /build/llvm/tools/iwyu --strip; \
    ln -sf llvm-ar /staging/usr/local/bin/llvm-ranlib; \
    ln -sf llvm-objcopy /staging/usr/local/bin/llvm-strip; \
    \
    # Build compiler-rt sanitizers now that builtins, libunwind, and libc++ are staged
    triple="$(/staging/usr/local/bin/clang -print-target-triple)"; \
    LD_LIBRARY_PATH="/staging/usr/local/lib/${triple}:/staging/usr/local/lib" \
    cmake -B /build/compiler-rt -S /src/llvm-project/runtimes -G Ninja \
      -DCMAKE_BUILD_TYPE=Release \
      -DCMAKE_INSTALL_PREFIX=/usr/local \
      -DCOMPILER_RT_INSTALL_PATH="/usr/local/lib/clang/${llvm_major}" \
      -DCMAKE_C_COMPILER=/staging/usr/local/bin/clang \
      -DCMAKE_CXX_COMPILER=/staging/usr/local/bin/clang++ \
      -DCMAKE_ASM_COMPILER=/staging/usr/local/bin/clang \
      -DCMAKE_C_COMPILER_TARGET="${triple}" \
      -DCMAKE_CXX_COMPILER_TARGET="${triple}" \
      -DCMAKE_ASM_COMPILER_TARGET="${triple}" \
      -DCMAKE_AR=/staging/usr/local/bin/llvm-ar \
      -DCMAKE_NM=/staging/usr/local/bin/llvm-nm \
      -DCMAKE_RANLIB=/staging/usr/local/bin/llvm-ranlib \
      -DLLVM_CMAKE_DIR=/build/llvm/lib/cmake/llvm \
      -DLLVM_ENABLE_RUNTIMES="libunwind;compiler-rt" \
      -DLLVM_ENABLE_PER_TARGET_RUNTIME_DIR=ON \
      -DLIBUNWIND_ENABLE_SHARED=OFF \
      -DLIBUNWIND_ENABLE_STATIC=ON \
      -DLIBUNWIND_USE_COMPILER_RT=ON \
      -DCOMPILER_RT_DEFAULT_TARGET_ONLY=ON \
      -DCOMPILER_RT_BUILD_BUILTINS=OFF \
      -DCOMPILER_RT_BUILD_SANITIZERS=ON \
      -DCOMPILER_RT_BUILD_XRAY=OFF \
      -DCOMPILER_RT_BUILD_MEMPROF=OFF \
      -DCOMPILER_RT_BUILD_CTX_PROFILE=OFF \
      -DCOMPILER_RT_BUILD_ORC=OFF \
      -DCOMPILER_RT_USE_BUILTINS_LIBRARY=ON \
      -DCOMPILER_RT_USE_LLVM_UNWINDER=ON \
      -DSANITIZER_USE_STATIC_LLVM_UNWINDER=ON \
      -DCOMPILER_RT_INCLUDE_TESTS=OFF; \
    LD_LIBRARY_PATH="/staging/usr/local/lib/${triple}:/staging/usr/local/lib" \
      cmake --build /build/compiler-rt --parallel "${jobs}"; \
    DESTDIR=/staging cmake --install /build/compiler-rt --strip; \
    rm -rf /staging/usr/local/share/man /staging/usr/local/share/doc; \
    rm -rf /src/llvm-project /src/iwyu /build/llvm /build/compiler-rt

######################## valgrind-build ########################
FROM builder AS valgrind-build
ARG VALGRIND_VERSION
ARG JOBS=

RUN set -eux; \
    jobs="${JOBS:-$(nproc)}"; \
    mkdir -p /src/valgrind; \
    curl -fsSL --retry 3 \
      "https://sourceware.org/pub/valgrind/valgrind-${VALGRIND_VERSION}.tar.bz2" \
      | tar -xj -C /src/valgrind --strip-components=1; \
    cd /src/valgrind; \
    ./configure --prefix=/usr/local; \
    make -j"${jobs}"; \
    make DESTDIR=/staging install-strip; \
    rm -rf /staging/usr/local/lib/valgrind /staging/usr/local/share/doc /staging/usr/local/share/man; \
    rm -rf /src/valgrind

######################## cppcheck-build ########################
FROM builder AS cppcheck-build
ARG CPPCHECK_VERSION
ARG JOBS=

RUN set -eux; \
    jobs="${JOBS:-$(nproc)}"; \
    git clone --depth 1 --branch "${CPPCHECK_VERSION}" \
      https://github.com/danmar/cppcheck.git /src/cppcheck; \
    cmake -B /build/cppcheck -S /src/cppcheck -G Ninja \
      -DCMAKE_BUILD_TYPE=Release \
      -DCMAKE_INSTALL_PREFIX=/usr/local \
      -DFILESDIR=/usr/local/share/Cppcheck \
      -DUSE_MATCHCOMPILER=ON; \
    cmake --build /build/cppcheck --parallel "${jobs}"; \
    DESTDIR=/staging cmake --install /build/cppcheck --strip; \
    rm -rf /src/cppcheck /build/cppcheck

######################## runtime (final slim image) ########################
FROM ${BASE_IMAGE} AS runtime
ARG BUILDARCH
ARG TARGETARCH

RUN apt-get update && \
    DEBIAN_FRONTEND=noninteractive apt-get install -y --no-install-recommends \
        binutils \
        ca-certificates \
        git \
        libc6-dbg \
        libc6-dev \
        make && \
    rm -rf /var/lib/apt/lists/*

COPY --from=tools-fetch    /staging/usr/local/ /usr/local/
COPY --from=gcc-build      /staging/usr/local/ /usr/local/
COPY --from=llvm-build     /staging/usr/local/ /usr/local/
COPY --from=valgrind-build /staging/usr/local/ /usr/local/
COPY --from=cppcheck-build /staging/usr/local/ /usr/local/

RUN set -eux; \
    echo /usr/local/lib64 > /etc/ld.so.conf.d/00-gcc.conf; \
    echo "/usr/local/lib/$(/usr/local/bin/clang -print-target-triple)" > /etc/ld.so.conf.d/01-llvm-runtimes.conf; \
    ldconfig; \
    ln -sf clang   /usr/local/bin/cc; \
    ln -sf clang++ /usr/local/bin/c++; \
    gcc --version; \
    clang --version; \
    clang-tidy --version; \
    clang-format --version; \
    clangd --version; \
    cmake --version; \
    ninja --version; \
    mold --version; \
    cppcheck --version; \
    valgrind --version; \
    include-what-you-use --version; \
    printf '#include <print>\nint main() { std::println("ok"); }\n' > /tmp/smoke.cpp; \
    g++ -std=c++26 /tmp/smoke.cpp -o /tmp/smoke-gcc; \
    /tmp/smoke-gcc; \
    clang++ -std=c++26 /tmp/smoke.cpp -o /tmp/smoke-clang; \
    /tmp/smoke-clang; \
    clang++ -std=c++26 -fsanitize=address,undefined /tmp/smoke.cpp -o /tmp/smoke-asan; \
    if [ "${TARGETARCH}" = "${BUILDARCH}" ]; then /tmp/smoke-asan; fi; \
    rm -f /tmp/smoke.cpp /tmp/smoke-gcc /tmp/smoke-clang /tmp/smoke-asan

ENV CC=/usr/local/bin/clang \
    CXX=/usr/local/bin/clang++

CMD ["bash"]
