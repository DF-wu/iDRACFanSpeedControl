#!/usr/bin/env bash

set -Eeuo pipefail

image="${1:?Pass a built fan controller image}"
test_dir="$(mktemp -d)"
container=""

cleanup() {
    if [[ -n "$container" ]]; then
        docker rm -f "$container" >/dev/null 2>&1 || true
    fi
    rm -rf -- "$test_dir"
}
trap cleanup EXIT

fail() {
    printf 'not ok - %s\n' "$*" >&2
    cat "$test_dir/fixture/ipmi.log" "$test_dir/logs/fan_control.log" >&2 || true
    if [[ -n "$container" ]]; then
        docker inspect --format '{{json .State.Health}}' "$container" >&2 || true
        docker logs "$container" >&2 || true
    fi
    exit 1
}

wait_for() {
    local description="$1" deadline=$((SECONDS + 25))
    shift
    until "$@"; do
        (( SECONDS < deadline )) || fail "$description"
        sleep 0.1
    done
}

is_health_status() {
    [[ "$(docker inspect --format '{{.State.Health.Status}}' "$container")" == "$1" ]]
}

mkdir "$test_dir/config" "$test_dir/fixture" "$test_dir/logs"
fixture="$test_dir/fixture"
trace="$fixture/ipmi.log"
cycle_log="$test_dir/logs/fan_control.log"
cycle_health="${cycle_log}.health"
touch "$trace"

cat > "$test_dir/config/.env" <<'CONFIG'
OPERATION_MODE=manual
IDRAC_IP=idrac.ci.test
IDRAC_ID=root
IDRAC_PASSWORD=fixture
TEMPERATURE_SOURCES=idrac,linux_disk
REQUIRED_TEMPERATURE_SOURCES=linux_disk
LINUX_DISK_DEVICES=/dev/sda
CHECK_INTERVAL=1
COMMAND_TIMEOUT=50
HEALTHCHECK_MAX_AGE=5
TEMP_LOW=65
TEMP_MEDIUM=70
TEMP_HIGH=75
TEMP_CRITICAL=80
FAN_SPEED_IDLE=30
FAN_SPEED_LOW=30
FAN_SPEED_MEDIUM=40
FAN_SPEED_HIGH=50
FAN_SPEED_CRITICAL=60
FAN_SPEED_INTERPOLATION=true
FAILSAFE_ON_ERROR=true
FAILSAFE_FAN_SPEED=70
RESTORE_AUTO_ON_EXIT=true
CONFIG

cat > "$test_dir/ipmitool" <<'MOCK'
#!/bin/sh
set -eu
while [ "$#" -gt 0 ]; do
    case "$1" in
        mc|raw|sdr) break ;;
    esac
    shift
done
printf '%s\n' "$*" >> /fixture/ipmi.log
case "$*" in
    'mc info') printf 'Firmware Revision : 2.80\nProduct Name : iDRAC\n' ;;
    'sdr type Temperature') printf 'Inlet Temp | 04h | ok | 7.1 | 34 degrees C\n' ;;
    'raw 0x30 0x30 0x01 0x00'|'raw 0x30 0x30 0x01 0x01'|'raw 0x30 0x30 0x02 0xff '0x*)
        # Reject 56% once, then expose the previous temperature on the next poll.
        if [ "$*" = 'raw 0x30 0x30 0x02 0xff 0x38' ]; then
            touch /fixture/hold
            printf '67\n' > /fixture/next-probe
            mv /fixture/next-probe /fixture/smart
            exit 1
        fi
        ;;
    *) exit 2 ;;
esac
MOCK

cat > "$test_dir/smartctl" <<'MOCK'
#!/bin/sh
set -eu
[ "$*" = '-n never -A -j /dev/sda' ] || exit 2
if [ -f /fixture/hold ]; then
    touch /fixture/probe-waiting
    while [ -f /fixture/hold ]; do sleep 0.1; done
fi
sample="$(cat /fixture/smart)"
if [ "$sample" = offline ]; then
    printf '%s\n' '{"smartctl":{"exit_status":2},"messages":[{"string":"Device open failed","severity":"error"}]}'
    exit 2
fi
printf '{"smartctl":{"exit_status":0},"device":{"name":"/dev/sda","type":"nvme","protocol":"NVMe"},"temperature":{"current":11759},"nvme_smart_health_information_log":{"temperature":%s}}\n' "$sample"
MOCK
chmod +x "$test_dir/ipmitool" "$test_dir/smartctl"

set_sample() {
    printf '%s\n' "$1" > "$fixture/next-sample"
    mv "$fixture/next-sample" "$fixture/smart"
}

container_options=(
    --network none --user "$(id -u):$(id -g)"
    --volume "$test_dir/config:/config:ro"
    --volume "$fixture:/fixture"
    --volume "$test_dir/logs:/var/log/fan-control"
    --volume "$test_dir/ipmitool:/usr/bin/ipmitool:ro"
    --volume "$test_dir/smartctl:/usr/sbin/smartctl:ro"
)
health_options=(--health-interval 1s --health-timeout 5s --health-start-period 1s --health-retries 1)

set_sample 72
diagnostics="$(docker run --rm "${container_options[@]}" "$image" diagnose)" || fail "diagnostics failed with both probes responding"
[[ "$diagnostics" == *'72C -> medium (44%)'* ]] || fail "diagnostics preview did not use the hotter SMART reading"
set_sample offline
if diagnostics="$(docker run --rm "${container_options[@]}" "$image" diagnose 2>&1)"; then
    fail "diagnostics accepted an unavailable required source"
