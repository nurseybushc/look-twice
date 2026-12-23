#!/usr/bin/env python3
"""The rules a pull request has to keep. CI runs them all, and so can anyone at work.

    rules.py          checks every rule
    rules.py NAME...  checks these

Each rule is a function that yields its findings. test_rules.py shows one bad example after another to it."""
import functools
import json
import os
import re
import subprocess
import sys

from swift_source import SwiftSource

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))

# What ends up in the app. Its words are the ones a user can meet.
SHIPPED = ("App/", "Config/", "Core/", "Intents/", "SampleLibrary/", "Widget/")

SAVER = "Core/Sources/LookTwicePhotos/PhotoKitCopySaver.swift"
DELETER = "Core/Sources/PhotosDeleteAdapter/"
# The one file that switches a feature on beside the real library, for a test that ends the app in a copy job.
TEST_RUN = "App/Shell/TestRun.swift"

CASES = "Tests/PropertyTests/FixedCases.swift"

# Modules that open no connection for the code that uses them, or only through a name in CONNECTS. Look into another
# one before it joins.
OFFLINE = set("""
    Accelerate Accessibility AppIntents AudioToolbox AVFAudio AVFoundation AVKit Charts Combine CoreAudio
    CoreFoundation CoreGraphics CoreImage CoreLocation CoreMedia CoreText CoreTransferable CoreVideo CryptoKit Darwin
    Dispatch Foundation ImageIO ObjectiveC Observation os OSLog PackageDescription Photos PhotosUI QuartzCore
    RegexBuilder simd SQLite3 Swift SwiftData SwiftUI Synchronization Testing UIKit UniformTypeIdentifiers
    VideoToolbox Vision WidgetKit XCTest

    Bench DriverKit evaluate LookTwice LookTwiceCore LookTwiceFake LookTwicePhotos LookTwiceStore PhotosDeleteAdapter
""".split())

IMPORT = r"\bimport\s+(?:(?:struct|class|enum|protocol|typealias|func|var|let|macro)\s+)?(\w+)"

CONNECTS = (r"\b(?:\w*URLSession\w*|\w*URLConnection|\w*URLRequest|URLProtocol|(?:NS)?HTTP\w+|(?:NS)?NetService\w*"
            r"|getStreamsToHost|CF\w*(?:FTP|Host|HTTP|NetService|Network|Socket|Stream)\w*|NW[A-Z]\w*|nw_\w+"
            r"|socket(?=\s*\()|sockaddr\w*|getaddrinfo|gethostby\w+|WK[A-Z]\w*|WebView|WebPage|AsyncImage"
            r"|CLGeocoder|NSUbiquitous\w+|forUbiquityContainerIdentifier|cloudKitDatabase:(?!\s*\.none\b))")

# Reading from an address is no networking as long as the address is a file's.
FROM_TEXT = r"\b(?:NS)?URL(?:Components)?\s*\(\s*(?:string:|\"|[^)]*\bstrategy:)"
READS = (r"\b[A-Z]\w*\s*\(\s*contentsOf:|\bAV\w+\s*\(\s*(?:url|URL):|\bCGImageSourceCreateWithURL\b"
         r"|\bCGDataProvider\s*\(\s*url:|\.(?:lines|resourceBytes)\b")

BY_NAME = (r"\bvalue\s*\(\s*forKey(?:Path)?:|\bsetValue\s*\(|\bdictionaryWithValues\b|#keyPath|\bNSExpression\b"
           r"|\bmutable(?:Array|Set|OrderedSet)Value\b|\bNS(?:Selector|Class)FromString\b|\bSelector\s*\("
           r"|\bobjc_\w+|\bdlopen\b|\bdlsym\b")

# Photos has more ways to change what is there. No part of the app needs one.
EDITS = (r"\b(?:PHAssetChangeRequest(?=\s*\()|removeAssets|replaceAssets|revertAssetContentToOriginal"
         r"|\w*[cC]ontentEditingOutput|UIImageWriteToSavedPhotosAlbum|UISaveVideoAtPathToSavedPhotosAlbum)\b")

