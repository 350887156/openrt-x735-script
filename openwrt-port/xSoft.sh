#!/bin/bash

# X735 software safe shutdown - OpenWrt (procd) port, libgpiod v2
# Usage: xSoft.sh <gpiochip> <button_pin>
#   X735 V2.1/V2.5/V3.0: xSoft.sh gpiochip0 20
#   X735 V1.0:           xSoft.sh gpiochip0 18
#
# gpioset -p holds the line for the given period (equivalent to the old
# libgpiod v1 "--mode=time -s 4"), then the second call restores the pin
# to 0 so the onboard button / AUTO ON keep working afterwards.

if [ "$#" -ne 2 ]; then
    echo "Usage: $0 <gpio_chip> <button_pin>" >&2
    exit 1
fi

GPIOCHIP=$1
BUTTON=$2

SLEEP=4

re='^[a-zA-Z0-9_-]+$'
if ! [[ $GPIOCHIP =~ $re ]] ; then
   echo "error: gpio_chip '$GPIOCHIP' is not a valid name" >&2; exit 1
fi
re='^[0-9]+$'
if ! [[ $BUTTON =~ $re ]] ; then
   echo "error: button_pin is not a number" >&2; exit 1
fi

echo "Your device will be shutting down in $SLEEP seconds..."

gpioset -c $GPIOCHIP -p $SLEEP $BUTTON=1

sleep $SLEEP

# Restore GPIO (avoids needing a double press of the onboard button, and
# keeps AUTO ON working)
gpioset -c $GPIOCHIP $BUTTON=0
