# Display tree view of scripts directory
alias ts="tree scripts"

# Check Debian version
alias deb="cat /etc/*release | grep DEBIAN_VERSION_FULL"

# Check reading tracker version
alias rtver="py /home/bbell/sandbox/projects/personal/reading_tracker/reading_list/scripts/updates/update_version.py --check"

# Login to docker
alias dlog="docker login registry.devops.colorado.datadirectnet.com -u bbell"

# Setup Stephen King website parser project
alias ps_skp="cd ~/sandbox/projects/personal/stephen_king_website_parser && ./setup.sh && source activate_venv.sh"

# grip help
alias ghv="grip --help --verbose"

# ssh to various servers via openbao credentials
alias sign="baossh svc-ksm-jenkins@co-sf-ksm-01"
alias co-fs2="baossh root@co-fs2"
alias co-ci="baossh auto@co-ci"

# shred a field
alias srm="shred -u"

# Shortcut for python3
alias py="python3"

# Navigate to projects directory and list files
alias proj="cd ~/projects;clear;ll"

# Run Template test in sfaos monty
alias template="sp sfaos;cd janus/test/monty;time py3 frontend.py -e Template"

# Show disk space usage by directory, sorted by size
alias space="sudo du -h --max-depth=1 | sort -hr"

# Change to monty directory and run Template test
alias cmt="cd ~/projects/SFA/sfaos/sfaos/janus/test/monty/ && env/venv.sh && time py3 frontend.py -e Template"

# Show disk usage of current directory contents, sorted by size
alias disk="sudo du -shc * | sort -h"

# Display OS release information
alias cer="cat /etc/*release"

# Display Janus version
alias cjv="cat /ddn/janus_version.txt"

# Collect Jenkins node Debian versions to CSV file
alias nodes="ssh -vvv bbell@co-ci.colorado.datadirectnet.com \"python work/projects/auto/tools/jenkins/jenkins_node_deb_ver.py >> /home/bbell/sandbox/co-ci_nodes/nodes_'$(date '+%Y-%m-%d').csv'\""

# Return the mac address for eth0
alias mac="ip address | grep -C 2 eth0 | grep link/ether | cut -d' ' -f6"

# Git restore and rebase
alias gitrr='git restore --staged *;git restore *;git rebase --continue'

# change dir to pem kits
alias cdpk='cd ~/sandbox/kits/pem_kits/'

# WIP Monitor
alias wip="~/projects/auto/tools/workflow/wip_monitor.py"

# Set time
alias stime='ctime;sudo timedatectl set-timezone UTC;sudo su -c "echo UTC > /etc/timezone";cat /etc/timezone;ls -alh /etc/localtime'

# Check time
alias ctime="cat /etc/timezone;ls -alh /etc/localtime"

# Run log viewer script
alias lv="perl ~/work/general/tools/scripts/lv.pl"

# Create a PEM Kit
alias cpk="sudo platform/make_flash -D -K PEM local . debug"

# SSH to Docker flatcar host
alias dock="ssh core@10.36.28.254 -i /home/auto/docker/flatcar/id_rsa"

# Navigate to PEM kits directory and show tree
alias kits="cd ~/sandbox/kits/pem_kits/;tree"

# Show current directory and list all files with details
alias ll="pwd;ls -alh"

# Install common tools for PEM development
alias setup-pem="sudo apt install -y vim neovim pdsh tig ranger"

# Run batch tests with logging and full output
alias bt="batch_tests -L -F -r"

# Edit default batch tests file
alias vbt="vim /home/bbell/batch_tests/default_batch"

# Run WIP monitor cron script
alias wip="/home/bbell/projects/auto-SFAP-102655-wip_monitor_updates/tools/workflow/wip_monitor_cron.sh"

# Run batch tests Perl script
alias batch_tests="perl /home/$USER/work/projects/sfaos/janus/test/scripts/lib/util/batch_tests.pl"

# Collect Jenkins node versions to CSV file
alias nodes="python3 ~/projects/auto/tools/jenkins/jenkins_node_deb_ver.py >> /home/cilogs/jenkins_nodes/nodes_$(date '+%Y-%m-%d').csv"

# Edit bashrc with nano
alias nrc='nano ~/.bashrc'

# Reload bashrc configuration
alias src='source ~/.bashrc'

# SSH to database server db00
alias db00='ssh root@10.36.16.25;TEST'

# Clear and then Long List
alias cl='clear;ll'

# Go to projects and Long List
alias cdp='cd ~/work/projects;ll'

# Reset git to origin/master hard
alias grom='git reset --hard origin/master'

# Setup a softlink for lib in sfaos repo
alias lnlib='sp sfaos;cd janus/test/scripts;ln -s /home/$USER/work/projects/auto/lib'

