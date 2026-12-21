# dotfiles

Personal Linux configuration files and system setup tools.

## Features

### Package Management System
The `pkg` command provides a unified interface for managing packages across different Linux distributions:

```bash
# Check for missing packages
pkg check

# Add a new package
pkg add <package-name>

# Remove a package
pkg remove <package-name>

# Update package list from system
pkg update

# Install all missing packages
pkg install
```

Supported package managers:
- apt (Debian/Ubuntu)
- dnf (Fedora)
- yum (RHEL/CentOS)
- pacman (Arch)

Package list is maintained in `packages/packages.txt`.

### Git Version Control Helper
The `gvc` command simplifies versioned commits:

```bash
# Create versioned commit and tag
gvc "1.0.0" "Your commit message"
```

This will:
1. Add all changes
2. Create a commit with version prefix
3. Create an annotated tag
4. Push changes and tags

### Utility Functions
- `mkcd`: Create directory and change into it
  ```bash
  mkcd new-directory
  ```

## Cron Management System
The `cron` command provides a unified interface for managing cron jobs:

```bash
# Check for missing cron jobs
cron check

# Install all missing cron jobs
cron install
```

Cron jobs are defined in `cron/crontab.txt` using the format:
```bash
<schedule> <command> # <description>
```

Example:
```bash
0 9 * * * /path/to/script.sh # Daily morning backup
```

## Quick Start

1. Clone the repository:
   ```bash
   git clone https://github.com/yourusername/dotfiles.git ~/projects/dotfiles
   ```

2. Run the installation script:
   ```bash
   cd ~/projects/dotfiles
   ./install.sh
   ```

3. Source your new configuration:
   ```bash
   source ~/.bashrc
   ```

### macOS (zsh)

Same two steps; `install.sh` sees Darwin and does the zsh setup instead:
```bash
git clone https://github.com/bmbell23/dotfiles.git ~/.dotfiles
~/.dotfiles/install.sh
```
- The checkout goes in `~/.dotfiles`, not `~/projects`: on the Mac `~/projects` is the synced copy
  of hoid's (below). `install.sh` refuses to run from a checkout in that copy.
- `~/.zshrc` gets one line that sources `zsh/main.zsh`. It's added once (after moving the checkout,
  a rerun repoints it), and the rest of the file is left alone. A backup is made first.
- `zsh/main.zsh` loads the portable `bashrc/conf.d` files in ksh emulation, so the bash
  functions run unchanged and `complete -F` goes through `bashcompinit`. The bash-only
  files are skipped (the list is at the top of the file). zsh history, completion styles,
  BSD `ls` colors and a prompt replace them. `DOTFILES_ZSH_PROMPT=0` before the source line
  keeps your own prompt.
- The base aliases and functions (`gac`, `gaca`, `gl`, `gp`, `gr`, `setproj`, `bhelp`, ...) live in
  `bashrc/conf.d/00-base.sh`, so both shells get them, and zsh also loads
  `bashrc/work/.bash_aliases` (add `.bash_aliases` to `DOTFILES_ZSH_SKIP` to leave it out).
  `PROJECTS_DIR` is `~/projects`. Put new ones in a conf.d file, not inline in `main.bashrc`.
- A launchd agent (`~/Library/LaunchAgents/com.bmbell23.dotfiles.pull.plist`) runs
  `git pull --ff-only` every 30 minutes. It's quiet when the pull fails (local commits,
  offline). The last run's output is in `~/Library/Logs/dotfiles-pull.log`.
- There's no crontab, no `.bashrc` and no `.dircolors` on macOS.

### macOS: `~/projects` is a live mirror of hoid's, plus daily snapshots

`scripts/mac/hoid-projects-backup.sh` keeps a one-way copy of hoid's `~/projects` on the Mac,
pulled over ssh every 5 minutes, and takes a dated snapshot of it each day. It's opt-in:
`install.sh` doesn't set it up.
```bash
~/.dotfiles/scripts/mac/hoid-projects-backup.sh install   # ~/projects link + launchd agent; starts a run now
~/.dotfiles/scripts/mac/hoid-projects-backup.sh status    # link, last pass, snapshots, agent state
```
- **Mirror:** `~/hoid-projects.noindex`, at most one interval behind hoid (`HOID_BACKUP_INTERVAL`
  at install; 300 s). `install` makes `~/projects` a link to it, so the Mac has hoid's exact layout,
  ticket worktrees included. A real `~/projects` is renamed to `~/projects.before-mirror.<time>`,
  never deleted (`HOID_BACKUP_LINK=` at install: no link).
