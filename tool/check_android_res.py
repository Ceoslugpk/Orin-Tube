#!/usr/bin/env python3
"""Check every Android resource reference resolves, without aapt2.

    python3 tool/check_android_res.py

`tool/check_kotlin.sh` catches symbols that do not exist in `android.jar`. This
catches the other half of a failed build: a reference to a resource that does not
exist, or that exists in the wrong folder — `@drawable/ic_launcher_background`
with no `drawable/ic_launcher_background.xml`, `R.drawable.ic_stat_orin` with no
`ic_stat_orin.png` anywhere, a colour named in a style and defined nowhere.

aapt2 would say this at build time; the build is 46 seconds away and this is
instant, and after the round-29 rebuild there is no reason to learn it the slow
way twice.

Exit code 0 means every reference resolves. Exit 1 lists what does not.
"""

from __future__ import annotations

import re
import sys
import xml.etree.ElementTree as ET
from pathlib import Path

REPO = Path(__file__).resolve().parent.parent
RES = REPO / "android/app/src/main/res"
KOTLIN = REPO / "android/app/src/main/kotlin"
MANIFEST = REPO / "android/app/src/main/AndroidManifest.xml"

# A resource of type T can live in any folder whose name is T or starts with
# "T-" (drawable-v21, mipmap-anydpi-v26, values-night, …).
FILE_TYPES = {"drawable", "mipmap", "layout", "xml", "anim", "raw", "menu", "font"}
VALUE_TYPES = {"color", "string", "style", "dimen", "integer", "bool", "array", "attr"}


def folder_kind(folder: str) -> str:
    return folder.split("-")[0]


def scan() -> tuple[dict[str, set[str]], dict[str, dict[str, str]]]:
    """Return (names by type, where each name was defined)."""
    names: dict[str, set[str]] = {}
    where: dict[str, dict[str, str]] = {}

    if not RES.is_dir():
        sys.exit(f"no resource directory at {RES}")

    for folder in sorted(RES.iterdir()):
        if not folder.is_dir():
            continue
        kind = folder_kind(folder.name)
        for f in folder.iterdir():
            if f.is_dir():
                continue
            if kind in FILE_TYPES:
                name = f.name.split(".")[0]
                names.setdefault(kind, set()).add(name)
                where.setdefault(kind, {})[name] = str(f.relative_to(REPO))
            elif kind in ("values", "values-night") or kind.startswith("values"):
                # Same file, different types inside: colours, styles, strings.
                try:
                    tree = ET.parse(f)
                except ET.ParseError as exc:
                    sys.exit(f"{f.relative_to(REPO)}: not valid XML — {exc}")
                for node in tree.getroot():
                    rtype = node.tag
                    name = node.get("name")
                    if rtype in VALUE_TYPES and name:
                        names.setdefault(rtype, set()).add(name)
                        where.setdefault(rtype, {})[name] = str(
                            f.relative_to(REPO)
                        )
    return names, where


def references() -> list[tuple[str, str, str]]:
    """Every `@type/name` in the resources and the manifest."""
    found: list[tuple[str, str, str]] = []
    pattern = re.compile(r"@(?!android:|null|\*)([a-z]+)/([A-Za-z0-9_.]+)")
    for path in list(RES.rglob("*.xml")) + [MANIFEST]:
        if not path.exists():
            continue
        text = path.read_text(encoding="utf-8")
        for match in pattern.finditer(text):
            found.append((match.group(1), match.group(2), str(path.relative_to(REPO))))
    return found


def kotlin_r_refs() -> list[tuple[str, str, str]]:
    """Every `R.<type>.<name>` in the Kotlin sources."""
    found: list[tuple[str, str, str]] = []
    # `(?<![\w.])` keeps `android.R.drawable.ic_media_play` out of it: those are
    # framework resources, resolved from android.jar, not from this module.
    pattern = re.compile(r"(?<![\w.])R\.([a-z]+)\.([A-Za-z0-9_]+)")
    for path in KOTLIN.rglob("*.kt"):
        text = path.read_text(encoding="utf-8")
        for match in pattern.finditer(text):
            found.append((match.group(1), match.group(2), str(path.relative_to(REPO))))
    return found


def main() -> int:
    names, where = scan()

    problems: list[str] = []

    for rtype, name, path in references():
        if rtype not in names and rtype not in FILE_TYPES and rtype not in VALUE_TYPES:
            problems.append(f"{path}: @{rtype}/{name} — unknown resource type")
            continue
        if name not in names.get(rtype, set()):
            problems.append(f"{path}: @{rtype}/{name} — no such {rtype}")

    for rtype, name, path in kotlin_r_refs():
        if name not in names.get(rtype, set()):
            problems.append(f"{path}: R.{rtype}.{name} — no such {rtype}")

    counts = ", ".join(f"{k}={len(v)}" for k, v in sorted(names.items()))
    print(f"res: {counts}")

    if problems:
        print(f"\n{len(problems)} unresolved reference(s):")
        for problem in sorted(set(problems)):
            print(f"  {problem}")
        return 1

    print("resources: OK")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
