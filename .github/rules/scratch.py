"""A small repository in which every rule holds, for the tests to break. It takes nothing from the real one but
gates.py and the approved statements, so the tests say the same whichever gates are open."""
import os
import shutil
import subprocess
import sys

REPOSITORY = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))

# gates.py takes a file beside it that it does not know for a fault, so Python must not leave its cache there.
sys.dont_write_bytecode = True
sys.path.insert(0, os.path.join(REPOSITORY, "Gates"))
import gates  # noqa: E402
import rules  # noqa: E402

PROJECT = "LookTwice.xcodeproj/project.pbxproj"


def make(root):
    subprocess.run(["git", "init", "--quiet", root], check=True)
    for path in ("Gates/gates.py", ".github/rules/approved-statements.json"):
        os.makedirs(os.path.dirname(os.path.join(root, path)))
        shutil.copy(os.path.join(REPOSITORY, path), os.path.join(root, path))
    for name in gates.GATES:
        write(root, "Gates/%s.json" % name, '{"state": "closed"}')
    write(root, PROJECT, "productName = LookTwiceCore;\n")
    write(root, "Config/App.xcconfig", "// REAL_DELETES goes in together with the gate.\n")
    suites = ["S%dSuite" % rule for rule in range(1, 8)] + ["C%dSuite" % rule for rule in range(1, 7)]
    write(root, "Tests/ContractTests/Contracts.swift",
          "\n".join("@Suite struct %s {}" % suite for suite in suites) + '\n@Suite("C7: names") struct Names {}\n')
    write(root, rules.CASES, "".join("@Test(arguments: [1, 2])\nfunc %s(_: Int) {}\n" % case for case in rules.FIXED_CASES))


def write(root, path, content):
    path = os.path.join(root, path)
    os.makedirs(os.path.dirname(path), exist_ok=True)
    with open(path, "wb") as file:
        file.write(content if isinstance(content, bytes) else content.encode())