# The words a promise about a deleted photo would use, for each language of the app. A fluent reader lists them before
# a language is added. In English only the statements in one catalog use them, word for word as a person approved them.
STATEMENTS = "App/Safety.xcstrings"
WORDS = {"en": r"(?i)\bfreed\b|recover|\b30[\s\u2010-\u2015-]*days?\b"}

# What a Shortcut or the widget may name of all that the app and Core declare. None of it decides about a photo.
HARMLESS = {"CountsContainer", "Gates", "Place", "SharedCounts"}
# A Shortcut is handed the app itself, and may do two things with it: open a screen and read the counts.
HANDED_OVER = r"@Dependency var model: AppModel\b"
MISUSED = r"(?<!\w)[_$]?model\b(?!\s*\.(?:open\(|sharedCounts\b))"
DECLARES = (r"^(?!import\b)(?:@?\w+(?:\([^)\n]*\))?\s+)*?"
            r"(?:struct|class|enum|actor|protocol|typealias|func|let|var)\s+(\w+)")

KEY_FILES = (".cer", ".certSigningRequest", ".crt", ".der", ".key", ".keychain", ".keychain-db", ".mobileprovision",
             ".p12", ".p8", ".pem", ".pfx", ".provisionprofile")


def networking():
    """No target opens a connection."""
    for path, line, module in in_code(IMPORT):
        if module not in OFFLINE:
            yield at(path, line, "%s is not on the list of modules that stay on the device" % module)
    for path, line, name in in_code(CONNECTS):
        yield at(path, line, "%s opens a connection, or could" % name)
    for path, line, _ in in_code(READS):
        if re.search(FROM_TEXT, swift_source(path).code):
            yield at(path, line, "a file that makes an address out of text reads from none, so it can fetch nothing")
    for path in files():
        if re.search(r"\.(?:c|cc|cpp|h|hpp|m|mm|modulemap|s)$", path, re.I) and not path.startswith("Reference/"):
            yield at(path, 1, "these rules read only Swift, so nothing else is compiled")


def changes():
    """Only the copy maker's saver and the delete adapter change the library, and only the adapter deletes."""
    for path, line, name in in_code(r"\bdelete(?:Assets|AssetCollections|CollectionLists)\b"):
        if not path.startswith(DELETER):
            yield at(path, line, "%s belongs to the delete adapter" % name)
    for path, line, name in in_code(r"\b(?:performChanges\w*|PH\w*(?:Change|Creation)Request)\b"):
        if path != SAVER and not path.startswith(DELETER):
            yield at(path, line, "%s belongs to the copy saver and the delete adapter" % name)
    for path, line, name in in_code(EDITS):
        yield at(path, line, "%s changes the library in a way no part of the app does" % name)


def keys():
    """Nothing is read from an object by the name of a key, documented or not."""
    for path, line, name in in_code(BY_NAME):
        yield at(path, line, "%s reaches for something by name" % name)
    for path in swift_files():
        for line, text in swift_source(path).strings:
            if re.search(r"\bfileSize\b", text):
                yield at(path, line, "fileSize is an undocumented key of Photos")


def wording():
    """No text promises that space or a photo comes back, outside the statements a person approved."""
    for path in files():
        if not path.startswith(SHIPPED):
            continue
        if path.endswith(".xcstrings"):
            yield from catalog(path)
            continue
        if path.endswith(".swift"):
            texts = swift_source(path).strings
            yield from missing_statements(path)
        elif path.endswith((".intentdefinition", ".json", ".plist", ".strings", ".stringsdict", ".xcconfig")):
            texts = enumerate(read(path).splitlines(), 1)
        else:
            continue
        for line, text in texts:
            if re.search(WORDS["en"], text):
                yield at(path, line, "only an approved statement in %s says this: %s" % (STATEMENTS, plain(text)))


def missing_statements(path):
    """The app would show the key of such a text instead of its words."""
    asked = list(matches(r'"([^"\n]*)",\s*table(?:Name)?:\s*"Safety"', read(path)))
    if asked:
        # A key goes on with one mark for each value: %@ in the catalog, and the value itself in the code.
        kept = {(key.split()[0], key.count("%")) for key in json.loads(read(STATEMENTS))["strings"]}
        for line, key in asked:
            if (key.split()[0], key.count("\\(")) not in kept:
                yield at(path, line, "%s has no text for %s" % (STATEMENTS, key))


