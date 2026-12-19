#!/bin/bash
# Install the dotfiles for the current user.
#   Linux: ~/.bashrc becomes a loader for bashrc/main.bashrc (the old one is backed up),
#          plus ~/.dircolors and the cron jobs in cron/crontab.txt.
#   macOS: zsh (DO-1800). ~/.zshrc gets one line that sources zsh/main.zsh (appended once,
#          never replaced), and a launchd agent runs git pull --ff-only on this checkout
#          every 30 minutes. Safe to run again. Keep it bash 3.2: that's /bin/bash on macOS.

DOTFILES_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

install_darwin() {
    local zshrc="${ZDOTDIR:-$HOME}/.zshrc"
    local line="[ -r \"${DOTFILES_DIR}/zsh/main.zsh\" ] && source \"${DOTFILES_DIR}/zsh/main.zsh\""

    if [ -f "$zshrc" ] && grep -qF "$line" "$zshrc"; then
        echo "$zshrc already sources zsh/main.zsh"
    else
        if [ -f "$zshrc" ]; then
            cp -p "$zshrc" "${zshrc}.backup.$(date +%Y%m%d_%H%M%S)"
        fi
        printf '\n# dotfiles (bmbell23/dotfiles): aliases, functions, prompt\n%s\n' "$line" >> "$zshrc"
        echo "Added to ${zshrc}: $line"
    fi

    # The agent keeps only its last run's output (empty when the pull worked), so it
    # never pops anything up and the log never grows.
    local label="com.bmbell23.dotfiles.pull"
    local plist="$HOME/Library/LaunchAgents/${label}.plist"
    local log="$HOME/Library/Logs/dotfiles-pull.log"
    mkdir -p "$HOME/Library/LaunchAgents" "$HOME/Library/Logs"
    cat > "$plist" << EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>Label</key>
    <string>${label}</string>
    <key>ProgramArguments</key>
    <array>
        <string>/bin/sh</string>
        <string>-c</string>
        <string>GIT_TERMINAL_PROMPT=0 exec /usr/bin/git -C "\$0" pull --ff-only --quiet &gt;"\$1" 2&gt;&amp;1</string>
        <string>${DOTFILES_DIR}</string>
        <string>${log}</string>
    </array>
    <key>StartInterval</key>
    <integer>1800</integer>
    <key>RunAtLoad</key>
    <true/>
    <key>ProcessType</key>
    <string>Background</string>
    <key>LowPriorityIO</key>
    <true/>
</dict>
</plist>
EOF
    if ! plutil -lint "$plist" > /dev/null; then
        echo "Error: $plist is not a valid plist"
        return 1
    fi

    # Reload, so a rerun picks up changes. bootout returns before the old job is gone, so
    # an immediate bootstrap can fail with "5: Input/output error": retry once.
    local domain="gui/$(id -u)"
    launchctl bootout "${domain}/${label}" 2> /dev/null
    if ! launchctl bootstrap "$domain" "$plist" 2> /dev/null; then
        sleep 2
        if ! launchctl bootstrap "$domain" "$plist"; then
            echo "Error: launchctl bootstrap $domain $plist failed"
            return 1
        fi
    fi
    echo "launchd agent $label loaded: git pull --ff-only every 30 min (last run: $log)"
}

if [ "$(uname -s)" = "Darwin" ]; then
    install_darwin || exit 1
    echo "Installation complete! Open a new terminal, or: exec zsh"
    exit 0
fi

# Backup existing files
if [ -f "${HOME}/.bashrc" ]; then
    mv "${HOME}/.bashrc" "${HOME}/.bashrc.backup.$(date +%Y%m%d_%H%M%S)"
fi

if [ -f "${HOME}/.dircolors" ]; then
    mv "${HOME}/.dircolors" "${HOME}/.dircolors.backup.$(date +%Y%m%d_%H%M%S)"
fi

# Create new .bashrc that sources our managed files
echo "# This file is managed by dotfiles repository" > "${HOME}/.bashrc"
echo "source ${DOTFILES_DIR}/bashrc/main.bashrc" >> "${HOME}/.bashrc"

# Install .dircolors
cp "${DOTFILES_DIR}/.dircolors" "${HOME}/.dircolors"

# Create local config template if it doesn't exist (the example isn't in the repo today)
if [ ! -f "${DOTFILES_DIR}/bashrc/local.sh" ] && [ -f "${DOTFILES_DIR}/bashrc/local.sh.example" ]; then
    cp "${DOTFILES_DIR}/bashrc/local.sh.example" "${DOTFILES_DIR}/bashrc/local.sh"
fi

# Install cron jobs
echo "Installing cron jobs..."
"${DOTFILES_DIR}/scripts/cron/install_crons.sh" install

echo "Installation complete! Please source your new .bashrc:"
echo "source ~/.bashrc"
