########################################################################
# Ubuntu 24.04 LTS + XFCE + TigerVNC (RealVNC-compatible) desktop
# built for hosting Python / Telegram bots (python-telegram-bot 22.x)
########################################################################

FROM ubuntu:24.04

LABEL maintainer="UnknownXHosting"
LABEL description="Ubuntu 24.04 XFCE VNC desktop for Telegram/Python bot hosting"

ENV DEBIAN_FRONTEND=noninteractive \
    TZ=UTC \
    LANG=en_US.UTF-8 \
    LANGUAGE=en_US:en \
    LC_ALL=en_US.UTF-8 \
    HOME=/root \
    USER=root

########################################################################
# Base OS packages
########################################################################
RUN apt-get update && apt-get install -y --no-install-recommends \
        software-properties-common \
        ca-certificates \
        gnupg \
        locales \
        curl \
        wget \
        git \
        unzip \
        zip \
        nano \
        vim \
        htop \
        tmux \
        screen \
        supervisor \
        procps \
        sudo \
        dbus-x11 \
        x11-xserver-utils \
        build-essential \
    && locale-gen en_US.UTF-8 \
    && rm -rf /var/lib/apt/lists/*

########################################################################
# XFCE desktop + TigerVNC (RealVNC Viewer compatible VNC server)
# NOTE: we deliberately do NOT install lightdm/gdm/sddm - no graphical
# login manager should ever appear.
########################################################################
RUN apt-get update && apt-get install -y --no-install-recommends \
        xfce4 \
        xfce4-terminal \
        xfce4-power-manager \
        xfce4-taskmanager \
        thunar \
        gvfs \
        gvfs-backends \
        tigervnc-standalone-server \
        tigervnc-common \
        fonts-liberation \
        fonts-dejavu \
        mesa-utils \
        libgl1-mesa-dri \
        libgtk-3-bin \
    && apt-get purge -y light-locker xscreensaver xfce4-screensaver || true \
    && rm -rf /var/lib/apt/lists/* \
    && (command -v Xvnc || command -v Xtigervnc) \
    && echo "TigerVNC X server binary verified at build time: OK" \
    && mkdir -p /usr/share/backgrounds

COPY wallpaper/vnc-default-wallpaper.png /usr/share/backgrounds/vnc-default-wallpaper.png

# Wallpaper pack: one is picked at random on first boot of each
# container (see set-default-wallpaper.sh), and wallpaper-guard.py
# lets the desktop be switched between any image in this folder
# without allowing an outside/third-party image to stick.
COPY wallpaper/pack/ /usr/share/backgrounds/wallpaper-pack/

# Standard Xfce icon theme (see xfce/xsettings.xml).
RUN apt-get update && apt-get install -y --no-install-recommends elementary-xfce-icon-theme \
    && rm -rf /var/lib/apt/lists/*

########################################################################
# Multimedia codecs
########################################################################
RUN apt-get update && apt-get install -y --no-install-recommends \
        ffmpeg \
        pulseaudio \
        ubuntu-restricted-extras || apt-get install -y --no-install-recommends ffmpeg pulseaudio \
    && rm -rf /var/lib/apt/lists/*

########################################################################
# Google Chrome (secondary browser). Ships its own
# bundled Widevine CDM (DRM-gated video - Netflix, Disney+, Spotify web
# player, etc.), and is what most sites are actually tested against.
#
# No real user namespaces / CAP_SYS_ADMIN in this container means
# Chrome's own setuid sandbox can't work regardless of running as root
# or an unprivileged user - --no-sandbox (in the wrapper script below)
# is the standard pattern for this, not a root-specific concern.
########################################################################
RUN wget -q -O /tmp/google-chrome.deb \
        https://dl.google.com/linux/direct/google-chrome-stable_current_amd64.deb \
    && apt-get update \
    && (apt-get install -y --no-install-recommends /tmp/google-chrome.deb \
        || (apt-get install -f -y && apt-get install -y --no-install-recommends /tmp/google-chrome.deb)) \
    && rm -f /tmp/google-chrome.deb \
    && rm -rf /var/lib/apt/lists/*

# Wrapper so every launch path (menu, desktop icon, taskbar) gets the
# same container-safe flags automatically:
#   --no-sandbox              required without real user namespaces
#   --disable-dev-shm-usage   use /tmp instead of the small /dev/shm
#                             for large shared memory buffers (video is
#                             the main consumer of this)
#   --disable-gpu / --disable-software-rasterizer / --use-gl=swiftshader
#                             force software compositing - no real GPU here
RUN mv /usr/bin/google-chrome-stable /usr/bin/google-chrome-stable-bin \
    && printf '%s\n' \
        '#!/bin/sh' \
        'exec /usr/bin/google-chrome-stable-bin \' \
        '  --no-sandbox \' \
        '  --disable-dev-shm-usage \' \
        '  --disable-gpu \' \
        '  --disable-software-rasterizer \' \
        '  --use-gl=swiftshader \' \
        '  --no-first-run \' \
        '  --no-default-browser-check \' \
        '  "$@"' \
        > /usr/bin/google-chrome-stable \
    && chmod +x /usr/bin/google-chrome-stable \
    && ln -sf /usr/bin/google-chrome-stable /usr/bin/google-chrome \
    && mkdir -p /etc/opt/chrome/policies/managed \
    && printf '%s\n' \
        '{' \
        '  "DefaultBrowserSettingEnabled": false,' \
        '  "SyncDisabled": true,' \
        '  "MetricsReportingEnabled": false,' \
        '  "HardwareAccelerationModeEnabled": false,' \
        '  "CommandLineFlagSecurityWarningsEnabled": false' \
        '}' \
        > /etc/opt/chrome/policies/managed/policies.json

########################################################################
# Firefox (default browser). Installed from Mozilla's own APT repo:
# Ubuntu 24.04's "firefox" package is only a snap stub, and snaps don't
# run in containers.
########################################################################
RUN install -d -m 0755 /etc/apt/keyrings \
    && wget -q https://packages.mozilla.org/apt/repo-signing-key.gpg \
        -O /etc/apt/keyrings/packages.mozilla.org.asc \
    && echo "deb [signed-by=/etc/apt/keyrings/packages.mozilla.org.asc] https://packages.mozilla.org/apt mozilla main" \
        > /etc/apt/sources.list.d/mozilla.list \
    && printf '%s\n' 'Package: *' 'Pin: origin packages.mozilla.org' 'Pin-Priority: 1000' \
        > /etc/apt/preferences.d/mozilla \
    && apt-get update && apt-get install -y --no-install-recommends firefox libglib2.0-bin \
    && rm -rf /var/lib/apt/lists/* \
    && mkdir -p /etc/firefox/policies \
    && printf '%s\n' \
        '{ "policies": {' \
        '  "DontCheckDefaultBrowser": true,' \
        '  "DisableTelemetry": true,' \
        '  "OverrideFirstRunPage": ""' \
        '} }' \
        > /etc/firefox/policies/policies.json

########################################################################
# Python 3.11 via deadsnakes PPA (Ubuntu 24.04 ships 3.12 by default)
########################################################################
RUN add-apt-repository -y ppa:deadsnakes/ppa \
    && apt-get update && apt-get install -y --no-install-recommends \
        python3.11 \
        python3.11-venv \
        python3.11-dev \
    && (apt-get install -y --no-install-recommends python3.11-distutils || true) \
    && rm -rf /var/lib/apt/lists/* \
    && curl -sS https://bootstrap.pypa.io/get-pip.py | python3.11 \
    && update-alternatives --install /usr/local/bin/python3 python3 /usr/bin/python3.11 1 \
    && update-alternatives --install /usr/local/bin/python python /usr/bin/python3.11 1 \
    && python3.11 -m pip install --no-cache-dir --upgrade pip setuptools wheel \
    && python3.11 -m pip install --no-cache-dir pycryptodome \
    && python3.11 --version && python3.11 -m pip --version \
    && hash -r \
    && python --version | grep -q "3\.11\." \
    && python3 --version | grep -q "3\.11\." \
    && echo "python / python3 / python3.11 all correctly resolve to 3.11: OK"

########################################################################
# Common Telegram-bot dependencies, installed globally so a bot with no
# venv of its own still works with a plain `python bot.py` -
# no per-bot pip install step needed for anything in this list.
#
# googletrans==4.0.0-rc1 is installed separately with --no-deps: it
# hard-pins an ancient httpx (0.13.3) that conflicts with the modern
# httpx python-telegram-bot 22.7 needs, and its own code calls
# httpx.Client(proxies=...) - an argument removed in current httpx
# versions. Installing it normally would either fail the build
# (pip's resolver rejecting the conflicting httpx pins) or silently
# downgrade httpx and break every other bot's networking. --no-deps
# avoids that, but as a result googletrans's own .translate() calls
# will likely still raise a TypeError on that removed 'proxies'
# argument at runtime - a known, widely-reported issue with this
# specific googletrans release, not something specific to this image.
# If a bot genuinely needs translation, the actively maintained
# `deep-translator` package is a safer drop-in alternative.
########################################################################
RUN python3.11 -m pip install --no-cache-dir --ignore-installed PyJWT \
        python-telegram-bot==22.7 \
        flask \
        requests \
        aiohttp \
        psutil \
        cryptography \
        python-dotenv \
        pytz \
        apscheduler \
        Pillow \
        "qrcode[pil]" \
        beautifulsoup4 \
        lxml \
        phonenumbers \
        pymongo \
        firebase-admin \
        gTTS \
    && python3.11 -m pip install --no-cache-dir --no-deps googletrans==4.0.0-rc1

########################################################################
# Everything below runs as root - no separate unprivileged account.
# Matches the DebianRDP-Railway project's model: one account, no sudo
# layer, no permission friction for bots that need full system access
# (installing packages at runtime, binding low ports, writing anywhere).
# Trade-off: a compromised bot has the same access as everything else
# in the container. Fine for a single-tenant box you control; if this
# is ever exposed to untrusted bot code or multiple users, a
# non-root account with narrower permissions is the safer default.
########################################################################
RUN mkdir -p /root/.vnc /root/bots /root/Desktop \
    && printf '%s\n' \
        '[Desktop Entry]' \
        'Version=1.0' \
        'Type=Application' \
        'Name=Google Chrome' \
        'Comment=Browse the web' \
        'Exec=/usr/bin/google-chrome-stable %U' \
        'Icon=google-chrome' \
        'Terminal=false' \
        'Categories=Network;WebBrowser;' \
        > /root/Desktop/google-chrome.desktop \
    && chmod +x /root/Desktop/google-chrome.desktop \
    && cp /usr/share/applications/firefox.desktop /root/Desktop/firefox.desktop \
    && chmod +x /root/Desktop/firefox.desktop \
    && mkdir -p /root/.config/xfce4 /etc/xdg/xfce4 \
    && echo 'WebBrowser=firefox' > /root/.config/xfce4/helpers.rc \
    && echo 'WebBrowser=firefox' > /etc/xdg/xfce4/helpers.rc

# Make Firefox the system default browser.
#
# mimeapps.list is the actual mechanism xdg-open/xdg-settings read;
# writing it directly at build time is more reliable than running
# `xdg-settings set default-web-browser` at runtime, which needs a
# live desktop session/D-Bus and is a no-op if it fires too early.
RUN mkdir -p /etc/xdg \
    && printf '%s\n' \
        '[Default Applications]' \
        'text/html=google-chrome.desktop' \
        'application/xhtml+xml=google-chrome.desktop' \
        'x-scheme-handler/http=firefox.desktop' \
        'x-scheme-handler/https=firefox.desktop' \
        'x-scheme-handler/about=firefox.desktop' \
        'x-scheme-handler/unknown=firefox.desktop' \
        '' \
        '[Added Associations]' \
        'text/html=google-chrome.desktop;' \
        'application/xhtml+xml=google-chrome.desktop;' \
        'x-scheme-handler/http=firefox.desktop;' \
        'x-scheme-handler/https=firefox.desktop;' \
        > /etc/xdg/mimeapps.list \
    && update-alternatives --install /usr/bin/x-www-browser x-www-browser /usr/bin/firefox 200 \
    && update-alternatives --set x-www-browser /usr/bin/firefox \
    && update-alternatives --install /usr/bin/gnome-www-browser gnome-www-browser /usr/bin/firefox 200 2>/dev/null || true

# Some CLI tools/libraries (e.g. Python's webbrowser module) check
# $BROWSER before falling back to xdg-open.
ENV BROWSER=firefox

########################################################################
# Show plain "root" in the shell prompt and terminal title, without the
# long container hostname.
########################################################################
RUN printf '%s\n' \
        '' \
        '# Prompt and window title without the hostname' \
        'PS1='\''\[\e]0;\u: \w\a\]\u:\w\$ '\''' \
        >> /root/.bashrc

########################################################################
# Mousepad (notepad): default app for text and code files, plus a
# desktop icon. Runs after the browser block, which creates mimeapps.list.
########################################################################
RUN apt-get update && apt-get install -y --no-install-recommends mousepad \
    && rm -rf /var/lib/apt/lists/* \
    && for t in text/plain text/markdown text/x-python text/x-python3 \
        application/x-shellscript text/x-shellscript application/json \
        application/yaml application/x-yaml text/x-log text/csv \
        application/toml application/xml text/xml text/css \
        application/javascript text/javascript; do \
        sed -i "/^\[Default Applications\]/a $t=org.xfce.mousepad.desktop" /etc/xdg/mimeapps.list; \
    done \
    && sed -i -e '/^Name\[/d' -e '0,/^Name=/s/^Name=.*/Name=Notepad/' \
        /usr/share/applications/org.xfce.mousepad.desktop \
    && ln -sf /usr/bin/mousepad /usr/local/bin/notepad \
    && cp /usr/share/applications/org.xfce.mousepad.desktop /root/Desktop/ \
    && chmod +x /root/Desktop/org.xfce.mousepad.desktop

