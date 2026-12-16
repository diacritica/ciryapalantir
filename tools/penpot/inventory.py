#!/usr/bin/env python3
"""Writes the code side of the penpot-sync inventory of the Penpot AI Kit.

The scanner of that skill reads React, Vue, Svelte or Angular, and does not see
Godot. What says which Penpot component lives where in the client is map.txt,
so this reads it instead: every component that map.txt places somewhere in the
client is a component in code, with the Godot files it reaches and, as its
props, the variants that map.txt follows.

    inventory.py MANIFEST OUT

MANIFEST is the Penpot inventory (penpot-components.*.json), which gives the
names of the components and the order of their variant axes. OUT is the
code-inventory.json for build-sync.mjs.
"""

import json
import re
import sys
from pathlib import Path

HERE = Path(__file__).resolve().parent
ROOT = HERE.parent.parent
MAP = HERE / "map.txt"


def components_of(manifest):
    """The components of the manifest, by name, with their variant axes."""
    found = {}

    for page in manifest["pages"]:
        for component in page["components"]:
            found[component["name"]] = list(component.get("variants", {}))

    return found


def split(cell, names):
    """The component of a cell of map.txt and its variant values."""
    for name in sorted(names, key=len, reverse=True):
        if cell == name:
            return name, []

        if cell.startswith(name + " "):
            return name, cell[len(name) + 1:].split("/")

    return None, None


def read_map(names):
    """For each component: the files it reaches and the values per axis."""
    found = {}
    cells = []
    followed = False

    def close():
        if not followed:
            return

        for cell in cells:
            name, values = split(cell, names)

            if name is None:
                continue

            entry = found.setdefault(name, {"files": [], "values": {}})
            entry["files"].extend(one for one in files if one not in entry["files"])

            for axis, value in zip(names[name], values):
                entry["values"].setdefault(axis, [])

                if value not in entry["values"][axis]:
                    entry["values"][axis].append(value)

    files = []

    for line in MAP.read_text(encoding="utf-8").splitlines():
        if line.startswith("//") or not line.strip():
            continue

        header = re.match(r"^\[(.*)\]\s*$", line)

        if header:
            close()
            cells = [cell.strip() for cell in header.group(1).split("|")]
            files = []
            followed = False
            continue

        columns = re.split(r"\s{2,}", line.strip())

        if len(columns) < 2 or columns[1] == "ignore":
            continue

        followed = True

        for place in columns[2:]:
            for one in place.split():
                path = "client/" + one.split("#")[0]

                if path not in files:
                    files.append(path)

    close()
    return found


def main():
    if len(sys.argv) != 3:
        sys.exit(__doc__)

    manifest = json.loads(Path(sys.argv[1]).read_text(encoding="utf-8"))
    names = components_of(manifest)
    found = read_map(names)
    components = []

    for name, entry in sorted(found.items()):
        files = entry["files"]
        components.append({
            "name": name,
            "file": files[0] if files else "tools/penpot/map.txt",
            "line": None,
            "framework": "godot",
            "props": entry["values"],
            "propNames": list(entry["values"]),
            "passthrough": False,
            "files": files,
        })

    inventory = {
        "schema": "penpot-sync/code@1",
        "root": str(ROOT),
        "scope": ["tools/penpot/map.txt"],
        "frameworks": ["godot"],
        "storybook": None,
        "components": components,
        "stories": [],
        "notes": [
            "Read from tools/penpot/map.txt, not by the scanner: a component is in code when map.txt "
            "places it in the client, and its props are the variants map.txt follows."
        ],
        "counts": {"files": 1, "components": len(components), "stories": 0, "storiesWithMapping": 0},
        "heuristic": False,
    }

    Path(sys.argv[2]).write_text(json.dumps(inventory, indent=2, ensure_ascii=False) + "\n", encoding="utf-8")
    print("%d components in code, from map.txt" % len(components))


main()
