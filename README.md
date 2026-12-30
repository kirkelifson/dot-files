## dot-files

Personal dotfiles for Fish shell + Ghostty terminal, managed via symlinks. Supports macOS, Debian/Ubuntu, Arch/Omarchy, and a smaller FreeBSD setup.
The kit is host-neutral: docs refer to roles (gateway host, NAS) and SSH
aliases — machine names, LAN IPs, and usernames are not hardcoded.

### Quick Start

```bash
git clone https://github.com/kirkelifson/dot-files.git
cd dot-files
./install
```

The install script is idempotent — safe to run multiple times. It will:

- Install system packages using Homebrew, apt, pacman, or FreeBSD pkg
- Symlink dotfiles and configs to your home directory
- Install GohuFont Nerd Font (required for Ghostty config)
- Install and set Fish as default shell
- Install language runtimes via mise (Ruby, Node, Python, Go, Elixir, Rust; automatic runtime installation is skipped on FreeBSD)
- Install vim packages

Use `./install --link-only` for an offline relink without package, plugin, font, or shell setup. `CI` and `DOTFILES_CI` select the CI path, which skips bulk system packages, `mise install`, and `chsh` while still exercising the rest of the installer.

### What's Included

| File/Dir | Purpose |
|---|---|
| `.config/fish/` | Fish shell config, prompt, abbreviations, aliases; failed-command handler lives in the interactive block of `config.fish` |
| `.config/fish/functions/fish_prompt.fish` | Prompt: hostname, last 2 dirs, git branch + status |
| `.config/fish/functions/ssh-load.fish` | `ssh-load`: add default SSH keys to the agent, keychain-backed on macOS |
| `.config/ghostty/` | Ghostty terminal config (theme, font, OSC 52, keybindings) |
| `.tmux.conf` | tmux config (C-a prefix, vi copy mode, sessionizer) |
| `.vimrc` | Vim config (Sierra theme) |
| `.gitconfig` | Git aliases and settings |
| `bin/` | Utility scripts (tmux-sessionizer, password, etc.) |
| `bin/arch/` | Arch desktop and maintenance helpers; on PATH in Linux fish |
| `Brewfile` | Homebrew packages (macOS) |
| `YUBIKEY.md` | YubiKey (C Bio) notes: fingerprint sudo (Arch + macOS), 1Password security-key 2FA, recovery/troubleshooting |
| `packages/` | Package lists: apt, pacman (+gaming), AUR, FreeBSD |
| `arch/` | Unattended Arch install kit — see `arch/README.md`; tools/scripts catalogue at `arch/USAGE.md`, keybindings at `arch/KEYBOARD.md` |
| `.config/mise/config.toml` | mise language versions |
| `.config/opencode/opencode.json` | opencode coding agent: LM Studio provider + models |
| `.config/mako/` | Notification daemon config (persistent top-right toasts; linked on Linux only, not Omarchy) |
| `.config/gtk-3.0/`, `.config/gtk-4.0/` | Dark-theme defaults for GTK apps (linked on Linux only, not Omarchy) |
| `bun-globals.txt` | JS packages installed globally on every platform with bun (pi coding agent, Cloudflare CLI) |
| `.config/nvim/` | Neovim config (vim.pack plugins; the daily driver) |
| `.config/waybar/` | Waybar status bar config + wifi module helper |
| `.config/fastfetch/` | fastfetch sysinfo config |
| `.config/cava/` | cava audio visualizer (gradient + spectrogram shaders) |
| `.config/mpv/mpv.conf` | mpv subtitle/OSD font size (~10% of player height, scales with the window) |

### FreeBSD

On a fresh FreeBSD machine, first run `pkg install bash sudo git curl` as root.
Give your normal account sudo access, clone this repo as that account, then run
`bash ./install`. Avoid running the whole installer as root unless you want root's
home configured. `/usr/local/bin` and `/usr/local/sbin` are added to PATH.

