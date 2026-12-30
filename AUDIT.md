# Audit checklist — 2026-12-30

Full read-only audit of install (macOS/root + arch kit), docs, and cruft.
Tick items off as they land. Each item cites file:line so it can be verified
in place. Commit per AGENTS.md rules (one concern per commit).

## 1. Broken / urgent

- [x] `gitleaks-action@v2 → v3` — Node 20 runners removed Sept 2026, secrets job is dead. (`.github/workflows/lint.yml:73`)
- [x] FreeBSD CI VM `14.4 → 14.5`/`15.2` — 14.4 EOL 2026-12-31. (`.github/workflows/test-install.yml:178`) — DONE: freeman upgraded to 15.2 (script auto-discovers the latest release now); CI pinned to `15.2`.
- [x] `.gdbinit` sources `~/peda/peda.py` — path absent, in no package list; gdb errors on every start. Drop the line or add peda to a package list. — DONE: line deleted.

## 2. Security

- [x] Pin Homebrew installer to a reviewed commit SHA instead of `HEAD` (no upstream checksum exists). (`install:52`) — DONE: pinned d76ed6a (2026-12-30), deliberate-bump comment.
- [x] Pin mise bootstrap: `curl -fsSL https://mise.run | MISE_VERSION=<ver> sh`. (`install:580`) — DONE: MISE_VERSION=v2026.12.21.
- [x] Pin actionlint download to a tagged release w/ checksums instead of `main`. (`.github/workflows/lint.yml:63`) — DONE: v1.7.12 + sha256 verify; curl|bash script removed.
- [x] Hash-pin the ChatGPT/Codex installer like every other download (`fetch_pinned_asset` pattern) — currently curl|bash as **root**. (`arch/post-install.sh:569-585`) — DONE: sha256 gate (0118dced…, reviewed 2026-12-30), warn-and-skip on mismatch.
- [x] Delete the `curl|pacman` fallback for pacman-gaming.txt (pulls from GitHub master as root); require the file in the preflight instead. (`arch/post-install.sh:186`) — DONE: fallback + GAMING_LIST_URL deleted; preflight requires the file.
- [x] Scope `brew trust`: whole-tap grant is forever + covers future formulas. Least-privilege: `brew trust --formula coursier/formulas/coursier`; keep whole-tap for terraform-linters. (`install:62-65`, fix the boilerplate comment) — DONE: per-item grants, new taps added deliberately.
- [x] Add sha256 check to the Gohu font tarball download (pinned v3.4.0 already). (`install_fonts`) — DONE: bumped to v3.5.1 + sha256 gate (b56a359a…); test_install.py 14/14 green.
- [x] Decide on arch firewall: sshd listens on all interfaces, kit installs no firewall, comment says "filter at the firewall if LAN-only matters". Add an nftables/ufw step to post-install or drop the claim. (`arch/post-install.sh:332-360`) — DONE: nftables step (LAN-only inbound: 8631, Sunshine, avahi; v4 private ranges incl. CGNAT; established-first so the post-install session survives). Validate via arch/test/run-vm-test.sh before next reinstall.
- [x] `aur-build.sh` glob anchor: `pacman -U "$BUILD/$pkg/$pkg-"*.pkg.tar.zst` lacks the `[0-9]*` anchor post-install.sh:452 already added — `-debug` split packages get swept in. (`arch/aur-build.sh:55`) — DONE: anchor added, mirrors the paru fix.
- [x] Optional hardening: refuse any disk containing a bootable NTFS in autostart.sh (BitLocker-off Windows disks currently only guarded by the typed protect list). (`arch/autostart.sh:97`) — DONE: candidate hint + hard guard match BitLocker OR NTFS; escape hatch unchanged.
- [x] Accept-or-change: gui-env.sh LaunchAgent executes the repo-tracked script at every login (repo compromise = login code exec). (`macos/gui-env.sh`) — ACCEPTED by decision: same trust model as everything dot-files links.
- [x] Verify `launchctl setenv PATH` still reaches Dock-launched apps on current macOS; if not, switch gui-env.sh to `sudo launchctl config user path`. (`macos/gui-env.sh`) — VERIFIED live 2026-12-30: a launchd GUI-spawned probe process saw the full managed PATH; mechanism not deprecated. Note added to gui-env.sh header.
- [x] Personal-choice: `.gitconfig` `nuke` force-deletes remote branches unconfirmed; `change-commits` uses deprecated `git filter-branch` with fragile quoting → `git filter-repo`. — KEPT by decision: both aliases stay as-is.
- [x] Paranoia-only: aur-build.sh verifies PGP keys exist but not that fingerprints match `validpgpkeys`. (`arch/aur-build.sh:30-41`) — SKIPPED by decision: gpg --recv-keys with a full fingerprint refuses mismatched keys; re-verification would be theater.

