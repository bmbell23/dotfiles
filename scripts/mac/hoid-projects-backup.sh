#!/bin/bash
# A live mirror of hoid's ~/projects on this Mac, plus daily snapshots of it (DO-1801).
# ~/projects here is a link to it, so the Mac has hoid's layout, ticket worktrees included (DO-1802).
#
#   hoid-projects-backup.sh run         a mirror pass, then today's snapshot if it isn't taken (what launchd runs)
#   hoid-projects-backup.sh install     link ~/projects to the mirror, and install the launchd agent:
#                                       a run every 5 minutes, and at login
#   hoid-projects-backup.sh uninstall   remove the launchd agent (the mirror and snapshots stay)
#   hoid-projects-backup.sh status      the mirror's last pass, the snapshots, the agent
#
# Mirror: ~/hoid-projects.noindex, one-way from hoid:projects/ over ssh with the Mac's own rsync
# (Apple openrsync, protocol 29), --delete, so it is at most one interval behind. Treat it as
# read-only: the next pass undoes any change made in it. The dotfiles checkout this script runs
# from must be outside it (~/.dotfiles), or the sync would overwrite it: install refuses otherwise.
# Link: ~/projects -> the mirror. install renames a real ~/projects, and never deletes it.
# Snapshots: ~/Backups/hoid-projects.noindex/<YYYY-MM-DD>, taken locally from the mirror by the
# first good pass of each day; "latest" points at the newest. Unchanged files are hard links into
# the previous snapshot (--link-dest), so a day costs only what changed, and a file deleted on hoid
# stays in the older snapshots. The 14 newest are kept. Snapshot files are copies, never links to
# the mirror's files, so a change in the mirror can't reach a snapshot.
# Passes that changed nothing don't log. Log: ~/Library/Logs/hoid-projects-backup.log.
# .noindex keeps Spotlight out (a .metadata_never_index file is ignored on macOS 27).
#
# Overrides (environment; install copies the ones that are set into the agent):
#   HOID_BACKUP_SRC          rsync source                      (hoid:projects/)
#   HOID_BACKUP_MIRROR       mirror directory                  (~/hoid-projects.noindex)
#   HOID_BACKUP_LINK         link to the mirror, for install   (~/projects; empty: no link)
#   HOID_BACKUP_DEST         snapshot directory                (~/Backups/hoid-projects.noindex)
#   HOID_BACKUP_KEEP         snapshots to keep                 (14)
#   HOID_BACKUP_INTERVAL     seconds between runs, for install (300)
#   HOID_BACKUP_MIN_FREE_GB  no pass or snapshot below this    (50)
#   HOID_BACKUP_LOG          log file                          (~/Library/Logs/hoid-projects-backup.log)
#   HOID_BACKUP_LABEL        launchd label                     (com.bmbell23.hoid-projects-backup)
#   HOID_BACKUP_TODAY        snapshot name, for tests          (today, YYYY-MM-DD)
# Keep it bash 3.2: that's /bin/bash on macOS.

set -u
export PATH="/usr/bin:/bin:/usr/sbin:/sbin"

SRC="${HOID_BACKUP_SRC:-hoid:projects/}"
MIRROR="${HOID_BACKUP_MIRROR:-$HOME/hoid-projects.noindex}"
LINK="${HOID_BACKUP_LINK-$HOME/projects}"
DEST="${HOID_BACKUP_DEST:-$HOME/Backups/hoid-projects.noindex}"
KEEP="${HOID_BACKUP_KEEP:-14}"
# The full tree's file list (~236k entries, 5 MB) reaches the Mac in ~6 s, so a pass that changes
# little is far shorter than this; the timed no-change pass is on DO-1801.
INTERVAL="${HOID_BACKUP_INTERVAL:-300}"
MIN_FREE_GB="${HOID_BACKUP_MIN_FREE_GB:-50}"
LOG="${HOID_BACKUP_LOG:-$HOME/Library/Logs/hoid-projects-backup.log}"
LABEL="${HOID_BACKUP_LABEL:-com.bmbell23.hoid-projects-backup}"
TODAY="${HOID_BACKUP_TODAY:-$(date +%Y-%m-%d)}"
# Rebuildable, and 1.7 GB of the 113 (DO-1801). A trailing / matches directories only.
EXCLUDES=".venv venv node_modules __pycache__ .tox .pytest_cache"
# On battery below this charge, skip the pass.
MIN_BATTERY=20
SSH_CMD="ssh -o BatchMode=yes -o ConnectTimeout=30 -o ServerAliveInterval=60 -o ServerAliveCountMax=10"
# State lives with the snapshots: anything in the mirror that hoid doesn't have gets deleted.
STATE="$DEST"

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

