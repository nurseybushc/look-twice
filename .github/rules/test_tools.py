"""Tests protected.py, simulators.py and product.py."""
import os
import tempfile
import unittest

import product
import protected
import rules
import scratch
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


if __name__ == "__main__":
    unittest.main()
