#!/bin/bash
# Container entrypoint.
#
# 1. Writes the VNC password from $VNC_PASSWORD into a TigerVNC
#    password file.
# 2. Applies resolution/port settings from env vars.
# 3. Generates supervisor config for every bot found in ~/bots.
# 4. Hands off to supervisord, which runs VNC, XFCE, and all bots.

set -e

# --- VNC_PASSWORD is mandatory. No default, no fallback. -------------
# There is deliberately no hard-coded or fallback password anywhere in
# this image. If it's missing (or a known-insecure value), refuse to
# start rather than silently exposing the desktop with a weak password.
if [ -z "${VNC_PASSWORD:-}" ]; then
    echo "=========================================================="
    echo " ERROR: VNC_PASSWORD is not set."
    echo "=========================================================="
    echo " This container will not start without a VNC password."
    echo " Set the VNC_PASSWORD environment variable, e.g.:"
    echo "   docker run -e VNC_PASSWORD='a-strong-password' ..."
    echo " On Railway: Service -> Variables -> add VNC_PASSWORD."
    echo "=========================================================="
    exit 1
fi

case "$VNC_PASSWORD" in
    changeme123|password|123456|admin|vncpassword|letmein)
        echo "=========================================================="
        echo " ERROR: VNC_PASSWORD is set to a well-known insecure value"
        echo " ('$VNC_PASSWORD'). Choose a different password."
        echo "=========================================================="
        exit 1
        ;;
esac

if [ "${#VNC_PASSWORD}" -lt 6 ]; then
    echo "WARNING: VNC_PASSWORD is very short (${#VNC_PASSWORD} chars)."
    echo "         Consider using a longer, unique password."
fi

VNC_RESOLUTION="${VNC_RESOLUTION:-1920x1080}"
VNC_DEPTH="${VNC_DEPTH:-24}"
VNC_PORT="${VNC_PORT:-25901}"
VNC_DISPLAY="${VNC_DISPLAY:-:1}"

export VNC_RESOLUTION VNC_DEPTH VNC_PORT VNC_DISPLAY

# --- Best-effort: use Google + Cloudflare DNS -------------------------
# Some container platforms mount /etc/resolv.conf read-only and manage
# DNS themselves, in which case this silently does nothing - that's
# fine, it's a "nice to have" and never worth failing startup over.
if [ -w /etc/resolv.conf ] || [ -w /etc ]; then
    { echo "nameserver 1.1.1.1"; echo "nameserver 1.0.0.1"; \
      echo "nameserver 8.8.8.8"; echo "nameserver 8.8.4.4"; \
    } > /etc/resolv.conf 2>/dev/null || true
fi

# --- Best-effort: grow /dev/shm ----------------------------------------
# Small /dev/shm (Docker's 64MB default) is a well-known cause of
# browser crashes, especially on video-heavy pages. Some platforms
# don't permit remounting inside the container - that's fine, this is
# a no-op in that case rather than a startup failure.
mount -o remount,size=1G /dev/shm 2>/dev/null || true

# --- Memory diagnostics --------------------------------------------------
# /proc/meminfo reports the HOST's total RAM, not this container's
# actual cgroup limit - if those numbers are wildly different, that
# mismatch is worth knowing about when diagnosing OOM-related crashes
# (browser cache sizes are already capped in policies.json to help
# with this, but the real fix if it's still happening is raising the
# container's memory limit on the hosting platform).
echo "Host-reported total RAM: $(grep MemTotal /proc/meminfo 2>/dev/null || echo 'unknown')"
if [ -f /sys/fs/cgroup/memory.max ]; then
    echo "Container cgroup v2 memory limit: $(cat /sys/fs/cgroup/memory.max) bytes"
elif [ -f /sys/fs/cgroup/memory/memory.limit_in_bytes ]; then
    echo "Container cgroup v1 memory limit: $(cat /sys/fs/cgroup/memory/memory.limit_in_bytes) bytes"
fi

# --- Best-effort: swap file ----------------------------------------------
# Adds disk-backed virtual memory to reduce the chance of the OOM
# killer taking down the browser under memory pressure. NOT a
# substitute for real RAM, and most platforms (Railway included, most
# likely) won't grant the capability this needs - that's fine, this
# silently does nothing rather than failing startup.
if [ ! -f /swapfile ] && command -v fallocate >/dev/null 2>&1; then
    fallocate -l 1G /swapfile 2>/dev/null \
        && chmod 600 /swapfile \
        && mkswap /swapfile >/dev/null 2>&1 \
        && swapon /swapfile 2>/dev/null \
        && echo "1G swapfile enabled" || true
