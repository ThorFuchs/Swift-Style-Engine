#!/usr/bin/env python3
# SPDX-License-Identifier: Apache-2.0
"""Compares two states of Scripts/check-consumers.sh.

compare-consumers.py drawings <state folder> <state folder>   text, SVG and PNG of client 17
compare-consumers.py folders <folder> <folder>                every file but PDF and reports with times
compare-consumers.py suite <state folder> <state folder> <package>   which tests failed

Drawings must be equal byte for byte. A PDF holds its creation date, so its page is compared as PNG and its fonts and
text through values.txt. An SVG's IDs come from a digest of its source and are left out. Ends with 1 on any difference.
"""
import difflib
import pathlib
import re
import sys


def content(path):
    data = path.read_bytes()
    return re.sub(rb"([a-z]-)[0-9a-f]{16}", rb"\1ID", data) if path.suffix == ".svg" else data


def folders(before, after, skipped=(".pdf",), names=()):
    def files(root):
        return {str(p.relative_to(root)) for p in root.rglob("*") if p.is_file() and p.suffix not in skipped and p.name not in names}

    first, second = files(before), files(after)
    if not first:
        sys.exit(f"{before} has no files")
    changes = [f"only in {before}: {name}" for name in sorted(first - second)]
    changes += [f"only in {after}: {name}" for name in sorted(second - first)]
    for name in sorted(first & second):
        old, new = content(before / name), content(after / name)
        if old == new:
            continue
        changes.append(f"different: {name}")
        if name.endswith((".txt", ".typ", ".html", ".svg")):
            lines = difflib.unified_diff(old.decode().splitlines(), new.decode().splitlines(), "before", "after", lineterm="", n=0)
            changes += [f"    {line[:300]}" for line in list(lines)[2:42]]
    print(f"{len(first & second)} files compared, {sum(c.startswith('different') for c in changes)} differ")
    return changes


def main():
    kind, before, after = sys.argv[1], pathlib.Path(sys.argv[2]), pathlib.Path(sys.argv[3])
    if kind == "drawings":
        changes = folders(before / "drawings", after / "drawings")
    elif kind == "folders":
        changes = folders(before, after, names=("report.json",))
    elif kind == "suite":
        old, new = ((state / f"{sys.argv[4]}.failed").read_text().splitlines() for state in (before, after))
        print(f"{len(old)} tests failed before, {len(new)} after")
        for name in sorted(set(old) & set(new)):
            print(f"  fails with both: {name}")
        changes = [f"fails only before: {name}" for name in sorted(set(old) - set(new))]
        changes += [f"fails only after: {name}" for name in sorted(set(new) - set(old))]
    else:
        sys.exit(__doc__)
    print("\n".join(changes) or "no difference")
    sys.exit(1 if changes else 0)


if __name__ == "__main__":
    if len(sys.argv) < 4:
        sys.exit(__doc__)
    main()
