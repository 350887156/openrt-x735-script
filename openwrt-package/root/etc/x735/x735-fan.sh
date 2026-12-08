#!/bin/bash
# X735 PWM fan control - OpenWrt port, UCI-aware
# UCI: x735.fan (pwmchip, channel, freq, interval, bands)
# CLI overrides for manual testing: x735-fan.sh [pwmchip] [channel] [freq]
#
# The pwm methods are a bash implementation of
# https://github.com/Pioreactor/rpi_hardware_pwm
# Requires 'dtoverlay=pwm-2chan,pin2=13,func2=4' in /boot/config.txt
# (PWM1 on GPIO13 for X735 V2.5/V3.0; on Pi 5 use pwmchip2).

. /lib/functions.sh

config_load x735
config_get PWM_CHIP_NAME fan pwmchip pwmchip0
config_get PWM_CHANNEL fan channel 1
config_get PWM_HERTZ fan freq 2000
config_get SLEEP_INTERVAL fan interval 5

[ -n "$1" ] && PWM_CHIP_NAME=$1
[ -n "$2" ] && PWM_CHANNEL=$2
[ -n "$3" ] && PWM_HERTZ=$3

PWM_CHIP_PATH=/sys/class/pwm/$PWM_CHIP_NAME
AUTO_CLEANUP=1 # If 1 then pwm channel is unexported on script exit, if 0 then its only stopped
SHOW_DEBUG=0

# fractional sleep: prefer GNU coreutils sleep, fall back to busybox
if [ -x /usr/libexec/sleep-coreutils ]; then
  FSLEEP=/usr/libexec/sleep-coreutils
else
  FSLEEP=sleep
fi

# temperature bands from UCI (list of "temp=duty", e.g. 60=70)
BAND_TEMPS=()
BAND_DUTIES=()

add_band() {
  local b=$1 t d
  case "$b" in
    *=*) t=${b%%=*}; d=${b##*=} ;;
    *) return ;;
  esac
  [[ "$t" =~ ^[0-9]+$ && "$d" =~ ^[0-9]+$ ]] || return
  [ "$d" -gt 100 ] && d=100
  BAND_TEMPS+=("$t")
  BAND_DUTIES+=("$d")
}

