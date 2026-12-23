#!/bin/bash
# session-fixes.sh
#
# Runs once per XFCE session (via ~/.config/autostart).
#
# Disable X server DPMS/screensaver blanking. Purging the screensaver
# *packages* (light-locker, xscreensaver, xfce4-screensaver) stops
# anything from locking the session, but the X server's own core DPMS
# extension is separate and still blanks the (virtual) display after
# its default timeout if left on - over VNC that shows up as a
# noticeable wake-up delay on the next click after being idle.

xset s off -dpms 2>/dev/null

# Clear stale cached icon bitmaps when the icon theme changes. xfdesktop and GTK cache rendered
# icons in ~/.cache; on a redeploy that reuses the same persistent
# home directory, those old cached bitmaps stick around even though
# the image itself now ships different artwork, so the desktop keeps
# showing the previous icon until the cache is dropped. Gated behind
# a version stamp so this doesn't wipe the cache (and cost a moment of
# re-render) on every single session start, only when the pack itself
# actually changed.
ICON_PACK_VERSION="elementary-xfce-1"
STAMP="$HOME/.cache/.icon-pack-version"
if [ ! -f "$STAMP" ] || [ "$(cat "$STAMP" 2>/dev/null)" != "$ICON_PACK_VERSION" ]; then
    rm -rf "$HOME/.cache/xfdesktop" "$HOME"/.cache/*icon* 2>/dev/null
    mkdir -p "$HOME/.cache"
    echo "$ICON_PACK_VERSION" > "$STAMP"
fi

# Mark desktop launchers as trusted, so XFCE doesn't ask to "Mark
# Executable" on first open. Needs the session D-Bus, so it runs here.
for f in "$HOME"/Desktop/*.desktop; do
    [ -f "$f" ] || continue
    chmod +x "$f"
    gio set -t string "$f" metadata::xfce-exe-checksum \
        "$(sha256sum "$f" | cut -d' ' -f1)"
done

exit 0
