# UnknownXHosting — VNC Bot Server

## Changes in this revision

The project was already well-structured; this pass fixed real bugs
and gaps rather than rebuilding it:

- **Switched the whole container to run as root** (VNC, XFCE, every
  bot), removing the `user2000` account and its sudo layer entirely -
  matches the DebianRDP-Railway project's single-account model, at the
  person's request. `pulseaudio`'s stanza gained `PULSE_ALLOW_ROOT=1`
  since it hard-refuses to start as root otherwise. See the security
  trade-off note in section 14.
- **Raised nproc/nofile ulimits in `start.sh`** before handing off to
  supervisord (which inherits them for VNC, XFCE, and every bot it
  spawns) - fixes bots hitting `RuntimeError: can't start new thread`
  under heavy `threading`/`subprocess` use. Also logs the container's
  cgroup PIDs limit at boot as a diagnostic: if that number is small,
  it's an external cap set by the hosting platform, not something
  fixable from inside the container (see the comments in `start.sh`).
- **Wallpaper pack + guarded selection**: a set of bundled wallpapers
  lives in `wallpaper/pack/`. One is picked at random on each fresh
  deploy (`scripts/set-default-wallpaper.sh`), and the desktop can be
  switched between any image in that pack from Desktop Settings or
  Thunar's "Set as Wallpaper" - but nothing outside the pack sticks;
  `scripts/wallpaper-guard.py` (its own supervisor process) reverts
  anything else back within a few seconds. This replaces the old
  single-image hard lock; `scripts/lock-wallpaper.py` is no longer
  called automatically but is left in place if you want to go back to
  pinning one single, uneditable wallpaper instead.
- **Icons**: the standard `elementary-xfce` theme.
- Desktop icon size bumped from XFCE's 48px default to 72px
  (`xfce/xfce4-desktop.xml`). Default UI font size set to 14pt (`xfce/xsettings.xml`,
  `xfce/xfwm4.xml`).
- **Firefox removed entirely** - Google Chrome is now the only browser
  in the image and is the system default (see section 9). All
  Firefox-specific packages, policies, desktop entries, and profile
  cleanup logic have been stripped from the Dockerfile and scripts.
- **Common Telegram-bot dependencies pre-installed globally** in the
  image (`python-telegram-bot==22.7`, `flask`, `requests`, `aiohttp`,
  `psutil`, `cryptography`, `python-dotenv`, `pytz`, `apscheduler`,
  `Pillow`, `qrcode[pil]`, `beautifulsoup4`, `lxml`, `phonenumbers`,
  `pymongo`, `firebase-admin`, `gTTS`, `googletrans==4.0.0-rc1`) - a
  bot with no `requirements.txt`/venv of its own now just runs with
  `python bot.py`. See the Dockerfile comment above that block for a
  known `googletrans`/`httpx` incompatibility if a bot uses translation.
- **Removed the hard-coded fallback VNC password** (`changeme123`)
  from the Dockerfile, `start.sh`, and `docker-compose.yml`. The
  container/compose stack now refuse to start without an explicit,
  non-default `VNC_PASSWORD`.
- Rewrote the VNC password-setting logic to avoid interpolating the
  raw password into a shell command string (the old approach could
  break or misbehave on passwords containing quotes/`$`/backslashes).
- Replaced the fixed `sleep 2` before starting XFCE with a real check
  that the Xvnc display socket exists (`scripts/wait-for-x`) — more
  reliable if Xvnc is slow to bind under load.
- Disabled the xfwm4 compositor and desktop thumbnails
  (`xfce/xfwm4.xml`, `xfce/xfce4-desktop.xml`) — noticeably lowers CPU
  use and latency over VNC.
