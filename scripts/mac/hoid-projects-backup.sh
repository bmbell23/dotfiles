#!/bin/bash
# Nightly snapshots of hoid's ~/projects on this Mac (DO-1801).
#
#   hoid-projects-backup.sh run         take today's snapshot (what launchd runs)
#   hoid-projects-backup.sh install     install the launchd agent: nightly at 02:30, and at login
#   hoid-projects-backup.sh uninstall   remove the launchd agent (the snapshots stay)
#   hoid-projects-backup.sh status      list the snapshots and the last run
#
# Pulls over ssh with the Mac's own rsync (Apple openrsync, protocol 29) into
# ~/Backups/hoid-projects.noindex/<YYYY-MM-DD>, with "latest" pointing at the newest. Unchanged files
# are hard links into the previous snapshot (--link-dest), so a night costs only what changed,
# and a file deleted on hoid is still in the older snapshots. The 14 newest are kept.
# A run writes into in-progress/ and renames it only when rsync finishes; an interrupted run
# is picked up by the next one. If today's snapshot exists, a run does nothing. launchd runs
# a missed 02:30 when the Mac wakes. Everything goes to ~/Library/Logs/hoid-projects-backup.log.
#
# Overrides (environment; install copies the ones that are set into the agent):
#   HOID_BACKUP_SRC          rsync source             (hoid:projects/)
#   HOID_BACKUP_DEST         snapshot directory       (~/Backups/hoid-projects.noindex)
#   HOID_BACKUP_KEEP         snapshots to keep        (14)
#   HOID_BACKUP_MIN_FREE_GB  refuse to run below this (50)
#   HOID_BACKUP_LOG          log file                 (~/Library/Logs/hoid-projects-backup.log)
#   HOID_BACKUP_LABEL        launchd label            (com.bmbell23.hoid-projects-backup)
#   HOID_BACKUP_TODAY        snapshot name, for tests (today, YYYY-MM-DD)
# Keep it bash 3.2: that's /bin/bash on macOS.

set -u
export PATH="/usr/bin:/bin:/usr/sbin:/sbin"

SRC="${HOID_BACKUP_SRC:-hoid:projects/}"
# .noindex keeps Spotlight out: 14 copies of every file would flood search results. (A
# .metadata_never_index file inside is ignored on macOS 27; the name suffix works.)
DEST="${HOID_BACKUP_DEST:-$HOME/Backups/hoid-projects.noindex}"
KEEP="${HOID_BACKUP_KEEP:-14}"
MIN_FREE_GB="${HOID_BACKUP_MIN_FREE_GB:-50}"
LOG="${HOID_BACKUP_LOG:-$HOME/Library/Logs/hoid-projects-backup.log}"
LABEL="${HOID_BACKUP_LABEL:-com.bmbell23.hoid-projects-backup}"
TODAY="${HOID_BACKUP_TODAY:-$(date +%Y-%m-%d)}"
# Rebuildable, and 1.7 GB of the 113 (DO-1801). A trailing / matches directories only.
EXCLUDES=".venv venv node_modules __pycache__ .tox .pytest_cache"
# Notify when a run fails and the newest snapshot is at least this many days old.
STALE_DAYS=3
SSH_CMD="ssh -o BatchMode=yes -o ConnectTimeout=30 -o ServerAliveInterval=60 -o ServerAliveCountMax=10"

log() {
    echo "[$(date '+%Y-%m-%d %H:%M:%S')] $*"
}

notify() {
    osascript -e "display notification \"$1\" with title \"hoid backup\"" > /dev/null 2>&1 || true
}

# Snapshot names, oldest first.
list_snapshots() {
    ls -1 "$DEST" 2> /dev/null | grep -E '^[0-9]{4}-[0-9]{2}-[0-9]{2}$' | sort
}

newest_snapshot() {
    list_snapshots | tail -n 1
}

last_run() {
    printf '%s %s\n' "$(date '+%Y-%m-%d %H:%M:%S')" "$*" > "$DEST/.last-run"
}

