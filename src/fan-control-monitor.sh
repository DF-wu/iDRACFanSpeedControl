#!/usr/bin/env bash

set -euo pipefail

readonly HISTORY_SIZE=48
readonly CYCLE_PATTERN='^([0-9]{4}-[0-9]{2}-[0-9]{2} [0-9]{2}:[0-9]{2}:[0-9]{2}) status=(ok|failsafe) temp=(-?[0-9]{1,3}|unknown) level=(idle|low|medium|high|critical|failsafe) fan=([0-9]{1,3})% details="([^"]*)"$'

log_path="${LOG_DIR:-./logs}/${LOG_FILE:-fan_control.log}"
once=false demo=false ascii=false interactive=false paused=false
high_load=false sensor_loss=false demo_temperature=44 demo_step=0
timestamp="" cycle_state="" details="" log_age="" wait_reason=""
columns=78 rows=24
accent="" dim="" normal="" warning="" reset=""
separator="─" solid="█" empty="░" gap="·" unit="°C"
heights=(▁ ▂ ▃ ▄ ▅ ▆ ▇ █)
temperatures=() duties=()

usage() {
    cat <<'EOF'
Usage: fan-control-monitor.sh [--log PATH] [--once] [--demo] [--ascii]

  --log PATH   Read a control-cycle log (default: $LOG_DIR/$LOG_FILE or logs/fan_control.log)
  --once       Print one plain-text snapshot
  --demo       Run simulated telemetry without a log or iDRAC
  --ascii      Use ASCII chart symbols
  --help       Show this help

Keys: q quit, Space pause, d toggle demo workload, f toggle demo sensor loss.
EOF
}

parse_args() {
    while (( $# )); do
        case "$1" in
            --log)
                if [[ -z "${2:-}" || "$2" == --* ]]; then
                    printf '%s\n' 'Missing path after --log' >&2
                    return 2
                fi
                log_path="$2"
                shift
                ;;
            --once) once=true ;;
            --demo) demo=true ;;
            --ascii) ascii=true ;;
            --help|-h) usage; exit 0 ;;
            *) printf 'Unknown monitor option: %s\n' "$1" >&2; return 2 ;;
        esac
        shift
    done
}

seconds_or_default() {
    local value="$1"
    value="${value#"${value%%[!0]*}"}"
    value="${value:-0}"
    if [[ "$value" =~ ^[0-9]{1,6}$ ]]; then
        printf '%s' "$value"
    else
        printf '%s' "$2"
    fi
}