- Made browser software-rendering behavior explicit instead of
  implicit (Chrome's `policies.json` + launch-wrapper flags),
  and installed Mesa's software GL driver so WebGL/canvas content
  doesn't silently fail with no GPU present.
- Made the `python3.11-distutils` install step non-fatal (package
  naming for this has shifted across Ubuntu/deadsnakes point releases)
  so it can't break the whole build, and added a build-time
  `python3.11 --version` / `pip --version` check so a broken Python
  install fails the build immediately instead of at container runtime.
- Purged `xfce4-screensaver` alongside the existing
  `light-locker`/`xscreensaver` removal.
- Added a second example bot pinned to `python-telegram-bot==22.8`
  (alongside the existing 22.7 one) so both required versions can be
  verified side-by-side out of the box.
- Removed a dead `xfconf-query` call in `vnc/xstartup` that always
  silently failed (no D-Bus session existed yet at that point) and
  did nothing.
- **Fixed two live crash-loop bugs found during actual Railway
  deployment testing.** First: `Xvnc` isn't guaranteed to exist under
  that exact name on Ubuntu 24.04's `tigervnc-standalone-server`
  package (some builds only ship `Xtigervnc`) - `run-vnc-server`
  resolves whichever name actually exists. Second, and deeper:
  `vncpasswd` and `tigervncpasswd` turned out to be *both*
  unreliable/absent on this platform (confirmed by an actual failed
  build log, not just docs). Rather than keep guessing binary names,
  `scripts/vnc-mkpasswd.py` now generates the TigerVNC/RealVNC passwd
  file directly in Python via PyCryptodome, implementing the standard
  (public, documented) VNC password format itself. This was verified
  against an independently-published, community-confirmed test vector
  before being adopted, and is self-tested at Docker build time - it
  removes all dependency on any TigerVNC-shipped password binary.
- **Fixed a third bug, found via manual audit (not yet hit in
  deployment, but would have broken the moment anyone actually used
  it):** `bot-start`/`bot-stop`/`bot-restart`/`bot-status` all shell
  out to `supervisorctl`, but `supervisord`'s control socket is
  `chmod=0700` owned by root, and `/etc/supervisor/conf.d/` (where
  `generate-bots.sh` writes each bot's config) is also root-owned.
  Since these commands run as the unprivileged `user2000` from an XFCE
  terminal, every one of them would have failed with a permission
  error the first time someone tried to manage a bot interactively.
  Fixed by routing through `sudo` (which `user2000` already has
  passwordless access to) in all five scripts.
- Added `procps` to the package list - `bot-status` calls `ps` and
  `free`, neither of which is guaranteed present on a minimal Ubuntu
  base image and neither was pulled in as a dependency of anything
  else installed.
- **Desktop experience pass, requested after deployment:**
  - 4 workspaces instead of 1 (`xfwm4.xml`) - switch via the panel's
    workspace pager (present in XFCE's stock default panel layout) or
    `Ctrl+Alt+Left/Right`.
  - A default wallpaper (`wallpaper/vnc-default-wallpaper.png` -
    originally a generated gradient, now the person's own custom
    image), applied through an XFCE autostart script rather than a
    hard-coded xfconf path - the exact per-monitor property name
    xfdesktop creates depends on what RandR output name TigerVNC
    reports, which varies, so the script waits for xfdesktop to
    register its own properties and then sets whichever ones actually
    exist.
  - Desktop icons re-enabled (Home, Filesystem, Trash, Removable
    Devices) - previously explicitly disabled for a minimal look.
    Added `gvfs`/`gvfs-backends` so Trash actually functions rather
    than just showing an icon.
  - **(Historical, no longer applicable)** Firefox used to crash on
    search/tab-switch due to its Linux content sandbox failing to
    initialize in containers without namespace/seccomp permissions.
    This was worked around via policy/env-var flags at the time.
    Firefox has since been removed from this image entirely, so this
    no longer applies - kept here only as a record of past work.
  - DNS-over-HTTPS via Cloudflare, plus a best-effort container-level
    `/etc/resolv.conf` override to Google (`8.8.8.8`) and Cloudflare
    (`1.1.1.1`). Honest caveat: some platforms (possibly including
    Railway) manage container DNS themselves and may not permit this
    override - it's a no-op rather than a failure in that case.
  - Best-effort `/dev/shm` resize to 1GB at container start (small
    shared memory is a second well-documented Docker+browser crash
    cause, especially for video). Also added `shm_size: 1gb` to
    `docker-compose.yml` for local testing. Same caveat as DNS above -
    this needs container-level permission Railway may not grant.

**Testing note:** this environment has no Docker daemon and no
outbound network access, so I could not do a live `docker build` /
container boot / RealVNC-connect test here. Every shell script, XML
config, JSON file, and Python template was syntax-validated
(`bash -n`, `xmllint`, `json.load`, `py_compile`), and the bot
auto-registration logic was dry-run tested against a fake bot
directory. Please do a real `docker compose up --build` (or Railway
deploy) as the final check before relying on this in production.

---

An Ubuntu 24.04 LTS + XFCE desktop, accessible directly through **RealVNC
Viewer**, built for hosting Python / Telegram bots (python-telegram-bot
22.x) long-term. Deployable on Railway or any Docker host.

- **OS:** Ubuntu 24.04 LTS (not Debian)
- **Desktop:** XFCE (lightweight, no login manager, compositor disabled for VNC performance)
- **VNC server:** TigerVNC (RealVNC Viewer compatible)
- **Python:** 3.11, via deadsnakes PPA
- **Process manager:** supervisord (VNC, XFCE, and every bot are independent
  supervised processes)

> **Security note:** There is no default/fallback VNC password baked
> into this image anywhere. `VNC_PASSWORD` is required — the container
> refuses to start without it, and also refuses a short list of
> well-known weak values (`changeme123`, `password`, `123456`, etc).
> See `.env.example`.

### Features ported from a reference project (this revision)

The person shared a different Debian+xrdp based project and asked for
missing features to be ported over. That project takes a fundamentally
different (and much less secure) approach - RDP instead of VNC, running
as root with no password. Most of that was intentionally not ported at
the time; the account model has since changed (see "Changes in this
revision" above - this project also now runs as root, at the person's
request), but the mandatory-password requirement in `start.sh` was kept
regardless. What else *was* genuinely worth taking from that project:

- **Google Chrome** (see section 9) - ships its own bundled Widevine
  CDM, good DRM/video site compatibility. It's since become the sole
  browser in this image after Firefox was removed.
- **Wireframe move/resize** in `xfwm4.xml` - draws an outline while
  dragging/resizing windows instead of redrawing live content, a real
  and well-known remote-desktop performance win.
- **`xsettings.xml`** (new file) - disables GTK animations and UI
  sounds, cutting unnecessary redraw/audio overhead.
- **Chrome memory/network tuning** in `policies.json` - disabled sync
  and metrics reporting, disabled hardware acceleration (no GPU in
  this container).
- **`session-fixes.sh`** (new) - disables X server DPMS/screensaver
  blanking (a separate mechanism from the screensaver packages already
  purged).
- **4 DNS servers instead of 2** (1.1.1.1, 1.0.0.1, 8.8.8.8, 8.8.4.4)
  for redundancy.
- **Best-effort swapfile + memory/cgroup diagnostics** in `start.sh` -
  reduces OOM-kill risk under memory pressure, logs the container's
  actual memory limit for troubleshooting.

**Not ported, on purpose:** RDP protocol/xrdp (this project is VNC
end-to-end, switching protocols is a much bigger change than "add a
missing feature"), root user / no password (security), disabling
SafeBrowsing (security trade-off for marginal speed), Wine (scope -
wasn't asked for, adds significant image bloat for a bot-hosting +
browsing use case). "Hold arrow to right click" wasn't found
implemented in the reference project's files either - that's most
likely a touch-gesture feature of the *VNC/RDP client app* itself
(check RealVNC Viewer's own in-app settings for a right-click gesture
option), not something a server-side config change can add.

---

## 1. Project structure

```
vnc-bot-server/
├── Dockerfile
├── start.sh                    # container entrypoint
├── railway.json                # Railway build/deploy config
├── docker-compose.yml          # for local testing
├── .env.example
├── vnc/
│   └── xstartup                 # launches XFCE, no login screen
├── xfce/
│   ├── xfce4-session.xml        # disables lock/autosave
│   ├── xfce4-power-manager.xml  # disables screen blanking
│   ├── xfwm4.xml                # workspaces, wireframe move/resize, no compositing
│   ├── xfce4-desktop.xml        # desktop icons (Home/Filesystem/Trash), wallpaper target
│   ├── xsettings.xml            # disables GTK animations/UI sounds
│   ├── terminalrc               # xfce4-terminal tuning (no cursor blink/bell)
│   ├── set-wallpaper-autostart.desktop
│   └── session-fixes-autostart.desktop
├── wallpaper/
│   ├── vnc-default-wallpaper.png   # build-safety fallback only, used if
│   │                                # the pack dir is ever empty - not
│   │                                # part of the random pool itself
│   └── pack/                       # bundled wallpapers - one picked at
│       ├── night-city.png          # random per deploy; switchable between
│       ├── hello-kitty-cozy.png    # each other via Desktop Settings/Thunar,
│       ├── terminal-purple.png     # enforced by scripts/wallpaper-guard.py
│       ├── sadako-horror.png
│       └── kali-dragon-blue.png
├── supervisor/
│   └── supervisord.conf        # manages vnc, xsession, pulseaudio, wallpaper-guard, bots
├── scripts/                    # bot-start / bot-stop / bot-restart /
│   ...                         # bot-status / bot-logs / generate-bots.sh /
│   ...                         # vnc-mkpasswd.py / run-vnc-server / wait-for-x /
│   ...                         # set-default-wallpaper.sh / session-fixes.sh
├── bots/
│   ├── example_bot/            # template bot, pinned to PTB 22.7 (disabled by default)
│   └── example_bot_ptb228/     # template bot, pinned to PTB 22.8 (disabled by default)
└── README.md
```

---

## 2. Build & run locally (test before deploying)

```bash
git clone <your-repo-url>
cd vnc-bot-server
cp .env.example .env        # set VNC_PASSWORD to something strong - required
docker compose up --build
```

`docker compose` will refuse to start (with a clear message) if `VNC_PASSWORD`
isn't set in `.env`. There's no default password anywhere in this project.

Then open **RealVNC Viewer** and connect to `localhost:25901`, enter your
`VNC_PASSWORD`, and you should land directly in the XFCE desktop.

---

## 3. Deploying to Railway

1. Push this repo to GitHub.
2. In Railway: **New Project → Deploy from GitHub repo**, select this repo.
   Railway detects the `Dockerfile` automatically (via `railway.json`).
3. Under the service's **Variables** tab, set:
   - `VNC_PASSWORD` — a strong password (required)
   - `VNC_RESOLUTION` — optional, defaults to `1920x1080`
4. Under the service's **Settings → Networking** tab, add a **TCP Proxy**
   (not an HTTP domain) pointing at container port **25901**. Railway will
   give you a public `host:port` pair — this is what you put into RealVNC
   Viewer as the server address (RealVNC Viewer accepts `host:port` even
   though the default VNC port is normally 5900+display).
5. Deploy. Watch the build logs; once the service is "Active", connect
   with RealVNC Viewer using the host/port Railway gave you and your
   `VNC_PASSWORD`.

Because Railway's containers are ephemeral by default, add a **Volume**
mounted at `/root/bots` if you want your bots' code/venvs to
survive redeploys (otherwise redeploy from the git-tracked `bots/`
folder each time, which is usually preferable for reproducibility).

---

## 4. Connecting with RealVNC Viewer

- **Port to expose:** `25901` (VNC display `:1`)
- Address: `<your-host>:25901` (or `<your-host>::1`, TigerVNC accepts either)
- Password: whatever you set as `VNC_PASSWORD`
- There is **no username prompt and no desktop login screen** — entering
  the VNC password drops you straight into the XFCE desktop.
- Disconnecting the viewer does **not** stop any bots or the desktop
  session; reconnecting returns you to the same desktop.

---

## 5. Using the terminal / Python

Open **Xfce Terminal** from the desktop or app menu - it's a normal
bash shell, nothing unusual about it. Verify Python (all three work):

```bash
python --version      # -> 3.11.x
python3 --version     # -> 3.11.x
python3.11 --version  # -> 3.11.x (the explicit, unambiguous form)
pip3 --version
```

Create a virtual environment for a script:

```bash
python3.11 -m venv myenv
source myenv/bin/activate
pip install -r requirements.txt
```

**Subprocesses and threads work with zero restrictions** - a bot's own
`subprocess.Popen(...)`, `threading.Thread(...)`, `multiprocessing`,
`asyncio` subprocesses, etc. all work exactly like any normal Linux
box. Nothing in this container sandboxes or blocks a bot's own process
creation.

**Persistent background sessions.** Bots registered under `~/bots/`
are managed by supervisor and already survive terminal/VNC disconnects
automatically (see section 7) - you don't need anything extra for
those. But if you want to run something ad-hoc in a terminal and have
it survive closing that terminal, use `tmux` or `screen` (both
preinstalled):

```bash
tmux new -s work        # start a named session
python3.11 myscript.py  # run whatever you want
# Ctrl+b then d          -> detach, script keeps running
tmux attach -t work      # reattach later from any terminal
```

Without `tmux`/`screen`/`nohup`, closing the terminal sends SIGHUP to
whatever's running in it, same as any Linux terminal - that's normal
Unix behavior, not a bug specific to this setup.

---

## 6. Hosting multiple Telegram bots

Each bot lives in its own folder under `~/bots/`:

```
~/bots/mybot/
    bot.py
    requirements.txt
    .env            # BOT_TOKEN=... (never commit this)
```

The first time a bot is started, `generate-bots.sh` auto-creates a
`run.sh` for it, which:

1. Creates `venv/` inside that bot's own folder (if missing).
2. Installs that bot's own `requirements.txt` into its own venv.
3. Runs `python3.11 bot.py`.

Because every bot has its own venv, one bot can pin
`python-telegram-bot==22.7` while another pins `==22.8` with zero
conflicts.

To test PTB versions manually:

```bash
cd ~/bots/mybot
python3.11 -m venv venv && source venv/bin/activate
pip install python-telegram-bot==22.7   # or ==22.8
python -c "import telegram; print(telegram.__version__)"
```

Two ready-made templates ship disabled under `~/bots/`:
`example_bot` (pinned to PTB 22.7) and `example_bot_ptb228` (pinned to
PTB 22.8). Drop a real `BOT_TOKEN` into each one's `.env`, delete their
`.disabled` files, then `bot-start all` — this is the fastest way to
confirm both PTB versions run side by side in isolated venvs with no
conflicts.

### Webhook-based bots

Polling bots need nothing extra. If a bot uses a Telegram **webhook**
instead, it binds its own HTTP port inside the container — that port
isn't reachable from the internet by default. On Railway, add a
second exposed port for that bot (Settings → Networking → a
domain/port mapping distinct from the VNC TCP proxy) pointing at
whatever port your webhook bot listens on.

### Enabling / disabling a bot

Add an empty `.disabled` file inside a bot's folder to keep it from
auto-starting (see `bots/example_bot/.disabled`). Delete that file to
enable it, then run `bot-start <name>`.

---

## 7. Bot management commands

Available anywhere in the terminal (installed to `/usr/local/bin`):

| Command                     | Purpose                                   |
|------------------------------|--------------------------------------------|
| `bot-start <name>`           | Start (or `all`) bots, picking up new ones |
| `bot-stop <name>`            | Stop a bot (or `all`)                      |
| `bot-restart <name>`         | Restart a bot (or `all`)                   |
| `bot-status`                 | Show status of everything (VNC/XFCE/bots)  |
| `bot-status <name>`          | Status of a single bot                     |
| `bot-status --resources`     | CPU/RAM snapshot                           |
| `bot-logs <name>`            | Tail a bot's stdout log                    |
| `bot-logs <name> err`        | Tail a bot's stderr log                    |
| `bot-watch <file.py>`        | Ad-hoc watchdog for a script run by hand   |
| `generate-bots.sh`           | Rescan `~/bots` and register new bots      |

Bots under `~/bots/<name>/` (started via `bot-start`/registered by
`generate-bots.sh`) already auto-restart if they crash or get killed
(`autorestart=true` in supervisor) — but supervisord won't
loop-restart one that keeps crashing instantly (`startretries=5`),
and a bot you stop yourself with `bot-stop <name>` correctly stays
stopped.

If you're instead just running a `.py` file directly in a terminal
window (not through the `~/bots` supervisor setup), use `bot-watch`
for the same behavior:

```
bot-watch mybot.py
```

It relaunches the script if it gets killed (OOM kill, `kill -9`,
crash, uncaught exception) but **not** if you stop it yourself —
Ctrl+C or a plain `kill <pid>` exits `bot-watch` for good instead of
restarting.

---

## 8. Restarting VNC / troubleshooting VNC

- Restart just the VNC server: `sudo supervisorctl restart vnc`
- Restart the XFCE session only: `sudo supervisorctl restart xsession`
- Check overall status: `bot-status` (also shows `vnc` and `xsession`)
- Logs: `/var/log/supervisor/vnc.log`, `/var/log/supervisor/vnc.err.log`,
  `/var/log/supervisor/xsession.log`
- If RealVNC Viewer can't connect at all, confirm port `25901` is the
  one exposed/proxied on your host or Railway service.
- If you get a black screen, restart `xsession` (above) — VNC and your
  bots are unaffected.

## 9. Browser

Firefox (from Mozilla's APT repo) is the system default, including the
panel's Web Browser button. HTML files open in Chrome. Google Chrome is also installed, via its
desktop icon and the app menu. Desktop launchers are marked trusted at
session start (`scripts/session-fixes.sh`).

- Bandwidth/decode-heavy playback (Netflix-level) still won't be
  smooth over a remote VNC session - see section 11 for the honest
  reasons why and what actually helps.

## 10. Troubleshooting Chrome

- Chrome is installed from Google's official `.deb`. Hardware
  acceleration is disabled (`HardwareAccelerationModeEnabled: false`
  in `/etc/opt/chrome/policies/managed/policies.json`, plus the
  `--disable-gpu --use-gl=swiftshader` launch flags) since no GPU/DRI
  device exists in the container - WebGL/canvas content renders via
  software (swiftshader) instead of crashing or silently doing
  nothing. This is expected behavior, not a bug — GPU-heavy pages will
  be slower, but stable.
- Chrome's own setuid sandbox can't work without real user namespaces,
  which most PaaS containers (Railway included) don't grant - this is
  why the wrapper script always launches it with `--no-sandbox`. This
  is a standard, well-documented pattern for Chrome-in-Docker, not a
  root-specific workaround.
- If Chrome won't start at all, check `~/.config/google-chrome` isn't
  corrupted; delete it and relaunch to reset the profile.

## 11. Troubleshooting video playback

- `ffmpeg` and common codec packages are preinstalled for standard
  formats.
- Small `/dev/shm` is a second common cause of video-related browser
  crashes in Docker. `start.sh` attempts to resize it to 1GB at
  startup, but this needs a container permission some platforms
  (possibly Railway) don't grant — it's a silent no-op if so, not a
  startup failure. If video specifically (but not general browsing)
  still crashes after the sandbox fix above, this is the next thing
  to investigate — from outside the container, if you control the
  runtime, that means passing something like `--shm-size=1g` at
  `docker run`.
- If a specific site's video won't play, it's most likely a
  DRM-protected stream requiring proprietary codecs not included here;
  this project deliberately does not bypass DRM or anti-bot
  protections.

### Reducing video lag/stutter (read this if playback feels slow)

There's no GPU in this container, so video is always software-decoded
on CPU — this is a real, physical constraint, not a setting anyone can
tune away. What actually helps, roughly in order of impact:

1. **Lower the picture quality in RealVNC Viewer itself** (client-side
   setting, usually called "Picture quality" or similar — set it to
   "High speed"/lower quality). This is the single biggest lever you
   control, since it's the VNC video *stream itself* being
   re-compressed for transmission, on top of the page's own video
   decode.
2. **Lower `VNC_RESOLUTION`** (e.g. `1280x720` instead of `1920x1080`)
   — fewer pixels for both video decode/scale and VNC encoding.
3. **Lower `VNC_DEPTH` to `16`** (from the default `24`) — cheaper
   per-pixel VNC encoding, at the cost of minor color banding.
4. **Pick a lower resolution on the video site itself** (e.g. YouTube
   480p/720p instead of 1080p/4K) — directly cuts decode CPU cost,
   which is the actual bottleneck.
5. Chrome's smooth-scroll/animation overhead is already minimized by
   the software-rendering flags baked into its launch wrapper — this
   only helps at the margins compared to 1-4 above.
6. If it's still not enough, the underlying constraint is CPU
   allocation — check what CPU/RAM tier your Railway plan actually
   gives this service.

## 12. Desktop responsiveness (click/window feel)

Everything below is already configured, listed here so it's clear
what's already been done rather than something to chase further:

- Compositing disabled (`xfwm4.xml`) — the single biggest win for VNC,
  avoids double-buffering overhead on every redraw.
- Wireframe move/resize — dragging/resizing a window shows an outline
  instead of live-redrawing its content.
- `click_to_focus` + `focus_delay=0` — no hover-to-focus delay.
- GTK animations and UI sounds disabled (`xsettings.xml`).
- xfce4-terminal: cursor blink and audible bell disabled, scrollback
  capped at 5000 lines (`terminalrc`) — less redraw/memory overhead,
  especially when tailing noisy bot logs.
- Desktop icon thumbnails disabled (`xfce4-desktop.xml`).

If it's still feeling slow after all that, it's most likely one of:
CPU allocation on your Railway plan, the RealVNC Viewer picture
quality setting (see section 11's video section — same client-side
lever applies to general responsiveness, not just video), or network
latency to Railway's region from your location — none of which a
server-side config change can fix.

## 13. Monitoring RAM/CPU

```bash
htop
# or
bot-status --resources
```

---

## 14. Security notes

- Bot tokens/API keys go in each bot's own `.env` file
  (`~/bots/<name>/.env`), loaded via `python-dotenv` — never hard-code
  them in `bot.py`, and `.env` files are git-ignored by default.
- Change `VNC_PASSWORD` from the default before deploying anywhere
  public.
- **Everything runs as root** (VNC, XFCE, and every bot) - there is no
  separate unprivileged account. This trades away process isolation
  for convenience: a bug or malicious dependency in any one bot has
  the same access as the rest of the container (VNC password file,
  other bots' `.env` files, the whole filesystem). Fine for a
  single-tenant box you fully control; reintroduce a dedicated
  non-root account if you ever run bots you don't fully trust, or
  expose this to more than one person.
- Only port `25901` needs to be exposed. No other service listens
  externally.
