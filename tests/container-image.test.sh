#!/usr/bin/env bash

set -Eeuo pipefail

image="${1:?Pass a built fan controller image}"
test_dir="$(mktemp -d)"
trap 'rm -rf -- "$test_dir"' EXIT
mkdir "$test_dir/config" "$test_dir/logs"
config="$test_dir/config/.env"

run_configured() {
    docker run --rm --network none --user "$(id -u):$(id -g)" \
        --volume "$test_dir/config:/config:ro" \
        "$@"
}

require_output() {
    local output="$1" expected="$2"
    if [[ "$output" != *"$expected"* ]]; then
        printf 'not ok - expected %s in container output\n%s\n' "$expected" "$output" >&2
        exit 1
    fi
}

require_output "$(docker run --rm --network none "$image" setup --help)" 'configuration TUI'

# Select the wizard, answer the iDRAC prompts, select iDRAC-only and save.
setup_output="$(
    printf '%s\n' 1 idrac.ci.test root 'test password $literal' '' '' 1 '-' y '' 0 |
        docker run --rm -i --network none --user "$(id -u):$(id -g)" \
            --volume "$test_dir/config:/config" -e NO_COLOR=1 "$image" setup
)"
require_output "$setup_output" 'Configuration saved.'
[[ -f "$config" && "$(stat -c '%a' "$config")" == 600 ]]

config_output="$(run_configured "$image" config)"
require_output "$config_output" 'root@idrac.ci.test'
[[ "$config_output" != *'test password'* ]]
require_output "$(run_configured "$image" validate 2>&1)" 'Configuration is valid'
require_output "$(run_configured -e IDRAC_IP=override.ci.test "$image" config)" 'root@override.ci.test'

# Treat dotenv values as literal data even when they contain shell syntax.
sed -i 's|^IDRAC_IP=.*|IDRAC_IP=$(printf evaluated)|' "$config"
require_output "$(run_configured "$image" config)" 'root@$(printf evaluated)'

# A hand-edited mounted file can contain inline comments and literal hashes.
sed -i \
    -e 's|^CHECK_INTERVAL=.*|CHECK_INTERVAL= 60 # seconds|' \
    -e 's|^IDRAC_IP=.*|IDRAC_IP="idrac.ci.test # literal" # target|' \
    -e 's|^LOG_FILE=.*|LOG_FILE=fan#control.log # mounted log|' "$config"
config_output="$(run_configured "$image" config)"
require_output "$config_output" 'root@idrac.ci.test # literal ('
require_output "$config_output" '/fan#control.log'
require_output "$(run_configured "$image" validate 2>&1)" 'Configuration is valid'
sed -i -e 's|^IDRAC_IP=.*|IDRAC_IP=idrac.ci.test|' -e "s|^LOG_DIR=.*|LOG_DIR='/ci-logs' # writable mount|" "$config"

cat > "$test_dir/ipmitool" <<'MOCK'
#!/bin/sh

while [ "$#" -gt 0 ]; do
    case "$1" in
        mc|raw|sdr) break ;;
    esac
    shift
done

case "$*" in
    'mc info') printf 'Device ID : 1\n' ;;
    'sdr type Temperature') printf 'Inlet Temp | 04h | ok | 7.1 | 27 degrees C\n' ;;
    'raw 0x30 0x30 0x01 0x00'|'raw 0x30 0x30 0x02 0xff 0x1e') exit 0 ;;
    *) exit 1 ;;
esac
MOCK
chmod +x "$test_dir/ipmitool"

mounted_tools=(
    --volume "$test_dir/logs:/ci-logs"
    --volume "$test_dir/ipmitool:/usr/bin/ipmitool:ro"
)
require_output "$(run_configured "${mounted_tools[@]}" "$image" diagnose 2>&1)" 'PASS'
run_configured "${mounted_tools[@]}" "$image" once
[[ -f "$test_dir/logs/fan#control.log" ]]
snapshot="$(run_configured --volume "$test_dir/logs:/ci-logs:ro" "$image" monitor --once --ascii)"
require_output "$snapshot" '27 C'
require_output "$snapshot" '30%'

printf 'ok - container wizard saved a private config reused by diagnose, once, and monitor\n'