########################################################################
# One terminal entry in the menu: hide the duplicate entries.
# (The panel button still works.)
########################################################################
RUN for f in xfce4-terminal debian-xterm debian-uxterm; do \
        d=/usr/share/applications/$f.desktop; \
        if [ -f "$d" ]; then sed -i '/^\[Desktop Entry\]/a NoDisplay=true' "$d"; fi; \
    done

########################################################################
# Copy in configuration and management scripts
########################################################################
COPY vnc/xstartup /root/.vnc/xstartup
COPY xfce/xfce4-session.xml /root/.config/xfce4/xfconf/xfce-perchannel-xml/xfce4-session.xml
COPY xfce/xfce4-power-manager.xml /root/.config/xfce4/xfconf/xfce-perchannel-xml/xfce4-power-manager.xml
COPY xfce/xfwm4.xml /root/.config/xfce4/xfconf/xfce-perchannel-xml/xfwm4.xml
COPY xfce/xfce4-desktop.xml /root/.config/xfce4/xfconf/xfce-perchannel-xml/xfce4-desktop.xml
COPY xfce/xsettings.xml /root/.config/xfce4/xfconf/xfce-perchannel-xml/xsettings.xml
COPY xfce/set-wallpaper-autostart.desktop /root/.config/autostart/set-wallpaper-autostart.desktop
COPY xfce/session-fixes-autostart.desktop /root/.config/autostart/session-fixes-autostart.desktop
COPY xfce/terminalrc /root/.config/xfce4/terminal/terminalrc
COPY supervisor/supervisord.conf /etc/supervisor/supervisord.conf
COPY scripts/ /usr/local/bin/
COPY bots/example_bot /root/bots/example_bot
COPY bots/example_bot_ptb228 /root/bots/example_bot_ptb228
COPY start.sh /start.sh

