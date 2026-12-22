#!/usr/bin/env python3
"""Judges the gates in this folder. Nothing else does. README.md tells a person how to open one.

    gates.py check         fails unless every gate is closed, or open with complete evidence that still holds
    gates.py values        prints what is open, as the file the build puts into the app
    gates.py hash PATH...  prints the hash of these paths, for a person to write into a gate
    gates.py adapter       fails unless the real-delete gate, the link to the delete adapter and its flag agree
"""
import datetime
import hashlib
import json
import math
import os
import re
import sys
import unicodedata
from typing import NamedTuple, Optional, Tuple

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))

# What every open gate has to say about its test.
EVIDENCE = ("test", "result", "device", "iOS", "date", "person")

# Where a covered path may be. The app's build phase declares the same places as its input, because Xcode's
# sandbox hides everything else from it.
AREAS = ("App", "Config", "Core/Package.swift", "Core/Sources", "Evaluation", "Intents", "Widget")

CORE = "Core/Sources/LookTwiceCore/"
PHOTOS = "Core/Sources/LookTwicePhotos/"
ADAPTER = "Core/Sources/PhotosDeleteAdapter"

LEVELS = ("strict", "standard", "relaxed")
VERSIONS = (18, 26, 27)


class Gate(NamedTuple):
    """What one gate asks for beyond the evidence all of them need."""

    # The least its test has to cover. A person can add to it.
    must_cover: Tuple[str, ...]
    # The numbers its test sets. They exist nowhere else.
    values: Tuple[str, ...] = ()
    # The major iOS version it opens.
    version: Optional[int] = None


# What a labeled photo set was judged on: the numbers Vision gives, the picture it sees, and the set itself.
SCORED = (PHOTOS + "VisionAnalyzer.swift", PHOTOS + "PhotoKitImages.swift", "Evaluation/held-out")
GROUPED = (CORE + "Similarity", CORE + "Model/StartingValues.swift") + SCORED
# The delete matrix: which photos are RAW or part of a burst, what locks them, and the request itself.
READ = (CORE + "Model", PHOTOS + "InView.swift", PHOTOS + "LibraryItem+Photos.swift", PHOTOS + "PhotoKitLibrary.swift")
DELETED = (ADAPTER, CORE + "DeleteQueue") + READ
# The kill matrix and the fidelity checks: the job with its journal and its limits, what a launch settles, the export,
# the save, and what is read back.
COPIED = (CORE + "CopyMaker", CORE + "Engine", CORE + "Library", CORE + "Storage", PHOTOS + "MediaExporter.swift",
          PHOTOS + "MediaFacts+AVFoundation.swift", PHOTOS + "PhotoKitCopySaver.swift", PHOTOS + "PhotoKitFiles.swift",
          PHOTOS + "PhotosRequest.swift", PHOTOS + "Video.swift") + READ

GATES = {
    # The contract tests, and all the code they run through.
    "real-deletes": Gate((ADAPTER,) + tuple(CORE + part for part in (
        "CopyMaker", "DeleteQueue", "Engine", "Index", "Library", "Model", "Similarity", "Storage"))),
    "level-strict": Gate(GROUPED, ("threshold",)),
    "level-standard": Gate(GROUPED, ("threshold", "usefulnessFloor")),
    "level-relaxed": Gate(GROUPED, ("threshold",)),
    # These two are judged inside the groups and against their keepers.
    "face-band": Gate((CORE + "Scoring",) + GROUPED, ("bandWidth",)),
    "only-here": Gate((CORE + "Review/OnlyHere.swift", CORE + "Scoring") + GROUPED),
    "utility-list": Gate(SCORED),
    **{"raw-ios-%d" % version: Gate(DELETED, version=version) for version in VERSIONS},
    **{"burst-ios-%d" % version: Gate(DELETED, version=version) for version in VERSIONS},
    "copy-jobs": Gate(COPIED),
    "mac-availability": Gate(DELETED + COPIED),
}


class Fault(Exception):
    """Something a person has to put right."""


