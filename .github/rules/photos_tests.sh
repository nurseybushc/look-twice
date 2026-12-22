#!/bin/bash
# Runs some of the tests on the library of a simulator, with a result bundle of their own.
#
#   photos_tests.sh NAME full|new TEST...
#
# With `full` the app is allowed to see every photo. With `new` it was never on the simulator before, so it has to ask.
# IPHONE is the simulator, as simulators.py prints it.
set -euo pipefail

name=$1
access=$2
shift 2
simulator=${IPHONE##*id=}
bundle=$(sed -n 's/^LOOKTWICE_ID = //p' "$(dirname "$0")/../../Config/Shared.xcconfig")

if [ "$access" = full ]; then
    xcrun simctl install "$simulator" .build/dd/Build/Products/Debug-iphonesimulator/LookTwice.app
    xcrun simctl privacy "$simulator" grant photos "$bundle"
else
    xcrun simctl uninstall "$simulator" "$bundle"
fi

mkdir -p "$RUNNER_TEMP/results"
# One simulator, and never a clone of it: a clone would start with a library of its own.
xcodebuild test-without-building -project LookTwice.xcodeproj -scheme 'LookTwice Photos Tests' \
    -destination "$IPHONE" -derivedDataPath .build/dd -parallel-testing-enabled NO \
    -resultBundlePath "$RUNNER_TEMP/results/$name.xcresult" "${@/#/-only-testing:}"