fi

# --- Raise process/thread and file-descriptor limits ---------------------
# supervisord does not reset rlimits when it forks/execs VNC, XFCE, or a
# bot's run.sh - every child simply inherits whatever limits THIS shell
# has at the moment supervisord is exec'd below. Raising them here is
# what makes bots that spawn lots of subprocess.Popen()/threading.Thread()
# calls behave like an unrestricted Debian/Ubuntu box instead of hitting
# "RuntimeError: can't start new thread" / "Resource temporarily
# unavailable" under load.
ulimit -u unlimited 2>/dev/null || ulimit -u 999999 2>/dev/null || \
    echo "Could not raise nproc (max user processes/threads) ulimit - continuing with host default"
ulimit -n 65536 2>/dev/null || \
    echo "Could not raise nofile (open files) ulimit - continuing with host default"
echo "Effective limits for this session: nproc=$(ulimit -u), nofile=$(ulimit -n)"

# --- Diagnostic: cgroup PIDs limit ----------------------------------------
# If bots still hit "can't start new thread" after the above, the ulimit
# isn't the bottleneck - it's almost always one of these two, and NEITHER
# is fixable from inside this container:
#   1. This cgroup pids.max cap, set by the host/platform (Railway), which
#      counts every thread as a PID. If the number below is small (not
#      "max"/unlimited), raise it in Railway's resource settings.
#   2. Not enough RAM - each new thread needs stack memory, so on a
#      memory-constrained plan, spawning many threads fails the same way
#      an OOM would, even with nproc/pids.max both wide open.
if [ -f /sys/fs/cgroup/pids.max ]; then
    echo "Container cgroup v2 PIDs limit: $(cat /sys/fs/cgroup/pids.max)"
elif [ -f /sys/fs/cgroup/pids/pids.max ]; then
    echo "Container cgroup v1 PIDs limit: $(cat /sys/fs/cgroup/pids/pids.max)"
fi

echo "=========================================================="
echo " UnknownXHosting VNC Bot Server"
echo "=========================================================="
echo " VNC port      : ${VNC_PORT}"
echo " VNC display   : ${VNC_DISPLAY}"
echo " Resolution    : ${VNC_RESOLUTION} (falls back to 1280x720"
echo "                 automatically if it can't be parsed)"
echo "=========================================================="

# Fall back to 1280x720 if the requested resolution can't be parsed
if ! [[ "$VNC_RESOLUTION" =~ ^[0-9]+x[0-9]+$ ]]; then
    echo "Invalid VNC_RESOLUTION '$VNC_RESOLUTION', falling back to 1280x720"
    export VNC_RESOLUTION="1280x720"
fi

# --- Set the VNC password (as root, TigerVNC's own format) -----------
# Written to a permission-locked temp file first so the password never
# has to be interpolated into a shell command string (safe for any
# characters, including quotes/backslashes/$).
#
# This does NOT shell out to vncpasswd/tigervncpasswd - their exact
# binary name/availability has proven unreliable across Ubuntu package
# revisions and previously caused a crash loop in production.
# vnc-mkpasswd.py implements the (public, standard) VNC password file
# format directly using pycryptodome, so it has no dependency on any
# TigerVNC-shipped binary at all.
mkdir -p /root/.vnc
umask 077
PW_TMP="$(mktemp)"
printf '%s' "$VNC_PASSWORD" > "$PW_TMP"
python3.11 /usr/local/bin/vnc-mkpasswd.py "$PW_TMP" /root/.vnc/passwd
rm -f "$PW_TMP"
unset VNC_PASSWORD PW_TMP
chmod 600 /root/.vnc/passwd

# --- Make sure log/pid dirs exist --------------------------------------
mkdir -p /var/log/supervisor /var/log/bots /root/bots

# --- Generate supervisor entries for every bot in ~/bots -------------
generate-bots.sh

echo "Startup checks:"
python3.11 --version
pip3 --version || true

echo "Handing off to supervisord..."
exec /usr/bin/supervisord -c /etc/supervisor/supervisord.conf
