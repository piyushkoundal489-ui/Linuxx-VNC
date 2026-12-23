#!/bin/bash
# set-default-wallpaper.sh
#
# Runs once per XFCE session (via ~/.config/autostart) to apply the
# wallpaper.
#
# Picks a random image from the wallpaper pack
# (/usr/share/backgrounds/wallpaper-pack/) the FIRST time this
# container boots, then remembers that choice in
# /root/.vnc-wallpaper-current for the rest of this container's life -
# so an XFCE crash/restart doesn't reshuffle mid-session, but each
# fresh deploy (new container, no state file yet) gets a fresh random
# pick, per-deploy.
#
# This script only picks the INITIAL wallpaper and applies it (not
# locked). Ongoing enforcement - so the desktop can be switched
# between any image in the pack via Desktop Settings/Thunar, but an
# outside/third-party image doesn't stick - is handled separately and
# continuously by wallpaper-guard.py (see supervisord.conf). That
# split is deliberate: this script only needs to run once at session
# start, the guard needs to keep running for the life of the session.
#
# Style is "Zoomed" (crops to fill the screen with no borders -
# verified against multiple independent sources that 5 is the correct
# xfdesktop image-style value for this, so a wallpaper that isn't
# filling the screen is an application-timing/path problem, not a
# wrong style value).
#
# Two complementary strategies, since either alone can miss:
#   1. Force-CREATE the property paths XFCE/TigerVNC combinations
#      commonly use, even if xfdesktop hasn't registered them yet.
#      xfconf-query's --create flag makes this safe to run before
#      xfdesktop would otherwise have set its own defaults.
#   2. ALSO detect and overwrite whatever xfdesktop actually did
#      create on its own (its real monitor name can vary), as a
#      catch-all for paths not covered by strategy 1.
#
# Run in two passes with a delay between them: xfdesktop can
# (re)create its own default properties shortly after first drawing
# the desktop, which would silently overwrite a too-early write from
# this script. The second pass re-applies everything to win that race.

PACK_DIR="/usr/share/backgrounds/wallpaper-pack"
FALLBACK="/usr/share/backgrounds/vnc-default-wallpaper.png"
STATE_FILE="/root/.vnc-wallpaper-current"

pick_wallpaper() {
    # Reuse a previously chosen pack image for this container's
    # lifetime, if one was recorded earlier this session and still
    # exists on disk.
    if [ -f "$STATE_FILE" ]; then
        prev="$(cat "$STATE_FILE" 2>/dev/null)"
        if [ -n "$prev" ] && [ -f "$prev" ]; then
            echo "$prev"
            return
        fi
    fi

    if [ -d "$PACK_DIR" ]; then
        mapfile -t candidates < <(find "$PACK_DIR" -maxdepth 1 -type f \
            \( -iname '*.png' -o -iname '*.jpg' -o -iname '*.jpeg' \) | sort)
        if [ "${#candidates[@]}" -gt 0 ]; then
            idx=$(( RANDOM % ${#candidates[@]} ))
            echo "${candidates[$idx]}"
            return
        fi
    fi

    # No pack (or it's empty) - fall back to the single default image.
    echo "$FALLBACK"
}

WALLPAPER="$(pick_wallpaper)"

if [ ! -f "$WALLPAPER" ]; then
    exit 0
fi

# Record the choice so wallpaper-guard.py knows what "valid" currently
# means, and so a session restart later in this same container reuses
# it instead of re-rolling.
echo "$WALLPAPER" > "$STATE_FILE"

apply_wallpaper() {
    # Strategy 1: force-create the common path shapes directly.
    # Covers: single generic "monitor0", and TigerVNC's typical RandR
    # output name "VNC-0", each across all 4 configured workspaces.
    for monitor in monitor0 monitorVNC-0; do
        for ws in workspace0 workspace1 workspace2 workspace3; do
            base="/backdrop/screen0/${monitor}/${ws}"
            xfconf-query -c xfce4-desktop -p "${base}/last-image" \
                --create -t string -s "$WALLPAPER" 2>/dev/null
            xfconf-query -c xfce4-desktop -p "${base}/image-style" \
                --create -t int -s 5 2>/dev/null
            xfconf-query -c xfce4-desktop -p "${base}/color-style" \
                --create -t int -s 0 2>/dev/null
        done
        # Older xfce4-desktop versions (no per-workspace split) use
        # this shorter path shape directly under the monitor.
        base="/backdrop/screen0/${monitor}"
        xfconf-query -c xfce4-desktop -p "${base}/last-image" \
            --create -t string -s "$WALLPAPER" 2>/dev/null
        xfconf-query -c xfce4-desktop -p "${base}/image-style" \
            --create -t int -s 5 2>/dev/null
    done

    # Strategy 2: catch whatever xfdesktop actually registered on its
    # own, under whatever real monitor name it ended up using.
    xfconf-query -c xfce4-desktop -l 2>/dev/null | grep 'last-image$' | while read -r prop; do
        xfconf-query -c xfce4-desktop -p "$prop" -s "$WALLPAPER" 2>/dev/null
    done
    xfconf-query -c xfce4-desktop -l 2>/dev/null | grep 'image-style$' | while read -r prop; do
        xfconf-query -c xfce4-desktop -p "$prop" -s 5 2>/dev/null
    done
}

# First pass: as soon as xfconf's own daemon is reachable at all.
for _ in $(seq 1 40); do
    if xfconf-query -c xfce4-desktop -l >/dev/null 2>&1; then
        break
    fi
    sleep 0.5
done
apply_wallpaper

# Second pass after a short delay, to win the race against xfdesktop
# potentially (re)writing its own defaults shortly after first draw.
sleep 3
apply_wallpaper

exit 0
