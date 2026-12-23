#!/usr/bin/env python3
"""Checks an app that was built: no contract rule can be switched off, nothing in it can delete a photo while that
gate is closed, it carries the gates as they are now, and only a debug build can be told to run the copy tests.

    product.py PATH/TO/LookTwice.app

It searches the programs themselves, so it does not matter how a thing got into one."""
import json
import os
import subprocess
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))

# How a program for a Mac or an iPhone starts, for one kind of processor and for several.
PROGRAM = (b"\xcf\xfa\xed\xfe", b"\xca\xfe\xba\xbe")

# Names as Swift writes them into a program. A few of Core's are there for good, and the ones that start with an
# underscore are gone once a program is stripped. Core has another `switchedOff`, which says that copy jobs are off.
CORE = b"$s13LookTwiceCore"
SWITCHES = b"13ContractRulesV11switchedOff"

# The variable that switches copy jobs on for a test, from App/Shell/TestRun.swift. Xcode puts a debug build into a
# folder whose name starts with Debug.
TEST_RUN = b"LOOK_TWICE_KILL_COPY_JOB"


def findings(app, gates):
    """`gates` is what gates.py prints for the app."""
    programs = {}
    for folder, _, names in os.walk(app):
        for name in names:
            path = os.path.join(folder, name)
            with open(path, "rb") as file:
                content = file.read()
            if content.startswith(PROGRAM):
                programs[os.path.relpath(path, app)] = content
    if not any(CORE in content for content in programs.values()):
        yield "no program in it holds Core"
    for name, content in sorted(programs.items()):
        if CORE in content and b"_" + CORE not in content:
            yield "%s was stripped of its names, so nobody can tell what is in it" % name
        if SWITCHES in content:
            yield "%s can switch a contract rule off" % name
        if TEST_RUN in content and not os.path.basename(os.path.dirname(os.path.abspath(app))).startswith("Debug"):
            yield "%s can be told to run copy jobs, and it is no debug build" % name
        if b"deleteAssets" in content and not json.loads(gates)["realDeletes"]:
            yield "%s can ask Photos for a delete, and the real-delete gate is closed" % name
    try:
        with open(os.path.join(app, "Gates.json"), encoding="utf-8") as file:
            if file.read() != gates:
                yield "Gates.json is not what gates.py prints now"
    except FileNotFoundError:
        yield "Gates.json is missing"


def main(app):
    gates = subprocess.run([sys.executable, os.path.join(ROOT, "Gates", "gates.py"), "values"],
                           stdout=subprocess.PIPE, check=True, text=True).stdout
    found = list(findings(app, gates))
    for finding in found:
        print("%s: %s" % (app, finding))
    if not found:
        print("%s holds no rule switch and no delete it may not hold, and its gates are right." % app)
    return 1 if found else 0


if __name__ == "__main__":
    if len(sys.argv) != 2:
        sys.exit(__doc__)
    sys.exit(main(sys.argv[1]))
