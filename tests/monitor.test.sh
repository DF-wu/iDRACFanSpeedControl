#!/usr/bin/env bash

set -Eeuo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
MONITOR="${ROOT_DIR}/src/fan-control-monitor.sh"
TEST_DIR="$(mktemp -d)"
trap 'rm -rf -- "$TEST_DIR"' EXIT

export TERM=xterm-256color
export NO_COLOR=1
export HEALTHCHECK_MAX_AGE=60

fail() {
    printf 'not ok - %s\n' "$*" >&2
    exit 1
}

assert_contains() {
    local needle="$1" output="$2"
    [[ "$output" == *"$needle"* ]] || fail "expected '$needle' in monitor output: $output"
}

snapshot() {
    bash "$MONITOR" --log "$1" --once
}

log_file="$TEST_DIR/fan_control.log"
snapshot_output="$(snapshot "$log_file")" || fail "missing log should produce a waiting snapshot"
assert_contains "Waiting" "$snapshot_output"
[[ ! -e "$log_file" ]] || fail "monitor created a missing control log"

: > "$log_file"
assert_contains "Waiting" "$(snapshot "$log_file")"

cat > "$log_file" <<'EOF'
2026-11-30 16:00:00 status=ok temp=46 level=idle fan=30% details="idrac:Inlet Temp=46C"
2026-11-30 16:01:00 status=ok temp=71 level=medium fan=44% details="idrac:CPU Temp=71C"
EOF
before="$(sha256sum "$log_file")"
mtime="$(stat -c '%y' "$log_file")"
snapshot_output="$(snapshot "$log_file")"
assert_contains "Normal" "$snapshot_output"
assert_contains "71" "$snapshot_output"
assert_contains "44%" "$snapshot_output"
assert_contains "Temperature trend" "$snapshot_output"
assert_contains "Duty trend" "$snapshot_output"
assert_contains "idrac:CPU Temp=71C" "$snapshot_output"
assert_contains "2026-11-30 16:01:00" "$snapshot_output"
[[ "$(sha256sum "$log_file")" == "$before" ]] || fail "snapshot changed the control log"
[[ "$(stat -c '%y' "$log_file")" == "$mtime" ]] || fail "snapshot refreshed the control log"
assert_contains "Normal" "$(timeout 5 bash "$MONITOR" --log "$log_file")"

cat >> "$log_file" <<'EOF'
2026-11-30 16:02:00 status=failsafe temp=unknown level=failsafe fan=70% details="temperature read failed"
malformed record
2026-11-30 16:03:00 status=ok temp=84 level=high fan=999% details="unusable duty"
EOF
printf '%s' '2026-11-30 16:04:00 status=ok temp=76 level=high fan=' >> "$log_file"
snapshot_output="$(snapshot "$log_file")"
assert_contains "Fail-safe" "$snapshot_output"
assert_contains "70%" "$snapshot_output"
assert_contains "temperature read failed" "$snapshot_output"
[[ "$snapshot_output" != *'999%'* ]] || fail "invalid duty was rendered"

printf '\n2026-11-30 16:05:00 status=ok temp=66 level=low fan=34%% details="idrac:Inlet Temp=66C \033]0;window-title\007"\n' >> "$log_file"
snapshot_output="$(snapshot "$log_file")"
assert_contains "idrac:Inlet Temp=66C" "$snapshot_output"
[[ "$snapshot_output" != *$'\e'* && "$snapshot_output" != *$'\a'* ]] \
    || fail "control characters from the log were rendered"

touch -d '2 hours ago' "$log_file"
snapshot_output="$(snapshot "$log_file")"
assert_contains "Stale" "$snapshot_output"
assert_contains "34%" "$snapshot_output"

touch -d 'tomorrow' "$log_file"
snapshot_output="$(snapshot "$log_file")"
assert_contains "Normal" "$snapshot_output"
[[ "$snapshot_output" != *'Stale'* ]] || fail "future log mtime reported as stale"

demo_output="$(bash "$MONITOR" --demo --once --ascii)"
assert_contains "DEMO" "$demo_output"
assert_contains "Temperature trend" "$demo_output"
[[ -z "$(printf '%s' "$demo_output" | LC_ALL=C tr -d '\011\012\040-\176')" ]] \
    || fail "--ascii emitted non-ASCII or terminal control bytes"

printf 'ok - monitor snapshots, fail-safe, stale data, and demo\n'
