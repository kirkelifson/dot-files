# AGENTS.md

Guidance for coding agents working in this repo.

## What this is

Personal dotfiles — fish, vim/nvim, tmux, git, plus per-OS package lists and
an Arch install kit with console safeguards (`arch/`). `./install` links everything into
the home directory; it is idempotent and safe to re-run at any time.

## Repo layout

- `install` — organized as linear stage functions (`install_system_packages`,
  `link_dotfiles`, `setup_fish_shell`, …) called in order at the bottom of the
  file; skim that final block to see the whole flow. Heavy steps (bulk
  packages, runtime compilation, `chsh`) are skipped when `$CI` or
  `$DOTFILES_CI` is set. `$CI` stops after linking; `$DOTFILES_CI` still
  does desktop setup. Use `./install --link-only` for a fast offline relink.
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
  resolute (Ubuntu 26.04), never noble. The Arch ISO uses only
  `arch/iso/packages-bootstrap.txt` for its target extras. Desktop and gaming
  lists are consumed by post-install, not baked into the ISO.
- `bin/` — utility scripts, linked to `~/bin`. Per-project search dirs for
  `tmux-sessionizer` are edited in that script.
- Platform policy: the macOS install path targets Apple Silicon
  (`/opt/homebrew` is hardcoded in `install` + `macos/gui-env.sh`). The only
  non-AS machine (the Omarchy T2) runs Arch, where no brew code executes.
- `tests/` — offline unit suites (`test_install.py` for `install`, `test_arch_*.py`
  for the arch kit, `test_screenwatch.py` for the bin/ tool); run the relevant
  suite after edits.
- `CONTRIBUTING.md` — commit format and rules; every commit (human or agent)
  follows it.
- `arch/` — Arch install kit; see `arch/README.md` (design + kit),
  `arch/USAGE.md` (tools/scripts catalogue), `arch/KEYBOARD.md` (keybindings),
  `arch/SUGGESTIONS.md` (improvement registry; "SUGGESTIONS #N" refs point
  here), `arch/HERMES-RESTORE.md` + `arch/HERMES-DISCORD.md` (Hermes gateway),
  and `arch/test/README.md`.
- `macos/gui-env.sh` — launchd GUI environment (PATH, EDITOR, locales) for
  apps launched from Finder/Dock; run by `install` and a LaunchAgent.
- `macos/llama-router.sh` — installs the llama.cpp router LaunchAgent on macOS
  (same router mode as the Arch kit's `llama-router.service`); the model
  preset (`~/.config/llama.cpp/models.ini`) and GGUFs stay host-local.
- `lmstudio/` — OPTIONAL LM Studio hub config + `bin/lmstudio-sync` tuning
  (no longer a default provider: opencode/pi/hermes are wired to llama.cpp
  routers; kept for machines that still run LM Studio).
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

- `python3 tests/test_install.py` after any `install` edit.
- Per-file validation: `fish -n` on fish files, `bash -n` on shell scripts,
  `vim -Nu ~/.vimrc -es -c quit` for vimrc, `sway --validate` for sway
  configs, `ruby -c Brewfile` (it is a Ruby DSL).
- CI (below) runs the same checks remotely; lint locally first so pushes stay
  green.

## CI (`.github/workflows/`)

- `gitleaks.yml` — scans pushes to master and PRs, including Markdown-only changes.
- `lint.yml` — one runner for ShellCheck, `fish -n`, `ruby -c Brewfile`,
  actionlint and `python3 -B -m unittest discover -s tests` (never arch/test).
- `test-install.yml` — on installer or linked config changes, run the CI link
  path twice on Ubuntu 26.04, macOS and FreeBSD. Check exact targets and
  stable backups, then load Vim, tmux, Git and fish headlessly.
- `packages.yml` — check affected catalogs on changes; check all weekly or
  manually. Only those full runs install the entire FreeBSD package set.
  Arch checks both ISO lists and the desktop and gaming lists, not the AUR.
- `arch-kit.yml` — syntax, prepared profile and encrypted root layout on
  kit changes. The advisory CVE report runs weekly or manually.
- `iso-smoke.yml` — real build, diskless headless boot and tty1 prompt check
  on image-input pushes or manual dispatch. No install. Never run the full
  harness or desktop tests in CI. `arch/test/README.md` lists local checks.

## Omarchy exceptions (Arch + Hyprland)

`install` detects Omarchy and avoids clobbering files its tooling rewrites:
- nvim and ghostty configs are NOT linked (Omarchy owns them; its theme/font
  commands edit them in place).
- `~/.config/tmux/tmux.conf` is written as a one-line REGULAR file (not a
  symlink — Omarchy's `refresh` would `cp -f` write through it) pointing at
  the linked `~/.tmux.conf`.
- Both `~/.gitconfig` and Omarchy's `~/.config/git/config` are read;
  `pull.rebase = true` (repo `.gitconfig`) wins over `pull.ff = only`, so a
  diverged `git pull` on any machine rebases local commits onto
  origin/master and keeps master linear — it does not abort.

Note: the mise conf.d linking is NOT Omarchy-specific — `link_mise_config`
runs on every platform (see the layout section).

## Arch kit rules (`arch/`)

- Rebuild for `arch/iso/**`, archinstall layout, build generation or live
  SSH public key changes. Use the reviewed checkout on the target; KVM
  tests must use that snapshot instead of pulling a different revision.
- The Samsung 980 Pro holds Windows and must never be an install target.
- Production credentials are entered at boot. Never read, upload or commit
  old credential files, keys, VM state or old images. Only reviewed public
  keys belong in `arch/ssh/`. Prefer native KVM over cross-ISA emulation.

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
  live on the host or in local.fish, not in tracked files. Known
  exception: generated GUI configs that need absolute paths (waybar's
  wallust theme `@import`); user-specific scripts use `$HOME`.
