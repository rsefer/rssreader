#!/usr/bin/env python3
"""Vendors the Lucide icons the app uses into rssreader/Lucide.xcassets.

The icons come from the LucideIcon enum (rssreader/UI/Components/LucideIcon.swift): add a case there and run this script.
It downloads the lucide-static npm package (ISC licence) unless --source points at an unpacked copy's icons folder.

    python3 scripts/lucide_icons.py [--source path/to/package/icons]
"""
import argparse
import json
import re
import shutil
import subprocess
import tempfile
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
ENUM = ROOT / "rssreader/UI/Components/LucideIcon.swift"
CATALOG = ROOT / "rssreader/Lucide.xcassets"
ICON_SIZE = 18


def icon_names():
    names = re.findall(r'^\s*case \w+ = "([a-z0-9-]+)"', ENUM.read_text(), re.M)
    names += re.findall(r'^\s*case ([a-z]+)$', ENUM.read_text(), re.M)
    return sorted(set(names))


def fetch_icons(workdir):
    subprocess.run(["npm", "pack", "lucide-static", "--silent"], cwd=workdir, check=True, stdout=subprocess.DEVNULL)
    tarball = next(Path(workdir).glob("lucide-static-*.tgz"))
    subprocess.run(["tar", "xzf", str(tarball)], cwd=workdir, check=True)
    return Path(workdir) / "package/icons"


def write_catalog(icons_dir, names):
    if CATALOG.exists():
        shutil.rmtree(CATALOG)
    CATALOG.mkdir()
    (CATALOG / "Contents.json").write_text(json.dumps({"info": {"author": "xcode", "version": 1}}, indent=2) + "\n")
    for name in names:
        svg = (icons_dir / f"{name}.svg").read_text()
        # Asset catalogs need a concrete colour; the template rendering mode re-tints it.
        svg = svg.replace("currentColor", "#000000")
        # The intrinsic size is what toolbars and menus draw; 24 reads larger than the SF Symbols it replaced.
        svg = re.sub(r'(\n\s*)width="24"(\s*)height="24"', rf'\1width="{ICON_SIZE}"\2height="{ICON_SIZE}"', svg, count=1)
        folder = CATALOG / f"lucide-{name}.imageset"
        folder.mkdir()
        (folder / f"{name}.svg").write_text(svg)
        contents = {
            "images": [{"filename": f"{name}.svg", "idiom": "universal"}],
            "info": {"author": "xcode", "version": 1},
            "properties": {"preserves-vector-representation": True, "template-rendering-intent": "template"},
        }
        (folder / "Contents.json").write_text(json.dumps(contents, indent=2) + "\n")


def main():
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("--source", type=Path, help="an unpacked lucide-static package's icons folder")
    args = parser.parse_args()
    names = icon_names()
    with tempfile.TemporaryDirectory() as workdir:
        icons_dir = args.source or fetch_icons(workdir)
        write_catalog(icons_dir, names)
    print(f"Vendored {len(names)} Lucide icons into {CATALOG.relative_to(ROOT)}")


if __name__ == "__main__":
    main()
