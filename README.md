# dot-files

Symlink-managed Fish, Ghostty, Vim/Neovim, tmux and Git settings for Apple
Silicon macOS, Debian/Ubuntu, Arch/Omarchy and a smaller FreeBSD setup.

## Quick start

Use your normal account with Bash, Git, network access and permission to
install packages. On FreeBSD see [bootstrap prerequisites](#freebsd) first.
For a new Arch system, use the [Arch install guide](arch/README.md) instead.

```bash
git clone https://github.com/kirkelifson/dot-files.git ~/dot-files
cd ~/dot-files
./install
```

Review [install](install) and the package lists first. A full run uses the
platform package manager, links configs and `~/bin`, installs Vim and tmux
plugins, tries to set Fish as the login shell and installs mise tools (except
on FreeBSD). It also tries to install missing [global JS CLIs](bun-globals.txt)
when Bun is available. On macOS it sets the GUI environment at login and can
load default keys into a reachable SSH agent. Restart the terminal afterwards.

- `./install --link-only` relinks offline without package, plugin, font or
  shell setup. It **does** change your home directory. Keep the clone in place:
  edits through links change the checkout. The installer numbers colliding
  backup names (`.1`, `.2`, …); back up important local state first.
- `CI` stops after linking. `DOTFILES_CI` skips bulk packages, `mise install`
  and `chsh` but still sets up plugins and fonts; it is **not** offline mode.
- Pi uses individual links for `models.json` and `settings.json`. An
  existing symlink at `~/.pi` or `~/.pi/agent` is left alone, not migrated.
  Check those paths before using Pi on an older install.
- Omarchy keeps its own Ghostty and Neovim configs. Its tmux config becomes
  a regular file sourcing the linked `~/.tmux.conf`.

## What's included

| File or guide | Purpose |
|---|---|
| [Fish](.config/fish/config.fish) and [functions](.config/fish/functions/) | Prompt, aliases, abbreviations, SSH key loading and integrations |
| [Ghostty](.config/ghostty/config) | Fonts, colors, keybindings and OSC 52 clipboard access |
| [tmux shortcuts](TMUX.md) | `Ctrl+a` prefix, vi copy mode, sessions and agent layouts |
| [Vim](.vimrc), [Neovim](.config/nvim/init.lua), [Git](.gitconfig) | Editor settings, plugins, aliases and Git defaults |
| [mise](.config/mise/config.toml) | Shared runtime and tool versions |
| [OpenCode](.config/opencode/opencode.json), [Pi models](.pi/agent/models.json) and [settings](.pi/agent/settings.json) | Agent configuration; supply credentials separately |
| [Utilities](bin/), [Arch helpers](bin/arch/) | Session pickers, maintenance and desktop tools |
| [Brewfile](Brewfile), [packages](packages/) | Platform package lists, separate Arch gaming and AUR lists; macOS vendored rarlab rar/unrar (installer) |
| [YubiKey](YUBIKEY.md) | Optional Bio enrollment, sudo and recovery |
| [Arch kit](arch/README.md) · [Tools](arch/USAGE.md) · [Keys](arch/KEYBOARD.md) | Installation, Sway, Waybar, streaming and optional services |
| [Waybar](.config/waybar/), [fastfetch](.config/fastfetch/), [cava](.config/cava/), [mpv](.config/mpv/) | Status bar, system info, visualizer and player settings |
| [mako](.config/mako/), [GTK 3](.config/gtk-3.0/), [GTK 4](.config/gtk-4.0/) | Notifications and dark defaults; linked on Linux outside Omarchy |

## FreeBSD

As root, run `pkg install bash sudo git curl` and grant your regular account
sudo access. Clone as that account and use `bash ./install`. The installer
adds `/usr/local/bin` and `/usr/local/sbin` to its PATH. It checks the active
pkg repository for the [reduced list](packages/freebsd.txt); unavailable
packages are reported and skipped, but missing core commands (`fish`, `git`,
`vim`, `tmux`, `fzf`, `fd`, `mise`, `curl`) stop the install.

Install runtimes and build dependencies per project (`mise use tool@version`);
backend support varies. Ghostty config is linked but the terminal isn't
installed. Clipboard tools need a local display. Use `tmux-sessionizer` for
the core workflow: `tmux-agents` expects agent CLIs and GNU `watch`, not
FreeBSD's `watch`; some `tai` monitors use Linux tools.

## Local settings and common surprises

- **Fish:** `~/.config/fish/local.fish` is gitignored and sourced only in
  interactive shells. Put secret exports (`set -gx`) in a private
  `~/.fish_secrets` outside the checkout; Fish sources it even non-interactively.
  Avoid secrets in command arguments: the interactive postexec hook records
  failed commands in `~/.local/share/fish/failed_history`, removes the latest
  failed history entry and usually restores it at the prompt. Exit 130 is
  ignored. Interactive `cp` and `mv` expand to `cp -Rv` and `mv -v`.
- **Git:** `pull.ff = only` rejects divergent pulls. Choose how to reconcile
  the branches explicitly.
- **mise:** `~/.config/mise/conf.d/dot-files.toml` links to the shared file
  without replacing `config.toml`. `node = "26"` selects a **major series**,
  not a reproducible patch release. Other tools also use ranges or `latest`.
  Use a project `mise.toml` for overrides; `mise use -g` may edit the linked
  file. Fish adds shims, not `mise activate`, and skips that step when
  `DEVENV_PROFILE` or `DEVENV_ROOT` is set.
- **Ghostty:** the first family is **Hack Nerd Font Mono**. The installer
  tries to download **GohuFont 14 Nerd Font Mono**, not Hack. Additional
  families cover missing glyphs; don't rely on them to replace an absent
  primary face. Install Hack separately or adjust `font-family`. The config
  lives at `~/Library/Application Support/com.mitchellh.ghostty/config` on
  macOS and `~/.config/ghostty/config` elsewhere.

## Project sessions

`tmux-sessionizer` (`Ctrl+a f`) searches existing roots in
[`search_dirs`](bin/tmux-sessionizer). `Ctrl+a A` runs `tmux-agents`, **not**
[`tai`](bin/tai). The latter creates a single `agents` window: two harness
panes, `tai-monitor`, `tai-ops` and a full-width shell. Set `TAI_PROJECTS_DIR`
(default `~/projects`) or `TAI_HARNESS` (default `hermes`) to change defaults.

```bash
tai --new myproj         # create directory and Git repo; try Hermes project registration
tai myproj               # attach to a matching session, or create one
tai -H pi --force myproj # separate session using Pi
tai .                    # use the current directory
tai fork                 # fork the live agent conversation (hermes /branch, pi --fork)
tai fork -m model name   # ... switching the fork to another model
```

A missing harness falls back to a shell. `tai-hermes` starts fresh unless
invoked with `--resume`. A nonzero exit leaves agent/monitor/ops panes for
inspection; `Ctrl+a e` replaces the selected pane's process.

`tai fork [-m model] [name]` branches the live conversation: the agent pane
keeps running as the fork with full context (`-m` switches its model), and
hermes parks the original conversation in a new `fork-<name>` window (pi
leaves it untouched). Hermes recompresses against the new model's context
window on the fork's next turn, so a smaller-window model needs no manual
compress. Supported harnesses: hermes and pi (opencode has no fork
primitive). Fork tuning: `TAI_FORK_IDLE_WAIT`, `TAI_FORK_PROMPT`,
`TAI_FORK_DRY_RUN`.

After a reboot, tmux-continuum's auto-restore brings snapshot sessions back
with bare-shell panes (resurrect relaunches no agent processes). `tai`
detects those on attach and offers to respawn the harness/monitor/ops panes;
answering no leaves them for manual inspection. Set `TAI_ASSUME_YES=1` to
skip the prompt.
