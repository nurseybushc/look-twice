"""Tests protected.py, simulators.py, product.py, seed.py, start_simulator.sh and photos_tests.sh."""
import contextlib
import io
import os
import pathlib
import re
import subprocess
import tempfile
import unittest
from unittest import mock

import product
import protected
import rules
import scratch
import seed
import simulators


class ProtectedTests(unittest.TestCase):
    def testFindsEveryChangeToAProtectedFolder(self):
        names = ["Reference/model.py", "Gates/real-deletes.json", ".github/workflows/ci.yml", "gates/real-deletes.json",
                 ".GitHub/rules/rules.py", "Gates"]
        self.assertEqual(protected.touched(names), names)

    def testLetsEverythingElsePass(self):
        names = ["App/A.swift", "Core/Gates/A.swift", "docs/Reference/a.md", ".gitignore", ""]
        self.assertEqual(protected.touched(names), [])


class SimulatorTests(unittest.TestCase):
    def choose(self, **runtimes):
        chosen = simulators.choose({"com.apple.CoreSimulator.SimRuntime." + runtime.replace("_", "-"): [
            {"name": name, "udid": runtime} for name in names] for runtime, names in runtimes.items()})
        return chosen and [(simulator["name"], simulator["udid"]) for simulator in chosen]

    def testTakesTheNewestVersionThatHasBoth(self):
        both = ["iPhone 17 Pro", "iPhone 17", "iPad mini", "iPad Pro"]
        chosen = self.choose(iOS_18_6=both, iOS_26_10=both, iOS_26_9=both, iOS_27_3=["iPhone 18"], tvOS_27_3=both)
        self.assertEqual(chosen, [("iPhone 17 Pro", "iOS_26_10"), ("iPad mini", "iOS_26_10")])

    def testFindsNoneWhenOneIsMissingOrTooOld(self):
        self.assertIsNone(self.choose())
        apart = self.choose(iOS_27_3=["iPhone 17"], iOS_26_4=["iPad mini"], iOS_17_5=["iPhone 15", "iPad mini"])
        self.assertIsNone(apart)


class ProductTests(unittest.TestCase):
    CLOSED, OPEN = '{"realDeletes": false}\n', '{"realDeletes": true}\n'
    CLEAN = product.PROGRAM[0] + b"switchedOff _" + product.CORE

    def findings(self, gates, files, folder="Release-iphoneos"):
        with tempfile.TemporaryDirectory() as products:
            app = os.path.join(products, folder, "LookTwice.app")
            for name, content in files.items():
                scratch.write(app, name, content)
            return list(product.findings(app, gates))

    def testACleanAppPasses(self):
        self.assertEqual(self.findings(self.CLOSED, {"LookTwice": self.CLEAN, "Gates.json": self.CLOSED}), [])

    def testWhatMustNotBeInAnAppIsFoundInEveryProgram(self):
        for name in ("LookTwice", "LookTwice.debug.dylib", "PlugIns/LookTwiceWidget.appex/LookTwiceWidget"):
            for start in product.PROGRAM:
                for part in (product.SWITCHES, b"deleteAssets:"):
                    files = {"Core": self.CLEAN, name: start + part, "Gates.json": self.CLOSED}
                    self.assertEqual(len(self.findings(self.CLOSED, files)), 1, (name, part))

    def testOnlyADebugBuildCanBeToldToRunTheCopyTests(self):
        files = {"LookTwice": self.CLEAN + product.TEST_RUN, "Gates.json": self.CLOSED}
        self.assertEqual(self.findings(self.CLOSED, files, "Debug-iphonesimulator"), [])
        for folder in ("Release-iphoneos", "Applications"):
            self.assertEqual(len(self.findings(self.CLOSED, files, folder)), 1, folder)

    def testTheVariableIsTheOneTheAppReads(self):
        self.assertIn('environment["%s"]' % product.TEST_RUN.decode(), rules.read(rules.TEST_RUN))

    def testADeleteMayBeInAnAppWhoseGateIsOpen(self):
        files = {"LookTwice": self.CLEAN + b"deleteAssets:", "Gates.json": self.OPEN}
        self.assertEqual(self.findings(self.OPEN, files), [])

    def testAProgramThatCannotBeReadIsNotTakenForClean(self):
        stripped = product.PROGRAM[0] + product.CORE
        for files in ({}, {"LookTwice": product.PROGRAM[0]}, {"LookTwice": self.CLEAN, "Widget": stripped}):
            self.assertEqual(len(self.findings(self.CLOSED, {**files, "Gates.json": self.CLOSED})), 1, files)

    def testGatesThatAreMissingOrOldAreFound(self):
        self.assertEqual(len(self.findings(self.CLOSED, {"LookTwice": self.CLEAN})), 1)
        self.assertEqual(len(self.findings(self.CLOSED, {"LookTwice": self.CLEAN, "Gates.json": self.OPEN})), 1)


