#!/bin/bash
# generate-bots.sh
#
# Scans ~/bots/<name>/ for directories containing a bot.py, creates a
# run.sh wrapper for each (if missing), and writes/refreshes a
# supervisor program file for each bot in /etc/supervisor/conf.d/.
#
# A bot directory can contain a file named ".disabled" to prevent it
# from being auto-started (useful while you're still editing it).
#
# Safe to re-run at any time (e.g. after adding a new bot folder) -
# existing running bots are left untouched.

set -e

BOTS_DIR="/root/bots"
CONF_DIR="/etc/supervisor/conf.d"
LOG_DIR="/var/log/bots"

mkdir -p "$BOTS_DIR" "$LOG_DIR"

for bot_path in "$BOTS_DIR"/*/; do
    [ -d "$bot_path" ] || continue
    bot_name=$(basename "$bot_path")

    # Skip if there's no bot.py yet (bot not ready)
    if [ ! -f "${bot_path}bot.py" ]; then
        continue
    fi

    # Create a run.sh wrapper if the bot doesn't already have one
    if [ ! -f "${bot_path}run.sh" ]; then
        cat > "${bot_path}run.sh" << 'RUNEOF'
#!/bin/bash
# Auto-generated launcher: creates/uses a dedicated venv for this bot
# and installs its own requirements.txt, so bots never conflict with
# each other's dependency versions.
set -e
cd "$(dirname "$0")"

if [ ! -d venv ]; then
    python3.11 -m venv venv
fi

source venv/bin/activate

if [ -f requirements.txt ]; then
    pip install --no-cache-dir --upgrade pip >/dev/null
    pip install --no-cache-dir -r requirements.txt
fi

exec python3.11 bot.py
RUNEOF
        chmod +x "${bot_path}run.sh"
    fi

    autostart="true"
    if [ -f "${bot_path}.disabled" ]; then
        autostart="false"
    fi

    conf_file="${CONF_DIR}/bot_${bot_name}.conf"
    tee "$conf_file" > /dev/null << CONFEOF
[program:bot_${bot_name}]
command=/bin/bash ${bot_path}run.sh
directory=${bot_path}
environment=HOME="/root",USER="root"
autostart=${autostart}
autorestart=true
startretries=5
startsecs=5
stopsignal=TERM
stopwaitsecs=15
stdout_logfile=${LOG_DIR}/${bot_name}.log
stdout_logfile_maxbytes=5MB
stdout_logfile_backups=3
stderr_logfile=${LOG_DIR}/${bot_name}.err.log
stderr_logfile_maxbytes=5MB
stderr_logfile_backups=3
priority=100
CONFEOF
done

# Tell supervisor about any new/changed programs without restarting
# ones that are already running and unchanged.
if [ -S /var/run/supervisor.sock ]; then
    supervisorctl reread >/dev/null 2>&1 || true
    supervisorctl update >/dev/null 2>&1 || true
fi
