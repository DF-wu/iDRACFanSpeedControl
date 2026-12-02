#!/usr/bin/env bash

set -Eeuo pipefail

image="${1:?Pass a built fan controller image}"
repo_root="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)"
test_dir="$(mktemp -d)"
suffix="${test_dir##*.}"
service=idrac-fan-control
recipe="$test_dir/compose.yaml"
override="$test_dir/offline.yaml"
compose=(docker compose --project-name "truenas-test-${suffix,,}" --project-directory "$test_dir" -f "$recipe" -f "$override")

cleanup() {
    "${compose[@]}" down --timeout 10 >/dev/null 2>&1 || true
    rm -rf -- "$test_dir"
}
trap cleanup EXIT

fail() {
    printf 'not ok - %s\n' "$*" >&2
    "${compose[@]}" logs --no-color "$service" >&2 || true
    exit 1
}

mkdir "$test_dir/config" "$test_dir/logs" "$test_dir/secrets" "$test_dir/mock"
cat > "$test_dir/config/.env" <<'CONFIG'
IDRAC_IP=idrac.truenas.test
IDRAC_ID=controller
IDRAC_PASSWORD=fixture-password
OPERATION_MODE=auto
CHECK_INTERVAL=60
TEMPERATURE_SOURCES=idrac
REQUIRED_TEMPERATURE_SOURCES=idrac
RESTORE_AUTO_ON_EXIT=true
LOG_FILE=truenas-cycle.log
CONFIG

cat > "$test_dir/mock/ipmitool" <<'MOCK'
#!/bin/sh

target=
while [ "$#" -gt 0 ]; do
    case "$1" in
        -H) target="$2"; shift ;;
        mc|raw|sdr) break ;;
    esac
    shift
done

[ "$target" = idrac.truenas.test ] && [ "$IPMI_PASSWORD" = fixture-password ] || exit 1
printf '%s\n' "$*" >> /mock/commands
case "$*" in
    'mc info') printf 'Product Name : TrueNAS CI fixture\n' ;;
    'sdr type Temperature') printf 'Inlet Temp | 04h | ok | 7.1 | 68 degrees C\n' ;;
    'raw 0x30 0x30 0x01 0x00'|'raw 0x30 0x30 0x02 0xff 0x24'|'raw 0x30 0x30 0x01 0x01')
        exit 0 ;;
    *) exit 1 ;;
esac
MOCK
chmod +x "$test_dir/mock/ipmitool"

sed -e "s|/mnt/tank/apps/idrac-fan-control|$test_dir|g" \
    -e "s|^    image: .*|    image: $image|" \
    "$repo_root/deploy/truenas.compose.yml" > "$recipe"
cat > "$override" <<'COMPOSE'
services:
  idrac-fan-control:
    network_mode: none
    volumes:
      - ./mock/ipmitool:/usr/bin/ipmitool:ro
      - ./mock:/mock
COMPOSE

commands="$test_dir/mock/commands"
cycle_log="$test_dir/logs/truenas-cycle.log"
diagnostic="$("${compose[@]}" run --rm --no-deps --pull never -T "$service" 2>&1)" \
    || fail "staged service failed: $diagnostic"
[[ "$diagnostic" == *'68C -> low (36%), no command sent'* ]] || fail "missing diagnostic preview: $diagnostic"
[[ "$(<"$commands")" == $'mc info\nsdr type Temperature' ]] || fail "diagnose did not use read-only IPMI"
[[ ! -e "$cycle_log" ]] || fail "diagnose created a cycle log"

# Match the documentation's promotion to continuous control.
sed -i -e 's|^    command: \[diagnose\]$|    command: [auto]|' \
    -e 's|^    restart: "no"$|    restart: unless-stopped|' "$recipe"
"${compose[@]}" up --detach --no-build --pull never "$service"

for ((attempt = 0; attempt < 100; attempt++)); do
    [[ -s "$cycle_log" ]] && break
    sleep 0.1
done
[[ -s "$cycle_log" && "$(<"$cycle_log")" == *'status=ok temp=68 level=low fan=36%'* ]] \
    || fail "controller did not write expected cycle to the dataset log"

monitor="$("${compose[@]}" run --rm --no-deps --pull never -T "$service" monitor --once --ascii 2>&1)" \
    || fail "dashboard failed: $monitor"
[[ "$monitor" == *$'\nNormal\n'* && "$monitor" == *'68 C'* && "$monitor" == *'36%'* ]] \
    || fail "dashboard did not read the shared dataset log: $monitor"

"${compose[@]}" stop --timeout 10 "$service"
expected=$'mc info\nsdr type Temperature\nsdr type Temperature\nraw 0x30 0x30 0x01 0x00\nraw 0x30 0x30 0x02 0xff 0x24\nraw 0x30 0x30 0x01 0x01'
[[ "$(<"$commands")" == "$expected" ]] || fail "unexpected IPMI sequence through controller stop"

"${compose[@]}" run --rm --no-deps --pull never -T "$service" restore
[[ "$(<"$commands")" == "$expected"$'\nraw 0x30 0x30 0x01 0x01' ]] \
    || fail "explicit restore did not return the configured iDRAC to automatic control"
printf 'ok - TrueNAS Compose recipe diagnosed, controlled, monitored, and restored using the dataset\n'
