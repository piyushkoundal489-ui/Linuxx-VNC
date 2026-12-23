#!/usr/bin/env python3.11
"""
wallpaper-guard.py

Keeps every XFCE desktop wallpaper slot pinned to one of the images in
the built-in wallpaper pack (/usr/share/backgrounds/wallpaper-pack/).

This is deliberately NOT the same thing as the old hard lock (see
lock-wallpaper.py): that pins the desktop to one single mandatory
image and greys out the Desktop Settings controls entirely. Here, any
image inside the pack folder is a valid choice - switch via Desktop
Settings, right-click, or Thunar's "Set as Wallpaper" and it sticks.
Anything else - a locally added file, something downloaded from the
web, any path outside the pack folder - gets reverted back to the
last valid pack choice within one poll interval.

Runs as its own supervisor-managed process (see supervisord.conf) so
it keeps enforcing for the life of the session, independent of
set-default-wallpaper.sh, which only needs to run once at session
start to pick the initial image.

State:
  /root/.vnc-wallpaper-current   - path of the last known-good pack
                                    image. Written here whenever a
                                    valid pack image is detected on
                                    any monitor/workspace slot, and
                                    read from here (a) on startup, so
                                    this doesn't fight the choice
                                    set-default-wallpaper.sh just
                                    made, and (b) whenever something
                                    outside the pack needs reverting.
"""
import glob
import os
import subprocess
import sys
import time

PACK_DIR = "/usr/share/backgrounds/wallpaper-pack"
STATE_FILE = "/root/.vnc-wallpaper-current"
POLL_SECONDS = 3
STARTUP_WAIT_SECONDS = 60


def pack_images():
    return sorted(
        p for p in glob.glob(os.path.join(PACK_DIR, "*"))
        if os.path.isfile(p) and p.lower().endswith((".png", ".jpg", ".jpeg"))
    )


def xfconf_list_last_image_props():
    try:
        result = subprocess.run(
            ["xfconf-query", "-c", "xfce4-desktop", "-l"],
            capture_output=True, text=True, timeout=5,
        )
    except Exception:
        return []
    return [
        line.strip() for line in result.stdout.splitlines()
        if line.strip().endswith("/last-image")
    ]


def xfconf_get(prop):
    try:
        result = subprocess.run(
            ["xfconf-query", "-c", "xfce4-desktop", "-p", prop],
            capture_output=True, text=True, timeout=5,
        )
        return result.stdout.strip()
    except Exception:
        return ""


def xfconf_set(prop, value):
    subprocess.run(
        ["xfconf-query", "-c", "xfce4-desktop", "-p", prop, "-s", value],
        capture_output=True, text=True, timeout=5,
    )


def read_state(valid_images):
    try:
        with open(STATE_FILE) as f:
            path = f.read().strip()
    except OSError:
        return ""
    return path if path in valid_images else ""


def write_state(path):
    try:
        with open(STATE_FILE, "w") as f:
            f.write(path)
    except OSError:
        pass


def main():
    images = pack_images()
    if not images:
        print("wallpaper-guard: pack is empty, nothing to enforce", file=sys.stderr)
        sys.exit(0)

    # Wait for xfconf to come up and for set-default-wallpaper.sh to
    # have made its first choice, so we don't fight the intended
    # startup pick during the first few seconds of the session.
    waited = 0
    while waited < STARTUP_WAIT_SECONDS:
        if os.path.exists(STATE_FILE) and xfconf_list_last_image_props():
            break
        time.sleep(1)
        waited += 1

    last_good = read_state(images) or images[0]

    while True:
        images = pack_images()  # tolerate the pack changing across a rebuild
        for prop in xfconf_list_last_image_props():
            current = xfconf_get(prop)
            if current in images:
                if current != last_good:
                    last_good = current
                    write_state(last_good)
            elif current and current != last_good:
                # Not one of ours - revert to the last valid pack pick.
                xfconf_set(prop, last_good)
        time.sleep(POLL_SECONDS)


if __name__ == "__main__":
    main()
