#!/usr/bin/env python3
"""Fails when a change touches what only a person may change.

    git diff -z --name-only --no-renames BASE...HEAD | protected.py"""
import os
import sys
import unicodedata

PROTECTED = ("Reference", "Gates", ".github")


def folded(name):
    """A Mac takes names that differ only in case or in how a letter is composed for the same file."""
    return unicodedata.normalize("NFKC", name).casefold()


def touched(names):
    folders = {folded(folder) for folder in PROTECTED}
    return [name for name in names if folded(name.split("/")[0]) in folders]


def main():
    names = touched(os.fsdecode(sys.stdin.buffer.read()).split("\0"))
    if not names:
        print("Nothing under %s is touched." % ", ".join(PROTECTED))
        return 0
    print("::error title=Protected files::This pull request changes files that only a person may change. If they are "
          "right, a person has to override this check to merge it.")
    for name in names:
        print("    %r" % name)
    return 1


if __name__ == "__main__":
    sys.exit(main())
