#!/usr/bin/env bash
# The case suite: one .tdm file per case, each asserting its own behaviour and
# printing "<case> ok" on success. A case that fails exits non-zero (an `assert`
# is a runtime error) and the runner names it.
#
#   ./tests/run.sh              every case that needs no server
#   ./tests/run.sh 0002         the cases whose name starts with 0002
#   ./tests/run.sh integration  the cases that need a Redis at $REDIS_URL
#
# TANDEM is the compiler to use; it defaults to `tandem` on the path.
# Cases under tests/cases run anywhere. Cases under tests/integration need a
# live Redis, pointed at by REDIS_HOST/REDIS_PORT or REDIS_URL, and are skipped
# when REDIS_HOST is unset unless their name is asked for by name.
set -uo pipefail
here=$(cd "$(dirname "$0")" && pwd)
root=$(cd "$here/.." && pwd)
tandem=${TANDEM:-tandem}
filter=${1:-}

pass=0
fail=0
skip=0
failed=()

run_dir() {
  local dir=$1
  local skip_without_server=$2
  [ -d "$dir" ] || return 0
  for case in "$dir"/*.tdm; do
    [ -e "$case" ] || continue
    local name
    name=$(basename "$case" .tdm)
    if [ -n "$filter" ] && [[ "$name" != "$filter"* ]] && [[ "$dir" != *"$filter"* ]]; then continue; fi
    if [ "$skip_without_server" = "yes" ] && [ -z "${REDIS_HOST:-}" ]; then
      skip=$((skip + 1))
      printf 'skip %s (no REDIS_HOST)\n' "$name"
      continue
    fi
    local out
    if out=$(cd "$root" && timeout "${CASE_TIMEOUT:-120}" "$tandem" run "$case" 2>&1); then
      if printf '%s' "$out" | grep -q "$name ok"; then
        pass=$((pass + 1))
        printf 'ok   %s\n' "$name"
      else
        fail=$((fail + 1))
        failed+=("$name")
        printf 'FAIL %s (ran but did not print "%s ok")\n%s\n' "$name" "$name" "$out"
      fi
    else
      fail=$((fail + 1))
      failed+=("$name")
      printf 'FAIL %s\n%s\n' "$name" "$out"
    fi
  done
}

run_dir "$here/cases" no
run_dir "$here/integration" yes

printf '\n%s passed, %s failed, %s skipped\n' "$pass" "$fail" "$skip"
if [ "$fail" -ne 0 ]; then
  printf 'failed: %s\n' "${failed[*]}"
  exit 1
fi
