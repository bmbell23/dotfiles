# .bashrc

# Color definitions: only with a terminal. Non-interactive shells (ssh host cmd,
# rsync/scp, agent shells) have no $TERM, and a bare tput prints
# "tput: No value for $TERM" on stderr each time; there the colors are empty.
RED="" GREEN="" YELLOW="" NC=""
if [ -t 1 ] && command -v tput >/dev/null 2>&1; then
    RED=$(tput setaf 1 2>/dev/null)
    GREEN=$(tput setaf 2 2>/dev/null)
    YELLOW=$(tput setaf 3 2>/dev/null)
    NC=$(tput sgr0 2>/dev/null)
fi

# Dotfiles checkout: wherever this file was sourced from, so newalias, pkg and
# friends follow the clone when it moves. Can be overridden before sourcing.
if [ -z "$DOTFILES_DIR" ]; then
    DOTFILES_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
    export DOTFILES_DIR
fi

# Prompt configuration
PS1="[\u@\h \W]\\$ "

# Git branch in prompt
parse_git_branch() {
     git branch 2> /dev/null | sed -e '/^[^*]/d' -e 's/* \(.*\)/ (\1)/'
}
export PS1="\u@\h \[\033[32m\]\w\[\033[33m\]\$(parse_git_branch)\[\033[00m\] $ "

# Directory colors
if [ -x /usr/bin/dircolors ]; then
    test -r ~/.dircolors && eval "$(dircolors -b ~/.dircolors)" || eval "$(dircolors -b)"
fi

###############################################################################
# SOURCING (must stay at end so later files can override earlier definitions)
###############################################################################

# Source modular configs from conf.d/ (prompt, aliases, completion, etc.).
# conf.d/00-base.sh holds PROJECTS_DIR and the base aliases and functions (gac, gl,
# gp, sp, bhelp, ...), shared with zsh/main.zsh; keep new ones there, not here.
for f in "$(dirname "${BASH_SOURCE[0]}")"/conf.d/*.sh; do
    [ -r "$f" ] && source "$f"
done

# Source work-specific configs (entry point chains to sibling files)
if [ -r "$(dirname "${BASH_SOURCE[0]}")/work/.bashrc" ]; then
    source "$(dirname "${BASH_SOURCE[0]}")/work/.bashrc"
fi
