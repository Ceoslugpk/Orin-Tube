#!/usr/bin/env python3
"""Compare two trees and say exactly what moved between them.

    python3 tool/rebase_inventory.py OLD_DIR NEW_DIR [--files]

Built for the round-32 rebase: the plan is to take the round-25 tree as the base
and re-apply everything that came after it, without losing a single feature. That
is only possible if the delta is a list rather than a memory, so this walks both
trees, hashes every file, and groups the differences by area of the code:

    android/    the Android half — services, media session, manifest, resources
    lib/data/   the data layer — players, library, downloads, sessions
    lib/features/  the screens
    lib/design/ the design system
    lib/app/    the shell, the app root, window chrome
    test/       the suite
    tool/       the build and check scripts
    packaging/  rpm, deb, flatpak, desktop entry
    ios/macos/windows/linux/  the other platforms
    docs/       the write-ups

Files that exist in both are compared by content; nothing is compared by date,
size or name alone.
"""

from __future__ import annotations

import hashlib
import sys
from collections import defaultdict
from pathlib import Path

SKIP_DIRS = {
    ".git",
    ".dart_tool",
    "build",
    "node_modules",
    ".idea",
    "ephemeral",
    ".gradle",
    "__pycache__",
}

AREAS = [
    ("android", "android/"),
    ("dart-data", "lib/data/"),
    ("dart-features", "lib/features/"),
    ("dart-design", "lib/design/"),
    ("dart-app", "lib/app/"),
    ("dart-root", "lib/"),
    ("tests", "test/"),
    ("tools", "tool/"),
    ("packaging", "packaging/"),
    ("linux", "linux/"),
    ("ios", "ios/"),
    ("macos", "macos/"),
    ("windows", "windows/"),
    ("web", "web/"),
    ("assets", "assets/"),
    ("docs", "docs/"),
]


def area_of(path: str) -> str:
    for name, prefix in AREAS:
        if path.startswith(prefix):
            return name
    return "other"


def digest(path: Path) -> str:
    h = hashlib.sha256()
    with path.open("rb") as fh:
        for chunk in iter(lambda: fh.read(1 << 20), b""):
            h.update(chunk)
    return h.hexdigest()


def walk(root: Path) -> dict[str, str]:
    files: dict[str, str] = {}
    for path in root.rglob("*"):
        if not path.is_file():
            continue
        rel = path.relative_to(root)
        if any(part in SKIP_DIRS for part in rel.parts):
            continue
        files[str(rel)] = digest(path)
    return files


def main() -> int:
    args = [a for a in sys.argv[1:] if not a.startswith("-")]
    verbose = "--files" in sys.argv
    if len(args) != 2:
        print(__doc__)
        return 2

    old_root, new_root = Path(args[0]), Path(args[1])
    for root in (old_root, new_root):
        if not (root / "pubspec.yaml").exists():
            print(f"{root}: no pubspec.yaml — is that a Flutter project root?")
            return 2

    old, new = walk(old_root), walk(new_root)

    added: dict[str, list[str]] = defaultdict(list)
    removed: dict[str, list[str]] = defaultdict(list)
    changed: dict[str, list[str]] = defaultdict(list)

    for path, sha in new.items():
        if path not in old:
            added[area_of(path)].append(path)
        elif old[path] != sha:
            changed[area_of(path)].append(path)
    for path in old:
        if path not in new:
            removed[area_of(path)].append(path)

    print(f"OLD  {old_root}  ({len(old)} files)")
    print(f"NEW  {new_root}  ({len(new)} files)")
    print()
    print(f"{'area':<15}{'added':>7}{'changed':>9}{'removed':>9}")
    print("-" * 40)
    for area in sorted(set(added) | set(changed) | set(removed)):
        print(
            f"{area:<15}{len(added[area]):>7}{len(changed[area]):>9}"
            f"{len(removed[area]):>9}"
        )
    print("-" * 40)
    print(
        f"{'total':<15}{sum(map(len, added.values())):>7}"
        f"{sum(map(len, changed.values())):>9}"
        f"{sum(map(len, removed.values())):>9}"
    )

    if verbose:
        for title, bucket in (
            ("ADDED", added),
            ("CHANGED", changed),
            ("REMOVED", removed),
        ):
            if not any(bucket.values()):
                continue
            print(f"\n{title}")
            for area in sorted(bucket):
                for path in sorted(bucket[area]):
                    print(f"  [{area}] {path}")

    # The files that decide whether a rebase lost something: the shell and the
    # data layer are where features live.
    must_check = [
        "lib/app/shell.dart",
        "lib/app/orin_app.dart",
        "lib/main.dart",
        "lib/data/player_engine.dart",
        "lib/data/session.dart",
        "lib/data/models.dart",
        "pubspec.yaml",
    ]
    print("\nnamed files:")
    for path in must_check:
        state = (
            "only in OLD"
            if path in old and path not in new
            else "only in NEW"
            if path in new and path not in old
            else "changed"
            if old.get(path) != new.get(path)
            else "identical"
        )
        print(f"  {state:<12} {path}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
