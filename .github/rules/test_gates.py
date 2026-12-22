"""Opens, breaks and outdates gates in a scratch copy, and looks at what gates.py makes of it."""
import itertools
import json
import os
import subprocess
import sys
import tempfile
import unittest

import scratch
from scratch import gates

FIXTURE = os.path.join(os.path.dirname(os.path.abspath(__file__)), "every-gate-open.json")
CORE = "Core/Sources/LookTwiceCore/"

# What the tests of these gates would have set. The fixture holds the same numbers.
NUMBERS = {
    "level-strict": {"threshold": 0.31},
    "level-standard": {"threshold": 0.42, "usefulnessFloor": 0.6},
    "level-relaxed": {"threshold": 0.53},
    "face-band": {"bandWidth": 0.15},
}


class GatesTests(unittest.TestCase):
    def setUp(self):
        folder = tempfile.TemporaryDirectory()
        self.addCleanup(folder.cleanup)
        self.root = folder.name
        scratch.make(self.root)
        for gate in gates.GATES.values():
            for path in gate.must_cover:
                self.write(path if path.endswith(".swift") else path + "/A.swift", path)

    def write(self, path, content):
        scratch.write(self.root, path, content)

    def judge(self, *arguments, conditions=None):
        environment = dict(os.environ)
        environment.pop("SWIFT_ACTIVE_COMPILATION_CONDITIONS", None)
        if conditions is not None:
            environment["SWIFT_ACTIVE_COMPILATION_CONDITIONS"] = conditions
        return subprocess.run([sys.executable, os.path.join(self.root, "Gates", "gates.py"), *arguments],
                              env=environment, stdout=subprocess.PIPE, stderr=subprocess.PIPE, universal_newlines=True)

    def hash(self, *paths):
        run = self.judge("hash", *paths)
        self.assertEqual(run.returncode, 0, run.stderr)
        return run.stdout.strip()

    def evidence(self, name):
        gate = gates.GATES[name]
        return {
            "state": "open", "test": "A test", "result": "It passed", "device": "iPhone 17",
            "iOS": "%d.1" % (gate.version or 27), "date": "2027-01-31", "person": "Somebody",
            "covers": list(gate.must_cover), "hash": self.hash(*gate.must_cover), **NUMBERS.get(name, {})}

    def open(self, *names):
        for name in names:
            self.write("Gates/%s.json" % name, json.dumps(self.evidence(name)))

    def values(self):
        run = self.judge("values")
        self.assertEqual(run.returncode, 0, run.stderr)
        return json.loads(run.stdout), run.stderr

    def testClosedGatesOpenNothing(self):
        self.assertEqual(self.judge("check").returncode, 0)
        self.assertEqual(self.values(), ({
            "format": 1, "realDeletes": False, "levels": {}, "faceBandWidth": None, "onlyHere": False,
            "utilityList": False, "rawQueueing": [], "burstQueueing": [], "copyJobs": False}, ""))

    def testOpenGatesReachTheApp(self):
        self.open(*gates.GATES)
        self.assertEqual(self.judge("check").returncode, 0)
        with open(FIXTURE, encoding="utf-8") as file:
            self.assertEqual(self.values(), (json.load(file), ""))

    def testEachGateOpensOnlyWhatItIsFor(self):
        opens = {"real-deletes": "realDeletes", "face-band": "faceBandWidth", "only-here": "onlyHere",
                 "utility-list": "utilityList", "copy-jobs": "copyJobs", "mac-availability": None}
        closed, _ = self.values()
        for name in gates.GATES:
            self.open(name)
            opened, _ = self.values()
            kind = name.split("-")[0]
            expected = {"level": "levels", "raw": "rawQueueing", "burst": "burstQueueing"}.get(kind) or opens[name]
            self.assertEqual({key for key in closed if opened[key] != closed[key]}, {expected} - {None}, name)
            self.write("Gates/%s.json" % name, '{"state": "closed"}')

    def testAChangeToCoveredCodeClosesTheGateAndNotTheBuild(self):
        covering = {"real-deletes", "copy-jobs", "mac-availability"}
        file = CORE + "CopyMaker/A.swift"
        for change in ("edit", "add", "remove", "rename"):
            with self.subTest(change):
                self.write(file, "as tested")
                self.open(*gates.GATES)
                if change == "edit":
                    self.write(file, "changed")
                elif change == "add":
                    self.write(CORE + "CopyMaker/New/B.swift", "")
                else:
                    os.remove(os.path.join(self.root, file))
                    if change == "rename":
                        self.write(CORE + "CopyMaker/B.swift", "as tested")

                values, warnings = self.values()
                self.assertFalse(values["copyJobs"] or values["realDeletes"])
                self.assertEqual((values["rawQueueing"], values["onlyHere"]), ([18, 26, 27], True))
                check = self.judge("check")
                self.assertEqual(check.returncode, 1)
                for messages, kind in ((warnings, "warning"), (check.stderr, "error")):
                    named = {os.path.basename(line.split(":1: %s: " % kind)[0]) for line in messages.splitlines()}
                    self.assertEqual(named, {name + ".json" for name in covering})
                for path in ("New/B.swift", "B.swift"):
                    if os.path.exists(os.path.join(self.root, CORE, "CopyMaker", path)):
                        os.remove(os.path.join(self.root, CORE, "CopyMaker", path))

    def testNothingElseClosesAGate(self):
        self.open(*gates.GATES)
        self.write(CORE + "CopyMaker/.DS_Store", "a window's position")
        self.write("App/A.swift", "")
        self.write("Tests/A.swift", "")
        self.assertEqual(self.judge("check").returncode, 0)

    def testEvidenceThatIsNotWholeIsAFault(self):
        for name in ("raw-ios-26", "level-strict", "level-standard", "face-band"):
            whole = self.evidence(name)
            for field in set(whole) - {"state"}:
                with self.subTest(name, without=field):
                    self.refuses("Gates/%s.json" % name, json.dumps({**whole, field: None}), field)
                    del whole[field]
                    self.refuses("Gates/%s.json" % name, json.dumps(whole), field)
                    whole = self.evidence(name)

    def testEvidenceThatSaysSomethingWrongIsAFault(self):
        raw, level = self.evidence("raw-ios-26"), self.evidence("level-strict")
        for name, whole, changes, expected in [
            ("raw-ios-26", raw, {"person": " "}, "person"),
            ("raw-ios-26", raw, {"threshold": 0.3}, "threshold"),
            ("raw-ios-26", raw, {"date": "2027-02-30"}, "date"),
            ("raw-ios-26", raw, {"date": "31.1.2027"}, "date"),
            ("raw-ios-26", raw, {"iOS": "26"}, "iOS"),
            ("raw-ios-26", raw, {"iOS": "27.1"}, "iOS 26"),
            ("raw-ios-26", raw, {"covers": gates.ADAPTER}, "covers"),
            ("raw-ios-26", raw, {"covers": [gates.ADAPTER, CORE + "DeleteQueue/A.swift"]}, CORE + "DeleteQueue,"),
            ("raw-ios-26", raw, {"covers": [*gates.DELETED, "Tests/A.swift"]}, "Tests/A.swift"),
            ("raw-ios-26", raw, {"state": "Open"}, "state"),
            ("level-strict", level, {"threshold": 0}, "threshold"),
            ("level-strict", level, {"threshold": "0.3"}, "threshold"),
            ("level-strict", level, {"threshold": True}, "threshold"),
            ("level-strict", level, {"threshold": float("nan")}, "threshold"),
            ("level-strict", level, {"threshold": float("inf")}, "threshold"),
        ]:
            with self.subTest(name, **changes):
                self.refuses("Gates/%s.json" % name, json.dumps({**whole, **changes}), expected)

    def testAFileThatIsNoGateIsAFault(self):
        for path, content, expected in [
            ("Gates/copy-jobs.json", '{"state": "closed", "person": "Somebody"}', "state"),
            ("Gates/copy-jobs.json", '{"state": "open", "state": "closed"}', "twice"),
            ("Gates/copy-jobs.json", "closed", "JSON"),
            ("Gates/copy-jobs.json", "[]", "state"),
            ("Gates/raw-ios-28.json", '{"state": "closed"}', "no gate"),
        ]:
            with self.subTest(path, content=content):
                self.refuses(path, content, expected)
        os.remove(os.path.join(self.root, "Gates/raw-ios-28.json"))
        os.remove(os.path.join(self.root, "Gates/copy-jobs.json"))
        self.assertIn("missing", self.judge("check").stderr)

    def refuses(self, path, content, expected):
        """Both `check` and `values` fail and say why, and the build gets nothing to put into the app."""
        self.write(path, content)
        for command in ("check", "values"):
            run = self.judge(command)
            self.assertEqual((run.returncode, run.stdout), (1, ""))
            self.assertIn("%s:1: error: " % path, run.stderr)
            self.assertIn(expected, run.stderr)

    def testTheHashIsOfNamesAndContentsAlone(self):
        self.write("App/one/A.swift", "ab")
        self.write("App/one/B.swift", "c")
        whole = self.hash("App/one")
        for same in (["App/one/"], ["App/one/B.swift", "App/one/A.swift"], ["App/one/A.swift", "App/one"]):
            self.assertEqual(self.hash(*same), whole)

        self.write("App/one/A.swift", "a")
        self.write("App/one/B.swift", "bc")
        self.assertNotEqual(self.hash("App/one"), whole)

    def testWhatCannotBeCoveredHasNoHash(self):
        os.makedirs(os.path.join(self.root, "App", "empty"))
        self.write("Tests/A.swift", "")
        os.symlink("../../Tests/A.swift", os.path.join(self.root, CORE, "Link.swift"))
        for path in ("App/none", "App/empty", "Tests/A.swift", "Core/Sources/../../Tests/A.swift", "/etc/hosts",
                     "core/Sources", CORE + "Link.swift", CORE):
            run = self.judge("hash", path)
            self.assertEqual((run.returncode, run.stdout), (1, ""), path)

    def testLinkFlagAndGateGoTogether(self):
        for is_linked, is_flagged, is_open in itertools.product((False, True), repeat=3):
            product = "PhotosDeleteAdapter" if is_linked else "LookTwiceCore"
            self.write(scratch.PROJECT, "productName = %s;" % product)
            condition = "$(inherited) REAL_DELETES" if is_flagged else "// REAL_DELETES"
            self.write("Config/App.xcconfig", "SWIFT_ACTIVE_COMPILATION_CONDITIONS = " + condition)
            if is_open:
                self.open("real-deletes")
            else:
                self.write("Gates/real-deletes.json", '{"state": "closed"}')
            fits = is_linked == is_flagged == is_open
            with self.subTest(linked=is_linked, flagged=is_flagged, open=is_open):
                self.assertEqual(self.judge("adapter").returncode, 0 if fits else 1)
                # Inside a build phase Xcode has the last word on the flag.
                self.assertEqual(self.judge("adapter", conditions="DEBUG REAL_DELETES").returncode,
                                 0 if is_linked and is_open else 1)
                self.assertEqual(self.judge("adapter", conditions="DEBUG").returncode, 1 if is_linked or is_open else 0)
        # The evidence no longer holds, and the code for a delete is still in the app.
        self.write(CORE + "DeleteQueue/A.swift", "changed")
        stale = self.judge("adapter")
        self.assertEqual(stale.returncode, 1)
        self.assertIn("out of date", stale.stderr)


class BuildPhaseTests(unittest.TestCase):
    def testTheBuildWatchesEverythingAGateCanCover(self):
        """What is not declared is hidden from the phase by Xcode's sandbox, and a change to it does not run it."""
        with open(os.path.join(scratch.REPOSITORY, scratch.PROJECT), encoding="utf-8") as file:
            inputs = file.read().split("inputPaths = (")[1].split(");")[0]
        for path in ("Gates", *gates.AREAS):
            self.assertIn('"$(SRCROOT)/%s"' % path, inputs)


if __name__ == "__main__":
    unittest.main()