def catalog(path):
    text = read(path)
    approved = set(json.loads(read(".github/rules/approved-statements.json"))) if path == STATEMENTS else set()
    found = set()
    for key, entry in json.loads(text)["strings"].items():
        # A key without an English text of its own is that text.
        translations = {"en": {"value": key}, **entry.get("localizations", {})}
        english = {plain(value) for value in values(translations["en"])}
        found |= english
        for language, translation in translations.items():
            for value in values(translation):
                line = text.count("\n", 0, max(0, text.find(json.dumps(value, ensure_ascii=False)))) + 1
                if language not in WORDS:
                    yield at(path, line, "a fluent reader has to list the words for %s in rules.py first" % language)
                elif re.search(WORDS[language], value) and not english <= approved:
                    yield at(path, line, "only an approved statement in %s says this: %s" % (STATEMENTS, plain(value)))
    for statement in sorted(approved - found):
        yield at(path, 1, "an approved statement is gone or changed: %s" % statement)


def values(node):
    """Every text in one translation, with its plural forms and its forms for each device."""
    for name, inner in node.items():
        if isinstance(inner, dict):
            yield from values(inner)
        elif name == "value":
            yield inner


def switches_copies_on_for_a_test(path, line):
    lines = [each.strip() for each in swift_source(path).code.splitlines()]
    return path == TEST_RUN and lines[line - 1] == "parts.gates.copyJobs = true" and is_for_debug_only(lines)


def is_for_debug_only(lines):
    """Whether all of this code stands between one #if DEBUG and its #endif, with no other branch."""
    lines = [line for line in lines if line]
    if not lines or lines[0] != "#if DEBUG":
        return False
    depth = 0
    for number, line in enumerate(lines, 1):
        directive = re.match(r"#\s*(if|else|elseif|endif)\b", line)
        kind = directive.group(1) if directive else None
        depth += {"if": 1, "endif": -1}.get(kind, 0)
        if depth == 1 and kind in ("else", "elseif"):
            return False
        if depth == 0:
            return number == len(lines)
    return False


def gates():
    """The gates hold, the link to the delete adapter fits them, and the real library takes them from the build.

    Besides the sample tour, no part of the app sets a gate. There is one exception. Copy jobs are tested before their
    gate is open, and only a person opens that gate. So TEST_RUN may switch them on, and nothing else, while all of it
    stands in #if DEBUG. No build that ships has that file then, and product.py looks for it in the app itself."""
    for command in ("check", "adapter"):
        run = subprocess.run([sys.executable, os.path.join(ROOT, "Gates", "gates.py"), command],
                             capture_output=True, text=True)
        if run.returncode:
            yield from (run.stderr.strip() or "gates.py %s fails" % command).splitlines()
    beside_photos = {path for path, _, module in in_code(IMPORT) if module == "LookTwicePhotos"}
    handed_over = r"\bgates:(?!\s*Gates\(builtIn:\s*Bundle\.main\.url\(forResource:)"
    for path, line, code in in_code(handed_over + r"|\bgates\b[\w.\[\]]*\s*=(?!=)"):
        in_reach = path in beside_photos and not path.startswith("Tests/")
        is_set = code.endswith("=") and path.startswith("App/") and not path.startswith("App/Sample/")
        if (in_reach or is_set) and not switches_copies_on_for_a_test(path, line):
            yield at(path, line, "the gates come from the build, so that nobody can open one by hand. Where the Photos "
                                 "library is, write gates: Gates(builtIn: Bundle.main.url(forResource: …))")


def links():
    """A screen opens once, however often its row is pressed."""
    for path, line, name in in_code(r"\b(NavigationLink)\b"):
        yield at(path, line, "%s opens its screen once for each press, so two quick ones open it twice. Use StepRow, or "
                             "a button that asks the navigator" % name)