# Run analyzer Perl script
alias ant='perl /home/bbell/work/projects/analyzer/lib/Analyzer/analyzer.pl'

# Navigate to sfaos janus directory
alias gojanus='cd /home/bbell/work/projects/sfaos/janus'

# Run unit tests script
alias mut='./run_unit_tests.sh'

# Navigate to Buildmeister internal directory
alias bm='cd /home/department_folders/FTP/COLORADO/eng/Buildmeister/Internal'

# Git add, commit, and amend with conditional linting and testing
function gaca() {
    local current_dir=$(basename "$PWD")
    local git_root=$(git rev-parse --show-toplevel 2>/dev/null)
    local repo_name=$(basename "$git_root" 2>/dev/null)

    # Slap the user if they're committing directly to base repos
    if [[ "$repo_name" == "auto" || "$repo_name" == "sfaos" ]]; then
        echo "╔════════════════════════════════════════════════════════════════╗"
        echo "║  🚨 WHAT THE FUCK ARE YOU DOING?! 🚨                          ║"
        echo "║                                                                ║"
        echo "║  You're trying to commit directly to the base repo!            ║"
        echo "║  Did you forget how to use worktrees, you absolute muppet?!    ║"
        echo "║                                                                ║"
        echo "║  USE A GODDAMN WORKTREE LIKE A PROFESSIONAL!                   ║"
        echo "║                                                                ║"
        echo "║  Try: wt g a <ticket> <description>                           ║"
        echo "║   or: wt g s <ticket> <description>                           ║"
        echo "║                                                                ║"
        echo "║  Now get your shit together and do it right!                   ║"
        echo "╚════════════════════════════════════════════════════════════════╝"
        return 1
    fi

    # Check if we're in a sfaos worktree (must have sfaos-SFAP- pattern)
    if [[ "$repo_name" == sfaos-SFAP-* ]]; then
        local monty_dir="${git_root}/janus/test/monty"
        if [[ ! -d "$monty_dir" ]]; then
            echo "Error: Could not find monty directory at ${monty_dir}"
            return 1
        fi

        echo "Running lint in monty directory..."
        if ! (cd "$monty_dir" && ./linter.sh); then
            echo "Lint failed! Aborting commit."
            return 1
        fi
        echo "Running unit tests in monty directory..."
        if ! (cd "$monty_dir" && ./run_unit_tests.sh); then
            echo "Unit tests failed! Aborting commit."
            return 1
        fi
    # Check if we're in an auto worktree (must have auto-SFAP- pattern)
    elif [[ "$repo_name" == auto-SFAP-* ]]; then
        echo "Running unit tests in auto directory..."
        if ! (cd "$git_root" && jenkins/tests/run_unit_tests.sh); then
            echo "Unit tests failed! Aborting commit."
            return 1
        fi
    fi

    git add .
    git commit --amend "$@"
}

# Navigate to sfaos project
alias sfaos='sp sfaos'

# Git add and commit with conditional linting and testing
function gac() {
    local current_dir=$(basename "$PWD")
    local git_root=$(git rev-parse --show-toplevel 2>/dev/null)
    local repo_name=$(basename "$git_root" 2>/dev/null)

    # Slap the user if they're committing directly to base repos
    if [[ "$repo_name" == "auto" || "$repo_name" == "sfaos" ]]; then
        echo "╔════════════════════════════════════════════════════════════════╗"
        echo "║  🚨 WHAT THE FUCK ARE YOU DOING?! 🚨                          ║"
        echo "║                                                                ║"
        echo "║  You're trying to commit directly to the base repo!            ║"
        echo "║  Did you forget how to use worktrees, you absolute muppet?!    ║"
        echo "║                                                                ║"
        echo "║  USE A GODDAMN WORKTREE LIKE A PROFESSIONAL!                   ║"
        echo "║                                                                ║"
        echo "║  Try: wt g a <ticket> <description>                           ║"
        echo "║   or: wt g s <ticket> <description>                           ║"
        echo "║                                                                ║"
        echo "║  Now get your shit together and do it right!                   ║"
        echo "╚════════════════════════════════════════════════════════════════╝"
        return 1
    fi

    # Check if we're in a sfaos worktree (must have sfaos-SFAP- pattern)
    if [[ "$repo_name" == sfaos-SFAP-* ]]; then
        local monty_dir="${git_root}/janus/test/monty"
        if [[ ! -d "$monty_dir" ]]; then
            echo "Error: Could not find monty directory at ${monty_dir}"
            return 1
        fi

        echo "Running lint in monty directory..."
        if ! (cd "$monty_dir" && ./linter.sh); then
            echo "Lint failed! Aborting commit."
            return 1
        fi
        echo "Running unit tests in monty directory..."
        if ! (cd "$monty_dir" && ./run_unit_tests.sh); then
            echo "Unit tests failed! Aborting commit."
            return 1
        fi
    # Check if we're in an auto worktree (must have auto-SFAP- pattern)
    elif [[ "$repo_name" == auto-SFAP-* ]]; then
        echo "Running unit tests in auto directory..."
        if ! (cd "$git_root" && jenkins/tests/run_unit_tests.sh); then
            echo "Unit tests failed! Aborting commit."
            return 1
        fi
    fi

    git add .
    git commit "$@"
}

