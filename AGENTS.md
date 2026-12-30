# AGENTS.md

Guidance for coding agents working in this repo.

## What this is

Personal dotfiles — fish, vim/nvim, tmux, git, plus per-OS package lists and
an unattended Arch install kit (`arch/`). `./install` links everything into
the home directory; it is idempotent and safe to re-run at any time.

## Repo layout

- `install` — organized as linear stage functions (`install_system_packages`,
  `link_dotfiles`, `setup_fish_shell`, …) called in order at the bottom of the
  file; skim that final block to see the whole flow. Heavy steps (bulk
  packages, runtime compilation, `chsh`) are skipped when `$CI` or
  `$DOTFILES_CI` is set. Use `./install --link-only` for a fast offline relink.
- `.config/` — fish, nvim, ghostty, waybar, fastfetch, cava, mpv, opencode, mise,
  mako, gtk-3.0, gtk-4.0. `install`
  links fish/waybar/fastfetch/cava/mpv, nvim, ghostty, the mise fragment, and the
  agent-config file links (opencode/pi) (Omarchy
  exceptions below); ghostty on macOS links into
  `~/Library/Application Support/com.mitchellh.ghostty/`. mako (Wayland
  notification daemon) links on Linux only, not on Omarchy.
- `mise` — linked as `~/.config/mise/conf.d/dot-files.toml` on EVERY platform
  (never replaces the directory, preserving Omarchy and local fragments);
  `mise use -g` may update the linked fragment — that's intentional, review
  before committing.
