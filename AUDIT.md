# Audit checklist — 2026-12-30

## Follow-up: 100 commits through be7f36b

Review window: `4b601d0..be7f36b` (87 changed paths). References below are
against that head. The earlier checklist is historical, not a current health
report. A KVM guest is not a bare-metal boot. The saved manual report was
73 pass, 6 fail, 24 warn; the automated verify log ended in SSH denial.

### Status after the follow-up edits

The findings below describe `be7f36b`, not the revised working tree. The
changes address the installer, builders, verifier, CI, guides, Pi linking
and screenwatch. The historical results do **not** validate these changes.

- [x] Offline disk refusal, credential lifecycle, profile and VM contracts;
  policy, unit and mount fixtures. The builder's current pacman catalog
  resolved all 219 selected entries, excluding comments.
- [x] Transport only: native KVM answered `query-kvm`; a separate blank
  Mac guest booted UEFI with isolated loopback forwards and QMP control.
- [ ] Run a fresh native install per [the harness guide](arch/test/README.md).
  Require both keyboard unlocks and the actual post-reboot verifier exit.
- [ ] Check hosted CI for the new revision, including the tty1 smoke boot.
- [ ] Review legacy media, remote work trees and any exposed credentials
  separately. No automatic deletion or migration. Test both OSes on hardware.

### Original findings: install safety

- [ ] Disk selection (`arch/iso/airootfs/root/autostart.sh:28-30,62-104`): lowercase `ntfs` is missed, probe errors pass, aliases bypass the protect list, partitions count as targets. Require a verified whole disk, canonicalize protected paths, reject mounted/in-use devices and Windows markers regardless of case. Never target the Windows disk.
- [ ] Encrypted boot (`arch/archinstall/user_configuration.json:39-47`, `arch/post-install.sh:279-303`, `arch/test/setup-installed.sh:86-97`): comments can satisfy the keyboard test, a failed rebuild is ignored and guest prep papers over the result. Check active hooks and LUKS mapping before any VM-only adjustments. A VM keyfile cannot prove keyboard unlock.
- [ ] Credentials and workspace (`bin/arch/remote-iso:29-75`, `bin/arch/remote-vm-test:30-68`, `arch/build-iso.sh:58-79,115-124`): both wrappers archive ignored files and leave generated credentials or images; even fetch resets the destination. Use tracked inputs, private per-run dirs, disposable VM credentials, read-only fetch, and cleanup on failure. Existing artifacts require a separate owner decision.
- [ ] Host policy (`arch/post-install.sh:378-411,463-509`, `arch/verify-install.sh:196-206,282-291`): a policy-accept substring does not identify a stock ruleset; prior guest logs say firewall setup was skipped. Preserve custom rules, verify actual SSH policy and active firewall, distinguish permission errors from absent rules. Do not open more ports implicitly.

### Original findings: validation and speed

- [ ] Reboot and result (`arch/test/run-vm-test.sh:267-312`, `arch/test/qmp.py:90-146`): stale or failed summary accepted, `qmp reset` unimplemented, no boot-ID change required, verify ends with `wc -l`. Require fresh exit status, new boot ID, hardened login and the actual verifier's status. Test the intended checkout rather than mixing local scripts with remote defaults (`arch/post-install.sh:172-200`).
- [ ] VM isolation / speed (`arch/test/run-vm-test.sh:85-167,170-184,208-244`, `bin/arch/remote-vm-test:51-65`, `arch/test/setup-installed.sh:7-9,143-169`): avoid global process kills/socket and static passwords, keep firmware state, use KVM and configured resources throughout, skip absent cache work, stop on prep errors. Keep the full chain out of CI.
- [ ] Verify the six failures (`arch/verify-install.sh:28-51,77-90,114-115,230-254`): skip AMD runtime only for a guest without AMD, verify driver packages, test boot entries and real root/ESP mounts rather than `nvme` text. Preserve strict checks on hardware. Check the packaged Sunshine unit/alias and PipeWire sockets even headless. Both enable steps actually warned (`arch/post-install.sh:73-79,635-653`); missing GPU is not an enablement gate.
- [ ] Package CI (`.github/workflows/arch-kit.yml:85-89`, `.github/workflows/packages.yml:47-55,115-125`, `install:209-219`): parse inline comments consistently and batch lookups. Runs `52896141826` and `52881329386` flagged comment text; FreeBSD also flagged `awscli` separately. Require exact nonempty matches and test installer stdin (`tests/test_install.py:307-319`).
- [ ] Coverage (`arch/test/check-configs.py:35-64,85-103`, `.github/workflows/iso-smoke.yml:22-30,91-104`): validate real bootstrap list, LUKS root, hostname pool, CI guards and generated inputs. Smoke-test the tty1 prompt, not a process substring. Include relevant changed paths and fix ShellCheck errors (`arch/build-iso.sh:23`, `arch/post-install.sh:146,284-295,332,946-948`, `arch/test/setup-installed.sh:91`).
- [ ] Symlink proof (`.github/workflows/test-install.yml:45-58,132-145,192-196`, `tests/test_install.py:407-439`): assert the intended targets and no extra backups, check source integrity instead of ignoring failure, test EOF outside an `if` context.
- [ ] OCR (`bin/screenwatch:71-78,120-136,162-164,212-246`, `arch/test/waitfor.py:50-56`): restore actual captures, handle Bash 3.2 and nonmatches, keep one path through live/where/highlight, duplicate RGB pixels not bytes and never overwrite input.