fi
[[ "$diagnostics" == *'[PASS] source:idrac'* && "$diagnostics" == *'[FAIL] source:linux_disk'* ]] \
    || fail "diagnostics did not distinguish the responding iDRAC from the missing disk"
[[ ! -e "$cycle_log" ]] || fail "diagnostics wrote a control-cycle record"
if grep -q '^raw ' "$trace"; then fail "diagnostics issued a fan write"; fi

set_sample 72
printf 'old or unrelated output\n' > "$cycle_log"
touch "$fixture/hold"
container="$(docker run -d "${container_options[@]}" "${health_options[@]}" "$image" auto)"
wait_for "controller did not enter its first SMART probe" test -f "$fixture/probe-waiting"
wait_for "Docker accepted a fresh log before the explicit auto controller completed a cycle" is_health_status unhealthy
rm "$fixture/hold" "$fixture/probe-waiting"
wait_for "controller did not apply 44% at 72C" \
    grep -qsF 'status=ok temp=72 level=medium fan=44% details="idrac:Inlet Temp=34C, linux_disk:sda=72C"' "$cycle_log"

touch "$fixture/hold"
wait_for "controller did not reach the probe before losing the disk" test -f "$fixture/probe-waiting"
previous_health="$(cat "$cycle_health")"
set_sample offline
rm "$fixture/probe-waiting" "$fixture/hold"
wait_for "controller did not apply 70% fail-safe with the disk offline" \
    grep -qF 'status=failsafe temp=unknown level=failsafe fan=70%' "$cycle_log"
health_state_changed() {
    [[ "$(cat "$cycle_health")" != "$previous_health" ]]
}
wait_for "successful fail-safe cycles did not refresh controller health" health_state_changed
wait_for "Docker did not report healthy after a successful fail-safe cycle" is_health_status healthy

set_sample 67
wait_for "controller did not recover to 34% at 67C" grep -qF 'status=ok temp=67 level=low fan=34%' "$cycle_log"

touch "$fixture/hold"
wait_for "controller did not reach the probe before the rejected write" test -f "$fixture/probe-waiting"
previous_health="$(cat "$cycle_health")"
set_sample 78
rm "$fixture/probe-waiting" "$fixture/hold"
wait_for "rejected write did not hold the next probe" test -f "$fixture/probe-waiting"
if health_state_changed; then fail "a rejected write refreshed controller health"; fi
rm "$fixture/probe-waiting" "$fixture/hold"
has_two_recovery_records() {
    [[ "$(grep -cF 'status=ok temp=67 level=low fan=34%' "$cycle_log")" -ge 2 ]] \
        && [[ "$(grep -cF 'raw 0x30 0x30 0x02 0xff 0x22' "$trace")" -ge 2 ]]
}
wait_for "controller did not reapply the last working duty after a rejected write" has_two_recovery_records
if grep -qF 'status=ok temp=78' "$cycle_log"; then fail "controller recorded an unsuccessful duty write as applied"; fi

wait_for "Docker did not report a healthy controller after a completed cycle" is_health_status healthy
touch "$fixture/hold"
wait_for "controller did not enter the held SMART query" test -f "$fixture/probe-waiting"
wait_for "Docker still reported healthy with stale cycle data" is_health_status unhealthy
touch "$cycle_log"
if docker exec "$container" /usr/local/bin/fan-control.sh healthcheck >/dev/null 2>&1; then
    fail "updating the cycle log made a stalled controller healthy"
fi
rm "$fixture/hold" "$fixture/probe-waiting"
wait_for "Docker did not report healthy when fresh cycles resumed" is_health_status healthy

docker stop --timeout 10 "$container" >/dev/null
[[ "$(docker inspect --format '{{.State.ExitCode}}' "$container")" != 137 ]] || fail "shutdown timed out"
expected="$(cat <<'TRACE'
raw 0x30 0x30 0x01 0x00
raw 0x30 0x30 0x02 0xff 0x2c
raw 0x30 0x30 0x01 0x00
raw 0x30 0x30 0x02 0xff 0x46
raw 0x30 0x30 0x01 0x00
raw 0x30 0x30 0x02 0xff 0x22
raw 0x30 0x30 0x01 0x00
raw 0x30 0x30 0x02 0xff 0x38
raw 0x30 0x30 0x01 0x01
raw 0x30 0x30 0x01 0x00
raw 0x30 0x30 0x02 0xff 0x22
raw 0x30 0x30 0x01 0x01
TRACE
)"
[[ "$(grep '^raw ' "$trace")" == "$expected" ]] || fail "unexpected IPMI writes across cycle, recovery, and shutdown"

touch "$fixture/hold"
docker start "$container" >/dev/null
wait_for "restarted controller did not enter its first SMART query" test -f "$fixture/probe-waiting"
wait_for "Docker accepted the prior controller's completed cycle on restart" is_health_status unhealthy
rm "$fixture/hold" "$fixture/probe-waiting"
wait_for "Docker did not recover after a new cycle in the restarted controller" is_health_status healthy
docker stop --timeout 10 "$container" >/dev/null
docker rm "$container" >/dev/null
touch "$fixture/hold"
container="$(docker run -d --init "${container_options[@]}" "${health_options[@]}" "$image" auto)"
wait_for "controller with Docker init did not enter its first SMART query" test -f "$fixture/probe-waiting"
wait_for "Docker accepted a completed cycle from a separate container" is_health_status unhealthy
rm "$fixture/hold" "$fixture/probe-waiting"
wait_for "Docker did not report healthy for the controller behind Docker init" is_health_status healthy
docker stop --timeout 10 "$container" >/dev/null
printf 'ok - controller lifecycle covers diagnostics, required-source failure, write recovery, Docker health, and restore\n'
