#!/usr/bin/env bash

set -Eeuo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
TMP_DIR="$(mktemp -d)"
trap 'rm -rf "$TMP_DIR"' EXIT

export NO_COLOR=1
export FAN_CONTROL_CONFIG="${TMP_DIR}/.env"

# shellcheck source=../src/fan-control-tui.sh
source "${ROOT_DIR}/src/fan-control-tui.sh"

PASS_COUNT=0

pass() {
    PASS_COUNT=$((PASS_COUNT + 1))
}

fail() {
    printf 'not ok - %s\n' "$*" >&2
    exit 1
}

assert_eq() {
    local expected="$1"
    local actual="$2"
    local message="$3"

    [[ "$expected" == "$actual" ]] || fail "${message}: expected '${expected}', got '${actual}'"
    pass
}

assert_contains() {
    local needle="$1"
    local haystack="$2"
    local message="$3"

    [[ "$haystack" == *"$needle"* ]] || fail "${message}: missing '${needle}'"
    pass
}

initialize_config

test_numeric_prompt_uses_bounded_decimal() {
    local CONFIG_FILE="${TMP_DIR}/decimal.env"
    cp -- "$FAN_CONTROL_CONFIG" "$CONFIG_FILE"

    prompt_integer FAN_SPEED_IDLE 'Idle fan speed' 1 100 <<< $'18446744073709551624\n08' >/dev/null
    assert_eq 8 "$(config_get FAN_SPEED_IDLE)" "numeric prompt rejects overflow and saves 08 as decimal"
    prompt_integer FAN_SPEED_IDLE 'Idle fan speed' 1 100 <<< '040' >/dev/null
    assert_eq 40 "$(config_get FAN_SPEED_IDLE)" "numeric prompt saves 040 as decimal"
}

test_config_round_trip_and_preserves_comments() {
    local value
    local raw

    value="p@ss word's \$literal"
    config_set IDRAC_PASSWORD "$value"
    assert_eq "$value" "$(config_get IDRAC_PASSWORD)" "round-trips a quoted password without eval"
    raw="$(sed -n 's/^IDRAC_PASSWORD=//p' "$CONFIG_FILE")"
    assert_contains "'p@ss word\\'s \$literal'" "$raw" "quotes values that would be unsafe in env files"
    assert_contains '# Copy this file to .env' "$(sed -n '1p' "$CONFIG_FILE")" "preserves template comments"
}

test_config_set_does_not_duplicate_keys() {
    local count

    config_set IDRAC_IP 192.0.2.55
    config_set IDRAC_IP 192.0.2.56
    count="$(grep -c '^IDRAC_IP=' "$CONFIG_FILE")"
    assert_eq "1" "$count" "updates an existing key in place"
    assert_eq "192.0.2.56" "$(config_get IDRAC_IP)" "returns the newest value"
}

test_config_preserves_file_on_write_failure() {
    local before
    before="$(cat "$CONFIG_FILE")"
    if (
        printf() {
            if [[ "$1" == '%s\n' && "${2:-}" == '# Copy this file to .env'* ]]; then
                return 1
            fi
            builtin printf "$@"
        }
        config_set IDRAC_IP idrac-write-failure.test
    ); then
        fail "a failed config write must fail the save"
    fi
    assert_eq "$before" "$(cat "$CONFIG_FILE")" "failed write preserves the original config"
    if compgen -G "$CONFIG_FILE.tmp.*" >/dev/null; then
        fail "failed save must remove the temporary config"
    fi
    pass
}

test_config_rejects_unknown_key_and_newline() {
    if config_set UNKNOWN_KEY value >/dev/null 2>&1; then
        fail "rejects an unknown key"
    fi
    if config_set IDRAC_ID $'root\nunsafe' >/dev/null 2>&1; then
        fail "rejects a multiline value"
    fi
    pass
}

test_sensitive_values_are_only_summarized() {
    assert_eq "set (6 characters)" "$(masked_state secret)" "masks configured secrets"
    assert_eq "not set / placeholder" "$(masked_state change-me)" "flags template placeholders"
}

test_load_config_environment_is_allowlisted() {
    local before

    config_set IDRAC_PASSWORD secret-value
    before="${PATH}"
    load_config_environment
    assert_eq "secret-value" "$IDRAC_PASSWORD" "loads known env keys"
    assert_eq "$before" "$PATH" "does not overwrite unrelated process environment"
}