The smaller `packages/freebsd.txt` set keeps Fish, Vim, Git, tmux, sessionizer,
search tools, clipboard helpers, fonts, and mise. The installer queries the active
pkg repository, reports unavailable packages by name, and skips them. Missing
core commands (fish, git, vim, tmux, fzf, fd, mise, curl) stop installation. Package availability
varies by FreeBSD release, architecture, and quarterly/latest repository.

| Area | FreeBSD support in this repo |
|---|---|
| mise | Installed via the [FreeBSD port](https://cgit.freebsd.org/ports/tree/sysutils/mise/); activated in Fish. Automatic installation of the shared Ruby/Node/Python/Go/Elixir/Rust/usage pins is skipped. Install and validate each project's tools with `mise use tool@version`; backend/binary support varies. |
| Development extras | GHC, cabal, Haskell LSP, Lua, golangci-lint, pnpm, CMake, Ninja, and GDB are omitted from this smaller package set. This does not mean they are unavailable in FreeBSD Ports; add them per project. (gh, git-delta, git-absorb, gopls, delve, uv, ast-grep, awscli, hyperfine, age, yt-dlp, weechat, and cmatrix ARE included — names verified against the ports tree; anything missing at install time is reported and skipped. ollama was removed 2026-12-30; llama.cpp is the local runtime elsewhere.) |
| Databases and media | PostgreSQL, Valkey/Redis, libvips, ImageMagick, Graphviz, FFmpeg, and additional runtime build libraries are omitted; install per project. |
| Containers and desktop | Podman and the Omarchy/Hyprland desktop setup are outside this FreeBSD bootstrap. Homebrew casks and VS Code extensions are macOS-only installer features. Ghostty is not installed; its shared config is linked for an independently installed terminal. |
| Clipboard | `wl-clipboard` for a local Wayland session, `xclip` for X11. Over SSH these need access to a display; the package set does not configure clipboard forwarding. |
| Agent layout | `tmux-agents` requires separately installed AI CLIs and GNU `watch`; FreeBSD base `watch` is a different utility. `tai` needs the same agent CLIs plus Linux tooling (`journalctl`/`ss`) for its monitor pane. Use `tmux-sessionizer` for the supported core session workflow. |
| Platform utilities | `apt-gpg` and `update-server` remain Debian/Ubuntu-only; `osx-restart-*` remain macOS-only. |

### Machine-Specific Config

**Fish:** Create `~/.config/fish/local.fish` for settings that shouldn't be committed (API keys, work-specific aliases, etc.). It's gitignored and sourced automatically by `config.fish` if it exists.

**Secret environment variables:** Create `~/.fish_secrets` with `set -gx` entries for API keys, tokens, etc. Sourced on every shell start (including non-interactive).

### tmux Sessionizer

Fuzzy-find project directories and create/switch tmux sessions:

```bash
tmux-sessionizer          # or prefix+f inside tmux
```

Edit `search_dirs` in `bin/tmux-sessionizer` to configure which directories to search. The defaults (`~/code`, `~/projects`, `~/work`, `~/src`, `~/dot-files`) are skipped silently if they don't exist — add your actual project dirs.

### tai — agentic project sessions

Project-centric tmux sessions named after the leading agent harness (`hermes-myproj`, `pi-myproj`, ...): a 2x2 grid of equal panes above a full-width free shell along the bottom — the two agent panes stacked in the left column, lazygit top-right (btop / network log / lazydocker / the `tai-ops` health watcher on its in-pane menu via `bin/tai-monitor`) and the `bin/tai-ops` watcher bottom-right (failed services, journal errors, running containers — refreshed passively, no CPU/mem duplication of waybar). Agent/monitor/ops panes have `remain-on-exit failed`: a crashed pane keeps its scrollback and raises `! N dead pane` in the status bar, while a clean quit (Ctrl+C/Ctrl+D) closes the pane. Agent panes run through `bin/tai-hermes`: it starts hermes fresh — a conversation stays open by keeping its tmux pane open (nothing auto-respawns; any pane can be brought back by hand via `ctrl+a e`); `tai-hermes --resume` opts back into the pane dropping into the project's latest conversation (off by default: the grid's two agent panes raced for the same session and the loser died on a SESSION_NOT_OWNED refusal).