def read(name):
    """The evidence of an open gate, or None while the gate is closed."""
    try:
        with open(path_of(name), encoding="utf-8") as file:
            gate = json.load(file, object_pairs_hook=without_repeats)
    except FileNotFoundError:
        raise Fault("the file is missing")
    except ValueError as error:
        raise Fault("this is not JSON: %s" % error)
    if gate == {"state": "closed"}:
        return None
    if not isinstance(gate, dict) or gate.get("state") != "open":
        raise Fault('a closed gate holds {"state": "closed"} and nothing else, and an open one says "state": "open"')

    rule = GATES[name]
    fields = {"state", "covers", "hash", *EVIDENCE, *rule.values}
    if set(gate) != fields:
        missing, unknown = sorted(fields - set(gate)), sorted(set(gate) - fields)
        raise Fault("it is open" + (" without " + ", ".join(missing) if missing else "")
                    + (" with fields that mean nothing here: " + ", ".join(unknown) if unknown else ""))
    for field in EVIDENCE:
        if not isinstance(gate[field], str) or not gate[field].strip():
            raise Fault("%s says nothing" % field)
    if not is_day(gate["date"]):
        raise Fault("date is not a day such as 2027-01-31")
    if not re.fullmatch(r"\d+(\.\d+){1,2}", gate["iOS"]):
        raise Fault("iOS is not a version such as 27.3")
    if rule.version and not gate["iOS"].startswith("%d." % rule.version):
        raise Fault("the test ran on iOS %s, and this gate is for iOS %d" % (gate["iOS"], rule.version))
    for field in rule.values:
        if type(gate[field]) not in (int, float) or not 0 < gate[field] < math.inf:
            raise Fault("%s is not a number above zero" % field)
    covers = gate["covers"]
    if not isinstance(covers, list) or not all(isinstance(path, str) for path in covers):
        raise Fault("covers is not a list of paths")
    left_out = [needed for needed in rule.must_cover if not any(is_within(needed, path) for path in covers)]
    if left_out:
        raise Fault("covers leaves out " + ", ".join(left_out))
    if not isinstance(gate["hash"], str) or not re.fullmatch("[0-9a-f]{64}", gate["hash"]):
        raise Fault("hash is not what `gates.py hash` prints for these paths")
    return gate


def judge():
    """The gates that are open and hold, those whose code has changed since, and the files with a fault."""
    holding, outdated, faults = {}, [], {}
    for name in GATES:
        try:
            gate = read(name)
            if gate is None:
                continue
            if hash_of(gate["covers"]) == gate["hash"]:
                holding[name] = gate
            else:
                outdated.append(name)
        except FileNotFoundError:
            outdated.append(name)
        except Fault as fault:
            faults[path_of(name)] = str(fault)
    known = {name + ".json" for name in GATES} | {"README.md", "gates.py", ".DS_Store"}
    for stranger in sorted(set(os.listdir(os.path.join(ROOT, "Gates"))) - known):
        faults[os.path.join(ROOT, "Gates", stranger)] = "no gate has this name"
    return holding, outdated, faults


def hash_of(paths):
    """One hash over the name and the content of every file at or under these paths.

    A file named twice counts once. Neither the order of the paths nor the platform makes a difference, and
    nothing is left out but `.DS_Store`."""
    names = {unicodedata.normalize("NFC", name): name for path in paths for name in files_at(path)}
    total = hashlib.sha256()
    for name in sorted(names):
        with open(os.path.join(ROOT, names[name]), "rb") as file:
            content = file.read()
        # Each part goes in with its length, so no two sets of files can read the same.
        for part in (name.encode(), content):
            total.update(b"%d:" % len(part) + part)
    return total.hexdigest()


def files_at(path):
    """Every file at or under a path a person wrote down. Raises FileNotFoundError when there is none."""
    if not any(is_within(path, area) for area in AREAS):
        raise Fault("%s cannot be covered. A covered path is one of these, or inside one: %s"
                    % (path, ", ".join(AREAS)))
    path = path.rstrip("/")
    folder = ROOT
    for part in path.split("/"):
        # A Mac would also find a name in the wrong case, and Linux would not.
        if not os.path.isdir(folder) or part not in os.listdir(folder):
            raise FileNotFoundError(path)
        folder = os.path.join(folder, part)
    files = files_under(path)
    if not files:
        raise FileNotFoundError(path)
    return files