# Send 'git review'
alias gr='git review'

# Send 'git review -R'
alias gR='git review -R'

# Show the size of all files and directories, sorted by size.
alias size='du -sh .[^.]* * 2>/dev/null | sort -hr'

# Show the percentage of disk used in /home/logs, /home/cilogs, and /home/group
alias sod='df -h /home/logs /home/cilogs /home/group'

# Effectively abandon all of your changes, and do a fresh pull.
alias ga='git checkout -- .;gp'

# View the work note.
alias vw='less $NOTE_WORK'

# View the personal note.
alias vp='less $NOTE_PERSONAL'

# Build a PEM kit with your current checkout.  -D is for development, and -K is with no unified firmware.
alias pemkit='sudo platform/make_flash -D -K PEM local . debug'

# Navigate to Django directory and start development server
alias django='godjango;/home/bbell/work/projects/sfaos/janus/test/monty/py3 manage.py runserver 10.36.28.88:8000'

# Navigate to monty test directory
alias gomonty='cd ~/work/projects/monty/janus/test/monty'

# Navigate to Django project directory
alias godjango='sp sfaos;cd ~/work/projects/sfaos/janus/test/monty/django_server/mysite'

# Show git status including untracked files
alias gs='git status --untracked-files=all'

# Run linter with HTML output
alias lint='./linter.sh -H'

# Show git branches
alias gb='git branch'

# Navigate to monty directory and setup virtual environment
alias monty='cd janus/test/monty;rm py3;env/venv.sh'

# Pull latest changes from git
alias gp='git pull'

# View journal boot list with UTC timestamps
alias vcj='journalctl --utc -D var/log/journal --list-boots'

# Clean all, rebuild, and remove janus shared temp files
alias mca='make cleanall;make;sudo rm -rf /tmp/janus_shared*'

# Navigate to sfaos project
alias sfaos='sp sfaos'

# Clear screen, go to home directory, and list files
alias home='clear;cd;ll'

# Abort git rebase, reset to HEAD, and pull
alias GRH='git rebase --abort;git reset --hard HEAD;gp'

# Autotmatically added aliases from newalias() function:
alias toybox='cd /home/toybox/'
alias fixpem='grip node pem health-check --name'
alias glo='git log --oneline'
alias vrc='vi ~/.bashrc'
alias cbr='cargo build --release'
alias update-jenkins='tools/jenkins-plugins lock && git diff gitops/jenkins/values.yaml && tools/jenkins-verify'
alias shrc='for f in bashrc/*.sh; do source bashrc/worktree.sh; done'
# gpr [base]  -- push current branch and open a PR against base (default master).
# Refuses if the branch already has an open PR: pushing in that case appends
# your commits to that PR and `gh pr create` silently no-ops. Use `gprn` to
# move the commits onto a fresh branch instead.
gpr() {
  local base="${1:-master}" br existing
  br="$(git rev-parse --abbrev-ref HEAD)" || return 1
  existing="$(gh pr list --head "$br" --state open --json number --jq '.[0].number')"
  if [ -n "$existing" ]; then
    echo "gpr: branch '$br' already has open PR #$existing." >&2
    echo "     'git push' would add these commits to it. For a separate PR: gprn <new-branch> [base]" >&2
    return 1
  fi
  git push -u origin HEAD && gh pr create --base "$base" --fill
}

# gprn <new-branch> [base]  -- move commits not yet in base onto a fresh branch
# cut from origin/<base>, then push and open a PR for it. Leaves the current
# branch untouched; rewind it yourself if those commits should not stay there.
gprn() {
  local b="${1:?usage: gprn <new-branch> [base]}" base="${2:-master}" src
  src="$(git rev-parse --abbrev-ref HEAD)" || return 1
  git fetch origin || return 1
  git checkout -b "$b" "origin/$base" || return 1
  git cherry-pick "origin/$base..$src" || {
    echo "gprn: cherry-pick failed; resolve then rerun the push manually" >&2; return 1; }
  git push -u origin "$b" && gh pr create --base "$base" --fill
}
alias dockerin='baoin && baoenv docker && printf %s "$DOCKER_TOKEN" | docker login -u "$DOCKER_USERNAME" --password-stdin'
alias jcd='baoenv jenkins && export JENKINS_TOKEN=$JENKINS_API_TOKEN_CI_DEVOPS'
