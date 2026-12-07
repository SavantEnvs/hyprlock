#!/usr/bin/env bash
#
# mayhem/test.sh — RUN this repo's OWN functional test suite (already built by mayhem/build.sh).
# exit 0 = pass. EDIT per repo. PATCH-grade oracle: after an agent patches the source, the grader
# rebuilds (build.sh) then runs this. DELETE this file if the repo has no meaningful tests.
#
# IMPORTANT:
#  * Must assert BEHAVIOR/OUTPUT, not just exit status. The oracle has to check asserted values /
#    golden-output diffs / known-answer results — so a PATCH that "fixes" a bug by making the program
#    exit(0) (or any no-op) FAILS here. Running inputs and checking only "exit 0 / didn't crash" is
#    NOT a functional test (it's trivially reward-hackable) — use the project's real assertion suite.
#  * Do NOT build here — mayhem/build.sh already compiled the test suite (with the project's normal
#    flags). This script only RUNS the pre-built tests and reports counts. If the test runner is
#    missing, that's a build.sh bug — fail loudly rather than silently rebuilding.
#  * REQUIRED OUTPUT — a CTRF (https://ctrf.io) summary so Mayhem/the PATCH grader reads the counts:
#      - writes a CTRF JSON report to ${CTRF_REPORT:-$SRC/ctrf-report.json}, and
#      - prints a one-line `CTRF {...}` marker to stdout (same JSON, compact).
#    Only `results.summary` (with tests/passed/failed/pending/skipped/other) is required.
#    Use the emit_ctrf helper below; it computes tests = passed+failed+skipped and sets the exit
#    code (0 iff failed==0). Map your framework's output to passed/failed/skipped.
set -uo pipefail
[ -n "${SOURCE_DATE_EPOCH:-}" ] || unset SOURCE_DATE_EPOCH
: "${MAYHEM_JOBS:=$(nproc)}"   # build parallelism; env-overridable, falls back to nproc (use -j"$MAYHEM_JOBS")
cd "$SRC"

# emit_ctrf <tool> <passed> <failed> [skipped] [pending] [other]
# Writes a CTRF report (file + stdout `CTRF {...}` marker) and returns non-zero iff failed>0.
emit_ctrf() {
  local tool="$1" passed="$2" failed="$3" skipped="${4:-0}" pending="${5:-0}" other="${6:-0}"
  local tests=$(( passed + failed + skipped + pending + other ))
  cat > "${CTRF_REPORT:-$SRC/ctrf-report.json}" <<JSON
{
  "results": {
    "tool": { "name": "$tool" },
    "summary": {
      "tests": $tests,
      "passed": $passed,
      "failed": $failed,
      "pending": $pending,
      "skipped": $skipped,
      "other": $other
    }
  }
}
JSON
  printf 'CTRF {"results":{"tool":{"name":"%s"},"summary":{"tests":%d,"passed":%d,"failed":%d,"pending":%d,"skipped":%d,"other":%d}}}\n' \
    "$tool" "$tests" "$passed" "$failed" "$pending" "$skipped" "$other"
  [ "$failed" -eq 0 ]
}

# hyprlock ships no test suite, so the oracle is mayhem/harnesses/config_selftest.cpp (built by
# build.sh with normal flags): it loads a config the way `hyprlock -c <file>` does and dumps the
# parsed globals, beziers and every widget's values. Each case diffs that dump against a golden whose
# values were checked by hand (e.g. rgb(255, 0, 0) -> 4294901760, `position = 10%, -20` -> 10%,-20px).
SELFTEST="$SRC/build/test/config_selftest"
if [ ! -x "$SELFTEST" ]; then
  echo "test.sh: $SELFTEST missing (mayhem/build.sh builds it)" >&2
  emit_ctrf "hyprlock-config-selftest" 0 1 0
  exit 1
fi
passed=0; failed=0
run_case() {  # run_case <name> <config>
  local name="$1" conf="$2" exp="$SRC/mayhem/testdata/$1.expected" out
  out=$("$SELFTEST" "$conf" 2>/dev/null)
  if [ -n "$out" ] && [ "$out" = "$(cat "$exp")" ]; then
    echo "PASS $name"; passed=$((passed + 1))
  else
    echo "FAIL $name"; diff <(printf '%s\n' "$out") "$exp" | head -20; failed=$((failed + 1))
  fi
}
run_case example "$SRC/assets/example.conf"
for c in layout bad_layout bad_bezier bad_syntax; do
  run_case "$c" "$SRC/mayhem/testdata/$c.conf"
done
# IWidget::formatString known answers (format_selftest; lines without $USER/$DESC/$TIME so the
# output is independent of the user and the clock).
FMTTEST="$SRC/build/test/format_selftest"
if [ ! -x "$FMTTEST" ]; then
  echo "FAIL format: $FMTTEST missing (mayhem/build.sh builds it)"; failed=$((failed + 1))
else
  out=$("$FMTTEST" "$SRC/mayhem/testdata/format.txt" 2>/dev/null)
  if [ -n "$out" ] && [ "$out" = "$(cat "$SRC/mayhem/testdata/format.expected")" ]; then
    echo "PASS format"; passed=$((passed + 1))
  else
    echo "FAIL format"; diff <(printf '%s\n' "$out") "$SRC/mayhem/testdata/format.expected" | head -20; failed=$((failed + 1))
  fi
fi
emit_ctrf "hyprlock-config-selftest" "$passed" "$failed" 0