## 3. Stale versions / drift

- [x] nerd-fonts pin `v3.4.0 → v3.5.1` (add the checksum from §2 at the same time). (`install:416`) — DONE with §2.7 (sha256 gate).
- [x] Plexamp seed `4.75.0 → 5.0.2` (seed-only, self-updates). (`arch/post-install.sh`) — DONE: re-pinned + recomputed sha256 (9249aec1…).
- [x] `actions/checkout`: align `arch-kit.yml` v4 → v5 (repo standard); consider v6/v7 (v6 moves the Actions token out of `.git/config`). — DONE: aligned to v5.
- [x] Fix OpenSSH comment: PQ hybrid was experimental 10.4, enabled 10.6, preferred in 10.7 — not "10.1". Key type used is correct. (`arch/post-install.sh:377`) — DONE.
- [x] Remove stale "2080 Ti" reference. (`arch/verify-install.sh:34`) — DONE: generic NVIDIA-ICD check kept.
- [x] Fix `user_credentials.json.example` username (`kirk` vs kit target `xtc`). — DONE.
- [x] Drop `ollama` from `Brewfile:126` + `packages/freebsd.txt:53` (llama.cpp migration 2026-12-19; llama-pull only hits the registry). — DONE, with README FreeBSD-table note updated.
- [x] Replace 2007/2009 `.vim/syntax/python.vim` + `javascript.vim` with modern copies or drop (they shadow runtime syntax). — DONE: dropped, installer copy step removed; test_install.py 14/14.
- [x] `tfsec` archived upstream → trivy (Brewfile + parity comments in apt/pacman lists). (`Brewfile:102`) — DONE: brew "trivy" (formula verified 0.77.0); parity comments updated.
- [x] Make `iso/airootfs/.../user_configuration.json` a gitignored build artifact — build-iso.sh writes into the tracked copy and it has already drifted (missing `disk_encryption`). (`arch/build-iso.sh:91-98`) — DONE: gitignored + rm --cached; check-configs.py validates the arch/archinstall source (passes).
- [x] README §10 Editing: claims post-install has `/home/kirk` paths — none left (all `$TARGET_USER`). (`README.md` §10) — DONE (arch/README).
- [x] Delete dead mkarchiso hooks. (`arch/iso/profiledef.sh:49-57`) — DONE.

## 4. Docs wrong / stale

