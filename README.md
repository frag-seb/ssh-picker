<p align="center">
  <img src="https://img.shields.io/badge/shell-bash%20%2F%20zsh-blue?style=flat-square" alt="Shell">
  <img src="https://img.shields.io/badge/requires-fzf-orange?style=flat-square" alt="fzf">
  <img src="https://img.shields.io/badge/oh--my--zsh-plugin-brightgreen?style=flat-square" alt="oh-my-zsh">
  <img src="https://img.shields.io/badge/license-MIT-lightgrey?style=flat-square" alt="License">
</p>

<h1 align="center">
  ⚡ ssh-picker
</h1>

<p align="center">
  <strong>An interactive SSH host launcher for your terminal.</strong><br>
  Browse, search, and connect to your SSH hosts with a single keystroke.<br>
  Favorites, config audit, new-host wizard — all from one tool.
</p>

---

## Why ssh-picker?

| Problem | Solution |
|---|---|
| You have 30+ hosts in `~/.ssh/config` and can't remember aliases | **Fuzzy search** — just type to filter |
| Switching between hosts takes too many keystrokes | **One shortcut** (`Ctrl+S`) opens the picker |
| You keep connecting to the wrong host | **Live preview** shows the config block before you connect |
| New team members misconfigure SSH | **Config audit** checks permissions, keys, and best practices |
| Adding hosts means editing config manually | **New-host wizard** guides you step by step |

## Features

- **Fuzzy picker** — browse all SSH hosts with [fzf](https://github.com/junegunn/fzf), type to filter
- **Config preview** — see the full SSH config block before connecting
- **Favorites** — pin your most-used hosts to the top (golden ★)
- **New host wizard** — add hosts interactively with input validation
- **Config audit** — checks global settings, per-host issues, key permissions
- **Best-practice template** — one-click setup for KeepAlive, ControlMaster, Compression
- **Key generation** — offers to generate ed25519 keys for new hosts
- **GitHub Dark theme** — looks great in iTerm2 and any 256-color terminal

## Requirements

- [fzf](https://github.com/junegunn/fzf) (0.38+ recommended for full functionality)
- bash 4+
- An existing `~/.ssh/config` (the wizard can create entries for you)

## Installation

### oh-my-zsh (recommended)

Clone into your custom plugins directory:

```bash
git clone https://github.com/frag-seb/ssh-picker.git \
  ${ZSH_CUSTOM:-~/.oh-my-zsh/custom}/plugins/ssh-picker
```

Then add `ssh-picker` to your plugins in `~/.zshrc`:

```zsh
plugins=(
  git
  ssh-picker    # <-- add this
  ...
)
```

Restart your shell or run `source ~/.zshrc`.

### Manual

```bash
# Download
git clone https://github.com/frag-seb/ssh-picker.git ~/.ssh-picker

# Add to your .bashrc or .zshrc
alias sshp='bash ~/.ssh-picker/ssh-picker.sh'
```

## Usage

### Quick start

```bash
sshp          # Open the interactive picker
```

Or press **`Ctrl+S`** anywhere in your terminal.

### Commands

| Command | Description |
|---|---|
| `sshp` | Open interactive picker |
| `sshnew` | Add a new host (guided wizard) |
| `sshaudit` | Audit your SSH config |
| `sshadd <host>` | Add host to favorites |
| `sshrm <host>` | Remove host from favorites |
| `sshfavs` | List all favorites |
| `sshdelete <host>` | Delete host from SSH config |

### Inside the picker

| Key | Action |
|---|---|
| Type anything | Fuzzy filter hosts |
| `Enter` | Connect to selected host |
| `Ctrl+F` | Add to favorites ★ |
| `Ctrl+D` | Remove from favorites |
| `Ctrl+N` | New host wizard |
| `Ctrl+X` | Delete host from config |
| `Ctrl+A` | Run config audit |
| `Ctrl+C` | Quit |


## Configuration

### Custom keybinding

By default, `Ctrl+S` opens the picker. To change or disable it, add this to your `~/.zshrc` **before** the line that sources oh-my-zsh:

```zsh
# Use Ctrl+O instead
zstyle ':omz:plugins:ssh-picker' keybinding '^o'

# Disable the keybinding entirely (use `sshp` alias instead)
zstyle ':omz:plugins:ssh-picker' keybinding 'none'
```

### Custom SSH config path

```bash
export SSH_CONFIG_FILE="$HOME/.ssh/config_work"
```

### Custom favorites location

Favorites are stored in `$XDG_DATA_HOME/ssh-picker/favorites` (defaults to `~/.local/share/ssh-picker/favorites`).

## What the audit checks

| Check | Severity |
|---|---|
| `ServerAliveInterval` missing | ⚠ Warning |
| `ControlMaster` not configured | ⚠ Hint |
| `Compression` not enabled | ℹ Info |
| Missing `IdentityFile` per host | ⚠ Warning |
| Key file doesn't exist | ✗ Error |
| Wrong key permissions (not 600) | ✗ Error |
| Wrong `~/.ssh` permissions (not 700) | ✗ Error |
| Wrong config file permissions | ✗ Error |

## Uninstall

### Quick (interactive)

```bash
sshp --uninstall
```

This will show you exactly what will be removed and ask for confirmation. It cleans up:

| What | Location |
|---|---|
| Favorites data | `~/.local/share/ssh-picker/` |
| Best-practice block | Removed from `~/.ssh/config` |
| Config backups | `~/.ssh/config.bak.*` |

Your SSH config hosts and `~/.ssh/ctrl/` sockets are **never** touched.

After running uninstall, finish by:

1. Remove `ssh-picker` from `plugins=(...)` in `~/.zshrc`
2. `rm -rf ${ZSH_CUSTOM:-~/.oh-my-zsh/custom}/plugins/ssh-picker`
3. Restart your shell

### Manual

```bash
# Remove favorites data
rm -rf "${XDG_DATA_HOME:-$HOME/.local/share}/ssh-picker"

# Remove config backups (optional)
rm -f ~/.ssh/config.bak.*

# Remove plugin
rm -rf ${ZSH_CUSTOM:-~/.oh-my-zsh/custom}/plugins/ssh-picker

# Edit ~/.zshrc and remove 'ssh-picker' from plugins=(...)
```

## Contributing

1. Fork the repository
2. Create your feature branch (`git checkout -b feature/my-feature`)
3. Commit your changes (`git commit -m 'Add my feature'`)
4. Push to the branch (`git push origin feature/my-feature`)
5. Open a Pull Request

## License

[MIT](LICENSE) — use it, fork it, improve it.