test_new_source_configuration_round_trips() {
    config_set LINUX_DISK_DEVICES '/dev/nvme1,/dev/sdb'
    config_set REMOTE_GPU_HOSTS 'gpu-vm-1,gpu-vm-2'
    config_set REMOTE_GPU_PASSWORD 'remote secret'

    assert_eq '/dev/nvme1,/dev/sdb' "$(config_get LINUX_DISK_DEVICES)" "round-trips Linux disk devices"
    assert_eq 'gpu-vm-1,gpu-vm-2' "$(config_get REMOTE_GPU_HOSTS)" "round-trips remote GPU hosts"
    assert_eq 'remote secret' "$(config_get REMOTE_GPU_PASSWORD)" "round-trips the remote GPU credential"
    assert_eq 'set (13 characters)' "$(masked_state "$(config_get REMOTE_GPU_PASSWORD)")" "masks the remote GPU credential"
}

test_required_sources_round_trip() {
    select_sources <<< $'4\nlinux_disk\n' >/dev/null
    load_config_environment
    assert_eq 'idrac,linux_disk' "$TEMPERATURE_SOURCES" "stores selected temperature sources"
    assert_eq linux_disk "$REQUIRED_TEMPERATURE_SOURCES" "passes the required source to the controller"
    select_sources <<< $'1\n-\n' >/dev/null
    assert_eq '' "$(config_get REQUIRED_TEMPERATURE_SOURCES)" "clears the previous requirement"
}

test_smart_inventory_and_selection() {
    local output
    output="$(
        timeout() { shift; "$@"; }
        smartctl() {
            case "$*" in
                '--scan -j')
                    printf '%s\n' '{"devices":[{"name":"/dev/sdb","type":"sat"},{"name":"/dev/nvme0","type":"nvme"},{"name":"/dev/bus/0","type":"megaraid,0"},{"name":"/dev/../bad","type":"ata"}]}' ;;
                '-d nvme -n never -i -A -j /dev/nvme0')
                    printf '%s\n' '{"model_name":"Mock NVMe","temperature":{"current":42}}' ;;
                '-d sat -n standby -i -A -j /dev/sdb') return 2 ;;
                *) fail "unexpected smartctl command $*" ;;
            esac
        }
        with_setup_config discover_smart_devices
    )"
    assert_contains $'/dev/nvme0\tNVMe  Mock NVMe  42 C' "$output" "reads the NVMe temperature with smartctl"
    assert_contains $'/dev/sdb\tSAT  Model unavailable  N/A' "$output" "lists sleeping disks with unavailable readings"
    [[ "$output" != *'/dev/bus/0'* && "$output" != *'/dev/../bad'* ]] || fail "unsupported SMART descriptors must be skipped"
    pass
    select_inventory_devices LINUX_DISK_DEVICES "$output" <<< $'999\n2,1,2' >/dev/null
    assert_eq '/dev/sdb,/dev/nvme0' "$(config_get LINUX_DISK_DEVICES)" "maps numbered choices to unique device paths"
}

test_gpu_selection_all_and_manual_input() {
    local inventory
    inventory=$'GPU-11111111-2222-3333-4444-555555555555\tGPU 0  Mock GPU  32 C\nGPU-11111111-2222-3333-4444-666666666666\tGPU 1  Mock GPU  N/A'
    select_inventory_devices GPU_DEVICES "$inventory" true <<< '2' >/dev/null
    assert_eq 'GPU-11111111-2222-3333-4444-666666666666' "$(config_get GPU_DEVICES)" "saves the selected GPU UUID"
    select_inventory_devices GPU_DEVICES "$inventory" true <<< '' >/dev/null
    assert_eq 'GPU-11111111-2222-3333-4444-666666666666' "$(config_get GPU_DEVICES)" "Enter keeps the current GPU selection"
    select_inventory_devices GPU_DEVICES '' true <<< 'GPU-11111111-2222-3333-4444-555555555555' >/dev/null
    assert_eq 'GPU-11111111-2222-3333-4444-555555555555' "$(config_get GPU_DEVICES)" "accepts a manual UUID when inventory is unavailable"
    select_inventory_devices GPU_DEVICES "$inventory" true <<< 'all' >/dev/null
    assert_eq '' "$(config_get GPU_DEVICES)" "all clears the GPU allowlist"
}

