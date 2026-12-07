# syntax=docker/dockerfile:1.7
#
# Commit-image Dockerfile (SMALL form, PREFERRED) — builds ON TOP of the org C/C++ base
# image (ghcr.io/savantenvs/base). The base already provides debian + clang/llvm +
# libFuzzer/afl++ + the identities + the build-contract ENV, so this only adds the
# per-commit build (built on top of the prebuilt base, rather than building the toolchain in-image).
#
# Build (from the repo root):
#   DOCKER_BUILDKIT=1 docker build -f mayhem/Dockerfile \
#       --build-arg COMMIT=$(git rev-parse HEAD) \
#       [--build-arg SOURCE_DATE_EPOCH=$(date +%s)] \
#       -t mytag .

# The org base, pinned to a fixed DATE-tagged base (YYYYMMDD; shared by all integrations
# minted against it). Use the current dated tag; pin by digest in production: ...base@sha256:<digest>.
FROM ghcr.io/savantenvs/base:20261023

ARG COMMIT
ARG REPO_URL
# SOURCE_DATE_EPOCH stays an ARG (available to build.sh); do NOT bake it as an ENV — an
# empty value breaks clang ("must be a non-negative decimal integer") both here and for
# any in-image rebuild. build.sh unsets it when empty.
ARG SOURCE_DATE_EPOCH

# Sanitizer override: the base exports SANITIZER_FLAGS (ASan+UBSan, halting) as the default.
# To change it for a build (e.g. ASan-only, or add MSan): --build-arg SANITIZER_FLAGS="...".
# Declare it WITHOUT a default (no '='): an undefaulted ARG lets the base ENV flow through to
# build.sh when not passed, and an explicit --build-arg overrides it. (An empty default — `=` —
# would instead shadow the base ENV and silently wipe the sanitizers.)
ARG SANITIZER_FLAGS
# Coverage (optional, off by default): instrument the TEST build to measure how much of the project
# the suite exercises — --build-arg COVERAGE_FLAGS="-fprofile-instr-generate -fcoverage-mapping".
# Empty by default (no effect on the normal oracle build); build.sh appends it to the test build only.
ARG COVERAGE_FLAGS=
# Build parallelism (optional). build.sh falls back to nproc when unset: --build-arg MAYHEM_JOBS=8
ARG MAYHEM_JOBS=

