#!/usr/bin/env python3
"""Renders the iOS app icon from the Android launcher sources, so both stay the same.

Reads app/src/main/res/drawable/ic_nightjar_foreground.xml and values/brand_colors.xml,
draws the foreground over the launcher background on a full-bleed square (iOS rounds the
corners itself) and writes ios/Nightjar/Assets.xcassets/AppIcon.appiconset/AppIcon.png at
1024x1024. Needs macOS (qlmanage renders the SVG).
"""
import re
import subprocess
import sys
import tempfile
import xml.etree.ElementTree as ET
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
RES = ROOT / "app/src/main/res"
OUT = ROOT / "ios/Nightjar/Assets.xcassets/AppIcon.appiconset/AppIcon.png"
ANDROID = "{http://schemas.android.com/apk/res/android}"


def colors() -> dict[str, str]:
    table = {c.get("name"): c.text.strip() for c in ET.parse(RES / "values/brand_colors.xml").getroot().iter("color")}
    resolved = {}
    for name, value in table.items():
        # Some entries point at colors defined in other files; the icon does not use them.
        while value.startswith("@color/") and value.removeprefix("@color/") in table:
            value = table[value.removeprefix("@color/")]
        if not value.startswith("@"):
            resolved[name] = value
    return resolved


def main() -> None:
    palette = colors()
    vector = ET.parse(RES / "drawable/ic_nightjar_foreground.xml").getroot()
    size = float(vector.get(ANDROID + "viewportWidth"))
    paths = []
    for path in vector.iter("path"):
        fill = path.get(ANDROID + "fillColor")
        fill = palette[fill.removeprefix("@color/")] if fill.startswith("@color/") else fill
        paths.append(f'<path fill="{fill}" d="{path.get(ANDROID + "pathData")}"/>')
    svg = (
        f'<svg xmlns="http://www.w3.org/2000/svg" width="1024" height="1024" viewBox="0 0 {size:g} {size:g}">'
        f'<rect width="{size:g}" height="{size:g}" fill="{palette["ic_launcher_background"]}"/>'
        + "".join(paths)
        + "</svg>"
    )
    with tempfile.TemporaryDirectory() as tmp:
        source = Path(tmp) / "AppIcon.svg"
        source.write_text(svg)
        subprocess.run(["qlmanage", "-t", "-s", "1024", "-o", tmp, str(source)], check=True, capture_output=True)
        rendered = Path(tmp) / "AppIcon.svg.png"
        if not rendered.exists():
            sys.exit("qlmanage did not render the icon")
        OUT.parent.mkdir(parents=True, exist_ok=True)
        # App Store icons must have no alpha channel: a JPEG round trip drops it.
        flat = Path(tmp) / "flat.jpg"
        subprocess.run(["sips", "-s", "format", "jpeg", "-s", "formatOptions", "100", str(rendered), "--out", str(flat)],
                       check=True, capture_output=True)
        subprocess.run(["sips", "-s", "format", "png", str(flat), "--out", str(OUT)], check=True, capture_output=True)
    print(f"Wrote {OUT.relative_to(ROOT)}")


if __name__ == "__main__":
    main()