### Original findings: guides and installer

- [ ] Build and test docs (`arch/README.md:237-305,339-432,460-483`, `arch/test/README.md:29-60`, `AGENTS.md:31-34,86-95,114-121`): consolidate bootstrap, sensitive media, first clone, reboot, KVM vs TCG, and manual-only checks. Correct hostname source (`arch/iso/airootfs/root/autostart.sh:12`) and unit label (`:146`).
- [ ] Tool guides (`README.md:123,138`, `YUBIKEY.md:109-134`, `TMUX.md:35`, `arch/KEYBOARD.md:149-167`, `arch/USAGE.md:114-121,158-174,199-213,314,331`, `arch/HERMES-RESTORE.md:39-72`): align prerequisites, actual keys, cache/update guarantees and opt-in network changes. Preserve open items and remove duplicate #35 in `arch/SUGGESTIONS.md:10-60,115-164`.
- [ ] Pi state (`install:253-264,661-675`): blanket dotdir link contradicts file-only policy. Avoid new whole-directory links; plan migration of existing state separately, without reading or copying auth data.
### Deferred tools and dependencies

- [ ] Dependencies (`install:65-70`, `Brewfile:53,72-73,103,159`, `.config/mise/config.toml:23-25`, `packages/pacman.txt:211,249-255`): review stale tap grants and overlapping tool providers before dropping packages.
- [ ] Quiet failures (`bin/arch/mem-watch:38-51`, `bin/arch/waybar-yubikey:79-108,157-161,218-221`, `bin/stock-quote:145-169,245-276`): fix helper paths, PID/notification handling and stale-price labels.
- [ ] Desktop ownership (`bin/tv:214-261,263-295,358-363`, `arch/sway/scripts/idle-gate:27-40`, `bin/arch/sway-session:124-156,223,271-273`): protect unrelated outputs, idle locking, named workspaces and the previous session snapshot.
- [ ] Wi-Fi (`bin/arch/waybar-wifi:242-254,298-358`, `bin/arch/starlink:189-214`, `arch/starlink-tui/src/main.rs:740-783`): remove duplicate switching paths, keep credentials off argv and verify the chosen route before reporting success.
- [ ] Hibernation (`bin/arch/hibernate-setup:95-104,129-132`): detect stale swap offsets and missing boot entries before claiming success.
- [ ] Restore (`bin/arch/hermes-restore:12,38-64`, `bin/arch/opnsense-cert-register:115-134`, `bin/arch/hermes-tls-bridge:20-26`): check prerequisites before changing state, confirm existing certificate targets and propagate name overrides consistently.

## Earlier review (historical decisions)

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
- [x] Add sha256 check to the Gohu font tarball download (pinned v3.4.0 already). (`install_fonts`) — DONE: bumped to v3.5.1 + sha256 gate (b56a359a…); tests/test_install.py 14/14 green.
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
