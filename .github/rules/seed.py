#!/usr/bin/env python3
"""Fills the photo library of a simulator that is running.

    seed.py UDID FOLDER

The two files of a Live Photo go in together, because Photos makes one item of them only then. Every item gets a few
tries: a simulator can say that it has started while Photos in it has not."""
import os
import subprocess
import sys
import time

TRIES = 5


def items(names):
    """The files of one item at a time. They have the same name and different extensions."""
    found = {}
    for name in sorted(names):
        found.setdefault(os.path.splitext(name)[0], []).append(name)
    return list(found.values())


def add(simulator, files):
    """Whether Photos took them.

    It can stand still for ten minutes and take them all the same. So this waits for its answer as long as the job
    may run: whoever stops waiting and adds them again has them twice."""
    answer = subprocess.run(["xcrun", "simctl", "addmedia", simulator] + files, stdout=subprocess.PIPE,
                            stderr=subprocess.STDOUT, text=True)
    if answer.returncode:
        print(answer.stdout)
    return answer.returncode == 0


def main(simulator, folder):
    # Without what Finder leaves in a folder.
    for names in items(name for name in os.listdir(folder) if not name.startswith(".")):
        files = [os.path.join(folder, name) for name in names]
        for attempt in range(TRIES):
            if add(simulator, files):
                break
            time.sleep(10)
        else:
            print("::error title=The library is not complete::%s could not be added in %d tries."
                  % (" and ".join(names), TRIES))
            return 1
        print("added %s" % " and ".join(names), flush=True)
    return 0


if __name__ == "__main__":
    if len(sys.argv) != 3:
        sys.exit(__doc__)
    sys.exit(main(*sys.argv[1:]))
