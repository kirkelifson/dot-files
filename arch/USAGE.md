# Usage — tools and scripts on arch-desktop

Every script this machine's dot-files install and how it fits together:
desktop session, the waybar module helpers, audio, game streaming, tmux
tooling, shell functions, and system maintenance. Key bindings live in
[KEYBOARD.md](KEYBOARD.md) — this file lists the tools they call.

The configs own the behavior; this file only catalogues. If a script
changes, re-sync the line here. `~/bin` links to `~/dot-files/bin`.
Linux fish adds `~/bin/arch` to PATH ahead of system tools, so commands
such as `notify-send` still select the desktop wrapper. Waybar and systemd
use explicit paths for their helper entry points.

After pulling the relocation into an active session, open a new fish shell,
reload Sway, restart Waybar, and run
`systemctl --user daemon-reload && systemctl --user restart waybar-alerts.service`.

## Hermes on Arch

Three user services on the Arch host, run under the target user's
systemd manager (needs `sudo loginctl enable-linger <target-user>`, once):

| Unit | What it is | Set up by |
|---|---|---|
| `hermes-gateway.service` | Agent gateway: Desktop-over-SSH clients, messaging (Discord), and the browser webapp (Dashboard) | `setup-hermes-gateway.sh` (below) |
| `hermes-dashboard.service` | retired: pre-gateway dashboard unit, disabled in place by the migration | — |
| `hermes-proxy.service` | OpenAI-compatible proxy to OAuth providers (`hermes proxy`) | kit unit (`arch/systemd/user/`), enabled by post-install when the hermes launcher exists and port 8645 is free |