- `packages/` — `apt.txt`, `pacman.txt`, `pacman-gaming.txt`, `aur.txt`,
  `freebsd.txt`; `Brewfile` at the repo root for macOS. Keep apt references on
  resolute (Ubuntu 26.04), never noble. NB: `build-iso.sh` bakes
  `packages/*.txt` into the ISO's install-time list, so a package-list change
  alters what a NEW ISO installs (post-install re-syncs from GitHub on the
  target, so existing flows don't need an ISO rebuild).
- `bin/` — utility scripts, linked to `~/bin`. Per-project search dirs for
  `tmux-sessionizer` are edited in that script.
- Platform policy: the macOS install path targets Apple Silicon
  (`/opt/homebrew` is hardcoded in `install` + `macos/gui-env.sh`). The only
  non-AS machine (the Omarchy T2) runs Arch, where no brew code executes.
- `test_install.py` — unit tests for `install`; run it after installer edits.
- `CONTRIBUTING.md` — commit format and rules; every commit (human or agent)
  follows it.
- `arch/` — unattended Arch install kit; see `arch/README.md` (design + kit),
  `arch/USAGE.md` (tools/scripts catalogue), `arch/KEYBOARD.md` (keybindings),
  `arch/SUGGESTIONS.md` (improvement registry; "SUGGESTIONS #N" refs point
  here), `arch/HERMES-RESTORE.md` + `arch/HERMES-DISCORD.md` (Hermes gateway),
  and `arch/test/README.md`.
- `macos/gui-env.sh` — launchd GUI environment (PATH, EDITOR, locales) for
  apps launched from Finder/Dock; run by `install` and a LaunchAgent.
- `lmstudio/` — LM Studio hub config (serves opencode/pi/Hermes; see
  `bin/lmstudio-sync`).
- `.pi/agent/models.json` — pi agent models (file-level link, like
  `.config/opencode/opencode.json`).
- `bun-globals.txt` — global JS CLIs installed with bun on every platform.
- `TMUX.md` / `YUBIKEY.md` — tmux keybindings and YubiKey setup notes.

## Conventions

- **Fish**: environment variables and PATH go in the top of
  `.config/fish/config.fish` (it runs for EVERY shell instance, including
  non-interactive); aliases, abbreviations, and integrations go inside the
  `if status is-interactive` block. `fish_add_path` dedupes. Machine-local
  settings belong in `~/.config/fish/local.fish` (gitignored, sourced if
  present).
- **Guard optional binaries** (`if type -q eza; alias ls='…'; end`) so machines
  without a tool degrade to stock behavior instead of breaking the alias.
- The config files are their own documentation — read the file instead of
  assuming a binding, alias, or setting exists (or doesn't).

## Testing

Run the relevant checks before claiming done (and before committing — see
CONTRIBUTING.md):

- `python3 test_install.py` after any `install` edit.
- Per-file validation: `fish -n` on fish files, `bash -n` on shell scripts,
  `vim -Nu ~/.vimrc -es -c quit` for vimrc, `sway --validate` for sway
  configs, `ruby -c Brewfile` (it is a Ruby DSL).
- CI (below) runs the same checks remotely; lint locally first so pushes stay
  green.

## CI (`.github/workflows/`)

- `lint.yml` — shellcheck (scripts found by shebang), `fish -n` over
  `.config/fish/`, `ruby -c` on the Brewfile, actionlint, gitleaks.
- `test-install.yml` — runs `./install` for real (root in an `ubuntu:26.04`
  container so `chsh` skips PAM; also macOS), asserts symlinks resolve into
  the repo, re-runs it to prove idempotency, and loads the configs headless.
- `packages.yml` — every package name still resolves in its repos (push +
  weekly; upstream removals aren't triggered by commits here).
- `arch-kit.yml` — superficial checks only. `arch/test/` is local-only and
  must never run in CI (its scripts self-guard).
- `iso-smoke.yml` — CI smoke-boot of the built ISO: headless QEMU boot
  asserting the kernel reaches autostart.sh's first prompt (triggered on
  `arch/iso/**` pushes; full install + post-install validation stays local).

## Omarchy exceptions (Arch + Hyprland)

`install` detects Omarchy and avoids clobbering files its tooling rewrites:
- nvim and ghostty configs are NOT linked (Omarchy owns them; its theme/font
  commands edit them in place).
- `~/.config/tmux/tmux.conf` is written as a one-line REGULAR file (not a
  symlink — Omarchy's `refresh` would `cp -f` write through it) pointing at
  the linked `~/.tmux.conf`.
- Both `~/.gitconfig` and Omarchy's `~/.config/git/config` are read; this
  repo's `pull.ff = only` + Omarchy's `pull.rebase` means a diverged
  `git pull` aborts instead of rebasing.

Note: the mise conf.d linking is NOT Omarchy-specific — `link_mise_config`
runs on every platform (see the layout section).

## Arch kit rules (`arch/`)

- Rebuild the ISO only when `arch/iso/**` or `arch/archinstall/**` change;
  everything else (post-install.sh, dot-files, package lists) flows from
  GitHub when post-install runs on the target.
- post-install's target user is `$TARGET_USER` (this install: `xtc`); the
  Samsung 980 Pro holds Windows and must never be an install target.
- Machine-specific creds (`arch/archinstall/user_credentials.json`,
  `arch/test/keys/`) are gitignored — never commit them. SSH pubkeys in
  `arch/ssh/` are fine.

## Machine-specific settings

Anything host-specific that shouldn't be committed goes in
`~/.config/fish/local.fish` (fish) or is edited directly on the host
(e.g. `search_dirs` in `bin/tmux-sessionizer`). Wallpaper and accent
choices persist host-locally in `~/.local/state/sway/` (`wallpaper`,
`accent` — includes at the end of `arch/sway/config`); `set-wallpaper`/
`waylust` write there, and those choices must never be moved back into
the repo-tracked config.
- **Host-neutral shared files**: docs and scripts never hardcode machine
  names, LAN IPs, or usernames — docs refer to roles (the gateway host,
  the NAS) and SSH aliases; service names (e.g. `hermes.marg.town`) are
  DNS aliases with documented overrides. This install's concrete values
  live on the host or in local.fish, not in tracked files.
