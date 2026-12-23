#!/bin/bash
# Starts a simulator and waits until it is ready.
#
#   start_simulator.sh UDID
#
# The push service of iOS reaches no server from a simulator and tries again without end. On a machine with three
# processors the tests take up to a quarter longer for it. Nothing in them needs it, so it is stopped. Should it have
# another name one day, they only take that long again.
set -euo pipefail

xcrun simctl bootstatus "$1" -b
xcrun simctl spawn "$1" launchctl bootout user/foreground/com.apple.apsd || echo "The push service keeps running."
