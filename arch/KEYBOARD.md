# Keyboard shortcuts — arch-desktop

A cheat sheet of every keyboard shortcut configured on this machine
(arch-desktop, sway). Saved for reference when re-learning the setup on a new
box or building a YubiKey-style cheat sheet for another host.

Derived from the configs that own these bindings, in this order of authority:
- Desktop: `arch/sway/config` (installed to `~/.config/sway/config`)
- Terminal multiplexer: `.tmux.conf`
- Shell: `.config/fish/config.fish`
- Editor: `.config/nvim/init.lua` (this file is the live config; `.vimrc`
  mirrors the core on other machines)
- fzf: defaults from `fzf --fish`, sourced in the fish interactive block

A searchable in-session copy of the sway half lives at `$mod+slash`
(`bin/arch/sway-keys`). If you edit the configs, re-sync this file — nothing in CI
checks it.

Mod key throughout: `$mod = Mod4` (Super / Windows key).

## Desktop — sway

`$mod` = Super. All from `arch/sway/config`.

### Apps & launcher

| Keys | Action |
|---|---|
| `$mod+Return` | foot terminal, placed before it renders: splits the focused window along its long axis (wide → beside, tall → below), so the new foot is born in its final tile — no slivers, no jumping (`arch/sway/scripts/smart-term`) |
| `$mod+Shift+Return` | duplicate the focused foot: same cwd, foreground process pre-filled at the prompt — Enter runs it; the duplicate also pre-splits along the long axis (`bin/arch/foot-dup`) |
| `$mod+i` | Firefox (`$mod+b` is taken by i3-standard `splith`) |
| `$mod+d` | launcher — fzf app/file/command picker (floating foot) |
| `$mod+p` | clipboard picker (cliphist → wofi → paste) |
| `$mod+Shift+n` | notes scratchpad — floating foot window running `note` (`~/notes/scratch.md` in `$EDITOR`); press again to focus the open one |
| `$mod+c` | cava audio visualizer in a foot window; pressing it again focuses the open one |
| `$mod+a` | screensaver toggle — randomized fish fullscreen (bypasses the fullscreen/mic gate; keepawake ⚡ blocks starts); press again to dismiss it, no locking; the machine locks after 10 idle minutes as usual |
| `$mod+x` | spectrogram — the scrolling heat-map visualizer (`cava -p config-raw \| cava-spectrogram`) in a foot window; pressing it again focuses the open one |
| `$mod+y` | YouTube: mpv as a normal tiled window (one-shot nudge toward the video's aspect); the single active entry in `~/.config/yt-menu/playlists` plays straight away (shuffled), menu only when 0 or 2+ are active (`bin/arch/yt-menu`; cookies from the default browser) |
| `$mod+Shift+y` | Stock ticker lookup: foot running `bin/stock-quote` — type a ticker (any case), Enter shows the quote, metrics, analyst + earnings summary and a news headline; edit text and Enter again, Ctrl+C quits. Finnhub free key (`~/.config/stock-quote/finnhub-key`) required — finnhub only, no browser fallback |
| `$mod+Shift+f` | file manager — yazi in its own foot window (`y` alias in fish too) |
| `$mod+slash` | searchable keybinding cheat sheet (`bin/arch/sway-keys`) |
| `$mod+o` | switch foot terminal font (cycles JetBrainsMono ↔ Iosevka; applies to new windows) |
| `$mod+Shift+r` | reload sway config in place |

### Workspaces (dwm tags → 1..9)

| Keys | Action |
|---|---|
| `$mod+1..9` | switch to workspace N |
| `$mod+Shift+1..9` | move focused window to workspace N |
| `$mod+0` | TV stats dashboard (`tv:stats`, fullscreen btm): focuses it, launching it on the TV output when the TV is extended but btm is not yet up; toast when the TV isn't extended (`bin/tv stats`) |
| `$mod+Ctrl+1..9` | context-sensitive TV workspace (`bin/tv ws tv:N`): from the desktop, move the focused window to `tv:N` on the TV output (created and bound there on first use); from the TV (Moonlight keyboard), switch to `tv:N` |

Workspace 9 hosts Steam Big Picture (games); `$mod+1..8` always shows the
desktop back.

### TV — second screen (`bin/tv`, Moonlight over Sunshine)

| Keys | Action |
|---|---|
| `$mod+Ctrl+o` | extend the desktop to the TV as a second output with its own `tv:*` workspaces and the btm dashboard (idempotent — reuses the headless output); whole-desktop mirroring instead: `tv mirror` from a terminal |
| `$mod+Ctrl+Shift+o` | tear the TV output down; its windows migrate back to the desktop and Sunshine's capture returns to the default pick |

### Focus & movement (vim muscle memory)

| Keys | Action |
|---|---|
| `$mod+j` / `$mod+k` | focus down / up |
| `$mod+Left` / `$mod+Right` | focus left / right |
| `$mod+Shift+j` / `$mod+Shift+k` | move window down / up |
| `$mod+Shift+Left` / `$mod+Shift+Right` | move window left / right |
| `$mod+Tab` | toggle focus tiling ↔ floating layer |
Moving windows between tiles: `$mod+Shift+<direction>` picks up the focused
window and inserts it next to the neighboring one — inside a column/row that
reorders it past the neighbor (swap positions), across a column/row it moves
it into that group (and can drop it inside the neighbor column/row). Move it
repeatedly in the same direction to travel; nothing re-arranges itself after
that — your manual layout is final (opening/closing a window never rebuilds
it). Group layouts are opt-in: `$mod+Shift+t` applies the row grid now.


### Layout & resize

| Keys | Action |
|---|---|
| `$mod+b` / `$mod+v` | split horizontally (right) / vertically (below) |
| `$mod+h` / `$mod+l` | quick-nudge resize: shrink / grow width 40 px |
| `$mod+e` | toggle split ↔ tabbed layout |
| `$mod+a` | no layout-daemon split binding here (spawn-time smart splits handle placement, `$mod+Shift+t` re-grids a workspace on demand); as an APP binding, `$mod+a` toggles the screensaver (see Apps) |
| `$mod+t` | workspace layout: tabbed |
| `$mod+u` | workspace layout: stacking (`$mod+s` is screenshot) |
| `$mod+g` | workspace layout: back to plain tiling (splith) |
| `$mod+Shift+t` | re-arrange now, same rules as autotile (one-shot) |
| `$mod+Shift+e` | swap the two halves/thirds of the focused workspace (browser jumps to the other side, sizes kept) |
| `$mod+r` | enter resize mode (dimensions shown in waybar) |

Resize mode (`$mod+r`, exits with Return / Escape / `$mod+r`):

| Keys | Action |
|---|---|
| `h` / `l` | shrink / grow width 20 px |
| `j` / `k` | grow / shrink height 20 px |
| `y` / `u` / `b` / `n` | diagonal: up-left / up-right / down-left / down-right, 20 px on both axes |
| arrows | same, arrow keys |

### Scratchpad

| Keys | Action |
|---|---|
| `$mod+Shift+minus` | hide focused window to scratchpad |
| `$mod+minus` | show / cycle scratchpad windows |

### Windows & session

| Keys | Action |
|---|---|
| `$mod+space` | toggle floating |
| `$mod+f` | fullscreen toggle |
| `$mod+q` (or `$mod+Shift+c`) | close window |
| `$mod+Shift+q` | swaynag confirmation → saves the window snapshot, then exits sway |
| `$mod+Ctrl+Shift+s` | save the window snapshot (`sway-session save`) — also auto-run on sway shutdown and every 5 min by a user timer |
| `$mod+Ctrl+Shift+r` | restore the saved windows onto their workspaces (`sway-session restore`) — after a reboot/relogin; browsers reopen their own tabs |
| `$mod+Shift+l` | lock now — sign-in view immediately; screen blanks after 10 minutes of no input (session stays locked); any input wakes the sign-in view |
| `$mod+Shift+p` | toggle pinning the focused window at its current position/size across workspaces on its monitor; pressing again restores how it looked before pinning (tiled again, or its original float) |
| `$mod+Ctrl+p` | Picture-in-Picture toggle (works from anywhere, targets the PiP window by title): tiled in the grid ↔ floating overlay stuck to every workspace at its last size, docked bottom-right |
| Left-drag the border of a floating window | resize by the edge or corner; floating borders are 12 px wide |
| Mod + left-drag / right-drag inside a floating window | move / resize without aiming for the border |

### Screenshots & media

| Keys | Action |
|---|---|
| `$mod+s` | screenshot: pick region (grim+slurp → file + clipboard) |
| `$mod+Shift+s` | screenshot: full screen |
| `$mod+Ctrl+s` | screen recording: pick region (wf-recorder → ~/shots/rec-<ts>.mp4); same key stops and finalizes the file |
| `$mod+Next` (PgDn) | playerctl play/pause |
| `$mod+Prior` (PgUp) | playerctl next track |
| `XF86AudioRaiseVolume` / `Lower` / `Mute` | volume +5% / −5% / toggle mute |
| `XF86MonBrightnessUp` / `Down` | brightness +5% / −5% |
| `$mod+n` | toggle night light (gammastep) — same toggle as the bar icon; off at boot, first press enables it |
| `$mod+w` | pick a wallpaper interactively (`set-wallpaper`) |
| `$mod+m` | toggle hermes-follow: while armed, a hermes turn finishing flashes a toast and shows the bar banner in red for 3 s, then pulls focus to its window (completions queue) |

## Terminal multiplexer — tmux

Prefix is `C-a` (from `.tmux.conf`). `C-a C-a` = last window; `C-a a` = send
the prefix through to a nested tmux (or a CLI like Claude Code).

| Keys | Action |
|---|---|
| `C-a r` | reload tmux config |
| `C-a \|` | duplicate focused pane left/right (same command + cwd) |
| `C-a _` | duplicate focused pane top/bottom (same command + cwd) |
| `C-a c` | new window (in current directory) |
| `C-a h j k l` | move focus left / down / up / right |
| `C-a H J K L` | resize pane 5 cells (repeatable) |
| `C-a f` | tmux-sessionizer — pick/attach a project session |
| `C-a s` | browse recent sessions with a live pane preview. Enter switches. |
| `C-a Backspace` | switch straight back to the last session |
| `C-a C-f` | fuzzy-search pane titles and visible text across tmux sessions, then jump to the selected pane |
| `C-a A` | tmux-agents — multi-agent layout for current directory |
| `C-a e` | switch the focused pane's program (menu: claude/opencode/gemini/grok/hermes, plus monitor/ops — also respawns a dead pane) |
| `C-a G` / `M` / `D` | jump to git / monitor / debug window |
| `C-a W` | open a git worktree + its own agents session |
| `C-a T` / `V` | layout: tiled grid / main-vertical stack |
| copy mode: `v` `V` `C-v` `y` | start selection / select line / rectangle toggle / yank (system clipboard) |
| mouse drag (no Shift) | selects in-pane; release copies to system clipboard |

Notes: mouse is on; base-index 1 everywhere; Shift+Enter passes through to
Claude Code (allow-passthrough).

## Shell — fish

Only one custom binding; everything else is stock fish + integrations
(from `.config/fish/config.fish`):

| Keys | Action |
|---|---|
| `Ctrl+G` | cmdgen — turn English on the command line into a shell command (Hermes) |
| `Ctrl+T` | fzf: insert selected file path (fd-based) |
| `Ctrl+R` | fzf: history search |
| `Alt+C` | fzf: cd into a selected directory |

Scrollback/clipboards are terminal-level: foot handles scrollback with its
defaults (Shift+PgUp/PgDn), and selecting text in any terminal lands on the
system clipboard (copy-on-select listener ≠ nothing to press). Git and
command shorthand is abbreviations (`gst`, `gco`, `ts`, …), not keys — see
the config's "Abbreviations" section.

## Editor — Neovim

Leader is `,` (from `.config/nvim/init.lua`). Only mappings that differ from
default Vim/Neovim behavior are listed.

### Editing & navigation

| Keys | Action |
|---|---|
| `;` | acts like `:` (muscle memory) |
| `,space` | clear search highlights |
| `Ctrl+h/j/k/l` | move between splits |
| `]q` / `[q` | next / previous quickfix entry |
| `]d` / `[d` | next / previous diagnostic |
| `,dl` | diagnostics → location list |
| `C-/` | toggle bottom terminal split (insert mode too) |

### Git (gitsigns + fugitive)

| Keys | Action |
|---|---|
| `]h` / `[h` | next / previous hunk |
| `,hs` / `,hr` | stage / reset hunk |
| `,hp` / `,hb` | preview hunk / full blame line |
| `,tb` | toggle inline line blame |
| `,hd` | diff this file |
| `,gs` / `,gd` | fugitive `:Git` status / vertical diff |

### Finder (fzf-lua)

| Keys | Action |
|---|---|
| `,ff` / `,fg` / `,fb` / `,fh` | files / live grep / buffers / help tags |
| `,gf` / `,gt` / `,gc` / `,gb` | git files / status / commits / buffer commits |
| `,f` | format buffer or selection (conform; format-on-save is off) |

## Not configured (on purpose)

- foot terminal: no custom key bindings
- Firefox/swaylock/mako: stock keybindings
- Moonlight client (on the laptop) — its shortcuts live there,
  not on this machine