# Extra apt packages: everything upstream's CMakeLists.txt and the full hyprgraphics ask pkg-config
# for (Wayland, wayland-protocols, EGL/GLES3, xkbcommon, cairo/pango, libdrm, gbm, PAM, sdbus-c++ 2.x,
# the image libraries) plus pugixml for hyprwayland-scanner. Re-pinned to SOURCE_DATE_EPOCH when set.
USER root
RUN [ -n "$SOURCE_DATE_EPOCH" ] && repro-sources-list.sh || true ; \
    apt-get update && apt-get install -yq --no-install-recommends pkg-config \
      libpixman-1-dev libwayland-dev wayland-protocols libegl-dev libgles-dev libxkbcommon-dev \
      libcairo2-dev libpango1.0-dev libdrm-dev libgbm-dev libpam0g-dev libsdbus-c++-dev \
      libjpeg-dev libwebp-dev libmagic-dev libpng-dev librsvg2-dev libjxl-dev libheif-dev \
      libpugixml-dev \
 && rm -rf /var/lib/apt/lists/*

# hyprutils, hyprlang, hyprgraphics and hyprwayland-scanner are not in Debian at the versions
# hyprlock needs, so they are fetched at the revisions hyprlock's own flake.lock pins and kept under
# /opt/toolchains/deps (SPEC §6.2 item 19). The three libraries' CMake files only build shared
# libraries, so hyprutils and hyprgraphics are compiled here (uninstrumented, -g -gdwarf-3) into
# static archives with a pkg-config file each, which upstream's CMake then finds. hyprlang is the
# config parser the harness exercises, so only its source is kept here: build.sh compiles it with
# the fuzz flags (the library is itself part of the target) and writes its .pc under build/.
ARG HYPRUTILS_REV=26054af5aaf26151eb949fde939303d88241195c
ARG HYPRUTILS_SHA256=f5565ac43ec60b49f08e83384ea0a83e96e698a2f2db2cfdfb8bc775d7f297c4
ARG HYPRLANG_REV=bdcf31008e804c40a9bc93e011d5bfb78fe8a92b
ARG HYPRLANG_SHA256=1e982d30f6e15693780fe670a1a2172327ee304c97a2a42b38af1f61db570531
ARG HYPRGRAPHICS_REV=0865e9a88f1c257e1e8db22f65e9d6e22be9ccbf
ARG HYPRGRAPHICS_SHA256=188800151cb98a347cf3056e4eaa28a93861046a856d2c805eb2da3978f51d85
ARG HWS_REV=8878ccd08042c994c55bf9dcf07ad1bf89c44530
ARG HWS_SHA256=c2cc172f270aa4e1d9e8c5d8bee44cc379ac709174e8e7560115ee4046a43eff
RUN set -eux; d=/opt/toolchains/deps/hyprutils-${HYPRUTILS_REV}; mkdir -p "$d/src" "$d/lib/pkgconfig" /tmp/dep-build \
 && curl -fsSL -o /tmp/dep.tgz https://github.com/hyprwm/hyprutils/archive/${HYPRUTILS_REV}.tar.gz \
 && echo "${HYPRUTILS_SHA256}  /tmp/dep.tgz" | sha256sum -c - \
 && tar -xzf /tmp/dep.tgz --strip-components=1 -C "$d/src" \
 && V=$(tr -d '[:space:]' < "$d/src/VERSION") && cd "$d/src" \
 && for f in $(find src -name '*.cpp' ! -name 'Kqueue.cpp' | sort); do \
      clang++ -std=c++26 -O2 -g -gdwarf-3 -fPIC -Wno-narrowing -Wno-c++11-narrowing -DHYPRUTILS_VERSION="\"$V\"" -Iinclude \
        $(pkg-config --cflags pixman-1) -c "$f" -o "/tmp/dep-build/$(echo "$f" | tr / _).o" || exit 1; \
    done \
 && ar rcs "$d/lib/libhyprutils.a" /tmp/dep-build/*.o \
 && ln -s src/include "$d/include" \
 && printf 'prefix=%s\nincludedir=${prefix}/include\nlibdir=${prefix}/lib\n\nName: hyprutils\nDescription: hyprutils (static)\nVersion: %s\nRequires: pixman-1\nCflags: -I${includedir}\nLibs: -L${libdir} -lhyprutils -lpthread\n' "$d" "$V" > "$d/lib/pkgconfig/hyprutils.pc" \
 && rm -rf /tmp/dep-build /tmp/dep.tgz && chmod -R a+rX "$d"
RUN set -eux; d=/opt/toolchains/deps/hyprlang-${HYPRLANG_REV}; mkdir -p "$d/src" \
 && curl -fsSL -o /tmp/dep.tgz https://github.com/hyprwm/hyprlang/archive/${HYPRLANG_REV}.tar.gz \
 && echo "${HYPRLANG_SHA256}  /tmp/dep.tgz" | sha256sum -c - \
 && tar -xzf /tmp/dep.tgz --strip-components=1 -C "$d/src" \
 && ln -s src/include "$d/include" \
 && rm -f /tmp/dep.tgz && chmod -R a+rX "$d"
# hyprgraphics, whole library (image formats, cairo, EGL, resources, colour), as upstream's
# CMakeLists.txt builds it: C++26, every src/*.cpp, JPEG XL and HEIF support on (both are in apt).
# One toolchain-compat edit: the base's libstdc++ 14 lacks std::vector::append_range (GCC 15), used
# once in the image encoder (Image.cpp:304, not reached by hyprlock); it becomes the equivalent insert().
RUN set -eux; d=/opt/toolchains/deps/hyprgraphics-${HYPRGRAPHICS_REV}; mkdir -p "$d/src" "$d/lib/pkgconfig" /tmp/dep-build \
 && curl -fsSL -o /tmp/dep.tgz https://github.com/hyprwm/hyprgraphics/archive/${HYPRGRAPHICS_REV}.tar.gz \
 && echo "${HYPRGRAPHICS_SHA256}  /tmp/dep.tgz" | sha256sum -c - \
 && tar -xzf /tmp/dep.tgz --strip-components=1 -C "$d/src" \
 && V=$(tr -d '[:space:]' < "$d/src/VERSION") && cd "$d/src" \
 && sed -i 's/result\.append_range(data);/result.insert(result.end(), data.begin(), data.end());/' src/image/Image.cpp \
 && grep -q 'result.insert(result.end(), data.begin(), data.end());' src/image/Image.cpp \
 && PCM="libdrm pixman-1 cairo pangocairo libjpeg libwebp libmagic libpng librsvg-2.0 libjxl libjxl_cms libjxl_threads libheif egl glesv2" \
 && CF="$(pkg-config --cflags $PCM) -I/opt/toolchains/deps/hyprutils-${HYPRUTILS_REV}/include" \
 && for f in $(find src -name '*.cpp' | sort); do \
      clang++ -std=c++26 -O2 -g -gdwarf-3 -fPIC -Wno-narrowing -Wno-c++11-narrowing -D__cpp_concepts=202002L \
        -DHYPRGRAPHICS_VERSION="\"$V\"" -Iinclude -Isrc $CF -c "$f" -o "/tmp/dep-build/$(echo "$f" | tr / _).o" || exit 1; \
    done \
 && ar rcs "$d/lib/libhyprgraphics.a" /tmp/dep-build/*.o \
 && ln -s src/include "$d/include" \
 && printf 'prefix=%s\nincludedir=${prefix}/include\nlibdir=${prefix}/lib\n\nName: hyprgraphics\nDescription: hyprgraphics (static)\nVersion: %s\nRequires: hyprutils %s\nCflags: -I${includedir}\nLibs: -L${libdir} -lhyprgraphics\n' "$d" "$V" "$PCM" > "$d/lib/pkgconfig/hyprgraphics.pc" \
 && rm -rf /tmp/dep-build /tmp/dep.tgz && chmod -R a+rX "$d"
# hyprwayland-scanner: the build-time protocol code generator upstream's CMake runs
# (find_package(hyprwayland-scanner 0.4.4)); built with its own CMake into the deps prefix.
RUN set -eux; d=/opt/toolchains/deps/hyprwayland-scanner-${HWS_REV}; mkdir -p "$d/src" \
 && curl -fsSL -o /tmp/dep.tgz https://github.com/hyprwm/hyprwayland-scanner/archive/${HWS_REV}.tar.gz \
 && echo "${HWS_SHA256}  /tmp/dep.tgz" | sha256sum -c - \
 && tar -xzf /tmp/dep.tgz --strip-components=1 -C "$d/src" \
 && cmake -S "$d/src" -B /tmp/dep-build -DCMAKE_INSTALL_PREFIX="$d" -DCMAKE_INSTALL_LIBDIR=lib -DCMAKE_CXX_FLAGS="-g -gdwarf-3" \
 && cmake --build /tmp/dep-build -j"$(nproc)" && cmake --install /tmp/dep-build \
 && rm -rf /tmp/dep-build /tmp/dep.tgz && chmod -R a+rX "$d"
ENV HYPRUTILS_DIR=/opt/toolchains/deps/hyprutils-${HYPRUTILS_REV} \
    HYPRLANG_DIR=/opt/toolchains/deps/hyprlang-${HYPRLANG_REV} \
    HYPRGRAPHICS_DIR=/opt/toolchains/deps/hyprgraphics-${HYPRGRAPHICS_REV} \
    HYPRWAYLAND_SCANNER_DIR=/opt/toolchains/deps/hyprwayland-scanner-${HWS_REV}
USER mayhem

# Source enters from the build CONTEXT (the CI checkout): the FULL repo (incl. .git
# history) is copied to /mayhem as `mayhem`; build.sh builds in place.
USER mayhem
WORKDIR /mayhem
COPY --chown=2000:2000 . /mayhem

# Anything a Dockerfile step materializes into the tree (downloaded fixtures, generated headers,
# vendored deps) MUST be committed or (re)created by build.sh: rlenv's patch grader runs
# `git clean -ffdX` before every graded build, so a gitignored, untracked file is gone by then and
# every honest patch scores zero (SPEC §6.2 item 16; verify-repo.sh checks it).
#
# OPTIONAL compile-cache pre-fill (SPEC §6.2 item 18). Bases minted with /opt/mayhem/ccache/prefill
# run the build under rlenv's pinned ccache, so the patch grader's first (otherwise cold) rebuild is
# warm — this is what keeps large C/C++ targets inside the build time limit. Older bases fall back to
# the plain build; a missing or stale pre-fill only costs a cold cache. Never enable ccache in
# build.sh or via ENV/PATH, and keep the compiler resolving by name (CC=clang) or nothing is cached.
RUN if [ -x /opt/mayhem/ccache/prefill ]; then /opt/mayhem/ccache/prefill bash mayhem/build.sh; \
    else bash mayhem/build.sh; fi

# Run the project's functional tests at build time IF the repo ships them (mayhem/test.sh is
# optional — omit it only when the repo has no tests meaningful for RL). A failing suite fails the
# image build, so the commit image is guaranteed to build AND pass its own tests.
RUN if [ -f mayhem/test.sh ]; then bash mayhem/test.sh; else echo "no mayhem/test.sh — repo ships no functional tests"; fi

LABEL org.opencontainers.image.source="${REPO_URL}" \
      org.opencontainers.image.revision="${COMMIT}" \
      rlenv.tier="commit" \
      rlenv.source_date_epoch="${SOURCE_DATE_EPOCH}" \
      rlenv.user="mayhem"

USER mayhem
WORKDIR /mayhem
