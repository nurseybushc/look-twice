"""Shows each rule small examples it has to catch, and near misses it has to let pass.

    python3 -m unittest discover -s .github/rules"""
import json
import os
import tempfile
import unittest

import rules
import scratch
from scratch import PROJECT
from swift_source import SwiftSource

APPROVED = json.loads(rules.read(".github/rules/approved-statements.json"))
SAFETY = "App/Safety.xcstrings"
WORDS = "App/Localizable.xcstrings"
COMMIT = "0123456789abcdef0123456789abcdef01234567"


def catalog(**strings):
    return json.dumps({"sourceLanguage": "en", "version": "1.0", "strings": strings}, ensure_ascii=False, indent=2)


def text(value, language="en"):
    return {"localizations": {language: {"stringUnit": {"state": "translated", "value": value}}}}


def photos(line):
    return "import LookTwicePhotos\n" + line


def debug(line):
    return "#if DEBUG\n%s\n#endif\n" % photos(line)


# For each rule: a file, what is in it, and the line the finding has to name.
BAD = {
    "networking": [
        ("App/A.swift", "import Network", 1),
        ("Widget/A.swift", "import Foundation\nimport struct WebKit.WKWebView", 2),
        ("Intents/A.swift", "@preconcurrency import CFNetwork", 1),
        ("App/A.swift", "import SwiftUI; import CloudKit", 1),
        ("Tests/CoreTests/A.swift", "import SomethingNew", 1),
        ("App/A.swift", "let session = URLSession.shared", 1),
        ("App/A.swift", "let request = URLRequest(url: url)", 1),
        ("App/A.swift", "let session = AVAssetDownloadURLSession(configuration: x)", 1),
        ("App/A.swift", "/* one /* two */ */ URLSession.shared", 1),
        ("App/A.swift", 'print("a \\(b ? "c" : "\\(URLSession.shared)")")', 1),
        ("App/A.swift", 'let quote = "\\""; URLSession.shared', 1),
        ("App/A.swift", 'let raw = #"\\"#; URLSession.shared', 1),
        ("App/A.swift", "let one = socket(AF_INET, SOCK_STREAM, 0)", 1),
        ("App/A.swift", 'Stream.getStreamsToHost(withName: "a", port: 1, inputStream: &i, outputStream: &o)', 1),
        ("App/A.swift", "CFSocketCreate(nil, 0, 0, 0, 0, nil, nil)", 1),
        ("App/A.swift", "CFReadStreamCreateForHTTPRequest(nil, request)", 1),
        ("App/A.swift", "AsyncImage(url: url)", 1),
        ("App/A.swift", "CLGeocoder().reverseGeocodeLocation(place)", 1),
        ("Core/Sources/LookTwiceStore/A.swift", "ModelConfiguration(cloudKitDatabase: .automatic)", 1),
        ("App/A.swift", 'let page = URL(string: "a")!\nlet all = try String(contentsOf: page)', 2),
        ("App/A.swift", 'let page = try URL(typed, strategy: .url)\nlet film = AVURLAsset(url: page)', 2),
        ("Core/Sources/LookTwiceCore/a.c", "int a;", 1),
    ],
    "changes": [
        ("App/A.swift", "\nPHPhotoLibrary.shared().performChanges { }", 2),
        ("App/A.swift", "try library.performChangesAndWait { }", 1),
        ("Core/Sources/LookTwicePhotos/PhotoKitLibrary.swift", "PHAssetCreationRequest.forAsset()", 1),
        ("Core/Sources/LookTwiceCore/DeleteQueue/A.swift", "PHAssetChangeRequest.deleteAssets(all)", 1),
        ("Tests/DeviceTests/A.swift", "PHAssetCollectionChangeRequest.deleteAssetCollections(albums)", 1),
        (rules.SAVER, "PHAssetChangeRequest.deleteAssets(all)", 1),
        (rules.SAVER, "PHAssetChangeRequest(for: original).isFavorite = true", 1),
        (rules.SAVER, "album.removeAssets(all)", 1),
        (rules.DELETER + "A.swift", "PHAssetChangeRequest(for: photo).revertAssetContentToOriginal()", 1),
        ("App/A.swift", "UIImageWriteToSavedPhotosAlbum(image, nil, nil, nil)", 1),
    ],
    "keys": [
        ("App/A.swift", 'let size = resource.value(forKey: "size")', 1),
        ("App/A.swift", "let size = resource.value( forKeyPath: name)", 1),
        ("App/A.swift", 'photo.setValue(answer(), forKey: "isFavorite")', 1),
        ("App/A.swift", "let name = #keyPath(PHAsset.isHidden)", 1),
        ("App/A.swift", 'photo.perform(NSSelectorFromString("a"))', 1),
        ("App/A.swift", 'let undocumented = "fileSize"', 1),
    ],
    "wording": [
        ("App/A.swift", 'let one = "fine"\nText("2 GB freed")', 2),
        ("App/A.swift", 'Text("You can recover \\(count) photos")', 1),
        ("App/A.swift", 'Text("Unrecoverable")', 1),
        ("App/A.swift", 'Text("""\n    Kept for 30\n    days.\n    """)', 1),
        ("App/A.swift", 'Text("""\n    Kept for 30 \\\n    days.\n    """)', 1),
        ("App/A.swift", 'Text(#"A 30-day wait"#)', 1),
        ("App/A.swift", 'Text("30\\u{a0}days")', 1),
        ("App/A.swift", 'Text("\\(kept ? "for 30 days" : "")")', 1),
        ("Intents/A.swift", 'static let title: LocalizedStringResource = "Recover photos"', 1),
        ("App/A.swift", 'Text("%s", tableName: "Safety")' % APPROVED[1], 1),
        ("App/A.swift", 'let a = 1\nLocalizedStringResource("statement.99 \\(a)", table: "Safety")', 2),
        ("App/A.swift", 'let a = 1\nLocalizedStringResource("statement.0", table: "Safety")', 2),
        ("Config/A.plist", "<plist>\n<string>Kept for 30 days</string>\n</plist>", 2),
        ("Config/A.xcconfig", "INFOPLIST_KEY_NSPhotoLibraryUsageDescription = Recovers space", 1),
        ("SampleLibrary/a.json", '{"album": "30 days in Spain"}', 1),
        (WORDS, catalog(**{"Space freed": {}}), 5),
        (WORDS, catalog(done=text("Space freed")), 10),
        (WORDS, catalog(done={"localizations": {"en": {"variations": {"plural": {
            "other": {"stringUnit": {"value": "Recovered"}}}}}}}), 12),
        (WORDS, catalog(done=text("Fertig", "de")), 10),
        (WORDS, catalog(**{APPROVED[1]: {}}), 5),
        (SAFETY, catalog(**{statement: {} for statement in APPROVED[:-1]}), 1),
        (SAFETY, catalog(**{statement: {} for statement in APPROVED[1:]},
                         reworded=text(APPROVED[0].replace("every", "any"))), 1),
        (SAFETY, catalog(**{statement: {} for statement in APPROVED}, more=text("You can recover it.")), 18),
        (SAFETY, catalog(**{statement: {} for statement in APPROVED}, more=text("Das bleibt.", "de")), 18),
    ],
    "gates": [
        ("Gates/real-deletes.json", '{"state": "open"}', None),
        ("Gates/more-deletes.json", '{"state": "closed"}', None),
        (PROJECT, "productName = PhotosDeleteAdapter;", None),
        ("Config/App.xcconfig", "SWIFT_ACTIVE_COMPILATION_CONDITIONS = $(inherited) REAL_DELETES", None),
        ("App/A.swift", photos("Parts(gates: SampleLibrary.gates)"), 2),
        ("App/A.swift", photos("Parts(gates: Gates(builtIn: chosen))"), 2),
        ("App/A.swift", photos("parts.gates.copyJobs = true"), 2),
        ("App/A.swift", photos("parts.gates.levels[.strict] = 1"), 2),
        ("App/A.swift", photos("parts.gates = opened"), 2),
        ("App/A.swift", "import LookTwiceCore\nfunc open(_ gates: inout Gates) { gates.realDeletes = true }", 2),
        # The one exception is one line, in one file, in a debug build.
        ("App/A.swift", debug("parts.gates.copyJobs = true"), 3),
        (rules.TEST_RUN, photos("parts.gates.copyJobs = true"), 2),
        (rules.TEST_RUN, debug("parts.gates.rawQueueing = true"), 3),
        (rules.TEST_RUN, debug("parts.gates.copyJobs = isOn"), 3),
        (rules.TEST_RUN, debug("parts.gates.copyJobs = true; parts.gates.burstQueueing = true"), 3),
        (rules.TEST_RUN, debug("") + "parts.gates.copyJobs = true\n", 5),
        (rules.TEST_RUN, debug("#else\nparts.gates.copyJobs = true"), 4),
        (rules.TEST_RUN, debug("#elseif os(iOS)\nparts.gates.copyJobs = true"), 4),
        (rules.TEST_RUN, "#if !DEBUG\n%s\n#endif" % photos("parts.gates.copyJobs = true"), 3),
        (rules.TEST_RUN, "// #if DEBUG\n%s\n// #endif" % photos("parts.gates.copyJobs = true"), 3),
    ],
    "links": [("App/A.swift", "Button(name) {}\nNavigationLink(value: step) { Text(name) }", 2)],
    "packages": [
        ("Core/Package.swift", '.package(\n    url: "https://example.com/a", from: "1.0.0")', 1),
        ("Core/Package.swift", '.package(name: "A", url: "https://example.com/a", from: "1.0.0")', 1),
        ("Tests/Package.swift", '\n.binaryTarget(name: "A", path: "A.zip")', 2),
        (PROJECT, "\nisa = XCRemoteSwiftPackageReference;", 2),
        ("Core/Package.resolved", "{}", 1),
        ("Vendor/A.xcframework/Info.plist", "", 1),
        (".gitmodules", "", 1),
    ],
    "shortcuts": [
        ("Intents/A.swift", "await model.session?.delete(photo, from: .months)", 1),
        ("Intents/A.swift", "try await model.library!.engine.queue.delete(photo, from: .months)", 1),
        ("Intents/A.swift", "\nawait model\n    .session?.queueOthers(in: group)", 2),
        ("Intents/A.swift", "model.session?.review?.confirm()", 1),
        ("Intents/A.swift", "let app = model\nawait app.session?.keepAll(in: group)", 1),
        ("Intents/A.swift", "await emptyQueue(of: model)", 1),
        ("Intents/A.swift", "let session = model[keyPath: \\.session]", 1),
        ("Intents/A.swift", "let session = _model.wrappedValue.session", 1),
        ("Intents/A.swift", "@Dependency var app: AppModel", 1),
        ("Intents/A.swift", "@Dependency var model: AppModel\n@Dependency var queue: DeleteQueue", 2),
        ("Intents/A.swift", "extension Session { func deleteAll() {} }", 1),
        ("Intents/A.swift", "await deleteEverything()", 1),
        ("Widget/A.swift", "let copy = try await CopyMaker(library).make(.still, of: photo)", 1),
        ("Widget/A.swift", "let engine = try await ReviewEngine(parts)", 1),
        ("App/A.swift", "import AppIntents\nstruct EmptyQueue: AppIntent {}", 2),
        ("Core/Sources/LookTwiceCore/A.swift", "@AppIntent(schema: .photos.deleteAssets)\nstruct Delete {}", 1),
    ],
    "secrets": [
        ("Config/Shared.xcconfig", "\nDEVELOPMENT_TEAM = ABCDE12345", 2),
        (PROJECT, "DEVELOPMENT_TEAM = ABCDE12345;", 1),
        ("ExportOptions.plist", "<key>teamID</key>\n<string>ABCDE12345</string>", 1),
        ("Config/App.xcconfig", "CODE_SIGN_IDENTITY[sdk=iphoneos*] = Apple Development", 1),
        ("Config/App.xcconfig", 'PROVISIONING_PROFILE_SPECIFIER = "Look Twice"', 1),
        ("docs/release.md", "Signed as Apple Distribution: Somebody (ABCDE12345).", 1),
        ("docs/release.md", "-----BEGIN PRIVATE KEY-----", 1),
        ("AuthKey.p8", "", 1),
    ],
    "contracts": [
        ("Tests/ContractTests/Contracts.swift", "@Suite struct S10Other {}", 1),
        ("Tests/ContractTests/Contracts.swift", "// Tests S1 to S7 and C1 to C7.", 1),
        ("Tests/PropertyTests/A.swift", "import Testing\n@Test(.disabled()) func a() {}", 2),
        ("Tests/PropertyTests/A.swift", "@Test(.enabled(if: isSlow)) func a() {}", 1),
        ("Tests/ContractTests/A.swift", "@Test func a() throws { try Test.cancel() }", 1),
    ],
    "workflows": [
        (".github/workflows/a.yml", "steps:\n  - uses: actions/checkout@v7", 2),
        (".github/workflows/a.yml", "  - uses: somebody/checkout@" + COMMIT, 1),
        (".github/workflows/a.yml", "env:\n  TOKEN: ${{ secrets.TOKEN }}", 2),
        (".github/workflows/a.yml", "runs-on: [self-hosted, macOS]", 1),
        (".github/workflows/a.yml", "permissions:\n  contents: write", 2),
    ],
}

