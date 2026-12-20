# dotfiles for zsh (DO-1800): the entry point on macOS, where the shell is zsh and the
# userland is BSD. ~/.zshrc sources this file (install.sh adds the line); bash keeps
# using bashrc/main.bashrc, which this file does not load.
#
# It loads bashrc/conf.d/*.sh, then bashrc/work/.bash_aliases (gac, gr, ...; DO-1802),
# each file sourced in ksh emulation. That gives 0-based
# arrays and bash-style word splitting, and the emulation sticks to the functions the file
# defines, so they behave the same when called from zsh later. `complete -F/-W` goes
# through bashcompinit; shopt and bind are no-ops while loading. The bash-only files
# (list below) are skipped, and zsh settings replace them: completion styles, history,
# ls colors, prompt. A new conf.d file loads here too unless it's added to that list.
#
# Settings, put before the source line in ~/.zshrc:
#   DOTFILES_ZSH_SKIP="..."   file names not to load (replaces the default list); add
#                             .bash_aliases to leave out the work aliases
#   DOTFILES_ZSH_PROMPT=0     keep your own prompt (oh-my-zsh, p10k, ...)

# The checkout: this file's directory, one up. Can be overridden before sourcing.
: ${DOTFILES_DIR:=${${(%):-%x}:A:h:h}}
export DOTFILES_DIR

# conf.d files that are bash-only or Linux-only, and what replaces them here:
#   10-completion.sh          readline bind, /etc/bash_completion  -> completion styles below
#   30-package-management.sh  apt/dnf/pacman and the Linux crontab -> nothing (no Homebrew)
#   35-phone.sh               mapfile, ${!assoc[@]}, BASH_REMATCH  -> not ported
#   40-prompt.sh              bash PS1 escapes, GNU ls, dircolors  -> colors and prompt below
: ${DOTFILES_ZSH_SKIP:="10-completion.sh 30-package-management.sh 35-phone.sh 40-prompt.sh"}

# Completion: zsh's own, plus bash's `complete`/`compgen` for the conf.d functions.
autoload -Uz compinit bashcompinit
(( $+functions[compdef] )) || compinit -i
(( $+functions[complete] )) || bashcompinit

# bash builtins conf.d calls at load time (00-exports: shopt -s histappend).
typeset -ga _dotfiles_shims
(( $+functions[shopt] || $+commands[shopt] )) || { shopt() { :; }; _dotfiles_shims+=(shopt); }
(( $+functions[bind] || $+commands[bind] )) || { bind() { :; }; _dotfiles_shims+=(bind); }

# 00-exports.sh points HISTFILE at ~/.bash_history; keep zsh's own.
_dotfiles_histfile=${HISTFILE:-${ZDOTDIR:-$HOME}/.zsh_history}

for _dotfiles_f in "$DOTFILES_DIR"/bashrc/conf.d/*.sh(N) "$DOTFILES_DIR"/bashrc/work/.bash_aliases(N); do
    (( ${${=DOTFILES_ZSH_SKIP}[(Ie)${_dotfiles_f:t}]} )) && continue
    [[ -r $_dotfiles_f ]] && emulate ksh -c 'source "$_dotfiles_f"'
done

(( $#_dotfiles_shims )) && unfunction $_dotfiles_shims

# History: 00-exports.sh is written for bash (HISTIGNORE, PROMPT_COMMAND history -a/-c/-r).
# Same behavior with zsh options: share across terminals, timestamps, ignore dups/space.
HISTFILE=$_dotfiles_histfile
typeset +x HISTFILE              # 00-exports exported it; a child bash must not write here
SAVEHIST=${HISTSIZE:-50000}
HISTORY_IGNORE='(ls|ll|cd|pwd|bg|fg|history|clear|exit)'
setopt APPEND_HISTORY SHARE_HISTORY EXTENDED_HISTORY HIST_IGNORE_DUPS HIST_IGNORE_SPACE
unset PROMPT_COMMAND

# Completion styles (10-completion.sh's bind settings). Trailing / on directories is
# zsh's default.
zstyle ':completion:*' matcher-list 'm:{a-zA-Z}={A-Za-z}'   # completion-ignore-case
setopt NO_LIST_AMBIGUOUS                                    # show-all-if-ambiguous
compdef _cd cd       # 20-functions.sh gives cd a bash completion; zsh's own is better
compdef _files lc

# ls and grep colors: BSD ls on macOS takes CLICOLOR (and has no dircolors).
if [[ $OSTYPE == darwin* ]]; then
    export CLICOLOR=1
else
    alias ls='ls --color=auto'
    if (( $+commands[dircolors] )); then
        [[ -r ~/.dircolors ]] && eval "$(dircolors -b ~/.dircolors)" || eval "$(dircolors -b)"
    fi
fi
alias grep='grep --color=auto'

alias src='source ~/.zshrc'

# Prompt: 40-prompt.sh's layout and colors, plus the git branch.
#   [12:34:56] host
#   ~/projects/dotfiles (main)
if [[ ${DOTFILES_ZSH_PROMPT:-1} != 0 ]]; then
    autoload -Uz vcs_info add-zsh-hook
    zstyle ':vcs_info:*' enable git
    zstyle ':vcs_info:git:*' formats ' (%b)'
    zstyle ':vcs_info:git:*' actionformats ' (%b|%a)'
    add-zsh-hook precmd vcs_info
    setopt PROMPT_SUBST
    PROMPT=$'%F{33}[%*]%f %F{135}%m%f\n%F{205}%~%f%F{3}${vcs_info_msg_0_}%f\n'
fi

unset _dotfiles_f _dotfiles_histfile _dotfiles_shims