- **One-way, hoid to Mac.** The next pass overwrites any edit made in `~/projects` on the Mac and
  deletes anything created there. Work on hoid, or in a clone outside `~/projects`.
- **Snapshots:** `~/Backups/hoid-projects.noindex/<YYYY-MM-DD>`, taken locally from the mirror by the
  first good pass of each day; `latest` points at the newest. Unchanged files are hard links into
  the previous snapshot (`--link-dest`), so a day costs only what changed. The 14 newest are kept.
  Snapshot files are copies, not links to the mirror's, so a change in the mirror can't reach them.
- `.venv`, `venv`, `node_modules`, `__pycache__`, `.tox` and `.pytest_cache` are skipped. The
  `.noindex` suffix keeps both out of Spotlight.
- launchd runs a pass every interval and at login; one missed while the Mac slept runs on wake.
  On AC power the Mac stays awake for a pass (`caffeinate -s`); on battery it sleeps as usual, and
  below 20% charge passes are skipped.
- It uses the Mac's own rsync (Apple openrsync, protocol 29) and needs `ssh hoid` to work
  without a password. The log is `~/Library/Logs/hoid-projects-backup.log`. A pass that changed
  nothing doesn't log, and a run of failures logs once. A notification appears once a day while
  the mirror is more than a day behind.

**git in the ticket worktrees on the Mac.** The main clones work as they are. A worktree's `.git`
file holds an absolute hoid path (`/home/bbell/projects/...`), so git there fails with
`not a git repository` until `/home/bbell` exists on the Mac. macOS reserves `/home` for its
automounter, so that takes root, once (a macOS upgrade may put `/etc/auto_master` back):
```bash
sudo sed -i.bak 's|^/home|#/home|' /etc/auto_master   # stop automounting /home
sudo automount -vc
sudo ln -s /Users/bbell /System/Volumes/Data/home/bbell
git -C ~/projects/BMB/dotfiles/<worktree> status      # check
```

## Project Structure

```
dotfiles/
├── bashrc/
│   ├── conf.d/            # Configuration modules (bash and zsh)
│   │   ├── 00-base.sh     # PROJECTS_DIR, base aliases and functions (gac, gl, sp, bhelp)
│   │   ├── 10-aliases.sh  # Alias definitions
│   │   ├── 20-functions.sh# Shell functions
│   │   └── 30-package-management.sh
│   ├── main.bashrc        # Main bashrc file (bash, Linux)
│   ├── local.sh          # Machine-specific settings (gitignored)
│   └── local.sh.example  # Template for local settings
├── zsh/
│   └── main.zsh           # zsh entry point (macOS): loads the portable conf.d files
├── packages/
│   ├── packages.txt      # Package list
│   └── install_packages.sh
└── install.sh           # Setup script
```

## Configuration

### Local Settings
Machine-specific configurations go in `bashrc/local.sh`:
1. Copy the example file:
   ```bash
   cp bashrc/local.sh.example bashrc/local.sh
   ```
2. Edit `local.sh` with your specific settings

### Package Management
1. Add packages to `packages/packages.txt`
2. Run `pkg check` to verify installation status
3. Run `pkg install` to install missing packages

## Development

### Adding New Features
1. Create feature branch:
   ```bash
   git checkout -b feature/new-feature
   ```
2. Make changes
3. Version and commit:
   ```bash
   gvc "1.1.0" "Added new feature"
   ```

### Version Control
- Use semantic versioning (X.Y.Z)
- Update CHANGELOG.md with changes
- Use `gvc` for versioned commits

## Maintenance

### Regular Updates
1. Update package list:
   ```bash
   pkg update
   ```
2. Check for missing packages:
   ```bash
   pkg check
   ```
3. Install updates:
   ```bash
   pkg install
   ```

### Troubleshooting
If you encounter issues:
1. Check `local.sh` for conflicts
2. Verify package manager detection
3. Ensure proper permissions
4. Check system compatibility

## Contributing
1. Fork the repository
2. Create feature branch
3. Make changes
4. Submit pull request

## License
[Add your chosen license here]

## Support
For issues and feature requests, please use the GitHub issue tracker.