def files_under(path):
    whole = os.path.join(ROOT, path)
    if os.path.islink(whole):
        raise Fault("%s is a link, so what it stands for could change unnoticed" % path)
    if not os.path.isdir(whole):
        return [path]
    return [file for name in os.listdir(whole) if name != ".DS_Store" for file in files_under(path + "/" + name)]


def path_of(name):
    return os.path.join(ROOT, "Gates", name + ".json")


def is_within(path, area):
    return (path + "/").startswith(area.rstrip("/") + "/")


def is_day(text):
    try:
        return bool(re.fullmatch(r"\d{4}-\d{2}-\d{2}", text) and datetime.date.fromisoformat(text))
    except ValueError:
        return False


def without_repeats(pairs):
    names = [name for name, _ in pairs]
    if len(set(names)) != len(names):
        raise ValueError("a field appears twice")
    return dict(pairs)


# The commands


def say(kind, path, message):
    # Xcode shows a line in this form beside the file it names.
    print("%s:1: %s: %s" % (path, kind, message), file=sys.stderr)


def check():
    holding, outdated, faults = judge()
    for name in outdated:
        faults[path_of(name)] = "the code it covers has changed since the test. Rerun the test, or close the gate"
    for path, fault in faults.items():
        say("error", path, fault)
    if faults:
        return 1
    print("%d gates, %s." % (len(GATES), "all closed" if not holding else "open: " + ", ".join(holding)))
    return 0


def values():
    holding, outdated, faults = judge()
    for path, fault in faults.items():
        say("error", path, fault)
    if faults:
        return 1
    for name in outdated:
        say("warning", path_of(name), "the code it covers has changed since the test, so it counts as closed")
    # Mac availability is a switch in App Store Connect, so the app has no use for that gate.
    print(json.dumps({
        "format": 1,
        "realDeletes": "real-deletes" in holding,
        "levels": {level: holding["level-" + level]["threshold"] for level in LEVELS if "level-" + level in holding},
        "faceBandWidth": holding["face-band"]["bandWidth"] if "face-band" in holding else None,
        "onlyHere": "only-here" in holding,
        "utilityList": "utility-list" in holding,
        "rawQueueing": [version for version in VERSIONS if "raw-ios-%d" % version in holding],
        "burstQueueing": [version for version in VERSIONS if "burst-ios-%d" % version in holding],
        "copyJobs": "copy-jobs" in holding,
    }, indent=4))
    return 0


def adapter():
    """While the real-delete gate is closed the app holds no code path to a delete. Once it is open, the
    product and the flag go in together."""
    project = os.path.join(ROOT, "LookTwice.xcodeproj", "project.pbxproj")
    with open(project, encoding="utf-8") as file:
        is_linked = "PhotosDeleteAdapter" in file.read()
    is_flagged = "REAL_DELETES" in conditions().split()
    holding, outdated, _ = judge()
    is_open = "real-deletes" in holding
    if is_linked == is_flagged == is_open:
        return 0
    say("error", project,
        "the real-delete gate is %s, PhotosDeleteAdapter is %s and REAL_DELETES is %s. Gates/README.md says how "
        "the three go together"
        % ("open" if is_open else "out of date" if "real-deletes" in outdated else "closed",
           "linked" if is_linked else "not linked", "set" if is_flagged else "not set"))
    return 1


def conditions():
    """The conditions the app compiles with. Xcode tells its build phases. Anyone else reads the settings."""
    told = os.environ.get("SWIFT_ACTIVE_COMPILATION_CONDITIONS")
    if told is not None:
        return told
    found = []
    folder = os.path.join(ROOT, "Config")
    for name in os.listdir(folder):
        if name.endswith(".xcconfig"):
            with open(os.path.join(folder, name), encoding="utf-8") as file:
                found += [line.split("//")[0] for line in file]
    return " ".join(found)


def main(arguments):
    commands = {"check": check, "values": values, "adapter": adapter}
    if len(arguments) == 1 and arguments[0] in commands:
        return commands[arguments[0]]()
    if len(arguments) > 1 and arguments[0] == "hash":
        try:
            print(hash_of(arguments[1:]))
            return 0
        except FileNotFoundError as error:
            print("There is nothing at %s." % error, file=sys.stderr)
        except Fault as fault:
            print("%s." % fault, file=sys.stderr)
        return 1
    print(__doc__, file=sys.stderr)
    return 2


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
