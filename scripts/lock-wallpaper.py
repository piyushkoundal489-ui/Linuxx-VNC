#!/usr/bin/env python3.11
"""
lock-wallpaper.py <wallpaper-path>

Writes a SYSTEM-WIDE, mandatory Xfconf channel file for xfce4-desktop
that pins the wallpaper (and its style/color settings) to the given
path.

Why this actually locks it, not just sets it:
Xfconf reads two sources per channel and merges them - the user's own
~/.config/xfce4/xfconf/xfce-perchannel-xml/<channel>.xml, and a
system-wide one at /etc/xdg/xfce4/xfconf/xfce-perchannel-xml/<channel>.xml.
The system one is treated as read-only and always wins. Once it exists:
  - The Desktop Settings dialog shows the wallpaper controls as locked
    (padlock icon, widgets disabled).
  - Thunar's right-click "Set as Wallpaper", or manually editing the
    user's own xfce4-desktop.xml, has no lasting effect - Xfconf keeps
    resolving reads to the system file's value regardless of what gets
    written to the user one.

Run this AFTER xfdesktop has had a chance to register its real backdrop
property paths - the actual monitor/workspace names come from the real
X server / VNC output and can't be known at build time. This reads
those real paths via `xfconf-query -l` and locks all of them, plus a
couple of common guessed names so the very first boot (before xfdesktop
has registered anything yet) is still covered.
"""
import subprocess
import sys
import xml.etree.ElementTree as ET
import xml.dom.minidom as minidom

OUT_PATH = "/tmp/xfce4-desktop-mandatory.xml"


def existing_backdrop_bases():
    """Real '.../last-image' property paths xfdesktop has already registered."""
    try:
        result = subprocess.run(
            ["xfconf-query", "-c", "xfce4-desktop", "-l"],
            capture_output=True, text=True, timeout=5,
        )
    except Exception:
        return []
    return [
        line.rsplit("/", 1)[0]
        for line in result.stdout.splitlines()
        if line.endswith("/last-image")
    ]


def guessed_bases():
    """Common monitor-name shapes, covering both older (no per-workspace
    split) and current xfdesktop path layouts, so this locks the
    wallpaper even before xfdesktop has registered its own properties."""
    bases = []
    for monitor in ("monitor0", "monitorVNC-0"):
        bases.append(f"/backdrop/screen0/{monitor}")
        for ws in range(4):
            bases.append(f"/backdrop/screen0/{monitor}/workspace{ws}")
    return bases


def build_channel_xml(wallpaper_path, bases):
    root = ET.Element("channel", {"name": "xfce4-desktop", "version": "1.0"})
    nodes = {"": root}

    def get_node(path):
        if path in nodes:
            return nodes[path]
        parent_path, _, name = path.rpartition("/")
        parent = get_node(parent_path)
        node = ET.SubElement(parent, "property", {"name": name, "type": "empty"})
        nodes[path] = node
        return node

    for base in sorted(set(bases)):
        node = get_node(base)
        ET.SubElement(node, "property", {"name": "last-image", "type": "string", "value": wallpaper_path})
        ET.SubElement(node, "property", {"name": "image-style", "type": "int", "value": "5"})
        ET.SubElement(node, "property", {"name": "color-style", "type": "int", "value": "0"})

    raw = ET.tostring(root, encoding="utf-8")
    pretty = minidom.parseString(raw).toprettyxml(indent="  ")
    return "\n".join(line for line in pretty.splitlines() if line.strip()) + "\n"


def main():
    if len(sys.argv) != 2:
        print("usage: lock-wallpaper.py <wallpaper-path>", file=sys.stderr)
        sys.exit(1)

    wallpaper_path = sys.argv[1]
    bases = set(guessed_bases()) | set(existing_backdrop_bases())
    xml_text = build_channel_xml(wallpaper_path, bases)

    with open(OUT_PATH, "w") as f:
        f.write(xml_text)

    print(f"Wrote locked wallpaper config covering {len(bases)} backdrop path(s) to {OUT_PATH}")


if __name__ == "__main__":
    main()
