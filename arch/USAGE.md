# Arch tools and scripts

Start with the [install guide](README.md) or [keyboard shortcuts](KEYBOARD.md).
`~/bin` links to [bin](../bin/); Linux Fish also puts [bin/arch](../bin/arch/)
ahead of system tools. [Sway](sway/config) and [Waybar](../.config/waybar/config)
use explicit helper paths. Post-install links [Sway scripts](sway/scripts/)
under `~/.config/sway/scripts/` and selected [user units](systemd/user/)
under `~/.config/systemd/user/`. Shipped units aren't proof a service is
running; check `systemctl --user status UNIT` and the user journal.

## Hermes on Arch

### Gateway over SSH

The gateway is **opt-in**, not part of the ISO or root post-install. Use
[setup-hermes-gateway.sh](setup-hermes-gateway.sh) as the regular gateway
user on installed Arch, with the default profile and standard `~/.hermes`.
It requires Python 3 and a reachable systemd user bus. For the gateway to
keep running after you log out, an administrator must enable lingering
BEFORE first start: `sudo loginctl enable-linger USER` on that host.

Install a reviewed [Hermes release](https://hermes-agent.nousresearch.com/docs)
first if you don't want the helper to download and run the unpinned vendor
installer. Choose a provider reachable from the gateway (`hermes model`);
`localhost` there is not your client machine.

From the checkout on the gateway, run `bash arch/setup-hermes-gateway.sh`.
Alternatively, with `arch` configured as a public-key SSH alias for the
same account (kit port 8631), run from the client checkout:

```bash
ssh arch 'bash -s' < arch/setup-hermes-gateway.sh
```

This installs/enables `hermes-gateway.service` and checks readiness. An
active service is left running. For a **deliberate** handover of an existing
manual gateway, finish active work first and pass `--adopt-running` (over
SSH: `bash -s -- --adopt-running`); this requests a restart. Check status
before retrying an interrupted handover. Don't start a second gateway.

- Chat: `ssh -t arch hermes`. Desktop: use an SSH gateway connection and
  test the same destination. No new inbound web port is needed.
- Check `hermes --profile default gateway status` and
  `journalctl --user -u hermes-gateway.service` on the gateway.
- `hermes-proxy.service` is separate. Post-install links it and attempts
  enablement only with `~/.hermes/hermes-agent/.hermes/bin/hermes` present
  and no detected listener on port 8645. It isn't a gateway or webapp.

### Computer use on Sway

`hermes computer-use doctor` checks the calling process, not the running
gateway. The [Wayland drop-in](systemd/user/hermes-gateway-cua-wayland.conf)
opts this account into desktop access for both the gateway and the kit's
Fish `hermes` and `tai-hermes` launchers. Follow its header to install it;
check the gateway's socket name against `echo $WAYLAND_DISPLAY` in Sway.

[hermes-sway](../bin/arch/hermes-sway) enables native capture for Hermes
only. With neither display set (e.g. SSH or a detached tmux session), it
uses the active Sway session's socket from the systemd user manager. This
means a remote Hermes CLI can operate the local desktop. An explicit X11
or Wayland target wins. Use `command hermes computer-use doctor` in Fish
to test the unmodified shell environment. Relaunch existing CLI sessions
to pick up a changed environment.

### Webapp, Discord and migration

For a gateway webapp **already enabled** on loopback port 9120, tunnel
from the client and open `http://127.0.0.1:9120`:

```bash
ssh -N -o ExitOnForwardFailure=yes -L 127.0.0.1:9120:127.0.0.1:9120 arch
```

Check `webapp.host` and `webapp.port` first. The setup script doesn't
configure webapp authentication, retire an old standalone dashboard unit,
register OAuth or install TLS. Never expose the HTTP listener directly.

- [Discord](HERMES-DISCORD.md) uses the existing gateway, not another unit.
- [Backup, restore and LAN TLS](HERMES-RESTORE.md) covers `hermes-backup`,
  `hermes-restore`, `opnsense-dhcp-reserve`, `opnsense-cert-register` and
  `hermes-tls-bridge`. **Restore changes DHCP, DNS, SSH authorization and
  certificate delivery**; it is not a requirement for SSH or Discord.

## Desktop session (Sway)

| Helper | Behavior |
|---|---|
| `launcher` | fzf picker for apps, files, windows and commands. `= expr` calculates, `web query` searches, `> cmd` runs a shell command. **Enter on an unmatched plain query can also execute it.** `ctrl-x` forgets the selected entry (drops it from cmds history and blocklists it — covers fish-history lines too — or clears an app's ★ launch marker). |
| `sway-keys` | Searches top-level bindings in wofi. Selecting a `run:` entry attempts its shell command; this isn't a read-only viewer or a complete list of modes. |
| `smart-term`, `foot-dup` | Split along the tile's long axis; duplicate a terminal with the foreground command prefilled, not executed. |
| `foot-font` | `cycle` or a family prefix edits the linked `foot.ini` in the checkout for new windows. |
| **ghostty** (default terminal) | Mod+Return spawns it via `smart-term`; ctrl (outside tmux) or ctrl+shift (inside tmux with `mouse on`) hover-underlines links, click opens. Config is a dispatcher: machine-local overrides → `ghostty-base` → wallust palette (live-reloaded). foot stays installed for the server-based helper windows (launcher, cava, tv, dup). |
| `autotile` | `retile` and `swap` are one-shot workspace operations, not a layout daemon. |
| `sway-pin`, `pip-toggle`, `dim-inactive` | Pin a floating window across one output's workspaces, toggle Picture-in-Picture between tile and overlay, and dim inactive windows to 85% except sticky/PiP windows. |
| `mako-history` | Read-only viewer for dismissed mako notifications (`Mod+Shift+m`), newest first with full bodies. The history is a bounded buffer (`max-history` in `.config/mako/config`, no timestamps); `makoctl restore` brings back only the most recent. |
| `shot-region`, `shot-full`, `rec-region` | Save PNGs in `~/shots/` and copy them. Region recording writes `rec-<timestamp>.mp4`; the stop toggle signals **all** matching `wf-recorder` processes it can signal. |
| `hermes-follow` | Toggle from the bar or keyboard. Watches `hermes-*` tmux sessions for prompts; queued notifications can move focus after a three-second warning. Its toasts are click-to-focus (see `notify-send` above), so you can jump to the session yourself during the grace window. |
| `notify-send`, `sway-window` | The Linux Fish wrapper tries to tag notifications with the source workspace via process or tmux client lookup. Unresolved senders can be untagged. `tmux-agent-state` needs-you toasts are tagged target-side instead: the workspace of the terminal showing the agent pane's tmux session. Any toast with a resolvable window carries a `↗ wN` default action — left-clicking the toast (mako's `invoke-default-action`) focuses that window via `bin/arch/notify-jump`, falling back to the workspace number if the container died. `notify-jump` discovers the sway socket itself, so it works from senders with no sway environment (the Hermes gateway, cron units). Window lookup ties same-terminal-pid matches by the holder's cwd against window titles, so two windows of one terminal process resolve separately. |
| `stock-quote` | Enter a symbol, blank to repeat, Ctrl+C to quit. Requires `FINNHUB_API_KEY` or a private `~/.config/stock-quote/finnhub-key`. A fresh lookup makes multiple requests. The 60-second cache is **not an age guarantee**: failed refreshes can show arbitrarily old data labeled `cached ≤ 60s`. Check the quote timestamp. |

### Idle and locking

`keepawake` **toggles** even without arguments. Use `keepawake status` for
JSON or `on` / `off` to set it. ☕ inhibits automatic screensaver, lock and
display-off actions; 🌙 removes that override. The flag lives in
`$XDG_RUNTIME_DIR` and can outlast a graphical logout if the user manager
persists. `Mod+a` toggles an unlocked saver, not a lock.

Sway schedules the saver at 5 minutes, lock at 10 and DPMS off at 15.
[`idle-gate`](sway/scripts/idle-gate) checks keepawake, non-monitor audio
capture and fullscreen windows **anywhere in the tree**, including hidden
workspaces or a TV stats window. A failed tree query can also suppress
locking. Don't assume the screen will lock when a timeout is skipped.
**Use `Mod+Shift+l` or `lock-screen` and verify the sign-in view** before
leaving. This calls `screensaver start-force` outside the gate. A separate
locked-idle timer requests blanking after 10 minutes; DPMS targets `DP-1`.

`screensaver list` shows installed choices. Normal `fish-wrapper` dismissal
stops the saver without locking; `idle-resume` handles wake and can request
a lock when a saver flag remains. It isn't a general lock-on-input guarantee.

### Session snapshots

[`sway-session save`](../bin/arch/sway-session) replaces
`~/.local/state/sway/session.json` with window metadata and launch arguments.
The exit prompt, shutdown hook and `sway-session-save.timer` (roughly every
five minutes) can overwrite the last good snapshot, even with an empty or
partial session. Preserve a private copy **before** relying on it after login.

Review `sway-session restore --dry-run` privately: `restore` can execute
saved commands again. One app ID per line in `~/.local/state/sway/session-exclude`
skips relaunch (also `launcher` by default), **not** storage of its arguments.
Workspace **numbers** are saved, not names such as `tv:stats`. Geometry and
placement are best effort. Firefox and Chromium launch once per browser;
tabs depend on browser state. A detected tmux foot runs `tmux attach`, not
a specific saved session. The completion count isn't a launch check.

### Wallpaper and color

- If `~/.config/sway/wallpapers/` is empty, populate it from the [shipped
  tiles](sway/wallpapers/) or run `~/.config/sway/scripts/generate-wallpapers`
  with Python 3 and Pillow.
- `set-wallpaper [name]` updates Sway, writes `~/.local/state/sway/wallpaper`
  and **rewrites** `~/.config/swaylock/config`. With `wallust` installed,
  `waylust` generates colors for Sway, Waybar, foot and swaylock. The accent
  override lives in `~/.local/state/sway/accent`; generated palettes live
  under `~/.local/state/wallust/`. Existing foot servers may retain old colors.
- SDDM is separate. To update the system login theme after changing wallpaper,
  review [update-sddm-background](sway/scripts/update-sddm-background) first;
  `sudo ~/.config/sway/scripts/update-sddm-background` writes the theme and
  `/etc/sddm.conf.d/10-dotfiles.conf`. The picker never runs it for you.

## Waybar and audio

[Waybar config](../.config/waybar/config) is JSONC. The helpers below run
in the desktop user session.

| Helper | Controls or output |
|---|---|
| `waybar-spark`, `waybar-alerts.service` | Resource values and hover histories. The alert service checks sustained thresholds (about five minutes); fullscreen apps/games can suppress usage alerts. |
| `waybar-net-rate`, `waybar-net-health` | Per-link traffic, gateway latency, loss and jitter. Health can ping an external fallback and fetch a cached public IP via ipify. Not proof of the active WAN. |
| `waybar-wifi` | Click for the [network picker](#wi-fi-and-starlink); opening it can enable Wi-Fi. |
| `waybar-llama` | The model loaded in the local llama.cpp router with its quant; hover for every preset model, the slot context and free VRAM. |
| `waybar-bluetooth`, `waybar-bluetooth-menu` | Device status and connect, disconnect, scan or pair menu. |
| `waybar-ps5-battery` | DualSense battery pill, visible only while a PS5 controller is connected; USB charging and low-battery states change the icon and color. |
| `waybar-calendar`, `waybar-nightlight` | Clock popup and `toggle-nightlight` (gammastep). |
| `waybar-yubikey`, `yk-pin-watch.service` | Status, PIN window and best-effort automatic prompt. See [YubiKey recovery](../YUBIKEY.md#waybar-recovery-arch). |
| `audio-dev` | `list`, `sink next`, `source next` or a node ID instead of `next`. VOL right-click cycles output; middle-click cycles input via WirePlumber. |
| `bt-audio-switch` + `bt-audio-switch.service` | Auto-switches the default output when a Bluetooth sink connects/disconnects; on disconnect it returns to the LAST non-Bluetooth sink in use — including a manual DAC pick made mid-session. State: `~/.local/state/bt-audio-switch/last-wired` |
| `waybar-media`, `waybar-media-menu` | Now playing, preferring `yt-menu` mpv. Click controls the displayed player when possible; right-click lists sources. Some are display-only. |
| `yt-menu` | `~/.config/yt-menu/playlists` takes `Name URL` lines. A single active entry plays directly, shuffled; otherwise pick in wofi. `yt-menu NAME` plays a named entry (parked ones included). Uses browser cookies via mpv/yt-dlp. |
| `somafm`, `waybar-somafm-menu` | `somafm list`, `somafm play ID`, `toggle`, `stop`, `vol +5`, `watch`. Click toggles, right-click picks a station, scroll adjusts **player** volume. |
| `cava-spectrogram` | Renders the heat map from cava raw output. |

Plexamp is seeded as a user-writable AppImage in `~/.local/plexamp`.
Use its in-app updater, not `pinned-update`.

## Wi-Fi and Starlink

Post-install requests Wi-Fi **off** when it detects an adapter, including
on reruns. NetworkManager remembers radio state. Opening the Waybar picker
can turn the radio on and allow saved networks to autojoin; Escape doesn't
undo this. Enter connects, Ctrl+D disconnects, Ctrl+O turns Wi-Fi off.
**Hidden input isn't secret transport:** the picker can put a new network's
passphrase in `nmcli` arguments. Prefer an existing trusted profile or
NetworkManager's own interactive secret prompt.

[`starlink`](../bin/arch/starlink) is manual, not automatic failover. Use a
local console: switching can drop Ethernet, LAN and SSH access.

- `starlink status` reports the selected route; `starlink wifi on` enables
  the radio. `starlink on [SECS]` needs Wi-Fi on, scans (unbounded by
  default) and **can prompt** via `nmcli --ask` without a saved profile.
  `toggle` can enable Wi-Fi; `back` activates a wired profile then disables
  Wi-Fi. A failed WAN check can leave Ethernet down.
- Bare `starlink` builds the [Rust dashboard](starlink-tui/) with Cargo on
  first use. `w` enables Wi-Fi, `s` selects the dish, `b` requests Ethernet,
  `t` toggles, `r` rescans, `q` quits. Its independent switching logic uses
  a fixed SSID and expects a saved profile; `STARLINK_SSID` affects the
  **shell helper**, not that compiled constant.
- Check the actual interface, SSID, default route and reachability after
  switching. The CLI's public-IP request isn't bound to the chosen device;
  the dashboard can report success without checking the WAN route at all.

## Game streaming (Sunshine and Moonlight)

Check the packaged Sunshine user unit (`app-dev.lizardbyte.app.Sunshine.service`
or `sunshine.service`) and `global_prep_cmd` before pairing. Post-install
only adds or migrates `~/bin/arch/sunshine-prep` commands **if the config
file exists**. Check the paths after first launch; custom prep commands may
need manual integration. Use absolute paths in Sunshine, not shell syntax.

- `sunshine-prep connect` wakes the display, saves default sink and mute
  states, and tries to keep local playback on the original sink.
- `disconnect` tries to restore audio and lock. `sunshine-prep quiet on`
  also requests an MPRIS pause (`off`, `toggle`, `status` are supported).
  **Both pause and lock are skipped** for any detected `HEADLESS-*` output
  or `output_name` override, even one unrelated to the TV. Check the desk
  yourself. Non-MPRIS audio may keep playing.

### TV

[`tv`](../bin/tv) uses `TV_NAME` for mDNS discovery. Pair Moonlight with
Sunshine separately. Inspect `tv status` **before** changing modes. The
helper assumes ownership of headless outputs; don't use these switches
alongside another virtual display. Changes to `output_name` in
`~/.config/sunshine/sunshine.conf` can restart Sunshine and drop streams.
`tv` targets the long unit name even if only `sunshine.service` is installed.

| Command | Effect |
|---|---|
| `tv wake` | Send a wake packet; discovery doesn't prove the panel is awake. |
| `tv extend [WxH@R] [workspaces...]` | Reuse the first `HEADLESS-*` output or create one, set capture, bind workspaces and open fullscreen `btm` on `tv:stats`. Re-runs only apply mode/position/capture that drifted; empty auto-created workspaces are reaped by a same-output focus change (no desktop repaints). |
| `tv stats [WxH@R] [ws...]` / `tv ws NAME` / `tv focus WS...` / `tv game [ws]` | Focus the dashboard, extending first when there is no TV output (args go to extend); the TV is woken only when a DIAL probe says the panel is down. `tv ws` sends a window from the desk or switches workspace from the TV; `tv focus 8 9` shows workspace(s) on the TV, relocating existing ones there; `tv game` shows the game workspace (default 9 — the sway config pins steam windows there) and launches Steam Big Picture on it when empty. |
| `tv off` / `tv mirror` | Park the btm dashboard in the scratchpad (nothing from the TV strands on the desk), unplug **every** `HEADLESS-*` output and clear the capture override, not restore its previous value. Mirror also requests a wake. Sunshine restarts triggered by `tv` don't fire the disconnect lock/pause (`tv-reconfigure.inhibit` flag, consumed by sunshine-prep). |
| `tv yt NAME...` | Cast a [named stream](../bin/tv-streams), YouTube URL or ID and queue additional items; a name mapping to a playlist id (`PL...`) plays a shuffled sample of it. May install `pychromecast` into a local cache venv. |
| `tv distraction [NAME\|URL]` | Premium playlist playback on the TV: fullscreen mpv on the TV output (extends first), streamed by Sunshine/Moonlight — browser cookies (signed in = ad-free), whole playlist shuffled, rerun = reshuffle. Dead videos (`[Private video]`/`[Deleted video]`) are auto-pruned from the queue after launch; gated-but-real videos stay. Name (default `distraction`) resolves from `~/.config/yt-menu/playlists`, then [tv-streams](../bin/tv-streams). |
| `tv ytctl <CMD>` | Drive the tv:yt player over its IPC socket: `next`/`prev`/`pause`/`play`/`toggle`/`stop`, `vol +N\|-N`, `seek +S\|-S`, `song` (now playing), `pick TEXT` (jump to the first title matching TEXT), `ls [all]` (queue with titles), `add <url\|id\|name>` (append to the queue), `mv FROM TO`, `rm INDEX`, `shuffle`, `clear`, `broken` (lists `[Private video]`/`[Deleted video]` entries). The queue — including injected videos — resets on the next `tv distraction`. `tv off`/`tv mirror` stop the player instead of stranding it on the desk. |

## tmux and Fish

See the [tmux bindings](../TMUX.md) for sessionizer, session/pane search,
`tmux-agents`, `tmux-worktree`, layout fitting and duplicate splits.
[Project sessions](../README.md#project-sessions) covers `tai` and
`tai-hermes`. `tai-monitor` starts with lazygit; its menu offers system
stats, network log, lazydocker and `tai-ops` (failed units, journal errors
and containers; `TAI_OPS_INTERVAL` controls refresh). `tai-relayout` runs
on resize. `tmux-agent-state`, `tmux-git-status` and `tmux-status-health`
feed pane borders and status indicators.

[Fish functions](../.config/fish/functions/) include `cmdgen`, `bt-scan`,
`bt-watch`, `dotfiles-lint`, `fish_prompt`, `ssh-load` (automatic installer
call on macOS only) and `tmux-quit` (preview, confirm, kill session).

## AI and model tools

- `llama-router.service` uses [llama.cpp presets](llama/models.ini) at
  `https://llama.marg.town:8080/v1` — a service DNS alias re-pointed at the
  serving host, so a reinstall under a new hostname only needs the alias
  re-registered. Native llama-server TLS with a cert pushed by the OPNsense
  DNS-01 pipeline (register:
  `TLS_NAME=llama.marg.town TLS_SFTP_PORT=8631 TLS_CERT_DIR=~/.config/llama-tls
  bin/arch/opnsense-cert-register` — or just `llama register llama.marg.town`;
  `llama-tls-reload.path` restarts the
  router on renewal), one resident model at a time. Post-install links
  presets and attempts to enable the unit with `llama-cpp` installed;
  **weights are separate**.
- [`llama-pull`](../bin/arch/llama-pull) downloads missing [manifest](llama/models.txt)
  files to `~/models/llama.cpp` from Hugging Face or the Ollama registry.
  `--list` can still contact the network. Use `--only=ID` (equals required,
  repeatable); `--only ID` doesn't filter and can download the entire set.
  **Any existing filename is skipped**, even empty or partial. Curl's resume
  flag doesn't repair these on rerun. Verify downloads independently and
  move incomplete files aside before retrying.
- `llama` ([bin/llama](../bin/llama)) puts the router ops behind one command,
  on every kit platform (Arch systemd user unit, macOS LaunchAgent;
  `--url` manages a remote router such as the M1 Max from a laptop):
  `llama status` (router/service/loaded model/memory + preset table),
  `list` (kit model set vs files on disk), `pull` (wraps `llama-pull`),
  `test [ID]` (load + prove it completes — a pulled model is not a working
  model), `ask [ID] TEXT` (one-shot), `restart|start|stop`, `log [-f] [N]`,
  `url`, and `register NAME [PORT]` — which runs the cert-register
  incantation above and restarts the router.
- `llama search` browses Hugging Face GGUF models sized against THIS
  machine (GPU budget = VRAM minus the router's 3GiB margin; macOS budget =
  75% of unified memory): sortable by `--sort downloads|likes|updated|size`,
  filtered by `--author`, `--min-downloads`, `--min-likes`, `--fits [gpu]`,
  `--limit`. **Recent releases by default**: `--since 3m` (Nd/Nw/Nm/Ny or
  YYYY-MM-DD) filters on the release date, `--age-field updated` filters on
  the last push instead, `--since all` disables. Shows both dates plus the
  best quant — the quality-maximal one that fits the GPU budget fully
  (falls back to RAM-fit = partial CPU offload, capped at q4-class there —
  higher quarts only cost RAM bandwidth when partially offloaded, and
  small models hit the full-fit tier anyway; then smallest; junk like
  LoRA/draft/mmproj files and sub-256MB add-ons never win the ladder) —
  with its real download size. `llama quants owner/name` lists every weight
  set in one repo with per-file fit marks (`--all` adds the add-on files
  the default view filters out). `llama fetch owner/name`
  downloads that best quant without naming files (a bare quant name like
  `iq4xs` overrides; exact filenames work too) into `~/models/llama.cpp` —
  resumable, skips existing; serving one still means adding it to
  models.txt + models.ini.
- `lmstudio-sync status`, `install`, `load` and `catalog` target LM Studio
  separately (OPTIONAL — no longer a default provider; clients use llama.cpp
  routers). `lmstudio-catalog.py` browses staff picks and Hugging Face.

## System maintenance

### Updates

The persistent `check-updates.timer` runs Fridays at noon plus up to 30
minutes. [check-updates](systemd/user/check-updates) checks repos/AUR,
firmware, Arch news, pinned Sunshine and AI coding CLIs. It doesn't install
updates. Its
`--dry-run` suppresses notifications, **not** network access, firmware
metadata refresh or news cursor changes. Failed probes can be skipped.

The notification action starts [`sys-update`](../bin/arch/sys-update):
`paru -Syu`, `mise self-update`, `mise up`, then on a nonzero pin check
**`pinned-update apply --yes` via sudo**. There's no separate pin confirmation
on this path. Review output: the final message reports paru's status, not
success of every stage. Firmware updates remain manual.

The persistent `dependabot-janitor.timer` runs
[`dependabot-janitor`](../../bin/dependabot-janitor) daily at 10:00 (plus up
to 15 minutes) across the authenticated `gh` account's repos: squash-merges
trivial dependabot PRs (mergeable, lockfile/manifest or `.github` changes
only, no PR-caused CI failure) and notifies via mako about everything else
(conflicts, major bumps, Dockerfile bumps, PR-caused failures). Systemic CI
failures are ignored so one broken workflow can't hold every PR hostage.

[`pinned-update`](../bin/arch/pinned-update) covers **Sunshine only**:

| Mode | What it checks or changes |
|---|---|
| `check` (default) | Compares the installed upstream version with the latest release. Exit 1 means stale; missing packages and failed manifest lookups can still yield 0. |
| `verify` | Compares installed version with `SUNSHINE_VER`, ignoring package release suffix; skips absent packages. **No file or hash verification.** |
| `apply` | Root operation. Downloads over HTTPS, computes a SHA-256 from those bytes, installs with pacman and edits [post-install.sh](post-install.sh). The computed digest is **not** compared against an independent checksum before installing. Review the source and resulting Git diff. |

[`agent-updates`](../bin/arch/agent-updates) detects stale user-level AI
coding CLIs: bun globals (pi, Claude Code, Codex, opencode — pinned seeds in
`bun-globals.txt`) against the npm registry, plus vendor installs (grok,
agy) via their own checkers or release manifests. Detection only — apply
with `bun update -g`, `grok update` or `agy update`. Failed probes are
skipped; when nothing can be probed (offline or no tools installed) the
check stays quiet.

`pkg-drift` compares explicitly installed packages against the pacman,
gaming and AUR lists plus its [allowlist](../bin/arch/pkg-drift.allowlist).
Report or `--json` exits 1 on strays. `-i` can edit tracked lists or print a
removal command for review.

### Vim plugin pins

The persistent `vim-pin-check.timer` runs on the 1st at noon plus up to 30
minutes. [vim-pin-check](systemd/user/vim-pin-check) compares each
`~/.vim/pack/bundle/start` checkout's HEAD with `git ls-remote origin HEAD`
and notifies only when upstream moved — it never touches the checkouts. A
failed `ls-remote` (offline) is skipped silently. Adopt newer commits by
bumping the SHA in [install](../install) and re-running `./install`; review
first with `git -C ~/.vim/pack/bundle/start/<plugin> log --oneline
HEAD..origin/master`.

### Memory, storage and backups

- `mem-watch.timer` checks swap every two minutes (defaults: warn at 60%,
  rearm below 30%; `MEM_WATCH_WARN`, `MEM_WATCH_REARM`). The current
  [helper](../bin/arch/mem-watch) writes its warning flag **before** calling
  a notifier at the wrong relative path. Don't rely on the toast or click
  action. `mem-purge --list` is read-only; interactive `mem-purge` sends
  TERM then KILL after three seconds to selected processes.
- `smartd`: configured tests are daily short at 02:00 and Monday long at
  06:00. Check `journalctl -u smartd`. Pacman tuning requests ten parallel
  downloads.
- Post-install attempts to generate `/etc/dot-files/drives.tsv` if absent
  (`sudo local-drives template` for manual setup). Mounting is opt-in.
  Review UUIDs, mountpoints and options before removing the `REVIEW` marker
  and running `sudo local-drives apply` (managed fstab block and mounts).
  **NTFS volumes can appear**; the BitLocker filter isn't the ISO wipe guard.
  Keep the Windows system disk out. [Source](local-drives).
- Post-install attempts [hibernate-setup](../bin/arch/hibernate-setup):
  btrfs `/swap/swapfile` (RAM + 8 GiB by default at creation), fstab,
  initramfs, systemd-boot options and a zram sleep hook. It doesn't test
  hibernation. Existing `resume=` entries are skipped, and no matching
  entries can still produce a success message. Before any manual test,
  compare the active entry and `/proc/cmdline` to the filesystem UUID and
  `btrfs inspect-internal map-swapfile -r /swap/swapfile`; recheck after
  recreating swap. Confirm active swap with `swapon --show` and save work.
- `host-backup --list` inventories selected private state. `host-backup`
  creates an **unencrypted** tarball including SSH by default (`--no-ssh`
  omits it), Pi auth, ACME, Sunshine, Yubico, token and Sway state when
  present. `drives.tsv` can be skipped without cached sudo. Protect the
  archive, check omissions and inspect paths and ownership before restoring.
  It is neither a full-system backup nor a scheduler. [Hermes is separate](HERMES-RESTORE.md).
- `acme-renew.timer` checks local acme.sh renewals daily when enabled;
  post-install checks for an executable `~/.acme.sh/acme.sh` first.

## Other utilities

| Command | Purpose |
|---|---|
| `screenwatch` | Optional Tesseract OCR (`ocr`, `where`, `wait`) and macOS/QEMU capture (`shot`). Requires Python 3; `highlight` and `live` also need ImageMagick. `wait` and `live` clear terminal scrollback. OCR isn't proof of success. |
| `note` | Edit `~/notes/scratch.md`; `-a` archives, `-l` lists, `-o` opens an archive and `-r` restores it. |
| `plan`, `weekly-plan` | Edit today's note in Vim / print the five most recently modified entries under `~/plan`. |
| `bin`, `hex2int`, `compressibility` | Decimal to binary, hex to integer, in-memory gzip/bzip2 size comparison. |
| `git-top-contributors`, `oldest-line DIR`, `grep-rails PATTERN` | Commit counts, old lines via blame, search `app`, `config`, `lib`, `spec`. |
| `password`, `sentry-user-ids`, `ssh-hosts` | Ruby password generator, first-column ID conversion, simple SSH Host listing. |
| `apt-gpg`, `update-server` | Debian/Ubuntu only: legacy `apt-key` helper; **noninteractive** apt upgrades, autoremove, cleanup and purge of deinstall selections. Not driven by this repo's package lists. |
| `opnsense-backup` | Pulls the newest OPNsense config revision via the API and writes it to the NAS share only when its sha256 changed. Needs `~/.config/opnsense-backup.env` (API key/secret) and the nas-backup mount. |
| `osx-restart-*`, `load-ocaml` | macOS UI restarts and a legacy machine-specific opam helper. |

For ISO and guest tooling see the [kit guide](README.md) and [local test
harness](test/README.md), not the desktop updater.
