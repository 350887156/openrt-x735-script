#!/bin/bash
# X735 power button daemon - OpenWrt (procd) port, libgpiod v2, UCI-aware
# Ported from geekworm-com/x735-script xPWR.sh:
#   - gpioget/gpioset v2 syntax (-c <chip> <line>, --numeric)
#   - millisecond timing via bash $EPOCHREALTIME (busybox date has no %N)
#   - fractional sleep via GNU coreutils sleep
#   - no sudo (runs as root under procd)
# UCI: x735.power (shutdown_pin, boot_pin, reboot_ms, poweroff_ms),
#      x735.global (gpiochip)
# CLI override for manual testing: xPWR.sh <gpiochip> <shutdown_pin> <boot_pin>
#   X735 V2.1/V2.5/V3.0: xPWR.sh gpiochip0 5 12
#   X735 V1.0:           xPWR.sh gpiochip0 4 17

. /lib/functions.sh

if [ "$#" -eq 3 ]; then
  GPIOCHIP=$1
  SHUTDOWN=$2
  BOOT=$3
else
  config_load x735
  config_get GPIOCHIP global gpiochip gpiochip0
  config_get SHUTDOWN power shutdown_pin 5
  config_get BOOT power boot_pin 12
fi

config_load x735
config_get REBOOTPULSEMINIMUM power reboot_ms 200
config_get REBOOTPULSEMAXIMUM power poweroff_ms 600

re='^[a-zA-Z0-9_-]+$'
if ! [[ $GPIOCHIP =~ $re ]] ; then
   echo "error: gpio_chip '$GPIOCHIP' is not a valid name" >&2; exit 1
fi
re='^[0-9]+$'
if ! [[ $SHUTDOWN =~ $re ]] ; then
   echo "error: shutdown_pin is not a number" >&2; exit 1
fi
if ! [[ $BOOT =~ $re ]] ; then
   echo "error: boot_pin is not a number" >&2; exit 1
fi

# fractional sleep: prefer GNU coreutils sleep, fall back to busybox
if [ -x /usr/libexec/sleep-coreutils ]; then
  SLEEP=/usr/libexec/sleep-coreutils
else
  SLEEP=sleep
fi

# milliseconds since epoch (bash 5 EPOCHREALTIME = seconds.microseconds)
now_ms() {
  echo $(( ${EPOCHREALTIME/./} / 1000 ))
}

# Initialize the BOOT pin to 1
gpioset -c $GPIOCHIP $BOOT=1

STATE_FILE=/var/run/x735-pwr.state

while [ 1 ]; do
  shutdownSignal=$(gpioget --numeric -c $GPIOCHIP $SHUTDOWN 2>/dev/null)
  if [ -z "$shutdownSignal" ]; then
    # gpioget failed - treat as idle rather than guessing a pulse
    shutdownSignal=0
  fi
  # publish the pin state for luci-app-x735 (tmpfs, no flash wear)
  echo "$shutdownSignal" > "$STATE_FILE"
  if [ "$shutdownSignal" = "0" ]; then
    $SLEEP 0.2
  else
    pulseStart=$(now_ms)
    while [ "$shutdownSignal" = "1" ]; do
      $SLEEP 0.02
      if [ $(( $(now_ms) - pulseStart )) -gt $REBOOTPULSEMAXIMUM ]; then
        echo "Your device is shutting down on pin $SHUTDOWN, halting Rpi ..."
        poweroff
        exit
      fi
      shutdownSignal=$(gpioget --numeric -c $GPIOCHIP $SHUTDOWN 2>/dev/null)
    done
    if [ $(( $(now_ms) - pulseStart )) -gt $REBOOTPULSEMINIMUM ]; then
      echo "Your device is rebooting on pin $SHUTDOWN, recycling Rpi ..."
      reboot
      exit
    fi
  fi
done
