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
git clone https://github.com/bmbell23/dotfiles.git ~/projects/dotfiles
~/projects/dotfiles/install.sh
```
- `~/.zshrc` gets one line that sources `zsh/main.zsh`. The line is appended once, and
  the rest of the file is left alone. A backup is made first.
- `zsh/main.zsh` loads the portable `bashrc/conf.d` files in ksh emulation, so the bash
  functions run unchanged and `complete -F` goes through `bashcompinit`. The bash-only
  files are skipped (the list is at the top of the file). zsh history, completion styles,
  BSD `ls` colors and a prompt replace them. `DOTFILES_ZSH_PROMPT=0` before the source line
  keeps your own prompt.
- A launchd agent (`~/Library/LaunchAgents/com.bmbell23.dotfiles.pull.plist`) runs
  `git pull --ff-only` every 30 minutes. It's quiet when the pull fails (local commits,
  offline). The last run's output is in `~/Library/Logs/dotfiles-pull.log`.
- There's no crontab, no `.bashrc` and no `.dircolors` on macOS.

### macOS: nightly snapshots of hoid's `~/projects`

`scripts/mac/hoid-projects-backup.sh` pulls hoid's `~/projects` to the Mac over ssh, nightly. It's
opt-in: `install.sh` doesn't set it up.
```bash
~/projects/dotfiles/scripts/mac/hoid-projects-backup.sh install   # launchd agent; starts a run now
~/projects/dotfiles/scripts/mac/hoid-projects-backup.sh status    # snapshots, last run, agent state
```
- Snapshots go in `~/Backups/hoid-projects.noindex/<YYYY-MM-DD>`, and `latest` points at the newest.
  Unchanged files are hard links into the previous snapshot (`--link-dest`), so a night costs only
  what changed. The 14 newest are kept. The `.noindex` suffix keeps them out of Spotlight.
- `.venv`, `venv`, `node_modules`, `__pycache__`, `.tox` and `.pytest_cache` are skipped.
- The launchd agent runs at 02:30 and at login. If the Mac slept through 02:30, the run happens
  on wake. If today's snapshot already exists, a run does nothing. An interrupted run is
  resumed by the next one.
- It uses the Mac's own rsync (Apple openrsync, protocol 29) and needs `ssh hoid` to work
  without a password. The log is `~/Library/Logs/hoid-projects-backup.log`. A notification
  appears if a run fails once the newest snapshot is 3 days old, or if a snapshot is missing files.

## Project Structure

```
dotfiles/
├── bashrc/
│   ├── conf.d/            # Configuration modules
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
