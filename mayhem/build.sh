#!/usr/bin/env bash
#
# mayhem/build.sh — build this repo's fuzz harness(es). EDIT per repo.
#
# Runs inside the commit image (mayhem/Dockerfile) as `mayhem` in /mayhem. The base image
# (ghcr.io/savantenvs/base) already exports the build contract — use these, don't redefine:
#   CC, CXX             stock clang / clang++
#   LIB_FUZZING_ENGINE  -fsanitize=fuzzer   (link into each harness that has a LLVMFuzzer entry)
#   SANITIZER_FLAGS     -fsanitize=address,undefined -fno-sanitize-recover=all -fno-omit-frame-pointer
#                       (ASan + UBSan, both set to HALT — so Mayhem catches memory AND UB defects)
#   DEBUG_FLAGS         -g -gdwarf-3   (DWARF debug info — always on for fuzz/standalone builds,
#                       independent of the sanitizer off-switch; DWARF version must be < 4)
#   RUST_DEBUG_FLAGS    -C debuginfo=2 -C force-frame-pointers=yes -C llvm-args=-gdwarf-3
#                       (thread through RUSTFLAGS on every cargo-fuzz build)
#   GO_DEBUG_FLAGS      -gcflags=all=-N -l
#                       (thread through go build / go-fuzz-build so the linked ELF keeps symbols)
#   SRC                 /mayhem (the repo source)
#
# Contract: build EVERYTHING here — one runnable binary per fuzz harness, AND the project's test
# suite (so mayhem/test.sh only has to RUN it, never compile). Keep it ADDITIVE (build upstream as
# upstream documents; don't edit upstream files). IMPORTANT: build the PROJECT ITSELF with
# $SANITIZER_FLAGS and $DEBUG_FLAGS (not just the harness) so the fuzzed code is instrumented
# AND carries DWARF < 4 symbols — otherwise ASan/UBSan only see the harness, not the library
# you're trying to find bugs in, and backtraces won't resolve project source lines. Build the TEST
# suite with the project's NORMAL flags (a clean, independent build) so test.sh stays an honest
# functional oracle and won't false-fail on benign UB. Leave the test binary/runner where test.sh
# expects it.
set -euo pipefail

# clang rejects SOURCE_DATE_EPOCH='' (empty) — it must be unset or a valid integer.
[ -n "${SOURCE_DATE_EPOCH:-}" ] || unset SOURCE_DATE_EPOCH

# Build knobs come from the ENVIRONMENT (overridable), with sane defaults — no if-statements,
# just parameter-expansion fallbacks. Default sanitizers are the base's ASan+UBSan (halting); override
# per build via the Dockerfile's `--build-arg SANITIZER_FLAGS="..."`.
# NB: SANITIZER_FLAGS uses `=` (no colon) on purpose — `=` only fills when the var is UNSET, so an
# explicit EMPTY value (`--build-arg SANITIZER_FLAGS=`) is honored and builds with NO sanitizers
# (useful when you want the program's natural crash / full backtrace, not an ASan report). The other
# knobs use `:=` (default on empty too). MAYHEM_JOBS sets build parallelism (falls back to nproc).
: "${SANITIZER_FLAGS=-fsanitize=address,undefined -fno-sanitize-recover=all -fno-omit-frame-pointer}"
# DEBUG_FLAGS carries DWARF debug info INDEPENDENTLY of the sanitizer off-switch (so an empty
# SANITIZER_FLAGS still yields DWARF symbols). DWARF MUST be < 4 (Mayhem triage can't read >=4); clang-19's
# plain `-g` emits DWARF-5, so `-gdwarf-3` is explicit. Apply $DEBUG_FLAGS to the fuzz/harness/standalone
# builds (NOT the test/oracle build). Rust/Go carry the same intent via their language flags below.
: "${DEBUG_FLAGS:=-g -gdwarf-3}"
: "${RUST_DEBUG_FLAGS:=-C debuginfo=2 -C force-frame-pointers=yes -C llvm-args=-gdwarf-3}"
: "${GO_DEBUG_FLAGS:=-gcflags=all=-N -l}"
: "${CC:=clang}" ; : "${CXX:=clang++}" ; : "${LIB_FUZZING_ENGINE:=-fsanitize=fuzzer}"
: "${MAYHEM_JOBS:=$(nproc)}"
# COVERAGE_FLAGS: empty by default → no effect on the normal oracle build. Set it via the Dockerfile's
# `--build-arg COVERAGE_FLAGS="-fprofile-instr-generate -fcoverage-mapping"` to instrument the TEST
# build for source-coverage measurement (how much of the project the test suite actually exercises —
# a quality signal for the oracle; complements the anti-reward-hack sabotage check). APPEND it to the
# test build's compile+link flags in step 3 (NOT the fuzz build); after `test.sh` runs, merge with
# `llvm-profdata` and report with `llvm-cov`. Empty value is honored (`=`, not `:=`).
: "${COVERAGE_FLAGS=}"
export SANITIZER_FLAGS DEBUG_FLAGS RUST_DEBUG_FLAGS GO_DEBUG_FLAGS CC CXX LIB_FUZZING_ENGINE MAYHEM_JOBS COVERAGE_FLAGS