- [x] YUBIKEY.md claims `ykman` + `pam-u2f` are in the Brewfile — they aren't. (`YUBIKEY.md:109`) — DONE: corrected to manual `brew install ykman pam-u2f`.
- [x] README: node lts/latest trap obsolete (mise pins `node = "26"`). (`README.md:119`) — DONE: rewritten (node pinned = "26").
- [x] README: "mise activate" wording stale — config.fish is shims-first. (`README.md:144`) — DONE: shims-first wording.
- [x] README: tai's `TAI_PROJECTS_DIR`/`TAI_HARNESS` are env vars with defaults, not literals to edit. (`README.md:100`) — DONE: env-var wording.
- [x] AGENTS.md: add `iso-smoke.yml` to the CI section. (`AGENTS.md:62-72`) — DONE.
- [x] AGENTS.md: layout list is missing HERMES-*.md, arch/SUGGESTIONS.md, macos/gui-env.sh, lmstudio/, .pi/, bun-globals.txt, root TMUX/YUBIKEY/SUGGESTIONS docs. (`AGENTS.md:33-35`) — DONE: full entries added.
- [x] AGENTS.md: mise conf.d linking listed as an Omarchy exception but `link_mise_config` runs on every platform. (`AGENTS.md:82-84` vs `install:329-340`) — DONE: moved out of Omarchy exceptions; note + layout bullet added.
- [x] Reconcile hermes-backup exclude lists — script, HERMES-RESTORE.md, and USAGE.md all disagree. (`bin/arch/hermes-backup:16-22`, `arch/HERMES-RESTORE.md:14-15`, `arch/USAGE.md:39`) — DONE: both docs now match the script (node_modules/state-snapshots already excluded there, per your intent).
- [x] arch/SUGGESTIONS #23: "post-install never mentions hermes" is false (hermes-proxy.service gated at post-install.sh:830-837) — drop the lead sentence. (`arch/SUGGESTIONS.md:129-131`) — DONE: false lead sentence dropped.
- [x] arch/README kit-layout tree missing: HERMES-DISCORD.md, HERMES-RESTORE.md, aur-build.sh (documented nowhere), llama/, starlink-tui/, systemd/, sway/wallpapers/, test/. (`arch/README.md:290-318`) — DONE: all missing entries added (+ kirk→xtc in the tree).
- [x] KEYBOARD.md: `$mod+a` "unbound" in layout table but bound to screensaver in its own Apps table — reword. (`KEYBOARD.md:89` vs `:36`) — DONE: reworded to point at the screensaver app binding.
- [x] KEYBOARD.md hardcodes "prometheus" — violates host-neutral rule. (`KEYBOARD.md:231`) — DONE: hostname dropped.
- [x] USAGE.md fish table: add `ssh-load.fish`, `tmux-quit.fish`; desktop table: `sway-window`, `fish-wrapper`. (`arch/USAGE.md`) — DONE (rows verified against the actual scripts).
- [x] README "What's Included": add `.config/nvim`, waybar, fastfetch, cava. (`README.md:26-48`) — DONE.
- [x] Root `SUGGESTIONS.md` referenced by nothing (all #N refs → arch/SUGGESTIONS.md) — prune or merge. — DONE: open items merged as arch/SUGGESTIONS #35–#39, file deleted.
- [x] Soften "rebuild ISO only when iso/archinstall change": packages/*.txt changes also alter the baked install-time list. (`AGENTS.md:91` vs arch/README §10) — DONE: packages/*.txt note added to AGENTS.md.

## 5. Unused / cruft

- [x] Dedupe claude-code: brew cask vs `@anthropic-ai/claude-code` (bun-globals) vs VS Code ext — pick one channel. (`Brewfile:128`, `bun-globals.txt`) — DONE: brew cask removed (repo + machine), stray native ~/.local/bin/claude removed; bun is the one channel (verified: claude 2.1.337 via ~/.bun).
- [x] Dedupe codex: brew cask vs `@openai/codex` (bun-globals) — pick one channel. (`Brewfile:147`, `bun-globals.txt`) — DONE: brew cask removed; bun only (codex-cli 0.175.0 verified).
- [x] `btop` listed twice in pacman.txt. (`packages/pacman.txt:17,256`) — ALREADY RESOLVED: single occurrence in pacman.txt (audit line refs were stale).
- [x] Docker Desktop leftovers: `config.fish:1-3` boilerplate w/ hardcoded `/Users/kirk` (→ local.fish) and tracked `.config/fish/completions/docker.fish` (repo engine is podman). — DONE: block replaced with a host-local pointer comment; docker.fish gitignored (kept locally).
- [x] `.config/fish/completions/mise.fish` is a tracked generated file — gitignore like grok/gork/bun completions. — DONE: gitignored, untracked.
- [x] Drop unused cava themes (`themes/solarized_dark`, `tricolor`) — own gradient defined, only shaders referenced. — DONE.
- [x] `cf` in bun-globals: no script/alias/doc references it — verify manual use, then drop or keep deliberately. — KEPT by decision: used manually (host-backup preserves ~/.config/cf-tokens).
- [x] `.ripgreprc` excludes `git/*`, probably meant `!.git/`. — DONE: `--glob=!.git/`.
- [x] Hardcoded usernames in tracked files: `update-sddm-background:19` (`xtc` fallback) and `arch/sway/config` default wallpaper `/home/xtc/...` — both violate the host-neutral rule. — DONE: $USER fallback + ~ wallpaper path (sway expands ~; waylust expanduser()s).

## 6. Test / CI coverage gaps

- [x] Add `macos/gui-env.sh` to lint.yml's shellcheck discovery loop. — DONE.
- [x] Stubbed-brew unit test for the Darwin `install_system_packages` branch (trust loop + bundle-log handling) — never executes in CI. — DONE: trust grants + bundle invocation + failure/log path.
- [x] Unit tests for: `ensure_git_pager`, `install_fonts`, `install_ghostty_terminfo`, `install_bun_globals`, `check_uncommitted_changes`, `link_agent_configs` (-ef guard). — DONE: 7 new tests, suite 22/22.
- [x] macOS CI job: add the `fish -c 'true'` sanity check the Linux/FreeBSD jobs have. — DONE.
- [x] packages.yml: add freebsd.txt resolve check (`pkg rquery` via vmactions) + bun-globals npm-name check. — DONE: vmactions pkg rquery job (15.1) + npm view check for bun-globals.
- [x] verify-install.sh: add Sunshine checks (package, setcap, user unit, avahi) — headline feature, zero coverage. — DONE: package/setcap/user unit/avahi.
- [x] verify-install.sh: add PipeWire/pipewire-pulse/wireplumber audio check. — DONE: 3 packages + 3 user services.
- [x] verify-install.sh: add timers/services (btrfs-scrub@, paccache, reflector, smartd, oomd + drop-in) and user units (mem-watch, ssh-agent, sway-session-save), amdgpu runpm, udev I/O scheduler, hibernation cmdline, wallust, Firefox policy. — DONE: timers, oomd+drop-in, user units, runpm, udev, resume, Firefox policy, nftables ruleset fingerprint.

## 7. Simplification (low stakes)

- [x] Collapse repeated pacman flags into a helper in `install` (3 sites) and post-install.sh (3 sites); consider dropping `--ask 4` (man page discourages it in scripts). — DONE: pacman_install() both scripts, --ask 4 dropped, test updated.
- [x] `link_managed()` helper for the symlink-with-backup idiom repeated ~8x in post-install.sh. — DONE: 7 sites converted.
- [x] Deduplicate BitLocker-exclusion logic (3 implementations, 3 awk variants). — DECIDED: keep 3 implementations (different ship contexts), cross-ref comments added.
- [x] bun-globals probe: substring `grep -F` → word-boundary or `--json` check (`cf` false-positives today). (`install:676`) — DONE: `grep -E "[[:space:]]$pkg@"`.
- [x] Strip inline comments in apt/pacman package readers like the bun reader does. — DONE.
- [x] `install_fonts`: mktemp failure aborts the whole install — degrade to warning like the download-failure path. (`install:434`) — DONE.
- [x] `ensure_git_pager`: bare `brew install` on Darwin dies under set -e on Intel/no-brew — print the fallback message like apt/pacman branches. (`install:124`) — DONE.
- [x] Commit to Apple Silicon-only or centralize brew-prefix detection (install:53 vs :516-518, gui-env.sh). — DECIDED: Apple Silicon-only policy documented in AGENTS.md (the only Intel machine is the Omarchy T2, where no brew code runs).
- [x] Conscious yes/no on `.gitconfig` `fetch.all = true` (heavy on multi-remote repos with pruneTags/followTags). — DECIDED: kept — plain `git fetch` should cover every remote.
- [x] FreeBSD CI note: consider a packages.yml equivalent for freebsd.txt (see §6). — DONE in §6.