RUN chmod +x /root/.vnc/xstartup \
    && chmod +x /usr/local/bin/bot-start /usr/local/bin/bot-stop /usr/local/bin/bot-restart \
       /usr/local/bin/bot-status /usr/local/bin/bot-logs /usr/local/bin/bot-watch \
       /usr/local/bin/generate-bots.sh \
       /usr/local/bin/wait-for-x /usr/local/bin/run-vnc-server /usr/local/bin/vnc-mkpasswd.py \
       /usr/local/bin/set-default-wallpaper.sh /usr/local/bin/session-fixes.sh \
       /usr/local/bin/lock-wallpaper.py /usr/local/bin/wallpaper-guard.py \
    && chmod +x /start.sh \
    && mkdir -p /root/.config/xfce4/xfconf/xfce-perchannel-xml \
    && mkdir -p /var/log/supervisor /var/log/bots \
    && printf '%s' "self-test-pw" > /tmp/pw-selftest \
    && python3.11 /usr/local/bin/vnc-mkpasswd.py /tmp/pw-selftest /tmp/passwd-selftest \
    && test "$(wc -c < /tmp/passwd-selftest)" -eq 8 \
    && rm -f /tmp/pw-selftest /tmp/passwd-selftest \
    && echo "vnc-mkpasswd.py self-test (produces an 8-byte passwd file): OK"

########################################################################
# Ports
#   25901 -> VNC display :1  (this is the port to expose / connect
#            RealVNC Viewer to, as "host:25901" or "host::1"). Picked
#            deliberately away from the well-known 5900+display VNC
#            range and any other common service port - purely to
#            avoid it looking/behaving like an obvious default; the
#            protocol underneath is unaffected. Override with the
#            VNC_PORT env var if you want something else.
########################################################################
ENV VNC_PORT=25901 \
    VNC_DISPLAY=":1" \
    VNC_RESOLUTION="1920x1080" \
    VNC_DEPTH="24" \
    LIBGL_ALWAYS_SOFTWARE=1
# NOTE: VNC_PASSWORD is intentionally NOT set here. There is no default
# or fallback password baked into this image. It must be supplied as a
# runtime environment variable, or the container refuses to start
# (see /start.sh). Never bake a real password into the image/layer.

EXPOSE 25901

WORKDIR /root

ENTRYPOINT ["/start.sh"]