cd "$SRC"

# hyprlock is one CMake executable over all of src/. build.sh runs upstream's own CMakeLists.txt
# twice (fuzz flags, then normal flags), with every dependency it asks for resolved offline: the
# apt -dev packages, plus hyprutils / hyprgraphics / hyprwayland-scanner prebuilt under
# /opt/toolchains/deps (mayhem/Dockerfile). hyprlang is the config parser the harness exercises, so it
# is compiled here from its pinned source with the same flags as hyprlock, into a static
# libhyprlang.a plus a hyprlang.pc that upstream's pkg_check_modules() finds. Each harness links all
# of hyprlock's objects except main.cpp.o, with upstream's own link line. Everything goes under
# build/ (gitignored, so `git clean -ffdX` resets it); the protocol sources CMake generates land in
# protocols/*.{cpp,hpp}, which upstream's .gitignore covers.
: "${HYPRUTILS_DIR:?HYPRUTILS_DIR unset (set by mayhem/Dockerfile)}"
: "${HYPRGRAPHICS_DIR:?HYPRGRAPHICS_DIR unset (set by mayhem/Dockerfile)}"
: "${HYPRLANG_DIR:?HYPRLANG_DIR unset (set by mayhem/Dockerfile)}"
: "${HYPRWAYLAND_SCANNER_DIR:?HYPRWAYLAND_SCANNER_DIR unset (set by mayhem/Dockerfile)}"
export PATH="$HYPRWAYLAND_SCANNER_DIR/bin:$PATH"
HL_SRCS=$(cd "$HYPRLANG_DIR/src" && find src -name '*.cpp' | sort)
HL_VER=$(tr -d '[:space:]' < "$HYPRLANG_DIR/src/VERSION")