def packages():
    """Nothing comes from outside this repository."""
    for path in files():
        name = os.path.basename(path)
        if name in (".gitmodules", "Cartfile", "Cartfile.resolved", "Package.resolved", "Podfile", "Podfile.lock") \
                or re.search(r"\.(?:xc)?framework/|\.(?:a|dylib|so|tbd)$", path):
            yield at(path, 1, "this app uses no code but its own and Apple’s")
        elif name == "project.pbxproj":
            for line, _ in matches(r"\bisa = XCRemoteSwiftPackageReference\b", read(path)):
                yield at(path, line, "the project uses no package but Core")
        elif name == "Package.swift":
            for line, _ in matches(r"\.package\([^)]*\b(?:url|id):|\.binaryTarget\b|\bunsafeFlags\b",
                                   swift_source(path).code):
                yield at(path, line, "a package here uses no code but its own")


def shortcuts():
    """Shortcuts and the widget name nothing of the app that can queue, copy, confirm or delete."""
    declared = set()
    for path in swift_files():
        if path.startswith(("App/", "Core/Sources/")):
            code = swift_source(path).code
            declared.update(name for _, name in matches(DECLARES, code))
            for line, name in matches(r"\b[A-Z]\w*Intent\b", code):
                yield at(path, line, "%s: a Shortcut belongs in Intents/, where this rule sees what it does" % name)
    beyond = r"%s|\b(?:%s)\b" % (MISUSED, "|".join(sorted(declared - HARMLESS)))
    for path in swift_files():
        if path.startswith(("Intents/", "Widget/")):
            for line, name in matches(beyond, re.sub(HANDED_OVER, "", swift_source(path).code)):
                yield at(path, line, "%s is out of reach here. A Shortcut gets “@Dependency var model: AppModel”, "
                                     "and uses open(…) and sharedCounts of it" % name)


def secrets():
    """Nobody's signing is in the repository."""
    for path in files():
        if path.endswith(KEY_FILES) or os.path.basename(path) == "Signing.local.xcconfig":
            yield at(path, 1, "a file of this kind stays on the Mac it belongs to")
            continue
        if path.startswith(".github/rules/"):
            # The patterns and the bad examples in there would find themselves.
            continue
        try:
            text = read(path)
        except UnicodeDecodeError:
            continue
        for line, _ in matches(r"-----BEGIN [A-Z ]*(?:PRIVATE KEY|CERTIFICATE)-----", text):
            yield at(path, line, "this is a key or a certificate")
        for line, _ in matches(r"\b(?:Apple|iPhone|Mac|Developer ID)[\w ]*: [^\n\"]+\([A-Z0-9]{10}\)", text):
            yield at(path, line, "this is somebody’s signing identity")
        for line, _ in matches(r"\b(?:DEVELOPMENT_TEAM|DevelopmentTeam|teamID|team-identifier)\b"
                               r"[^\n]*\n?[^\n]*?\b[A-Z0-9]{10}\b", text):
            yield at(path, line, "a team ID belongs in Config/Signing.local.xcconfig, which git ignores")
        for line, _ in matches(r"\b(?:PROVISIONING_PROFILE|CODE_SIGN_IDENTITY)[\w\[\]=*]*\s*=\s*\"?[^\s\";-]", text):
            yield at(path, line, "signing belongs in Config/Signing.local.xcconfig, which git ignores")


# The cases that the reviews of the two contracts came up with, in the order of CLAUDE.md. One of them takes two tests.
FIXED_CASES = """
    aPairQueuedOneHalfAfterTheOther theRankingHasNoLoop aHundredLookAlikes aPhotoIsAddedAtTheStartOfTheSeries
    accessCutDuringAnAttempt aKillRightAfterACopyIsSaved everyIdentifierChanged accessRevokedAndRestoredWithAPair
    theKeeperIsQueuedAfterTheOthers theCopyIsTrimmedBeforeTheRecoveryCheck aPhotoIsHiddenDuringAnAttempt
    aCaptureDateMovesAPhotoToAnotherRun aFailedStillCopyIsNotGroupedWithItsLivePhoto
    aGroupDecisionAgainstACopyOfThePhoto theOriginalIsEditedAfterItsCopyPassed theKeeperIsEditedBeforeConfirm
    aKeeperIsRemovedAfterItsBatchIsConfirmed theCopyIsEditedBeforeConfirm theOriginalIsEditedWhileItsCopyJobRuns
""".split()


