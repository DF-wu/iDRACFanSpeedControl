#!/usr/bin/env bash

set -Eeuo pipefail

image="${1:?Pass a local fan controller image}"
test_dir="$(mktemp -d)"
container=""

cleanup() {
    if [[ -n "$container" ]]; then
        docker rm -f "$container" >/dev/null || true
    fi
    rm -rf -- "$test_dir"
}
trap cleanup EXIT

fail() {
    printf 'not ok - %s\n' "$*" >&2
    docker logs "$container" >&2
    exit 1
}

cat > "$test_dir/ipmitool" <<'MOCK'
#!/bin/sh

while [ "$#" -gt 0 ]; do
    case "$1" in
        raw|sdr) break ;;
    esac
    shift
done

printf 'MOCK_IPMI %s\n' "$*" >&2
case "$*" in
    'sdr type Temperature')
        if [ "$STALL_PROBE" = true ]; then
            sleep 60
        fi
        printf 'Inlet Temp | 04h | ok | 7.1 | 27 degrees C\n' ;;
    'raw 0x30 0x30 0x01 0x00'|'raw 0x30 0x30 0x02 0xff 0x1e'|'raw 0x30 0x30 0x01 0x01')
        exit 0 ;;
    *) exit 1 ;;
esac
MOCK
chmod +x "$test_dir/ipmitool"

test_stop() {
    local stall_probe="$1"
    local expected="$2"
    local sleep_started=false commands
    container="$(docker create --network none --no-healthcheck \
        --volume "$test_dir/ipmitool:/usr/bin/ipmitool:ro" \
        -e IDRAC_IP=10.0.0.10 -e IDRAC_PASSWORD=test -e CHECK_INTERVAL=60 \
        -e TEMPERATURE_SOURCES=idrac -e RESTORE_AUTO_ON_EXIT=true \
        -e STALL_PROBE="$stall_probe" "$image" auto)"
    docker start "$container" >/dev/null

    for ((attempt = 0; attempt < 100; attempt++)); do
        if docker exec "$container" pgrep -x sleep >/dev/null 2>&1; then
            sleep_started=true
            break
        fi
        sleep 0.1
    done
    [[ "$sleep_started" == true ]] || fail "controller did not enter polling sleep or stalled probe"

    docker stop --timeout 10 "$container" >/dev/null
    commands="$(docker logs "$container" 2>&1 | sed -n 's/^MOCK_IPMI //p')"
    [[ "$commands" == "$expected" ]] || fail "unexpected IPMI command sequence during container stop"
    [[ "$(docker inspect --format '{{.State.ExitCode}}' "$container")" != 137 ]] \
        || fail "Docker killed the controller after the stop timeout"
    docker rm "$container" >/dev/null
    container=""
}

test_stop false $'sdr type Temperature\nraw 0x30 0x30 0x01 0x00\nraw 0x30 0x30 0x02 0xff 0x1e\nraw 0x30 0x30 0x01 0x01'
test_stop true $'sdr type Temperature\nraw 0x30 0x30 0x01 0x01'
printf 'ok - Docker stop restored automatic fan control during polling sleep and a stalled probe\n'
