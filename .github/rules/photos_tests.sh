#!/bin/bash
# Runs some of the tests on the library of a simulator, with a result bundle of their own.
#
#   photos_tests.sh NAME full|new TEST...
#
# With `full` the app is allowed to see every photo. With `new` it was never on the simulator before, so it has to ask.
# IPHONE is the simulator, as simulators.py prints it. The results go to RUNNER_TEMP in CI and to .build elsewhere.
set -euo pipefail
cd "$(dirname "$0")/../.."

name=${1:?"see the first lines of this file"}
access=${2:?"see the first lines of this file"}
: "${IPHONE:?"see the first lines of this file"}"
shift 2
simulator=${IPHONE##*id=}
results=${RUNNER_TEMP:-.build}/results
# The last one counts, as in the build.
bundle=$(cat Config/Shared.xcconfig $(ls Config/Signing.local.xcconfig 2>/dev/null) | sed -n 's/^LOOKTWICE_ID = //p' | tail -1)

if [ "$access" = full ]; then
    xcrun simctl install "$simulator" .build/dd/Build/Products/Debug-iphonesimulator/LookTwice.app
    xcrun simctl privacy "$simulator" grant photos "$bundle"
else
    xcrun simctl uninstall "$simulator" "$bundle"
fi

mkdir -p "$results"
# xcodebuild writes over no result of an earlier run.
rm -rf "$results/$name.xcresult"
# One simulator, and never a clone of it: a clone would start with a library of its own.
exec xcodebuild test-without-building -project LookTwice.xcodeproj -scheme 'LookTwice Photos Tests' \
    -destination "$IPHONE" -derivedDataPath .build/dd -parallel-testing-enabled NO \
    -resultBundlePath "$results/$name.xcresult" "${@/#/-only-testing:}"
