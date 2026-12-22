#!/usr/bin/env python3
"""Picks an iPhone and an iPad simulator for the UI tests, both on the newest iOS that this machine has for them.

    xcrun simctl list --json devices available | simulators.py

Prints an xcodebuild destination for each, as `iphone=...` and `ipad=...`. Fails when there is none."""
import json
import re
import sys

# The app's own minimum, from Config/Shared.xcconfig.
OLDEST = 18


def choose(devices):
    """The two simulators as simctl describes them, or None."""
    runtimes = {}
    for runtime, installed in devices.items():
        version = re.search(r"\.iOS-(\d+(?:-\d+)*)$", runtime)
        if version:
            runtimes[tuple(int(part) for part in version.group(1).split("-"))] = installed
    for version in sorted(runtimes, reverse=True):
        phone, pad = (next((each for each in runtimes[version] if each["name"].startswith(kind)), None)
                      for kind in ("iPhone", "iPad"))
        if version[0] >= OLDEST and phone and pad:
            return phone, pad
    return None


def main():
    chosen = choose(json.load(sys.stdin)["devices"])
    if not chosen:
        print("::error title=No simulator::This machine has no iOS %d or later with both an iPhone and an iPad "
              "simulator, so the UI tests cannot run." % OLDEST, file=sys.stderr)
        return 1
    for key, simulator in zip(("iphone", "ipad"), chosen):
        # The name is for whoever reads the log. xcodebuild gets the identifier, which fits one simulator only.
        print("%s: %s" % (key, simulator["name"]), file=sys.stderr)
        print("%s=platform=iOS Simulator,id=%s" % (key, simulator["udid"]))
    return 0


if __name__ == "__main__":
    sys.exit(main())