```bash
tai --new myproj          # mkdir + git init + hermes project + session
tai myproj                # attach (any harness), or create if not running
tai --force myproj        # duplicate session even if one exists
tai -H pi myproj          # pick the leading harness (default hermes)
```

Edit the projects root and default harness via env vars `TAI_PROJECTS_DIR` / `TAI_HARNESS` (in-script defaults live at the top of `bin/tai`). An uninstalled harness degrades to a plain shell in its panes. Splitting with `ctrl+a |` / `ctrl+a _` duplicates the focused pane (the agent harness or `tai-monitor` relaunches; shell panes open a plain shell) and preserves the cwd (`bin/tai-dup-split`).

**Notifications carry the source workspace.** A `bin/arch/notify-send` wrapper shadows `/usr/bin` (Linux fish puts `~/bin/arch` ahead of `/usr/bin`): it resolves the calling process to a sway window (direct pids in the tree, or for tmux panes via `$TMUX` → session → client pty → window) and prefixes the notification body with `[wN]`. Windowless daemons send untagged notifications — resolution is best-effort and never blocks or drops an alert.

---

### Known Traps & Gotchas

**`cp` and `mv` are aliased** to verbose/recursive variants (`cp -Rv`, `mv -v`). If you expect silent copies or moves, you'll get output. These aliases only apply to interactive shells.

**`pull.ff = only` in `.gitconfig`** means `git pull` will refuse to create a merge commit if the branch has diverged. You'll get an error and need to rebase manually.

**Failed commands come back on your command line.** The postexec hook in
`config.fish` (`__log_failed_commands`) removes failed commands from history
— logged separately to `~/.local/share/fish/failed_history` — and restores
them to the command line so you can fix and re-run. Ctrl+C-terminated
commands (exit 130) are left alone. It can feel surprising the first time a
failed command "comes back."

**`node` is pinned in `.config/mise/config.toml`** (currently `node = "26"`), like the other tools — no dynamic `lts`/`latest` resolution, so reinstalls reproduce the same version.

**mise can detect idiomatic version files** (`.nvmrc`, `.ruby-version`, `Gemfile`, `go.mod`, etc.) inside a project directory and prefers them over `~/.config/mise/config.toml`. Enable the relevant tools with `mise settings set idiomatic_version_file_enable_tools ruby,node,python,go`, or use an explicit project `mise.toml`.

**mise manages runtime selection.** Repo defaults are linked at
`~/.config/mise/conf.d/dot-files.toml`, preserving an existing `config.toml` such
as Omarchy's. `mise use` writes project settings; `mise use -g` may edit the
linked repo fragment when it declares that tool. These repo changes are allowed;
review them before committing. No rbenv, RVM, or asdf initialization is used. The legacy virtualenvwrapper
loader has been removed; use project virtual environments with mise/uv instead.

**Backups are retained.** Replaced configs use the usual backup name, then `.1`,
`.2`, and so on when that name already exists. Omarchy tmux backups follow the
same rule (`tmux.conf.omarchy-default`, `.omarchy-default.1`, ...).

**GohuFont Nerd Font is required** for the Ghostty config. The install script downloads it automatically, but if you configure Ghostty before running `./install`, it will fall back through the font stack (`SF Mono` → `DejaVu Sans Mono` → `monospace`). Nerd Font glyphs (used by some prompts/tools) won't render without it.

**Ghostty config location differs by platform:**
- macOS: `~/Library/Application Support/com.mitchellh.ghostty/config` (symlinked by install)
- Linux: `~/.config/ghostty/config` (symlinked by install, except on Omarchy, where Omarchy's own themed config is left in place)

The repo stores the config at `.config/ghostty/config` — don't edit the symlink target directly on macOS.

**`ulimit -n 4096`** is raised in interactive shells to avoid "too many open files" errors in Rails/dev. It does not affect non-interactive shells or scripts.

**mise is skipped when devenv is active.** If `$DEVENV_PROFILE` or `$DEVENV_ROOT` is set, the mise shims dir is not added to PATH (shims-first policy — config.fish never uses `mise activate`). This prevents conflicts when using Nix/devenv for per-project tooling.
