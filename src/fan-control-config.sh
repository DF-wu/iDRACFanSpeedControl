#!/usr/bin/env bash

CONFIG_KEYS=(
    IDRAC_IP IDRAC_ID IDRAC_PASSWORD IPMI_INTERFACE IPMI_TIMEOUT IPMI_RETRIES
    OPERATION_MODE CHECK_INTERVAL COMMAND_TIMEOUT DRY_RUN RESTORE_AUTO_ON_EXIT
    TEMPERATURE_SOURCES REQUIRED_TEMPERATURE_SOURCES WITH_GPU_TEMP GPU_TEMP_OFFSET GPU_DEVICES
    IDRAC_SENSOR_INCLUDE_REGEX IDRAC_SENSOR_EXCLUDE_REGEX
    ESXI_HOST ESXI_USERNAME ESXI_PASSWORD ESXI_SSH_KEY ESXI_SSH_PORT
    SSH_CONNECT_TIMEOUT SSH_STRICT_HOST_KEY_CHECKING SSH_KNOWN_HOSTS_FILE DRIVE_DEVICE
    LINUX_DISK_DEVICES LINUX_DISK_TEMP_OFFSET LINUX_DISK_NOCHECK
    REMOTE_GPU_HOSTS REMOTE_GPU_USERNAME REMOTE_GPU_PASSWORD REMOTE_GPU_SSH_KEY
    REMOTE_GPU_SSH_PORT REMOTE_GPU_TEMP_OFFSET REMOTE_GPU_DEVICES
    TEMP_LOW TEMP_MEDIUM TEMP_HIGH TEMP_CRITICAL
    FAN_SPEED_IDLE FAN_SPEED_LOW FAN_SPEED_MEDIUM FAN_SPEED_HIGH FAN_SPEED_CRITICAL
    FAN_SPEED_INTERPOLATION HYSTERESIS FAILSAFE_ON_ERROR FAILSAFE_FAN_SPEED MANUAL_FAN_SPEED
    LOG_DIR LOG_FILE LOG_LEVEL HEALTHCHECK_MAX_AGE
)

is_supported_key() {
    local wanted="$1"
    local key

    for key in "${CONFIG_KEYS[@]}"; do
        [[ "$key" == "$wanted" ]] && return 0
    done
    return 1
}

decode_env_value() {
    local value="${1:-}" trimmed
    local single_quoted_comment="^('([^'\\\\]|\\\\.)*')[[:blank:]]*#"
    local double_quoted_comment='^("([^"\\]|\\.)*")[[:blank:]]*#'

    value="${value%$'\r'}"
    trimmed="${value#"${value%%[![:blank:]]*}"}"
    if [[ "$trimmed" =~ $single_quoted_comment || "$trimmed" =~ $double_quoted_comment ]]; then
        value="${BASH_REMATCH[1]}"
    elif [[ "$trimmed" == \'* || "$trimmed" == \"* ]]; then
        value="$trimmed"
    else
        value="${value%%[[:blank:]]#*}"
        value="${value#"${value%%[![:blank:]]*}"}"
    fi
    value="${value%"${value##*[![:blank:]]}"}"

    if (( ${#value} >= 2 )) && [[ "${value:0:1}" == "'" && "${value: -1}" == "'" ]]; then
        value="${value:1:${#value}-2}"
        value="${value//\\\'/\'}"
    elif (( ${#value} >= 2 )) && [[ "${value:0:1}" == '"' && "${value: -1}" == '"' ]]; then
        value="${value:1:${#value}-2}"
        value="${value//\\\"/\"}"
    fi

    printf '%s' "$value"
}

config_get() {
    local key="$1"
    local line
    local raw

    is_supported_key "$key" || return 2
    [[ -f "$CONFIG_FILE" && -r "$CONFIG_FILE" ]] || return 1

    while IFS= read -r line || [[ -n "$line" ]]; do
        if [[ "$line" == "${key}="* ]]; then
            raw="${line#*=}"
            decode_env_value "$raw"
            return 0
        fi
    done < "$CONFIG_FILE"
    return 1
}

load_config_environment() {
    local precedence="${1:-file}"
    local line key value
    local -A loaded=()

    [[ -f "$CONFIG_FILE" && -r "$CONFIG_FILE" ]] || return 0
    while IFS= read -r line || [[ -n "$line" ]]; do
        [[ "$line" == *=* ]] || continue
        key="${line%%=*}"
        is_supported_key "$key" || continue
        [[ -z "${loaded[$key]:-}" ]] || continue
        if [[ "$precedence" == environment && -v "$key" ]]; then continue; fi
        value="$(decode_env_value "${line#*=}")"
        export "${key}=${value}"
        loaded["$key"]=1
    done < "$CONFIG_FILE"
}