# One run at a time: launchd won't overlap its own job, but a manual run could.
LOCKDIR=""
take_lock() {
    local pid
    LOCKDIR="$DEST/.lock"
    if ! mkdir "$LOCKDIR" 2> /dev/null; then
        pid=$(cat "$LOCKDIR/pid" 2> /dev/null)
        if [ -n "$pid" ] && kill -0 "$pid" 2> /dev/null; then
            log "another run (pid $pid) is still going: nothing to do"
            LOCKDIR=""
            return 1
        fi
        log "removing a stale lock (pid ${pid:-unknown})"
        rm -f "$LOCKDIR/pid"
        rmdir "$LOCKDIR" && mkdir "$LOCKDIR" || { LOCKDIR=""; return 1; }
    fi
    echo $$ > "$LOCKDIR/pid"
    trap 'release_lock' EXIT
    trap 'exit 143' TERM INT HUP
}

release_lock() {
    if [ -n "$LOCKDIR" ]; then
        rm -f "$LOCKDIR/pid"
        rmdir "$LOCKDIR" 2> /dev/null
    fi
}

# A snapshot can hold read-only directories (copied with -p): make them writable first, or
# rm can't empty them. Only directories: files are hard links shared with the other snapshots.
remove_snapshot() {
    find "$DEST/$1" -type d ! -perm -u=rwx -exec chmod u+rwx {} \; 2> /dev/null
    rm -rf "${DEST:?}/$1"
}

prune() {
    local n s
    n=$(list_snapshots | grep -c .)
    if [ "$n" -le "$KEEP" ]; then
        return 0
    fi
    for s in $(list_snapshots | head -n $((n - KEEP))); do
        log "prune: removing $s (keeping the newest $KEEP)"
        remove_snapshot "$s" || log "WARNING: could not fully remove $DEST/$s"
    done
}

# On a failed run: a notification only once the backups are going stale.
fail() {
    local newest cutoff
    log "FAILED: $*"
    last_run "FAILED: $*"
    newest=$(newest_snapshot)
    cutoff=$(date -v-${STALE_DAYS}d +%Y-%m-%d 2> /dev/null || date -d "${STALE_DAYS} days ago" +%Y-%m-%d)
    if [ -z "$newest" ] || [ ! "$newest" \> "$cutoff" ]; then
        notify "Backup failed and the newest snapshot is ${newest:-missing}: $*"
    fi
    exit 1
}

cmd_run() {
    local host path free_gb prev rc start x
    local -a args

    mkdir -p "$DEST" "$(dirname "$LOG")" || exit 1
    if [ -t 1 ]; then
        echo "Logging to $LOG"
    fi
    # Keep the log small: the previous one is kept as .1.
    if [ -f "$LOG" ] && [ "$(wc -c < "$LOG")" -gt 5000000 ]; then
        mv -f "$LOG" "$LOG.1"
    fi
    exec >> "$LOG" 2>&1

    take_lock || exit 0
    if [ -d "$DEST/$TODAY" ]; then
        log "skip: today's snapshot $DEST/$TODAY already exists"
        exit 0
    fi
    log "start: $SRC -> $DEST/$TODAY"

    free_gb=$(df -Pk "$DEST" | awk 'NR == 2 { print int($4 / 1048576) }')
    if [ "${free_gb:-0}" -lt "$MIN_FREE_GB" ]; then
        fail "only ${free_gb} GB free on $DEST (minimum $MIN_FREE_GB)"
    fi

    # An unreachable host and a missing source say so here, instead of as an rsync error.
    host="${SRC%%:*}"
    path="${SRC#*:}"
    if ! $SSH_CMD -n "$host" "test -d '$path'" < /dev/null; then
        fail "$host unreachable, or $path is not a directory there"
    fi

    args=(-rlpt --delete --delete-excluded --stats -e "$SSH_CMD")
    for x in $EXCLUDES; do
        args+=("--exclude=$x/")
    done
    prev=$(newest_snapshot)
    if [ -n "$prev" ]; then
        args+=("--link-dest=$DEST/$prev")
        log "unchanged files are hard links into $prev"
    else
        log "no earlier snapshot: this is a full copy"
    fi
    if [ -d "$DEST/in-progress" ]; then
        log "resuming the interrupted run in $DEST/in-progress"
    fi

    start=$(date +%s)
    # caffeinate: no idle sleep while it copies (closing the lid still sleeps).
    caffeinate -i rsync "${args[@]}" "$SRC" "$DEST/in-progress/"
    rc=$?
    case $rc in
        0) ;;
        24) log "WARNING: some files vanished on hoid during the copy (rsync 24): the snapshot is fine" ;;
        23)
            # Some files couldn't be read. Keep the snapshot (everything else is in it), but say so.
            if [ -z "$(ls -A "$DEST/in-progress" 2> /dev/null)" ]; then
                fail "rsync exited 23 and copied nothing"
            fi
            log "WARNING: rsync exited 23: some files could not be copied (see the errors above)"
            notify "Snapshot $TODAY is missing some files: see $LOG"
            ;;
        *) fail "rsync exited $rc after $(($(date +%s) - start))s; in-progress/ is kept for the next run" ;;
    esac

    mv "$DEST/in-progress" "$DEST/$TODAY" || fail "could not rename in-progress to $TODAY"
    ln -sfn "$TODAY" "$DEST/latest"
    log "done: $DEST/$TODAY in $(($(date +%s) - start))s (rsync $rc)"
    last_run "ok: $TODAY in $(($(date +%s) - start))s (rsync $rc)"
    prune
}