free_gb() {
    df -Pk "$1" | awk 'NR == 2 { print int($4 / 1048576) }'
}

# One run at a time: launchd won't overlap its own job, but a manual run could. A run that finds
# the lock held by a live process leaves quietly (a long snapshot holds it for many intervals).
LOCKDIR=""
take_lock() {
    local pid
    LOCKDIR="$STATE/.lock"
    if ! mkdir "$LOCKDIR" 2> /dev/null; then
        pid=$(cat "$LOCKDIR/pid" 2> /dev/null)
        if [ -n "$pid" ] && kill -0 "$pid" 2> /dev/null; then
            # Quiet, but a holder that never lets go still gets noticed.
            notify_if_stale "a run (pid $pid) has held $LOCKDIR since $(stat -f '%Sm' "$LOCKDIR" 2> /dev/null)"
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
        rm -f "$LOCKDIR/pid" "$TMP_OUT"
        rmdir "$LOCKDIR" 2> /dev/null
    fi
}

# The first failure is logged; repeats aren't, until a pass works again ("recovered").
mirror_failed() {
    if ! grep -q ' FAILED: ' "$STATE/.last-mirror" 2> /dev/null; then
        log "mirror: FAILED: $*"
        [ -s "$TMP_OUT" ] && grep -vE '^(sent|total size|Number|Total|Unmatched|Matched|File list|$)' "$TMP_OUT" | tail -n 20
    fi
    printf '%s FAILED: %s\n' "$(date '+%Y-%m-%d %H:%M:%S')" "$*" > "$STATE/.last-mirror"
    notify_if_stale "$*"
    return 1
}

# Once the mirror is a day behind, say so (log and notification), at most once a day. Before
# the first full copy finishes there's no .last-mirror-ok, and nothing to compare.
notify_if_stale() {
    [ -f "$STATE/.last-mirror-ok" ] || return 0
    if [ -z "$(find "$STATE/.last-mirror-ok" -mmin -1440 2> /dev/null)" ] \
        && [ "$(cat "$STATE/.notified" 2> /dev/null)" != "$TODAY" ]; then
        echo "$TODAY" > "$STATE/.notified"
        log "mirror: STALE: last good pass $(stat -f '%Sm' "$STATE/.last-mirror-ok"): $1"
        notify "The hoid mirror hasn't synced for a day: $1"
    fi
}

mirror_pass() {
    local start rc changes x
    local -a args

    if [ "$(free_gb "$MIRROR")" -lt "$MIN_FREE_GB" ]; then
        mirror_failed "less than $MIN_FREE_GB GB free"
        return 1
    fi
    # --timeout: a pass whose connection goes quiet (seen after the Mac slept mid-copy: both
    # ends alive, nothing moving) ends after 10 minutes awake, instead of holding the lock forever.
    # A no-change pass over the full tree is far shorter than that.
    args=(-rlpt --delete --delete-excluded --itemize-changes --stats --timeout=600 -e "$SSH_CMD")
    for x in $EXCLUDES; do
        args+=("--exclude=$x/")
    done
    start=$(date +%s)
    # caffeinate -s: no sleep during a pass on AC power; on battery the Mac sleeps as usual
    # and the next pass carries on.
    caffeinate -s rsync "${args[@]}" "$SRC" "$MIRROR/" > "$TMP_OUT" 2>&1
    rc=$?
    case $rc in
        0 | 24) ;; # 24: files vanished on hoid mid-pass; the next pass has them
        23) log "mirror: WARNING: some files could not be copied (rsync 23):"
            grep -vE '^(\*deleting|[<>c.][fdLDS]|sent|total size|Number|Total|Unmatched|Matched|File list|$)' "$TMP_OUT" | tail -n 20 ;;
        *) mirror_failed "rsync exited $rc (hoid unreachable?)"; return 1 ;;
    esac

    # Count what changed: created/updated/deleted entries, not directory timestamp updates.
    changes=$(grep -cE '^(\*deleting |[<>c][fdLDS])' "$TMP_OUT")
    if grep -q ' FAILED: ' "$STATE/.last-mirror" 2> /dev/null; then
        log "mirror: recovered"
    fi
    if [ "$changes" -gt 0 ]; then
        log "mirror: $changes changes in $(($(date +%s) - start))s"
        if [ "$changes" -le 20 ]; then
            grep -E '^(\*deleting |[<>c][fdLDS])' "$TMP_OUT" | sed 's/^/    /'
        fi
    fi
    printf '%s ok: %s changes in %ss\n' "$(date '+%Y-%m-%d %H:%M:%S')" "$changes" "$(($(date +%s) - start))" > "$STATE/.last-mirror"
    touch "$STATE/.last-mirror-ok"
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

