#!/bin/bash

# X735 power button daemon - OpenWrt (procd) port, libgpiod v2
# Ported from geekworm-com/x735-script xPWR.sh:
#   - gpioget/gpioset v2 syntax (-c <chip> <line>, --numeric)
#   - millisecond timing via bash $EPOCHREALTIME (busybox date has no %N)
#   - fractional sleep via GNU coreutils sleep (busybox sleep is integer-only on Kwrt)
#   - no sudo (runs as root under procd)
# Usage: xPWR.sh <gpiochip> <shutdown_pin> <boot_pin>
#   X735 V2.1/V2.5/V3.0: xPWR.sh gpiochip0 5 12
#   X735 V1.0:           xPWR.sh gpiochip0 4 17

if [ "$#" -ne 3 ]; then
  echo "Usage: $0 <gpio_chip> <shutdown_pin> <boot_pin>"
  exit 1
fi

GPIOCHIP=$1
SHUTDOWN=$2
BOOT=$3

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

REBOOTPULSEMINIMUM=200
REBOOTPULSEMAXIMUM=600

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

while [ 1 ]; do
  shutdownSignal=$(gpioget --numeric -c $GPIOCHIP $SHUTDOWN 2>/dev/null)
  if [ -z "$shutdownSignal" ]; then
    # gpioget failed - treat as idle rather than guessing a pulse
    shutdownSignal=0
  fi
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