def contracts():
    """Every rule of both contracts has a suite of tests that carries its name, such as S4KeeperStays. Every fixed case
    has its test, and none of these tests can be left out of a run."""
    tests = "\n".join(read(path) for path in swift_files() if path.startswith("Tests/"))
    named = set(re.findall(r"(?:\b(?:struct|class|enum|actor)\s+|@Suite\(\s*\")([SC]\d+)", tests))
    for rule in [contract + str(number) for contract in "SC" for number in range(1, 8)]:
        if rule not in named:
            yield at("Tests/ContractTests", 1, "no suite is named for rule %s" % rule)
    run = {name for path, _, name in in_code(r"@Test\b[^{]*?\bfunc\s+(\w+)") if path == CASES}
    for case in FIXED_CASES:
        if case not in run:
            yield at(CASES, 1, "the fixed case %s has no test" % case)
    for path, line, way_out in in_code(r"\.(disabled|enabled)\s*\(|\bTest\.(cancel)\b"):
        if path.startswith(("Tests/ContractTests/", "Tests/PropertyTests/")):
            yield at(path, line, "a test of a contract always runs, so “%s” has no place in it" % way_out)


def workflows():
    """CI runs nobody else's code, writes nothing, and holds neither a secret nor a device."""
    for path in files():
        if not path.startswith(".github/workflows/"):
            continue
        for number, line in enumerate(read(path).splitlines(), 1):
            line = re.sub(r"(?:^|\s)#.*", "", line)
            used = re.search(r"\buses:\s*(\S+)", line)
            if used and not re.fullmatch(r"actions/[\w-]+@[0-9a-f]{40}", used.group(1)):
                yield at(path, number, "%s is not one of GitHub’s own actions at a full commit hash" % used.group(1))
            if re.search(r"\bsecrets\b|\bself-hosted\b|:\s*write(?:-all)?\b", line):
                yield at(path, number, "CI has no secret, no machine of its own and no right to write")


RULES = {rule.__name__: rule for rule in (
    networking, changes, keys, wording, gates, links, packages, shortcuts, secrets, contracts, workflows)}


def at(path, line, message):
    return "%s:%d: %s" % (path, line, message)


def matches(pattern, text):
    """Each match with its line. A pattern with a group stands for what is in the group."""
    for match in re.finditer(pattern, text, re.M):
        yield text.count("\n", 0, match.start()) + 1, match.group(match.lastindex or 0)


def plain(text):
    return " ".join(text.split())


@functools.cache
def files():
    """Every file of the repository, also one that is not committed yet. What git ignores is not in it."""
    listed = subprocess.run(["git", "ls-files", "-z", "--cached", "--others", "--exclude-standard"], cwd=ROOT,
                            stdout=subprocess.PIPE, check=True).stdout
    paths = sorted(set(os.fsdecode(listed).split("\0")) - {""})
    return [path for path in paths if os.path.isfile(os.path.join(ROOT, path))]


def read(path):
    with open(os.path.join(ROOT, path), encoding="utf-8") as file:
        return file.read()


def swift_files():
    return [path for path in files() if path.endswith(".swift")]


@functools.cache
def swift_source(path):
    try:
        return SwiftSource(read(path))
    except ValueError as error:
        raise SystemExit(at(path, 1, "cannot be read as Swift: %s" % error))


def in_code(pattern):
    """Each match in the Swift of the repository, comments and strings left out, with its file and line."""
    for path in swift_files():
        for line, name in matches(pattern, swift_source(path).code):
            yield path, line, name


def main(names):
    unknown = set(names) - set(RULES)
    if unknown:
        print("There is no rule called %s. The rules are %s." % (", ".join(sorted(unknown)), ", ".join(RULES)))
        return 2
    count = 0
    for name in names or RULES:
        findings = list(RULES[name]())
        count += len(findings)
        print("%s %s" % ("FAIL" if findings else "ok  ", name))
        for finding in findings:
            print("    " + finding)
    return 1 if count else 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