record_cycle() {
    timestamp="$1" cycle_state="$2" details="$5"
    if (( ${#temperatures[@]} == HISTORY_SIZE )); then
        temperatures=("${temperatures[@]:1}")
        duties=("${duties[@]:1}")
    fi
    temperatures+=("$3")
    duties+=("$4")
}

read_log() {
    local line stamp state temperature level duty reading modified
    local before after stat_format='%d:%i:%s:%y:%Y'
    timestamp="" cycle_state="" details="" log_age=""
    temperatures=() duties=()
    wait_reason="A completed auto or once cycle will appear here."

    [[ -f "$log_path" && -r "$log_path" ]] || return 0
    before="$(stat -Lc "$stat_format" -- "$log_path" 2>/dev/null)" || return 0
    while IFS= read -r line; do
        if [[ ! "$line" =~ $CYCLE_PATTERN ]]; then
            continue
        fi
        stamp="${BASH_REMATCH[1]}" state="${BASH_REMATCH[2]}" temperature="${BASH_REMATCH[3]}"
        level="${BASH_REMATCH[4]}" duty="$((10#${BASH_REMATCH[5]}))" reading="${BASH_REMATCH[6]}"
        if [[ "$state" == failsafe ]]; then
            [[ "$temperature" == unknown && "$level" == failsafe ]] || continue
        else
            [[ "$temperature" != unknown && "$level" != failsafe ]] || continue
            if [[ "$temperature" == -* ]]; then
                temperature="$((-10#${temperature#-}))"
            else
                temperature="$((10#$temperature))"
            fi
            (( temperature >= -20 && temperature <= 150 )) || continue
        fi
        (( duty >= 1 && duty <= 100 )) || continue
        record_cycle "$stamp" "$state" "$temperature" "$duty" "$reading"
    done < <(tail -c 65536 -- "$log_path" 2>/dev/null | LC_ALL=C tr -cd '\12\40-\176')

    if [[ -n "$timestamp" ]]; then
        if after="$(stat -Lc "$stat_format" -- "$log_path" 2>/dev/null)" && [[ "$before" == "$after" ]]; then
            modified="${after##*:}"
            log_age=$(($(date +%s) - modified))
            if (( log_age < 0 )); then log_age=0; fi
        else
            log_age='unknown'
        fi
    fi
}

demo_sample() {
    local sample_time target=46 temperature duty state=ok sources
    printf -v sample_time '%(%Y-%m-%d %H:%M:%S)T' -1
    if [[ "$high_load" == true ]]; then target=84; fi

    demo_step=$((demo_step + 1))
    target=$((target + (demo_step % 9 - 4)))
    if (( demo_temperature < target )); then
        demo_temperature=$((demo_temperature + 2))
    elif (( demo_temperature > target )); then
        demo_temperature=$((demo_temperature - 1))
    fi
    temperature="$demo_temperature"
    duty="$((30 + (temperature > 58 ? (temperature - 58) * 2 : 0)))"
    sources="idrac:CPU1 Temp=${temperature}C, idrac:Inlet Temp=$((28 + demo_step % 3))C"
    if [[ "$sensor_loss" == true ]]; then
        temperature=unknown duty=70 state=failsafe sources="Simulated iDRAC sensor timeout"
    fi
    record_cycle "$sample_time" "$state" "$temperature" "$duty" "$sources"
}

seed_demo() {
    local step
    for (( step = 0; step < 32; step++ )); do
        if (( step == 8 )); then high_load=true; fi
        if (( step == 21 )); then high_load=false; fi
        demo_sample
    done
}

repeat_symbol() {
    local symbol="$1" count="$2" padding
    printf -v padding '%*s' "$count" ''
    printf '%s' "${padding// /$symbol}"
}

trend() {
    local minimum="$1" maximum="$2" limit="$3"
    shift 3
    local points=("$@") point index
    local start=$((${#points[@]} > limit ? ${#points[@]} - limit : 0))
    for point in "${points[@]:start}"; do
        if [[ "$point" == unknown ]]; then
            printf '%s' "$gap"
        else
            index=$(((point - minimum) * 7 / (maximum - minimum)))
            if (( point <= minimum )); then index=0; fi
            if (( point >= maximum )); then index=7; fi
            printf '%s' "${heights[index]}"
        fi
    done
}

crop() {
    local text="$1" limit="$2"
    if (( limit < 4 )); then
        printf '%s' "${text:0:limit}"
    elif (( ${#text} > limit )); then
        printf '%s...' "${text:0:limit-3}"
    else
        printf '%s' "$text"
    fi
}

render() {
    local title='iDRAC Fan Control' mode='LIVE'
    local state='Waiting' state_color="$dim" temp='--' duty='--' bar='' last_age='' workload='Idle'
    local last bar_size bar_fill chart_size keys
    if (( columns < 38 || rows < 17 )); then
        printf '%s\n' "$(crop 'Resize terminal (38x17 minimum)' "$columns")"
        if (( rows > 2 )); then printf '%s\n' "$(crop 'q Quit' "$columns")"; fi
        return 0
    fi
    local columns=$((columns - 1))

    if [[ "$demo" == true ]]; then mode='DEMO'; fi
    if [[ "$paused" == true ]]; then mode+=" | Paused"; fi
    if [[ "$high_load" == true ]]; then workload='High'; fi
    bar_size=$((columns > 58 ? 30 : columns - 25))
    chart_size=$((columns - 22))

    if [[ -n "$cycle_state" ]]; then
        state='Normal' state_color="$normal"
        last=$((${#duties[@]} - 1))
        if [[ "${temperatures[last]}" != unknown ]]; then temp="${temperatures[last]} $unit"; fi
        duty="${duties[last]}%"
        bar_fill=$((duties[last] * bar_size / 100))
        bar="$(repeat_symbol "$solid" "$bar_fill")$(repeat_symbol "$empty" "$((bar_size - bar_fill))")"
        if [[ "$cycle_state" == failsafe ]]; then state='Fail-safe' state_color="$warning"; fi
        if [[ "$log_age" == unknown ]]; then
            state="Freshness unknown ($state)" state_color="$warning"
        elif [[ -n "$log_age" ]]; then
            last_age="  |  Log age ${log_age}s"
            if (( log_age > max_age )); then state="Stale ($state)" state_color="$warning"; fi
        fi
    fi

    printf '%s%s%s' "$accent" "$title" "$reset"
    printf '%*s%s%s%s\n' "$((columns - ${#title} - ${#mode}))" '' "$dim" "$mode" "$reset"
    printf '%s%s%s\n' "$dim" "$(repeat_symbol "$separator" "$columns")" "$reset"
    printf '%s%s%s\n' "$state_color" "$state" "$reset"
    printf 'Decision temp  %s%s%s\n' "$accent" "$temp" "$reset"
    printf 'Fan duty       %4s  %s%s%s\n' "$duty" "$state_color" "$bar" "$reset"

    if [[ -n "$timestamp" ]]; then
        printf '\nTemperature trend %s%s%s\n' "$accent" "$(trend 0 100 "$chart_size" "${temperatures[@]}")" "$reset"
        printf 'Duty trend        %s%s%s\n' "$state_color" "$(trend 0 100 "$chart_size" "${duties[@]}")" "$reset"
        printf '\n%s\n' "$(crop "Sources        ${details:-No source details recorded}" "$columns")"
        printf '%s%s%s\n' "$dim" "$(crop "Last cycle     ${timestamp}${last_age}" "$columns")" "$reset"
    else
        printf '\n%s\n' "$(crop "$wait_reason" "$columns")"
        printf '%s%s%s\n' "$dim" "$(crop "$display_path" "$columns")" "$reset"
    fi

    if [[ "$demo" == true ]]; then
        printf '\nWorkload: %s  |  Sensor: %s\n' "$workload" "$(if [[ "$sensor_loss" == true ]]; then printf Lost; else printf Online; fi)"
    fi
    if [[ "$interactive" == true ]]; then
        keys='q Quit   Space Pause'
        if [[ "$paused" == true ]]; then keys='q Quit   Space Resume'; fi
        printf '\n%s%s%s\n' "$dim" "$keys" "$reset"
        if [[ "$demo" == true ]]; then printf '%sd Load   f Sensor loss%s\n' "$dim" "$reset"; fi
    fi
}

terminal_size() {
    local size height width
    if size="$(stty size 2>/dev/null)"; then
        read -r height width <<< "$size"
        if (( width > 0 )); then columns=$((width > 98 ? 98 : width)); fi
        if (( height > 0 )); then rows="$height"; fi
    fi
}

monitor() {
    local key read_status refresh=1
    trap 'printf "\033[0m\033[?25h\033[?1049l"' EXIT
    trap 'exit 130' INT
    trap 'exit 143' TERM
    trap 'exit 129' HUP
    printf '\033[?1049h\033[?25l'
    if [[ "$demo" == true ]]; then refresh=0.4; fi

    while true; do
        if [[ "$paused" == false ]]; then
            if [[ "$demo" == true ]]; then demo_sample; else read_log; fi
        fi
        terminal_size
        printf '\033[H'
        render | while IFS= read -r line; do printf '%s\033[K\n' "$line"; done
        printf '\033[J'

        read_status=0
        IFS= read -rsn 1 -t "$refresh" key || read_status=$?
        if (( read_status == 1 )); then return 0; fi
        case "$key" in
            q|Q) return 0 ;;
            ' ') if [[ "$paused" == true ]]; then paused=false; else paused=true; fi ;;
            d|D)
                if [[ "$demo" == true ]]; then
                    if [[ "$high_load" == true ]]; then high_load=false; else high_load=true; fi
                fi
                ;;
            f|F)
                if [[ "$demo" == true ]]; then
                    if [[ "$sensor_loss" == true ]]; then sensor_loss=false; else sensor_loss=true; fi
                fi
                ;;
        esac
    done
}

main() {
    local max_age display_path locale_name
    parse_args "$@"
    max_age="$(seconds_or_default "${HEALTHCHECK_MAX_AGE:-0}" 0)"
    if (( max_age == 0 )); then
        max_age=$(( $(seconds_or_default "${CHECK_INTERVAL:-60}" 60) * 3 + $(seconds_or_default "${COMMAND_TIMEOUT:-20}" 20) ))
    fi
    display_path="$(printf '%s' "$log_path" | LC_ALL=C tr -cd '\40-\176')"
    locale_name="${LC_ALL:-${LC_CTYPE:-${LANG:-}}}"
    if [[ "$ascii" == true || "${locale_name,,}" != *utf-8* && "${locale_name,,}" != *utf8* ]]; then
        separator='-' solid='#' empty='.' gap='?' unit='C'
        heights=(_ . : - = + '*' '#')
    fi
    if [[ "$once" == false && -t 0 && -t 1 && "${TERM:-dumb}" != dumb ]]; then
        interactive=true
        if [[ -z "${NO_COLOR:-}" ]]; then
            accent=$'\033[1;36m' dim=$'\033[2m' normal=$'\033[1;32m' warning=$'\033[1;33m' reset=$'\033[0m'
        fi
    fi
    if [[ "$demo" == true ]]; then seed_demo; fi
    if [[ "$interactive" == true ]]; then
        monitor
    else
        if [[ "$demo" == false ]]; then read_log; fi
        render
    fi
}

main "$@"