# For each rule: a file it has to find nothing in.
FINE = {
    "networking": [
        ("App/A.swift", '// import Network\n/* URLSession /* and */ sockets */\nlet name = "URLSession"'),
        ("App/A.swift", 'let page = URL(string: "looktwice://queue")!\nitems.append(contentsOf: more)'),
        ("App/A.swift", "let bytes = try Data(contentsOf: file)"),
        ("Core/Sources/LookTwiceStore/A.swift", "ModelConfiguration(cloudKitDatabase: .none)"),
        ("Tests/CoreTests/A.swift", "@testable import LookTwiceCore\nimport os.log"),
        ("Reference/model.c", "int a;"),
    ],
    "changes": [
        (rules.SAVER, "library.performChanges {\n    let copy = PHAssetCreationRequest.forAsset()\n"
                      "    PHAssetCollectionChangeRequest(for: album)?.addAssets([copy])\n}"),
        (rules.DELETER + "A.swift", "library.performChanges { PHAssetChangeRequest.deleteAssets(all) }"),
        ("App/A.swift", "// Only the adapter calls deleteAssets inside performChanges."),
    ],
    "keys": [
        ("App/A.swift", "let bytes = try file.resourceValues(forKeys: [.fileSizeKey]).fileSize"),
        ("App/A.swift", "let dates = photos.map(\\.creationDate)\nlet one = dictionary[key]"),
    ],
    "wording": [
        ("App/A.swift", '// Never say recover.\ncase recovered\nText("130 days of freedom")'),
        ("Tests/CoreTests/A.swift", 'let words = ["freed", "recover", "30 days"]'),
        ("App/A.swift", 'LocalizedStringResource(\n    "statement.0 \\(a.text(in: .short))",\n    table: "Safety")'),
        (WORDS, catalog(done={"comment": "Never say recover.", **text("Removed from your library")})),
        (SAFETY, catalog(**{statement: {} for statement in APPROVED}, more=text("Something you kept can’t be found"))),
        (SAFETY, catalog(**{str(number): text(statement) for number, statement in enumerate(APPROVED)})),
    ],
    "gates": [
        ("App/A.swift", photos('Parts(gates: Gates(\n    builtIn: Bundle.main.url(forResource: "Gates", withExtension: '
                               '"json")))').replace("(\n    ", "(")),
        ("App/A.swift", photos("if engine.gates.copyJobs == true {}")),
        ("App/A.swift", "import LookTwiceCore\nlet lines = Lines(gates: engine.gates)"),
        ("App/Sample/A.swift", "import LookTwiceFake\nvar gates = Gates()\ngates.copyJobs = true"),
        (rules.TEST_RUN, "// A test.\n" + debug("#if A\n#else\n#endif\nparts.gates.copyJobs = true // On")),
    ],
    "links": [("App/A.swift", "/// Not a `NavigationLink`.\nButton(name) { navigator.open(step) }")],
    "packages": [("Tests/Package.swift", '.package(path: "../Core", traits: ["RuleSwitches"])')],
    "shortcuts": [
        ("Intents/A.swift", "// It never sees the DeleteQueue.\n@Dependency var model: AppModel\n"
                            "await model.open(Place.queue)\nawait self.model.open(.months)\nmodel.sharedCounts"),
        ("Widget/A.swift", 'let counts: SharedCounts?\nText("DeleteQueue")\nText(counts.queued, format: .number)'),
        ("App/A.swift", "import AppIntents\nlet session = model.session\nlet queue: DeleteQueue"),
    ],
    "secrets": [
        ("Config/Shared.xcconfig", "// DEVELOPMENT_TEAM = <your team ID>\nDEVELOPMENT_TEAM =\nCODE_SIGN_IDENTITY = -"),
        ("App/a.png", b"\x89PNG\xff\xfe"),
    ],
    "contracts": [
        ("App/A.swift", "Button(title).disabled(isBusy)"),
        ("Tests/ContractTests/A.swift", "// Never .disabled(\n@Test func a() { #expect(session.isEnabled) }"),
    ],
    "workflows": [
        (".github/workflows/a.yml",
         "# No secrets and no self-hosted runner.\n  - uses: actions/checkout@%s # v7" % COMMIT),
        (".github/workflows/a.yml", "permissions:\n  contents: read"),
    ],
}


class RulesTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        folder = tempfile.TemporaryDirectory()
        cls.addClassCleanup(folder.cleanup)
        cls.addClassCleanup(setattr, rules, "ROOT", rules.ROOT)
        rules.ROOT = folder.name
        scratch.make(folder.name)
        scratch.write(folder.name, SAFETY, catalog(
            **{"statement.%d %%lld" % number: text(statement) for number, statement in enumerate(APPROVED)}))
        # Some of what the app and Core declare, for the rule about who may name it.
        scratch.write(folder.name, "App/Shell.swift", """\
enum Place {}
@Observable
final class AppModel {}
final class Session {}
func deleteEverything() async {}
""")
        scratch.write(folder.name, "Core/Sources/LookTwiceCore/Core.swift", """\
public actor ReviewEngine {}
public actor DeleteQueue {}
@available(iOS 18, *) public actor CopyMaker {}
public struct SharedCounts {}
""")

    @staticmethod
    def write(path, content):
        scratch.write(rules.ROOT, path, content)
        rules.files.cache_clear()
        rules.swift_source.cache_clear()

    def findings(self, rule, path, content):
        """What a rule says once this file is there, or has this in it."""
        whole = os.path.join(rules.ROOT, path)
        before = None
        if os.path.exists(whole):
            with open(whole, "rb") as file:
                before = file.read()
        self.write(path, content)
        try:
            return list(rules.RULES[rule]())
        finally:
            if before is None:
                os.remove(whole)
            else:
                self.write(path, before)

    def testEveryRuleHasExamples(self):
        self.assertEqual(set(BAD), set(rules.RULES))
        self.assertEqual(set(FINE), set(rules.RULES))

    def testEveryBadExampleIsFound(self):
        for rule, examples in BAD.items():
            for path, content, line in examples:
                with self.subTest(rule, path=path, content=content):
                    found = self.findings(rule, path, content)
                    if path == "Tests/ContractTests/Contracts.swift":
                        self.assertEqual(len(found), 14)
                    elif line is None:
                        self.assertTrue(found)
                    else:
                        self.assertEqual({finding.split(": ")[0] for finding in found}, {"%s:%d" % (path, line)})

    def testNothingFineIsFound(self):
        for rule, examples in FINE.items():
            for path, content in examples:
                with self.subTest(rule, path=path, content=content):
                    self.assertEqual(self.findings(rule, path, content), [])

    def testEveryFixedCaseIsMissed(self):
        whole = rules.read(rules.CASES)
        for case in rules.FIXED_CASES:
            for change in ("", "// "):
                # Gone, or no longer a test.
                without = whole.replace("@Test(arguments: [1, 2])\nfunc %s(_: Int) {}\n" % case,
                                        change and "%s@Test func %s() {}\n" % (change, case))
                with self.subTest(case, change=change):
                    self.assertEqual(self.findings("contracts", rules.CASES, without),
                                     ["%s:1: the fixed case %s has no test" % (rules.CASES, case)])

    def testAFileGitIgnoresIsLeftOut(self):
        self.write(".gitignore", "Signing.local.xcconfig")
        self.assertEqual(self.findings("secrets", "Config/Signing.local.xcconfig", "DEVELOPMENT_TEAM = ABCDE12345"), [])

    def testSourceTheReaderCannotFollowStopsTheRun(self):
        for content in ("/* /* */", 'let text = """\n'):
            with self.subTest(content), self.assertRaises(SystemExit):
                self.findings("networking", "App/A.swift", content)


class SwiftSourceTests(unittest.TestCase):
    def testCodeAndStringsComeApart(self):
        for source, code, strings in [
            ('a // "b"\nc', "a       \nc", []),
            ("a /* b /* c */\n d */ e", "a             \n      e", []),
            ('a("b//c")', 'a("    ")', [(1, "b//c")]),
            ('"a\\"b" + c', '"    " + c', [(1, 'a"b')]),
            ('#"a"b\\"# + c', '#"    "# + c', [(1, 'a"b\\')]),
            ('"a\\(b("c") + 1)d" + e', '" \\(b(" ") + 1) " + e', [(1, "c"), (1, "a%@d")]),
            ('#"\\(a)\\#(b)"#', '#"    \\#(b)"#', [(1, "\\(a)%@")]),
            ('x = """\n  "a"\n  b\n  """ + c', 'x = """\n     \n   \n  """ + c', [(1, '\n  "a"\n  b\n  ')]),
            ('"a\n+ b', '" \n+ b', [(1, "a")]),
        ]:
            with self.subTest(source):
                read = SwiftSource(source)
                self.assertEqual((read.code, read.strings), (code, strings))


if __name__ == "__main__":
    unittest.main()