class SeedTests(unittest.TestCase):
    def testTheFilesOfOneItemGoInTogether(self):
        names = ["b.mov", "a.heic", "c.dng", "b.heic", "c.jpg", "b-2.heic"]
        self.assertEqual(seed.items(names), [["a.heic"], ["b-2.heic"], ["b.heic", "b.mov"], ["c.dng", "c.jpg"]])

    def testASlowAnswerIsWaitedFor(self):
        with mock.patch.object(seed.subprocess, "run") as run:
            run.return_value.returncode = 0
            self.assertTrue(seed.add("UDID", ["a.heic"]))
        self.assertIsNone(run.call_args[1].get("timeout"))

    def testWhatFinderLeavesInAFolderStaysOut(self):
        with tempfile.TemporaryDirectory() as folder, contextlib.redirect_stdout(io.StringIO()), \
                mock.patch.object(seed, "add", return_value=True) as add:
            for name in (".DS_Store", "a.heic"):
                scratch.write(folder, name, "")
            self.assertEqual(seed.main("UDID", folder), 0)
            add.assert_called_once_with("UDID", [os.path.join(folder, "a.heic")])

    def testAnItemThatDoesNotGoInIsTriedAgainAndThenNamed(self):
        for answers, result, said in (([False, True], 0, "added a.heic"), ([False] * seed.TRIES, 1, "::error")):
            with tempfile.TemporaryDirectory() as folder, contextlib.redirect_stdout(io.StringIO()) as output, \
                    mock.patch.object(seed.time, "sleep"), mock.patch.object(seed, "add", side_effect=answers) as add:
                scratch.write(folder, "a.heic", "")
                self.assertEqual(seed.main("UDID", folder), result)
            self.assertEqual(add.call_count, len(answers))
            self.assertIn(said, output.getvalue())


class StartSimulatorTests(unittest.TestCase):
    def isReady(self, failing):
        """Whether the script calls the simulator ready when one command of simctl fails."""
        with tempfile.TemporaryDirectory() as folder:
            scratch.write(folder, "xcrun", '#!/bin/bash\n[ "$2" != "%s" ]\n' % failing)
            os.chmod(os.path.join(folder, "xcrun"), 0o755)
            script = os.path.join(scratch.REPOSITORY, ".github/rules/start_simulator.sh")
            return subprocess.run(["bash", script, "UDID"], env={"PATH": folder + ":/usr/bin:/bin"},
                                  stdout=subprocess.DEVNULL).returncode == 0

    def testOnlyASimulatorThatDoesNotStartStopsTheJob(self):
        self.assertTrue(self.isReady(failing="none"))
        self.assertTrue(self.isReady(failing="spawn"))
        self.assertFalse(self.isReady(failing="bootstatus"))


class PhotosTestsTests(unittest.TestCase):
    SCRIPT = ".github/rules/photos_tests.sh"

    def calls(self, *arguments, own=None):
        """What the script asks of xcrun and xcodebuild, which are only stand-ins here. The settings are not the real
        ones: a file with settings of one's own is on some Macs and not on others."""
        with tempfile.TemporaryDirectory() as folder:
            scratch.write(folder, self.SCRIPT, rules.read(self.SCRIPT))
            scratch.write(folder, "Config/Shared.xcconfig", "LOOKTWICE_ID = shared\n")
            if own:
                scratch.write(folder, "Config/Signing.local.xcconfig", own)
            for name in ("xcrun", "xcodebuild"):
                scratch.write(folder, name, '#!/bin/bash\necho "%s $*" >> "$RUNNER_TEMP/calls"\n'
                                            'echo $PPID > "$RUNNER_TEMP/parent"\n' % name)
                os.chmod(os.path.join(folder, name), 0o755)
            subprocess.run(["bash", os.path.join(folder, self.SCRIPT), *arguments], check=True,
                           env={"PATH": folder + ":/usr/bin:/bin", "RUNNER_TEMP": folder,
                                "IPHONE": "platform=iOS Simulator,id=UDID"})
            with open(os.path.join(folder, "parent"), encoding="utf-8") as parent:
                self.parent = int(parent.read())
            with open(os.path.join(folder, "calls"), encoding="utf-8") as calls:
                return calls.read().splitlines()

    def testAnAppWithFullAccessIsInstalledAndAllowed(self):
        install, allow, test = self.calls("kills", "full", "ATests", "BTests/KillTests/testOne")
        self.assertRegex(install, r"^xcrun simctl install UDID \S+/LookTwice\.app$")
        self.assertEqual(allow, "xcrun simctl privacy UDID grant photos shared")
        self.assertRegex(test, r"^xcodebuild test-without-building .* -destination platform=iOS Simulator,id=UDID .*"
                               r"/results/kills\.xcresult -only-testing:ATests -only-testing:BTests/KillTests/testOne$")

    def testANewAppIsTakenOffFirst(self):
        remove, test = self.calls("welcome", "new", "ATests")
        self.assertEqual(remove, "xcrun simctl uninstall UDID shared")
        self.assertTrue(test.endswith("/results/welcome.xcresult -only-testing:ATests"))

    def testAnIdentifierOfOnesOwnGoesFirst(self):
        remove, _ = self.calls("welcome", "new", "ATests", own="DEVELOPMENT_TEAM = TEAM\nLOOKTWICE_ID = own\n")
        self.assertEqual(remove, "xcrun simctl uninstall UDID own")

    def testNoShellIsLeftBetweenCIAndTheTests(self):
        """At a time limit CI ends what it has started. A shell would end by itself then, and the tests go on."""
        self.calls("library", "full", "ATests")
        self.assertEqual(self.parent, os.getpid())

    def testEveryTestThatIsToBeRunIsThere(self):
        """xcodebuild runs nothing for a name that no test has, and calls that a success."""
        for path in (".github/workflows/ci.yml", "Tests/DeviceTests/README.md"):
            named = re.findall(r"\bLookTwice(\w*Tests)((?:/\w+)*)", rules.read(path))
            self.assertGreater(len(named), 5, path)
            for folder, names in named:
                files = pathlib.Path(scratch.REPOSITORY, "Tests", folder).glob("*.swift")
                code = "\n".join(file.read_text("utf-8") for file in files)
                for name in names.split("/")[1:]:
                    self.assertTrue(re.search(r"\b(?:class|struct|func) %s\b" % name, code), (path, folder, name))


if __name__ == "__main__":
    unittest.main()