# Today's snapshot, from the mirror. It goes into in-progress/ and is renamed when rsync
# finishes; a failed one is picked up by the next pass.
take_snapshot() {
    local start rc prev
    local -a args

    if [ "$(free_gb "$DEST")" -lt "$MIN_FREE_GB" ]; then
        log "snapshot: FAILED: less than $MIN_FREE_GB GB free"
        return 1
    fi
    args=(-rlpt --delete --stats)
    prev=$(newest_snapshot)
    if [ -n "$prev" ]; then
        args+=("--link-dest=$DEST/$prev")
    fi
    log "snapshot: $MIRROR -> $DEST/$TODAY${prev:+ (unchanged files linked to $prev)}"
    start=$(date +%s)
    caffeinate -s rsync "${args[@]}" "$MIRROR/" "$DEST/in-progress/" > "$TMP_OUT" 2>&1
    rc=$?
    if [ $rc -ne 0 ]; then
        log "snapshot: FAILED: rsync exited $rc; in-progress/ is kept for the next pass"
        tail -n 20 "$TMP_OUT"
        return 1
    fi
    mv "$DEST/in-progress" "$DEST/$TODAY" || { log "snapshot: FAILED: could not rename in-progress"; return 1; }
    ln -sfn "$TODAY" "$DEST/latest"
    log "snapshot: $TODAY done in $(($(date +%s) - start))s, $(awk -F': ' '/^Number of files transferred/ { print $2 }' "$TMP_OUT") files copied"
    prune
}

TMP_OUT=""
cmd_run() {
    mkdir -p "$MIRROR" "$DEST" "$(dirname "$LOG")" || exit 1
    # Keep the log small: the previous one is kept as .1.
    if [ -f "$LOG" ] && [ "$(wc -c < "$LOG")" -gt 5000000 ]; then
        mv -f "$LOG" "$LOG.1"
    fi
    if [ -t 1 ]; then
        echo "Logging to $LOG"
    fi
    exec >> "$LOG" 2>&1

    take_lock || exit 0
    TMP_OUT=$(mktemp "${TMPDIR:-/tmp}/hoid-projects-backup.XXXXXX") || exit 1

    if pmset -g batt 2> /dev/null | grep -q "'Battery Power'"; then
        local pct
        pct=$(pmset -g batt | grep -oE '[0-9]+%' | head -n 1 | tr -d %)
        if [ -n "$pct" ] && [ "$pct" -lt "$MIN_BATTERY" ]; then
            exit 0
        fi
    fi

    mirror_pass || exit 1
    if [ ! -d "$DEST/$TODAY" ]; then
        take_snapshot || exit 1
    fi
}

cmd_status() {
    local s
    echo "Mirror: $MIRROR"
    if [ -n "$LINK" ]; then
        if [ "$LINK" -ef "$MIRROR" ]; then
            echo "  link: $LINK"
        else
            echo "  link: $LINK is not a link to it (run: $0 install)"
        fi
    fi
    echo "  last pass: $(cat "$STATE/.last-mirror" 2> /dev/null || echo never)"
    echo "Snapshots in $DEST (keeping $KEEP):"
    for s in $(list_snapshots); do
        echo "  $s"
    done
    [ -d "$DEST/in-progress" ] && echo "  in-progress (an unfinished snapshot)"
    echo "Free: $(df -h "$DEST" 2> /dev/null | awk 'NR == 2 { print $4 }')"
    if launchctl print "gui/$(id -u)/$LABEL" > /dev/null 2>&1; then
        echo "launchd agent $LABEL: loaded"
        launchctl print "gui/$(id -u)/$LABEL" | awk '/^\t(state|runs|last exit code|run interval) =/'
    else
        echo "launchd agent $LABEL: not loaded (install with: $0 install)"
    fi
    echo "Log: $LOG"
}