test_setup_wizard_saves_on_confirmation() {
    local before after output
    before="$(cat "$CONFIG_FILE")"
    if quick_setup <<< '192.0.2.41' >/dev/null; then
        fail "incomplete wizard input should cancel setup"
    fi
    assert_eq "$before" "$(cat "$CONFIG_FILE")" "EOF leaves the old config untouched"
    quick_setup <<< $'192.0.2.40\nroot\nmock-secret\n\n\n1\n-\nn\n' >/dev/null
    after="$(cat "$CONFIG_FILE")"
    assert_eq "$before" "$after" "declining confirmation keeps the old config"

    output="$(quick_setup <<< $'192.0.2.40\nroot\nmock-secret\n\n\n1\n-\ny\n')"
    assert_contains 'IPMI temperature sensors' "$output" "review identifies the source mechanism"
    assert_contains 'The highest remaining temperature enters the fan curve' "$output" "review explains the fan speed decision"
    assert_contains 'Duty from idle through critical' "$output" "review displays the actual curve duty settings"
    [[ "$output" != *mock-secret* ]] || fail "wizard review must mask the supplied password"
    assert_eq '192.0.2.40' "$(config_get IDRAC_IP)" "confirmation saves the staged config"
    assert_eq '600' "$(stat -c %a "$CONFIG_FILE")" "confirmed configuration remains private"
}

test_monitor_uses_configured_cycle_log() {
    local actual
    local MONITOR_SCRIPT="$TMP_DIR/mock-monitor"
    cat > "$MONITOR_SCRIPT" <<'MOCK'
printf '%s\n' "$CHECK_INTERVAL" "$COMMAND_TIMEOUT" "$HEALTHCHECK_MAX_AGE" "$@"
MOCK
    config_set CHECK_INTERVAL 12
    config_set COMMAND_TIMEOUT 8
    config_set HEALTHCHECK_MAX_AGE 36
    config_set LOG_FILE 'cycle history.log'
    actual="$(run_live_monitor --once)"
    assert_eq "$(
        printf '%s\n' 12 8 36 --log "$ROOT_DIR/logs/cycle history.log" --once
    )" "$actual" "opens the Compose log and passes the controller freshness settings"
}

test_interpolation_round_trip() {
    assert_eq true "$(config_get FAN_SPEED_INTERPOLATION)" "new configurations enable interpolation"
    configure_curve <<< $'no\n\n\n\n\n\n\n\n\n' >/dev/null
    assert_eq false "$(config_get FAN_SPEED_INTERPOLATION)" "TUI disables interpolation"
    load_config_environment
    assert_eq false "$FAN_SPEED_INTERPOLATION" "controller environment preserves false"
    prompt_boolean FAN_SPEED_INTERPOLATION 'Interpolation' <<< yes >/dev/null
    assert_eq true "$(config_get FAN_SPEED_INTERPOLATION)" "TUI enables interpolation"
    load_config_environment
    assert_eq true "$FAN_SPEED_INTERPOLATION" "controller environment preserves true"
}

test_legacy_config_defaults_to_interpolation() {
    local CONFIG_FILE="${TMP_DIR}/legacy.env"
    local output
    sed '/^FAN_SPEED_INTERPOLATION=/d' "$FAN_CONTROL_CONFIG" > "$CONFIG_FILE"
    output="$(show_config <<< '')"
    assert_eq true "$(awk '/Fan speed interpolation/ {print $NF}' <<< "$output")" "review defaults existing env files to interpolation"
    config_set FAN_SPEED_INTERPOLATION ''
    output="$(show_config <<< '')"
    assert_eq true "$(awk '/Fan speed interpolation/ {print $NF}' <<< "$output")" "review treats an empty switch like the controller default"
    configure_curve <<< $'\n\n\n\n\n\n\n\n\n' >/dev/null
    assert_eq true "$(config_get FAN_SPEED_INTERPOLATION)" "blank TUI input applies default to existing env files"
}

test_numeric_prompt_uses_bounded_decimal
test_legacy_config_defaults_to_interpolation

test_interpolation_round_trip

test_config_round_trip_and_preserves_comments
test_config_set_does_not_duplicate_keys
test_config_preserves_file_on_write_failure
test_config_rejects_unknown_key_and_newline
test_sensitive_values_are_only_summarized
test_load_config_environment_is_allowlisted
test_new_source_configuration_round_trips
test_required_sources_round_trip
test_smart_inventory_and_selection
test_gpu_selection_all_and_manual_input
test_setup_wizard_saves_on_confirmation
test_monitor_uses_configured_cycle_log

printf 'ok - %s assertions passed\n' "$PASS_COUNT"