Discord is not a separate service: it is an adapter inside the gateway, so
it only needs config plus a gateway restart ([Discord](#hermes-discord)).

### Backup / restore / LAN TLS

Moving Hermes to a fresh install (hostname may change between installs) and
the `https://hermes.marg.town:8643` API endpoint used by group chats:
[HERMES-RESTORE.md](HERMES-RESTORE.md). Short version:

- `hermes-backup` — tar `~/.hermes` (includes `.env` secrets; excludes
  regenerable `cache/`, `logs/`, `tools/`, `installs/`, `hermes-agent/`,
  `node_modules/`, `state-snapshots/`)
  to `~/hermes-backup-<date>.tar.gz`.
- `hermes-restore <archive>` — fresh-install path: installs Hermes,
  extracts the home, installs the TLS terminator units, re-registers this
  machine with the OPNsense cert pipeline (re-points the
  `hermes.marg.town` DNS alias at the current LAN IP), and installs the
  gateway service. Refuses while a gateway is active.
- `opnsense-dhcp-reserve` — Kea DHCPv4 static reservations on OPNsense:
  bare `set` reserves this machine's current IP + MAC + hostname
  (idempotent), `del <ip-or-mac>` removes one, bare invocation lists all.
  Restore runs it before the cert step so a fresh box keeps its IP. Needs
  the same OPNsense API creds from `~/.hermes/.env`.
- `opnsense-cert-register` — idempotent standalone (re)registration of a
  service TLS name: Unbound override + SFTP push action + Let's Encrypt
  cert, identity into `authorized_keys`, sign/push/verify, optional
  terminator restart. Configured by `TLS_NAME` (default
  `hermes.marg.town`), `TLS_SFTP_PORT` (default 22; hermes uses 8631),
  `TLS_CERT_DIR` (default `~/certs/$TLS_NAME`; hermes uses
  `~/.config/hermes-tls`) and optional `TLS_RESTART_UNIT`.
  `hermes-restore` calls it with the hermes values; the gitea flow is
  plain `TLS_NAME=gitea.marg.town opnsense-cert-register`.
  Needs `OPNSENSE_API_KEY`/`OPNSENSE_API_SECRET` in `~/.hermes/.env`.
- `hermes-tls-bridge` + `arch/systemd/user/hermes-tls*` — https :8643 →
  127.0.0.1:8642 byte-pipe terminator with a path-unit auto-reload on cert
  pushes; the API server itself has no native TLS.

### Gateway over SSH

From the Mac, use the existing `arch` SSH alias (public-key SSH,
port `8631`). Enable the Arch user's systemd manager at boot once with
`sudo loginctl enable-linger <target-user>` on Arch, if not already enabled. Then run
the setup from a dot-files checkout:

```bash
ssh arch 'bash -s' < arch/setup-hermes-gateway.sh
```

If a manual Hermes gateway is already running, wait for any active work to
finish, then use `ssh arch 'bash -s -- --adopt-running' < arch/setup-hermes-gateway.sh`.
The handover drains the old process before starting the service. If SSH
disconnects during the drain, wait for the old gateway to exit, then re-run
setup without `--adopt-running`. Re-running setup against an active service
leaves it running. The script installs Hermes only if missing and does not replace
its profiles or configure a dashboard or messaging adapter.

- Chat: `ssh -t arch hermes`. On a fresh install, run `ssh -t arch hermes model`
  to configure the provider first. A Mac-local LM Studio `localhost` URL
  won't resolve to the Mac from Arch; use an Arch-reachable provider.
- Desktop: **Settings → Gateways → Add connection → SSH**, enter the SSH
  destination (the same host as the `arch` alias — public-key SSH,
  port 8631), then use **Test**.
- Service: `ssh arch 'systemctl --user is-enabled hermes-gateway.service; systemctl --user is-active hermes-gateway.service'`.
  The SSH client uses the gateway's loopback listener; no extra inbound port
  is needed. The gateway also serves the browser webapp ([Dashboard](#hermes-dashboard)).

<a id="hermes-dashboard"></a>
### Dashboard

The browser UI (config, API keys, sessions) is the gateway's built-in
webapp, served by `hermes-gateway.service` — there is no separate dashboard
process. The old standalone unit (`hermes dashboard --host 0.0.0.0 --port
9119`) was retired by the gateway migration: `hermes-dashboard.service` is
disabled in place (drop-in: `hermes-migrated.conf`) and can be deleted.

Port and bind are read from `webapp.port` / `webapp.host` in `config.yaml`,
never baked into the service. This install uses the stock default 9120 —
don't pin a custom port unless you have to (9119 belonged to the retired
dashboard). The webapp binds loopback, so reach it over SSH:

```bash
ssh -N -o ExitOnForwardFailure=yes -L 127.0.0.1:9120:127.0.0.1:9120 arch
# then browse to http://localhost:9120
```

For LAN/WireGuard clients (Hermes Mobile, Desktop remote-machine
connections) the webapp is fronted by a second TLS terminator:
`hermes-webapp-tls.service` (https :8644 → 127.0.0.1:9120, same
OPNsense-pushed cert and reload path units as the API bridge).
`webapp.public_url` names that https URL and the Nous Portal OAuth client
is registered against it, so phone and Desktop connect there over TLS —
plain-http 9120 stays loopback-only, and the https front is the only
network path (never port-forward the plain HTTP listener).

Sign-in password: `hermes dashboard password`. Logs:
`journalctl --user -u hermes-gateway`.

<a id="hermes-discord"></a>
### Discord

1. Follow [Discord setup steps 1–4](HERMES-DISCORD.md#1-create-the-discord-application)
   to create, invite, and configure the bot. Keep the gateway service installed
   above rather than installing a second one.
2. For cron or `hermes send` output, set `DISCORD_HOME_CHANNEL` and optionally
   `DISCORD_HOME_CHANNEL_THREAD_ID` in `~/.hermes/.env`.
3. Optional, in `~/.hermes/config.yaml` — channels where it answers without
   an @mention:
   ```yaml
   discord:
     free_response_channels: '<channel id>'
     free_response_auto_thread: true
   ```
4. `systemctl --user restart hermes-gateway.service`, then check
   `hermes gateway status` / `journalctl --user -u hermes-gateway` for the
   Discord connection. Test with `hermes send` or a DM to the bot.

Secrets stay in `~/.hermes/.env` on the host — never in this repo.

## Desktop session (sway)

Wired from `arch/sway/config` → shipped as `~/.config/sway/scripts/` by
post-install.

| Script | What it does |
|---|---|
| `launcher` | Mod+d picker: apps, home files, shell commands, sway windows, calc, web search. `> cmd` runs, `= expr` calc, `web q` search; plain no-match runs as shell. `★` marks apps you have launched before (history) vs plain apps; xfce/thunar/Qt-Assistant and dependency-package demo GUIs are filtered out of the app list (`HIDE_RE` at the top of the script). Description pane is below the full-width list (window 2600×1150, dedicated 20pt font; Mod+d focuses an already-open picker instead of spawning a second one) |
| `sway-keys` | Mod+/ searchable cheat sheet of every sway binding; can run `exec` bindings from the menu |
| `sway-pin` | Mod+Shift+p — floats the original window at its current frame and sticks it to every workspace on the same monitor; no copies or relaunches. Press again (or run `sway-pin unpin` with it focused) to unpin: the window returns to how it looked before pinning (tiled again, or its original float). Pinned windows stay opaque (dim-inactive exempts them) |
| `yt-menu` | Mod+y — YouTube in mpv as a normal tiled window, nudged once toward the video's real aspect (16:9, 4:3; never re-fires, manual resizes stick). Pressing Mod+y again while a player is already up is a silent no-op (gate = its live IPC sockets, so SomaFM's mpv is unaffected; dead sockets sweep themselves). `~/.config/yt-menu/playlists` holds `Name URL` lines (URL = last token; the name may contain spaces) of which exactly one is active (uncommented) and plays directly, shuffled; a menu explaining the state (marked `(commented out)` rows) appears only when 0 or 2+ entries are active. Auth via the default browser's cookies (`xdg-settings`) |
| `stock-quote` | Mod+Shift+y — terminal quote loop: type a ticker + Enter for price/change, day + 52-wk ranges, prev close, 10-day avg volume, mkt cap, P/E, beta, dividend, margins, analyst consensus, last EPS surprise, a news headline; text stays editable for the next lookup, Ctrl+C quits. 60 s disk cache → Finnhub free key (`~/.config/stock-quote/finnhub-key`, required — the only source; no browser fallback, so no chromium and no keyring prompts) |
| `screensaver` | The idle chain's control point: randomized screensaver fish on the UNLOCKED idle path (aquarium / matrix / bonsai / pipes — registry at the top of the script, only installed entries run; auto at 300s, any input dismisses it (never auto-locks); `manual`/`toggle` = Mod+a starts one on demand (input dismisses, never auto-locks; the key toggles it off; keepawake ⚡ blocks starts too), `start-force` = real lock now (Mod+Shift+l), `blank` (screen off 10 min into a lock — ignores `idle-gate` on purpose: a manual lock always gets burn-in protection; the session stays locked, any input wakes the sign-in view), `stop`, `lock`, `should-lock`, `list`. Watcher + follower are systemd-run --user units. Auto paths consult `idle-gate` |
| `idle-gate` / `idle-resume` | Choke points for swayidle timeouts: gate skips while screensaver shouldn't fire (keepawake ⚡ flag, a fullscreen window, or a capture from a REAL source — `*.monitor` captures like cava don't count); resume covers return-to-desk lock-on-input |
| `sway-window` *(helper)* | Shared bin/arch Python module (no extension): maps a tmux client tty or surface pid to its sway window; consumed by `notify-send` and `hermes-follow` |
| `fish-wrapper` *(internal)* | Spawned by the screensaver's foot window — makes the idle fish dismissible by any mouse motion/keypress without ever auto-locking |
| `autotile` | workspace re-arranging on demand only (no daemon): `retile` = Mod+Shift+t applies the row grid / master-stack now, Mod+Shift+e swaps halves. Spawns place themselves via `smart-term` (long-axis pre-split) instead |
| **ghostty** (default terminal) | Mod+Return spawns ghostty via `smart-term`. Clickable URLs: hover with ctrl (outside tmux) or ctrl+shift (inside tmux with `mouse on`) underlines the link, click opens it. Config is a dispatcher in `.config/ghostty/config`: machine-local overrides → `ghostty-base` (shared) → wallust palette (live-reloaded). foot stays installed for the server-based helper windows (launcher, cava, tv, dup) |
| `dim-inactive` | Dims non-focused windows to 85%, restores on focus; Picture-in-Picture overlays stay opaque |
| `pip-toggle` | Mod+Ctrl+p: flips the Picture-in-Picture window between tiled-in-the-grid and floating+sticky overlay (all workspaces); remembers the overlay frame |
| `shot-region` / `shot-full` | Mod+s / Mod+Shift+s screenshots (grim+slurp) → file + clipboard |
| `rec-region` | Mod+Ctrl+s region screen recording (wf-recorder → ~/shots/rec-<ts>.mp4); toggle — same key stops and finalizes the file |
| `sway-session` | Mod+Ctrl+Shift+s / Mod+Ctrl+Shift+r — save / restore open windows across sway restarts and reboots. Save writes every window (app, workspace, geometry, launch argv) to `~/.local/state/sway/session.json`; restore relaunches them on their workspaces — tiled in save order, floats/fullscreen restored exactly, browsers launch once (their own session store reopens tabs/windows), tmux-running foots re-attach, and the exit dialog + sway's shutdown event + a 5-min user timer (`sway-session-save.timer`) keep the snapshot fresh. `restore --dry-run` prints the plan. Preserve-selectively: list app ids (one per line) in `~/.local/state/sway/session-exclude` (launcher excluded by default) |
| `generate-wallpapers` | Regenerates the wallpaper tiles in `~/.config/sway/wallpapers/` — 8 seamless 512px patterns (nebula, truchet, hex-grid, voronoi, reaction-diffusion, fish-scales, halftone, waves). The generated set is saved in the repo at `arch/sway/wallpapers/` |
| `set-wallpaper` | Mod+w (or `set-wallpaper <name>`); persists the choice host-locally to `~/.local/state/sway/wallpaper` (a sway-config include — NOT the repo, so wallpaper changes never dirty the worktree), also mirrors the choice into the SDDM background, then re-themes the desktop via `waylust` |
| `waylust` | Runs automatically from `set-wallpaper` (or directly: `waylust [wallpaper]`) — wallust extracts a palette from the wallpaper and repaints the sway border accent (persisted host-locally to `~/.local/state/sway/accent`, never the repo config), the waybar accents (bar border, focused workspace, clock, mode banners), the foot 16-color palette and the swaylock indicator colors. Needs the `wallust` AUR package; sway/waybar apply live, foot on new windows (the pre-forked server keeps its palette until next login). Files: `arch/wallust/` (config + palette template, linked to `~/.config/wallust`), generated state in `~/.local/state/wallust/` |
| `update-sddm-background` | Run as root: syncs SDDM's login background to the current wallpaper (reads the `~/.local/state/sway/wallpaper` override, falling back to the config default) and accents the greeter's hostname/clock text with the waylust accent |
| `toggle-nightlight` | Mod+n — single toggle for gammastep; writes the state file the waybar module reads. NOT enabled at boot (no sway exec) — the first toggle turns the filter on |
| `starlink` + `arch/starlink-tui/` | (rust TUI) | Live dish dashboard by default (`q`/Ctrl-C to exit): photo-derived dish with twinkling stars and stacked TX/RX graphs. Red `×` marks detected outages; `·` means idle. Session stats show drops, uptime, downtime, and current/last and longest outages. Tracking starts when the dish comes online and pauses on wired. White RX pulses down to a fixed spot on the dish face; cyan TX reflects up at the opposite angle. Each beam gets wider, brighter and faster with its own graph rate and disappears at idle. Only the panel face shimmers. Red means waiting; wired mutes the dish and turns the beams off. Stats include path, SSID, signal, WAN IP, ping and jitter. When Wi-Fi is off, press `w` or run `starlink wifi on` to enable the radio without requesting a WAN switch. A hardware block needs the physical switch. Keys: `s` switch to dish, `b` back to wired with Wi-Fi off, `t` toggle between Starlink and wired, `r` rescan. Deliberately never automatic — no watcher, no failover trigger. Subcommands stay non-interactive: `starlink toggle` and `t` enable Wi-Fi for Starlink and turn it off after Ethernet activates on the way back, preventing other saved networks from autojoining; `starlink on [SECS]` rescans until the dish appears (safe to run before it's powered), connects, then drops wired and verifies the dish WAN; `starlink back` also activates Ethernet before turning Wi-Fi off; `starlink status` shows the route and flags Wi-Fi off. TUI source ships in the kit and builds lazily into `~/.cache/starlink-tui/` on first run (needs cargo) |
| `hermes-follow` | Mod+m toggle or click on the bar's `hermes` banner (left, next to the workspace list). Watches `hermes-*` tmux panes for turn completion or a blocking prompt. The banner turns red for a 3 s grace window before focus switches; the warning and confirmation toasts show the target terminal's `[wN]` when it can be resolved. Events queue. This is a Waybar banner, not a Sway mode, so other bindings stay active. |
| `foot-dup` | Mod+Shift+Return — duplicate the focused foot: same working directory, the foreground process's command line (incl. pipeline members) pre-filled at the prompt, not started |
| `foot-font` | Switch the foot terminal font — `cycle` (bound to Mod+o) or a name prefix (`foot-font iosevka`); appends the mono/CJK/emoji fallback chain |

File browsing: yazi (terminal) via Mod+Shift+f or the `y` fish alias — the
session ships no GUI file manager by design.

## Waybar modules and their helpers

All modules live in `~/dot-files/.config/waybar/config` (JSONC); helpers
are the `exec` targets in `bin/arch/`.

| Helper | Module | Purpose |
|---|---|---|
| `waybar-spark` | `custom/spark-*` | Label + fixed-width value on the bar; hover = rolling chart with a ┄ line at the warn threshold — CPU shows 5-min rolling averages and its alert class gates on the sustained average (Steam games mute it). Alert classes feed `waybar-alerts` |
| `waybar-net-rate` | `custom/net-rate` | Per-interface live throughput — one segment per link with carrier (both ethernet ports, Wi-Fi), dim short names (`eth79`, `wifi`) + colored rate fields (down blue, up purple) with a dim `│` between links when there's more than one; hover = exact byte rates + address per interface |
| `waybar-net-health` | `custom/net-health` | Per-interface gateway latency (whole ms on the bar) + packet-loss quality check (jitter counts toward the warn class but only shows on hover). Each link's segment is colored by its own state — one dead link shows ✗ red without recoloring healthy ones. Probe target = the device's own default-route gateway, else its NM-learned DHCP gateway, else 1.1.1.1 forced via the device. Hover = per-link detail: ip → probe target, loss/avg/jitter, wired link speed or Wi-Fi ssid + signal (`iw`), and the public IP (background-refreshed every 10 min) |
| `waybar-wifi` | `custom/wifi` | Wi-Fi is opt-in: radio off by default (NM persists it; off state = muted `wifi` label). Connected = SSID + signal-strength glyph, hover = full details (channel, BSSID, security, link rate, IPs). Click = fzf picker window (floating `wifi-picker` foot window): opens instantly on the cached scan list with a `scanning…` status header, auto-refreshes when the rescan lands. Controls are header keybinds, not list entries: enter connect · ctrl-d disconnect · ctrl-o Wi-Fi off. PSK prompt is in-window (echo off, 8-63 validated); connect errors print inline in the window, not just as a toast. Hidden on machines without Wi-Fi |
| `waybar-bluetooth` + `waybar-bluetooth-menu` | `custom/bluetooth` | Idle = bluetooth rune + `bt` label (same muted style as the wifi module); connected = device icons. Click = connect/disconnect/scan/pair menu |
| `waybar-media` | `custom/media` | Now-playing prefers the active `yt-menu` playlist, then other players via MPRIS or PipeWire. rinse.fm streams are resolved against the station's schedule API so the bar tracks DJ changes (the player tab's media-session title goes stale). SomaFM supplies its own track metadata. Left-click pauses or resumes the displayed player when controllable; right-click lists sources. |
| `waybar-media-menu` | (media module right-click) | Lists the same sources, including paused players and resumable SomaFM and rinse.fm (a stopped rinse stream stays playable ~1 h — its play action reopens the channel page). Rows without a control connection are display-only. |
| `somafm` + `waybar-somafm-menu` | `custom/somafm` | SomaFM radio control, always on the bar: `▶ <station>` playing, `‖ <station>` paused, bare `somafm` stopped (click play/pause; the now-playing module carries the artist - song). Right-click = channel picker popup, a resident daemon (first open ~0.2 s, later opens ~instant; lives ≤10 min hidden). Channel list cached durably in ~/.cache; listeners/lastPlaying refresh ~1 min from the stations API, the current song comes live off the stream |
| `waybar-calendar` | `clock` click | Month-calendar popup |
| `waybar-nightlight` | `custom/nightlight` | Blue-light filter button (shares state with `toggle-nightlight`) |
| `keepawake` | `custom/keepawake` | ⚡/🌙 idle-inhibit toggle (screensaver + lock + DPMS); resets on logout/reboot |
| `waybar-alerts` | (systemd user `waybar-alerts.service`) | Toasts when spark alert states hold ~5 min; mutes usage alerts while a fullscreen window or Steam game is up |
| `waybar-yubikey` + `yubikey-pin-watch.service` | `custom/yubikey` | 🔒/🔑/🔐 fingerprint-sudo state, contention-aware (probes stand down whenever anything holds the key's hidraw node, so no crossed-channel ykman tracebacks). Entering the blocked state auto-opens a big floating PIN window (`ykman fido access verify-pin`, entry hidden; ~5s detection; 5-min cooldown after a closed window; bar click opens/focuses it, bypassing the cooldown) |

Waybar configs are JSONC — validate by stripping `//` lines before
`json.loads`.

## Audio

| Script | What it does |
|---|---|
| `audio-dev` | Cycle or set the default sink/source through WirePlumber (persists across reboots); waybar VOL right = output device, middle = input source |
| `bt-audio-switch` + `bt-audio-switch.service` | Auto-switches the default output when a Bluetooth sink connects/disconnects; on disconnect it returns to the LAST non-Bluetooth sink in use — including a manual DAC pick made mid-session. State: `~/.local/state/bt-audio-switch/last-wired` |
| `somafm` | SomaFM player CLI: `somafm toggle|stop|vol ±N|watch`, `somafm channel <id>` |
| `cava-spectrogram` | Scrolling heat-map spectrogram (feeds from `cava` raw output); `cspec` alias, `$mod+x` opens it in its own foot window |
| `keepawake` | ⚡/🌙 idle-inhibit toggle. ⚠️ While ON, the AUTO screensaver, auto-lock and DPMS-off chain are inhibited (a manual lock still blanks the screen after 10 min for burn-in protection) — the machine stays unlocked indefinitely; switch it off before walking away. Resets on logout/reboot |

Plexamp (Plex music client) is installed as a user-space x64 AppImage in
`~/.local/plexamp`, seeded by `post-install.sh` from a hash-verified pin
(PLEXAMP_VER/SHA256 there are the first-install seed only). Updates come
from the app's own "Update now" button — the install is user-writable, so
no root and no script; `pinned-update` does not cover it. It launches from
the Plexamp desktop entry.

`~/.config/fish/local.fish` (gitignored) is the place for machine-local
audio or other overrides.

## Game streaming (Sunshine + Moonlight)

Sunshine runs as the systemd user unit `app-dev.lizardbyte.app.Sunshine`;
its `global_prep_cmd` calls one script for every client (MacBook
Moonlight included):

| Command | What it does |
|---|---|
| `sunshine-prep connect` | Wakes the DPMS-off display; snapshots the listening state (default sink + per-sink mutes) for the session; guards the default sink — Sunshine swaps it onto its virtual sink at every client connect, the guard flips it straight back (desk audio never leaves; mute the stream at the client) |
| `sunshine-prep disconnect` | Restores that snapshot (default sink + mutes — audio comes home to the host), pauses all MPRIS players when *disconnect silence* is on, then locks the session — EXCEPT when the desktop is extended to the TV (a `HEADLESS-*` output or a capture override exists): ending a couch session must not lock the desk |
| `sunshine-prep quiet on\|off\|toggle\|status` | The disconnect-silence option — sticky across reboots (marker in `~/.local/state/`); skipped while extended to the TV. Moonlight's connect emits a spurious disconnect during negotiation, so with the option ON a TV connect would otherwise pause desk playback. See the script header for the what-no-MPRIS caveat |

The host keeps playing locally during a stream (Sunshine only taps the
sink monitor) — the disconnect restore is what puts things back.

For an existing install, `post-install.sh` migrates the old `sunshine-prep`
paths without replacing other prep commands. If updating only the checkout,
change the saved connect and disconnect commands in Sunshine to use
`~/bin/arch/sunshine-prep`, then restart Sunshine.

### TV (Google TV on the LAN)

`bin/tv` drives the living-room Google TV (Moonlight Android TV app from the
Play Store, paired once via the PIN at Sunshine's web UI). The Cast protocol
has no Linux desktop-mirroring sender and Google TV does not speak Miracast —
Moonlight is the only path. Override the TV's mDNS friendly name with
`$TV_NAME` (default `Den TV`).

| Command | What it does |
|---|---|
| `tv status` | Sunshine state, capture target, headless outputs, TV mDNS presence |
| `tv wake` | Wake-on-LAN the TV (TCL standby is shallow; ~15-20 s) |
| `tv mirror` | Restore default capture (the real monitor) and wake the TV — Moonlight shows the whole desktop |
| `tv extend [WxH@R] [ws...]` | Add/reuse a headless sway output (default `3840x2160@60Hz`) beside the monitor, aim Sunshine's capture at it, bind the named workspaces to it (the TV shows ONLY that output — a second screen with its own workspace series), and open `btm` fullscreen on it (workspace `tv:stats`) — a live resource wall the moment the stream connects |
| `tv off` | Unplug headless outputs and restore default capture |
| `tv stats` | Focus the TV's btm dashboard (`tv:stats`), launching it on the TV output when extended but missing — the `$mod+0` binding |
| `tv ws <name>` | Context-sensitive TV workspace: from the desktop, move the focused window there (created + bound to the TV output on first use, so it always appears on the TV); from the TV, switch to it — the `$mod+Ctrl+1..9` bindings |
| `tv yt <name\|url\|id>...` | Wake the TV if the cast endpoint is asleep, open YouTube on it, play the first stream and queue the rest. Names resolve from `bin/tv-streams` (the NSF 24/7 cams: spacecoast, starbase, mcgregor); URLs and raw video ids work too. Casting is pychromecast over the Cast protocol (pacman `python-pychromecast`, or a self-bootstrapped venv in `~/.cache/tv/castenv`) — nothing to pair, works while Moonlight is idle |
| `lock-screen` | Lock the session from anywhere (Discord / Hermes mobile / cron / SSH) — funnels into the guarded Mod+Shift+L path; say `lock` to the agent on any surface and it runs this |

Extend writes an `output_name = ...` line into the host-local
`~/.config/sunshine/sunshine.conf` and restarts the unit (sunshine 2026.914
has no env override for config keys; restarting drops any active Moonlight
session, so switch modes between sessions).

## tmux tooling

Prefix `C-a`; the tmux-side bindings are in
[KEYBOARD.md](KEYBOARD.md#terminal-multiplexer--tmux).

| Script | What it does |
|---|---|
| `tmux-sessionizer` (`C-a f`) | Fuzzy-pick a project dir → create/attach its session |
| `tmux-agent-state` | Classifies hermes/codex panes (working / needs you / idle) — codex from its TUI title run-state, hermes from screen content — and sets pane/window options driving the state-coloured pane borders, window-entry colours and the agent "needs you" desktop notification; sweep runs from the status bar every interval, and "needs you" is sticky until the agent starts a new turn or closes (a fresh pane's startup screen never alerts — hermes prompts only go sticky-waiting after a real turn ran) |
| `tmux-agents` (`C-a A`) | Multi-agent session: agent pane + comparison grid + git + monitor + debug windows |
| `tmux-fit-layout` | client-attached hook: fit the agents grid to laptop vs external width |
| `tmux-worktree` (`C-a W`) | Git worktree for a branch + its own agents session |
| `tmux-git-status` | Status-bar git: branch, ahead/behind, dirty, loud conflict warning |
| `tmux-status-health` | Status-bar problem segment: `! N dead pane` (exited panes) / `! N failed unit` (systemd, system + user scope); empty when healthy |
| `notify-send` | Wrapper (shadows `/usr/bin` via PATH): prefixes notification bodies with the caller's `[wN]` workspace — resolved from ancestor pids in the sway tree, or for tmux panes via `$TMUX` → session client pty → window. Best-effort, fails open (untagged) for windowless daemons |
| `tai` | Standalone project-centric agentic tmux sessions (per-harness named); agent/monitor/ops panes use `remain-on-exit failed`: a crash (nonzero exit) freezes the pane with scrollback and raises `! N dead pane` in the status bar, while a clean exit (Ctrl+C/Ctrl+D/harness quit) closes the pane and its window — nothing auto-respawns; bring a harness back with `ctrl+a e` |
| `tai-hermes` | hermes launcher — the start command of `tai` hermes agent panes: starts a fresh chat by default (conversations stay live by keeping the tmux pane open); `tai-hermes --resume` opts into the old behavior of resuming the project's latest hermes session. Auto-resume stopped being the default because the grid's two agent panes raced for the same conversation and the loser died frozen on a SESSION_NOT_OWNED refusal (Dec 2026) |
| `tai-monitor` | Lazygit monitor pane for `tai` sessions (in-pane menu: btop, network log, lazydocker, `tai-ops`) |
| `tai-ops` | Passive dev-environment watcher pane: failed services, error-priority journal (10 min), running containers; `TAI_OPS_INTERVAL` sets the refresh |
| `tai-relayout` | Re-applies `tai` window proportions after resize (window-resized hook) |
| `tai-dup-split` (`C-a \|` / `C-a _`) | Split by duplicating the focused pane: same start command + cwd (agent panes relaunch the harness) |

## Shell (fish)

Functions in `~/.config/fish/functions/`.

| Function | What it does |
|---|---|
| `cmdgen` (`Ctrl+G`) | Replace the command line with a Hermes-generated shell command |
| `bt-scan` (+ `__bt_*` helpers) | Scan nearby Bluetooth devices: vendor, UUIDs, signal bars |
| `bt-watch` | Live signal strength for one Bluetooth device |
| `dotfiles-lint` | Run the dot-files CI lint suite locally (shellcheck/fish -n/Brewfile/actionlint/gitleaks) |
| `fish_prompt` | Custom prompt; failed commands are logged to `failed_history` by the postexec hook in config.fish |
| `ssh-load` | Add the default SSH keys to the agent (skips keys already held; keychain-backed on macOS; also run by `install`) |
| `tmux-quit` | Show the panes of a tmux session (default: the current one), confirm, then kill that session |

Default fzf bindings (Ctrl+T / Ctrl+R / Alt+C) come from `fzf --fish`,
sourced in the interactive block.

## AI / model tooling

| Script | What it does |
|---|---|
| `llama-router.service` (user unit) | llama.cpp router — default local LLM runtime. One OpenAI endpoint (`127.0.0.1:8080/v1`) serving the GGUFs named in `arch/llama/models.ini` (preset symlinked to `~/.config/llama.cpp/models.ini`); loads models on demand from `~/models/llama.cpp`, one resident at a time. Agents pick models by the preset ids. GGUFs are not pulled by post-install — run `llama-pull` |
| `llama-pull` | Download the kit's llama.cpp model set (`arch/llama/models.txt` — the single source of truth, mirrored by `models.ini` presets) into `~/models/llama.cpp`; resumable, skips files already present. `--list` reports, `--only=ID` restricts. Sources: Hugging Face repos and the ollama registry (no ollama client needed) |
| `host-backup` | Gzip the machine's private, kit-untracked state (SSH keys, pi auth, acme.sh account, Sunshine pairings, YubiKey mapping, CF token, sway theme, drives.tsv) to `~/host-backup-<ts>.tar.gz`; restore with `sudo tar -xzf <archive> -C /`. `--list` inventories, `--no-ssh` omits keys. Pairs with `hermes-backup` (Hermes home) — together they carry a reinstall |
| `acme-renew.service` + `.timer` (user units) | Daily acme.sh renewal check for certs minted on this host for OTHER machines (e.g. the NAS); enabled by post-install only when `~/.acme.sh` exists — the acme.sh account state is host-local (in `host-backup`) |
| `lmstudio-sync` | Sync the shared LM Studio model set across machines over HTTP |
| `lmstudio-catalog.py` | Staff-picks + Hugging Face catalog browser, RAM-aware |

## System maintenance

| Script / unit | What it does |
|---|---|
| `check-updates` + `check-updates.service`/`.timer` | Weekly (Fri noon, persistent) user-timer check: pacman repos + AUR (`[aur]`-tagged) + device firmware (fwupdmgr) + Arch news since the last run → desktop notification (units in `arch/systemd/user/`; `--dry-run` prints instead of notifying) |
| `pkg-drift` | Explicit packages missing from `packages/*.txt` (allowlist-aware). Interactive triage (`-i`: backfill / allowlist / queue a printed `sudo pacman -Rns`), report mode, `--json` for agents. Allowlist: `bin/arch/pkg-drift.allowlist` |
| `smartd` (enabled by post-install) | SMART self-tests: short daily 02:00, long Mondays 06:00; results in `journalctl -u smartd` |
| `mem-watch` + `.service`/`.timer` | Every 2 min: swap ≥ 60% → one mako warning with the top 3 consumers; click opens `mem-purge` in foot. Re-arms below 30% (`MEM_WATCH_WARN`/`MEM_WATCH_REARM` override; oomd is the backstop) |
| `mem-purge` | Interactive killer for memory hogs: fzf multi-select by RSS/swap → TERM, 3s, KILL; reports memory freed. Session-critical processes are protected. `--list` for a read-only top-15, `--btop` opens btop pre-filtered on the top offender |
| `check-updates-notify` | The notification half (mako click target) |
| `sys-update` | One-stop update terminal — `paru -Syu` (repos + AUR), `mise up` toolchains, then `pinned-update` covers the pinned apps (Sunshine; sudo prompts inside); also the notification's click action |
| `pinned-update` | Pinned release-asset apps (Sunshine pkg): `check` (exit 1 = stale), `verify` (installed artifacts vs the post-install.sh pins), `apply` (root: download from the vendor channel, sha-verify what it downloaded, install, bump the pins in post-install.sh — `git diff` is the audit trail). Plexamp is NOT covered — it lives in `~/.local/plexamp` and self-updates in-app |
| `update-server` | Purge packages marked for uninstall. ⚠️ Uninstalls packages — check `packages/` before running |
| `ssh-hosts` | List hosts from `~/.ssh/config` |
| `pacman.conf` tuning | `ParallelDownloads=10` (set by post-install) |
| `sudo local-drives` | Data-disk automount: `template` (once) writes `/etc/dot-files/drives.tsv` from the attached disks — host-local, NEVER committed; edit rows (add/replace/remove a drive) and re-run `apply`. fstab changes live in a managed block; Windows disks are excluded by the BitLocker rule. Setup is opt-in: once the tsv exists, post-install never touches it again |
| `sudo hibernate-setup` | Enable hibernation (idempotent): dedicated `/swap` subvol + RAM+8G swapfile (zram cannot hold a hibernation image), fstab, mkinitcpio `resume` hook, systemd-boot `resume=`/`resume_offset=` params, and a system-sleep hook that parks zram during hibernate so the image lands on the swapfile deterministically. Never hibernates by itself — test with `sudo systemctl hibernate`. Size override: `sudo HIBERNATE_SWAP_GB=48 hibernate-setup`. Wired by post-install on future installs |

## Everything else in `bin/` (portable one-off utilities)

| Script | What it does |
|---|---|
| `apt-gpg KEY` | Add an apt GPG key (Debian/Ubuntu machines) |
| `bin` | Decimal → binary (`bin 16`) |
| `compressibility` | gzip/bz2-compressed size of files, dirs, or stdin |
| `git-top-contributors` | Contributors by commit count |
| `grep-rails PATTERN` | Rails-tree grep (app/config/lib/spec) |
| `hex2int` | Hex → integer |
| `oldest-line` | Find the oldest changed line in a repo |
| `opnsense-backup` | Pull the newest OPNsense config revision via the API and write it to the NAS share only when its sha256 changed; needs `~/.config/opnsense-backup.env` (API key/secret) and the nas-backup mount |
| `osx-restart-dock/finder/menubar` | macOS UI restarts |
| `password` | Random password generator (Ruby) |
| `plan` / `weekly-plan` | Open today's / this week's `~/plan/MM-DD-YY.plan` note |
| `note` | Persistent scratchpad: `note` opens `~/notes/scratch.md` in `$EDITOR` (content survives close/reopen; a dated divider is added once per day); `-a [tag]` archives it to `~/notes/archive/` and starts fresh, `-o [tag]` / `-l` / `-r [tag]` reopen / list / restore archives. Notes live outside the repo on purpose |
| `sentry-user-ids` | Flatten a CSV id column to a comma-joined list |
| `load-ocaml` | macOS opam init helper |