load_bands() {
  local i j t d
  config_list_foreach fan bands add_band
  # insertion sort ascending by temperature
  for ((i=1; i<${#BAND_TEMPS[@]}; i++)); do
    t=${BAND_TEMPS[$i]}; d=${BAND_DUTIES[$i]}; j=$((i-1))
    while (( j>=0 && BAND_TEMPS[j] > t )); do
      BAND_TEMPS[j+1]=${BAND_TEMPS[j]}
      BAND_DUTIES[j+1]=${BAND_DUTIES[j]}
      j=$((j-1))
    done
    BAND_TEMPS[j+1]=$t
    BAND_DUTIES[j+1]=$d
  done
}

# duty (0-100) for a given integer temperature; 0 below the lowest band
duty_for_temp() {
  local ct=$1 i out=0
  for i in "${!BAND_TEMPS[@]}"; do
    if [ "$ct" -ge "${BAND_TEMPS[$i]}" ]; then
      out=${BAND_DUTIES[$i]}
    else
      break
    fi
  done
  echo "$out"
}

# Log debug info, only when SHOW_DEBUG=1 above
function logdebug {
    if [ "$SHOW_DEBUG" -eq 1 ]; then
        echo "$@" >&2
    fi
}

# Log errors
function logerr {
    echo "$@" >&2
}

# Helper util to do float comparisons without bc
function num_compare {
    awk "BEGIN {exit !($*)}"
}

# Get a path to the pwm chip
function pwm_get_chip_path {
    local SUB_PATH="$1"

    if [ -n "$SUB_PATH" ]; then
        echo "$PWM_CHIP_PATH/$SUB_PATH"
    else
        echo "$PWM_CHIP_PATH"
    fi
}

# Get a path to the pwm channel
function pwm_get_channel_path {
    local CHANNEL="$1"
    local SUB_PATH="$2"

    local PWM_PATH="$PWM_CHIP_PATH/pwm$CHANNEL"

    if [ -n "$SUB_PATH" ]; then
        echo "$PWM_PATH/$SUB_PATH"
    else
        echo "$PWM_PATH"
    fi
}

# Export the given pwm channel
function pwm_create {
    local CHANNEL="$1"

    PWM_CHANNEL_PATH="$(pwm_get_channel_path "$CHANNEL")"
    if [ ! -d "$PWM_CHANNEL_PATH" ]; then
        echo "$CHANNEL" > "$(pwm_get_chip_path "export")"
        # let sysfs settle to avoid transient EINVAL on the first writes
        $FSLEEP 0.2
    fi
}

# Transforms a frequency to a period
function frequency_to_period {
    local FREQUENCY="$1"

    PERC=$(awk -v freq="$FREQUENCY" 'BEGIN { printf "%.0f", 1 / freq * 1000 * 1000000; exit(0) }')
    echo "$PERC"
}

# Change the pwm duty cycle
function pwm_change_duty_cycle {
    local CHANNEL="$1"
    local FREQUENCY="$2"
    local DUTY_CYCLE="$3"

    if [ "$DUTY_CYCLE" -lt 0 ] || [ "$DUTY_CYCLE" -gt 100 ]; then
        logerr "Duty cycle must be greater or equal then 0 and lower or equal to 100"
        return 1
    fi

    PERIOD=$(frequency_to_period "$FREQUENCY")
    logdebug "f=$FREQUENCY, p=$PERIOD, dc=$DUTY_CYCLE"
    NEW_DUTY_CYCLE=$(awk -v period="$PERIOD" -v dc="$DUTY_CYCLE" 'BEGIN { printf "%.0f", period * dc / 100; exit(0) }')

    logdebug "pwm_change_duty_cycle: $NEW_DUTY_CYCLE > $(pwm_get_channel_path "$CHANNEL" "duty_cycle")"
    echo "$NEW_DUTY_CYCLE" > "$(pwm_get_channel_path "$CHANNEL" "duty_cycle")"
}

# Change the pwm frequency
function pwm_change_frequency {
    local CHANNEL="$1"
    local FREQUENCY="$2"

    if num_compare "$FREQUENCY < 0.1"; then
        logerr "Frequency can't be lower than 0.1 on the Rpi."
        return 1
    fi

    # See: https://stackoverflow.com/a/23050835/1895939
    if [ "$CURRENT_DUTY_CYCLE" == -1 ]; then
        CURRENT_DUTY_CYCLE=0
    elif [ "$CURRENT_DUTY_CYCLE" -gt 0 ]; then
        pwm_change_duty_cycle "$CHANNEL" "$FREQUENCY" "0"
    fi

    PERIOD=$(frequency_to_period "$FREQUENCY")

    logdebug "pwm_change_frequency: $PERIOD > $(pwm_get_channel_path "$CHANNEL" "period")"
    echo "$PERIOD" > "$(pwm_get_channel_path "$CHANNEL" "period")"

    pwm_change_duty_cycle "$CHANNEL" "$FREQUENCY" "$CURRENT_DUTY_CYCLE"
}

# Enable the pwm channel
function pwm_start {
    local CHANNEL="$1"
    logdebug "echo 1 > $(pwm_get_channel_path "$CHANNEL" "enable")"
    echo 1 > "$(pwm_get_channel_path "$CHANNEL" "enable")"
}

# Disable the pwm channel
function pwm_stop {
    local CHANNEL="$1"
    logdebug "echo 0 > $(pwm_get_channel_path "$CHANNEL" "enable")"
    echo 0 > "$(pwm_get_channel_path "$CHANNEL" "enable")"
}

# Validate & init the pwm
function pwm_init {
    local CHANNEL="$1"
    local FREQUENCY="$2"

    if [ ! -d "$PWM_CHIP_PATH" ]; then
        logerr "PWM chip $PWM_CHIP_PATH not found."
        logerr "Add 'dtoverlay=pwm-2chan,pin2=13,func2=4' to /boot/config.txt and reboot"
        logerr "(on Raspberry Pi 5 use pwmchip2 instead of pwmchip0)"
        exit 1
    fi

    if [ ! -w "$(pwm_get_chip_path "export")" ]; then
        logerr "Need write access to files in $PWM_CHIP_PATH"
        exit 1
    fi

    if [ "$CHANNEL" != "0" ] && [ "$CHANNEL" != "1" ]; then
        logerr "Only channel 0 and 1 are available on the Rpi"
        exit 1
    fi

    pwm_create "$CHANNEL"
    pwm_change_frequency "$CHANNEL" "$FREQUENCY"
    pwm_start "$CHANNEL"
}

# Unexport the pwm channel
function pwm_cleanup {
    local CHANNEL="$1"

    logdebug "pwm_cleanup: $CHANNEL $(pwm_get_chip_path "unexport")"
    echo "$CHANNEL" > "$(pwm_get_chip_path "unexport")"
}

# Get the raspberry pi temperature as float with 2 decimals
function get_temp {
  RAW_TEMP="$(cat /sys/class/thermal/thermal_zone0/temp)"
  TEMP="$(awk -v temp="$RAW_TEMP" 'BEGIN { printf "%0.2f", temp / 1000; exit(0) }')"
  echo "$TEMP"
}

# Main method
function __main__ {
  if [ "$AUTO_CLEANUP" -eq 1 ]; then
    trap 'pwm_cleanup $PWM_CHANNEL' EXIT
  else
    trap 'pwm_stop $PWM_CHANNEL' EXIT
  fi

  load_bands
  pwm_init "$PWM_CHANNEL" "$PWM_HERTZ"

  while true; do
    TEMP="$(get_temp)"
    DUTY_CYCLE=0

    printf -v CUR_TEMP %0.0f "$TEMP" # Convert float to int
    DUTY_CYCLE=$(duty_for_temp "$CUR_TEMP")

    if [ "$DUTY_CYCLE" != "$CURRENT_DUTY_CYCLE" ]; then
      pwm_change_duty_cycle "$PWM_CHANNEL" "$PWM_HERTZ" "$DUTY_CYCLE"
      CURRENT_DUTY_CYCLE="$DUTY_CYCLE"

      echo "Fan speed changed to $DUTY_CYCLE, temp is $TEMP"
    fi

    sleep "${SLEEP_INTERVAL:-5}"
  done
}

CURRENT_DUTY_CYCLE=-1

__main__