cmd_status() {
    local s
    echo "Snapshots in $DEST (keeping $KEEP):"
    for s in $(list_snapshots); do
        echo "  $s"
    done
    [ -d "$DEST/in-progress" ] && echo "  in-progress (an unfinished run)"
    echo "Last run: $(cat "$DEST/.last-run" 2> /dev/null || echo never)"
    echo "Free: $(df -h "$DEST" 2> /dev/null | awk 'NR == 2 { print $4 }')"
    if launchctl print "gui/$(id -u)/$LABEL" > /dev/null 2>&1; then
        echo "launchd agent $LABEL: loaded"
        launchctl print "gui/$(id -u)/$LABEL" | awk '/^\t(state|runs|last exit code) =/'
    else
        echo "launchd agent $LABEL: not loaded (install with: $0 install)"
    fi
    echo "Log: $LOG"
}

cmd_install() {
    local plist="$HOME/Library/LaunchAgents/$LABEL.plist" script domain env var val
    if [ "$(uname -s)" != "Darwin" ]; then
        echo "install is for macOS (launchd)" >&2
        return 1
    fi
    script="$(cd "$(dirname "$0")" && pwd)/$(basename "$0")"
    domain="gui/$(id -u)"

    # Overrides set now go into the agent; unset ones follow the script's defaults.
    env=""
    for var in HOID_BACKUP_SRC HOID_BACKUP_DEST HOID_BACKUP_KEEP HOID_BACKUP_MIN_FREE_GB HOID_BACKUP_LOG HOID_BACKUP_LABEL; do
        eval "val=\${$var:-}"
        if [ -n "$val" ]; then
            env="${env}        <key>${var}</key>
        <string>${val}</string>
"
        fi
    done
    if [ -n "$env" ]; then
        env="    <key>EnvironmentVariables</key>
    <dict>
${env}    </dict>
"
    fi

    mkdir -p "$HOME/Library/LaunchAgents"
    cat > "$plist" << EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>Label</key>
    <string>${LABEL}</string>
    <key>ProgramArguments</key>
    <array>
        <string>/bin/bash</string>
        <string>${script}</string>
        <string>run</string>
    </array>
${env}    <key>StartCalendarInterval</key>
    <dict>
        <key>Hour</key>
        <integer>2</integer>
        <key>Minute</key>
        <integer>30</integer>
    </dict>
    <key>RunAtLoad</key>
    <true/>
    <key>ProcessType</key>
    <string>Background</string>
</dict>
</plist>
EOF
    if ! plutil -lint "$plist" > /dev/null; then
        echo "Error: $plist is not a valid plist" >&2
        return 1
    fi
    # bootout returns before the old job is gone: retry the bootstrap once (as install.sh does).
    launchctl bootout "$domain/$LABEL" 2> /dev/null
    if ! launchctl bootstrap "$domain" "$plist" 2> /dev/null; then
        sleep 2
        launchctl bootstrap "$domain" "$plist" || return 1
    fi
    echo "launchd agent $LABEL loaded: $script run, nightly at 02:30 and at login"
    echo "It starts a run now (RunAtLoad); follow it with: tail -f $LOG"
}

cmd_uninstall() {
    local plist="$HOME/Library/LaunchAgents/$LABEL.plist"
    launchctl bootout "gui/$(id -u)/$LABEL" 2> /dev/null
    rm -f "$plist"
    echo "launchd agent $LABEL removed; the snapshots in $DEST are untouched"
}

case "${1:-}" in
    run) cmd_run ;;
    status) cmd_status ;;
    install) cmd_install ;;
    uninstall) cmd_uninstall ;;
    *)
        sed -n '2,7p' "$0" | sed 's/^# \{0,1\}//'
        exit 2
        ;;
esac