# build_hyprlock <dir> <flags>: hyprlang (static, with <flags>) + upstream's CMake build of hyprlock
build_hyprlock() {
  local out="$1" flags="$2"
  mkdir -p "$out/hyprlang/obj" "$out/pkgconfig"
  local pids=() f
  for f in $HL_SRCS; do
    # hyprlang's CMakeLists.txt: C++23, -DHYPRLANG_INTERNAL, include/ + src/
    $CXX $flags -std=c++23 -fPIC -DHYPRLANG_INTERNAL -I"$HYPRLANG_DIR/include" -I"$HYPRLANG_DIR/src/src" \
      -I"$HYPRUTILS_DIR/include" -c "$HYPRLANG_DIR/src/$f" -o "$out/hyprlang/obj/$(echo "$f" | tr / _).o" & pids+=($!)
  done
  for p in "${pids[@]}"; do wait "$p"; done
  rm -f "$out/hyprlang/libhyprlang.a"
  ar rcs "$out/hyprlang/libhyprlang.a" "$out"/hyprlang/obj/*.o
  printf 'Name: hyprlang\nDescription: hyprlang (static, built by mayhem/build.sh)\nVersion: %s\nRequires: hyprutils\nCflags: -I%s\nLibs: -L%s -lhyprlang\n' \
    "$HL_VER" "$HYPRLANG_DIR/include" "$SRC/$out/hyprlang" > "$out/pkgconfig/hyprlang.pc"
  PKG_CONFIG_PATH="$SRC/$out/pkgconfig:$HYPRUTILS_DIR/lib/pkgconfig:$HYPRGRAPHICS_DIR/lib/pkgconfig" \
    cmake -S "$SRC" -B "$out/cmake" -DCMAKE_PREFIX_PATH="$HYPRWAYLAND_SCANNER_DIR" \
      -DHYPRLOCK_COMMIT=mayhem -DHYPRLOCK_VERSION_COMMIT=mayhem -DCMAKE_CXX_FLAGS="$flags" >/dev/null
  cmake --build "$out/cmake" -j"$MAYHEM_JOBS"
}

# link_harness <dir> <extra flags> <output> <harness objects...>: link against hyprlock's objects
# (all of src/ and the generated protocols, minus main.cpp.o) with upstream's link libraries, taken
# from CMake's own link line for the hyprlock executable.
link_harness() {
  local out="$1" flags="$2" bin="$3"; shift 3
  local objs libs
  objs=$(find "$SRC/$out/cmake/CMakeFiles/hyprlock.dir" -name '*.o' ! -path '*/src/main.cpp.o' | sort)
  libs=$(sed 's/.* -o hyprlock //' "$out/cmake/CMakeFiles/hyprlock.dir/link.txt")
  (cd "$out/cmake" && $CXX $flags "$@" $objs $libs -o "$bin")
}

# Harnesses compile with the include paths and defines CMake gave hyprlock's own sources.
harness_cflags() {
  sed -n -e 's/^CXX_INCLUDES = //p' -e 's/^CXX_DEFINES = //p' "$1/cmake/CMakeFiles/hyprlock.dir/flags.make" | tr '\n' ' '
  echo " -std=gnu++23 -Wno-narrowing -Wno-c++11-narrowing -Imayhem/harnesses"
}

# 1) Fuzz build: hyprlock + hyprlang instrumented with ASan+UBSan (halting), SanCov, DWARF 3.
# -fsanitize=fuzzer-no-link: SanCov edge instrumentation on the project + parser objects (the link
# step adds the libFuzzer runtime; the standalone links the no-main runtime).
FUZZ="-fsanitize=fuzzer-no-link $SANITIZER_FLAGS $DEBUG_FLAGS"
build_hyprlock build/fuzz "$FUZZ"
HF=$(harness_cflags build/fuzz)
$CXX $FUZZ -c mayhem/lsan_off.cc -o build/fuzz/lsan_off.o
$CC $FUZZ -c "$STANDALONE_FUZZ_MAIN" -o build/fuzz/standalone_main.o
for t in fuzz_config fuzz_format; do
  $CXX $FUZZ $HF -c mayhem/harnesses/$t.cpp -o build/fuzz/$t.o
  link_harness build/fuzz "$FUZZ $LIB_FUZZING_ENGINE" /mayhem/$t "$SRC/build/fuzz/$t.o" "$SRC/build/fuzz/lsan_off.o"
  link_harness build/fuzz "$FUZZ" /mayhem/$t-standalone "$SRC/build/fuzz/standalone_main.o" "$SRC/build/fuzz/$t.o" "$SRC/build/fuzz/lsan_off.o"
done

# 2) Self-tests (the functional oracle test.sh runs): upstream's normal flags, its own CMake build.
build_hyprlock build/test "$COVERAGE_FLAGS"
HT=$(harness_cflags build/test)
for t in config_selftest format_selftest; do
  $CXX $COVERAGE_FLAGS $HT -O2 -c mayhem/harnesses/$t.cpp -o build/test/$t.o
  link_harness build/test "$COVERAGE_FLAGS" "$SRC/build/test/$t" "$SRC/build/test/$t.o"
done
echo "build.sh: built /mayhem/fuzz_{config,format}{,-standalone}, build/test/{config,format}_selftest (and upstream's hyprlock under build/{fuzz,test}/cmake)"