# True if directory $1 is $2 or inside it, links resolved.
is_inside() {
    local dir parent
    dir=$(cd "$1" 2> /dev/null && pwd -P) || return 1
    parent=$(cd "$2" 2> /dev/null && pwd -P) || return 1
    case "$dir/" in
        "$parent"/*) return 0 ;;
    esac
    return 1
}

# $LINK -> the mirror. A real directory there is renamed; a link to somewhere else is an error.
link_projects() {
    local old
    if [ -z "$LINK" ]; then
        return 0
    fi
    if [ "$LINK" -ef "$MIRROR" ]; then
        echo "$LINK is already $MIRROR"
        return 0
    fi
    if [ -L "$LINK" ]; then
        echo "Error: $LINK is a link to $(readlink "$LINK"), not to $MIRROR; remove it first" >&2
        return 1
    fi
    if [ -e "$LINK" ]; then
        old="$LINK.before-mirror.$(date +%Y%m%d_%H%M%S)"
        mv "$LINK" "$old" || return 1
        echo "Renamed the existing $LINK to $old"
    fi
    ln -s "$MIRROR" "$LINK" || return 1
    echo "Linked $LINK -> $MIRROR"
}

cmd_install() {
    local plist="$HOME/Library/LaunchAgents/$LABEL.plist" script domain env var val tries
    if [ "$(uname -s)" != "Darwin" ]; then
        echo "install is for macOS (launchd)" >&2
        return 1
    fi
    script="$(cd "$(dirname "$0")" && pwd)/$(basename "$0")"
    domain="gui/$(id -u)"

    # The checkout can't be in the mirror (the sync overwrites it) or in a ~/projects that's about
    # to be renamed (the agent's path would then lead into the mirror).
    mkdir -p "$MIRROR" || return 1
    if is_inside "$(dirname "$script")" "$MIRROR" || { [ -n "$LINK" ] && is_inside "$(dirname "$script")" "$LINK"; }; then
        echo "Error: this dotfiles checkout is inside ${LINK:-$MIRROR}, which is the synced copy of hoid." >&2
        echo "Install from a checkout outside it. To move this Mac's own checkout, or make one:" >&2
        echo "  mv <checkout> ~/.dotfiles    or    git clone https://github.com/bmbell23/dotfiles.git ~/.dotfiles" >&2
        echo "  ~/.dotfiles/install.sh && ~/.dotfiles/scripts/mac/$(basename "$script") install" >&2
        return 1
    fi
    link_projects || return 1

    # Overrides set now go into the agent; unset ones follow the script's defaults.
    env=""
    for var in HOID_BACKUP_SRC HOID_BACKUP_MIRROR HOID_BACKUP_DEST HOID_BACKUP_KEEP HOID_BACKUP_MIN_FREE_GB HOID_BACKUP_LOG HOID_BACKUP_LABEL; do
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
${env}    <key>StartInterval</key>
    <integer>${INTERVAL}</integer>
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
    # bootout returns before the old job is gone, and a pass in progress can take launchd 20 s to
    # end (its ExitTimeOut); until then bootstrap fails with "5: Input/output error". Keep trying.
    launchctl bootout "$domain/$LABEL" 2> /dev/null
    tries=0
    until launchctl bootstrap "$domain" "$plist" 2> /dev/null; do
        tries=$((tries + 1))
        if [ "$tries" -ge 15 ]; then
            launchctl bootstrap "$domain" "$plist" && break
            echo "Error: $LABEL is NOT loaded; run this again" >&2
            return 1
        fi
        sleep 2
    done
    echo "launchd agent $LABEL loaded: $script run, every ${INTERVAL}s and at login"
    echo "It starts a run now (RunAtLoad); follow it with: tail -f $LOG"
}

cmd_uninstall() {
    local plist="$HOME/Library/LaunchAgents/$LABEL.plist"
    launchctl bootout "gui/$(id -u)/$LABEL" 2> /dev/null
    rm -f "$plist"
    echo "launchd agent $LABEL removed; $MIRROR, ${LINK:+the link $LINK }and the snapshots in $DEST are untouched"
}

case "${1:-}" in
    run) cmd_run ;;
    status) cmd_status ;;
    install) cmd_install ;;
    uninstall) cmd_uninstall ;;
    *)
        sed -n '2,10p' "$0" | sed 's/^# \{0,1\}//'
        exit 2
        ;;
esac
