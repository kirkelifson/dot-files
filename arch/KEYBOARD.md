# Keyboard shortcuts — Arch desktop

`Mod` = Super (Mod4). [Sway config](sway/config) owns desktop bindings;
`Mod+/` opens the searchable picker. See [the tool guide](USAGE.md) for
helper behavior and limitations. Application shortcuts are separate below.

## Desktop — Sway

### Apps and launcher

| Keys | Action |
|---|---|
| `Mod+Return` | Open foot, splitting the focused tile along its long axis |
| `Mod+Shift+Return` | Duplicate foot in the same directory; inspect the prefilled command before pressing Enter |
| `Mod+i` / `Mod+d` | Firefox / launcher (apps, files, commands, windows, calculator and web search) |
| `Mod+p` | Pick a cliphist item with wofi and **copy** it; paste separately |
| `Mod+Shift+n` | Open or focus the `note` scratchpad |
| `Mod+Shift+m` | Open or focus the mako notification history (read-only, full bodies) |
| `Mod+c` / `Mod+x` | cava / scrolling spectrogram |
| `Mod+a` | Toggle an **unlocked** screensaver; keepawake blocks starts |
| `Mod+y` / `Mod+Shift+y` | YouTube in mpv / Finnhub quote prompt (key required; quotes can be stale) |
| `Mod+Shift+f` | yazi file manager |
| `Mod+/` | Search Sway bindings |
| `Mod+o` | Cycle JetBrainsMono / Iosevka for new foot windows; edits the linked `foot.ini` |
| `Mod+Shift+r` | Reload Sway config |

### Workspaces and TV

| Keys | Action |
|---|---|
| `Mod+1…9` / `Mod+Shift+1…9` | Switch to a numbered workspace / move the focused window there. Steam client windows are assigned to 9. |
| `Mod+0` | Focus or launch the fullscreen `btm` dashboard on `tv:stats` while extended |
| `Mod+Ctrl+1…9` | From the desk, send the focused window to `tv:N`; from the TV, switch to it |
| `Mod+Ctrl+o` | `tv extend`: create or reuse the first headless output and change Sunshine capture |
| `Mod+Ctrl+Shift+o` | `tv off`: unplug **all** headless outputs and clear the capture override |

Check [TV side effects](USAGE.md#tv) before switching modes. A capture
change can disconnect Moonlight; fullscreen TV windows can inhibit auto-lock.

### Focus, layout and resize

| Keys | Action |
|---|---|
| `Mod+Left/Right` / `Mod+j/k` | Focus left/right / down/up; add Shift to move the window instead |
| `Mod+Tab` | Switch focus between tiled and floating layers |
| `Mod+b` / `Mod+v` | Split horizontally (right) / vertically (below) |
| `Mod+h` / `Mod+l` | Shrink / grow width by 40 px |
| `Mod+e` | Toggle split / tabbed layout |
| `Mod+t` / `Mod+u` / `Mod+g` | Tabbed / stacking / horizontal split |
| `Mod+Shift+t` / `Mod+Shift+e` | One-shot retile / swap workspace groups |
| `Mod+r` | Enter resize mode |
| `Mod+Shift+-` / `Mod+-` | Hide to scratchpad / show or cycle scratchpad windows |

In resize mode, `h/l` shrink/grow width, `j/k` grow/shrink height, and the
arrow keys do the same in 20 px steps. `y/u/b/n` adjust both axes (upper
left/right, lower left/right). Return, Escape or `Mod+r` exits.

### Windows and session

| Keys | Action |
|---|---|
| `Mod+Space` / `Mod+f` | Toggle floating / fullscreen |
| `Mod+q` or `Mod+Shift+c` | Close window |
| `Mod+Shift+q` | Confirm exit; attempts a snapshot, then exits even if saving fails |
| `Mod+Ctrl+Shift+s` / `Mod+Ctrl+Shift+r` | Save / relaunch the [session snapshot](USAGE.md#session-snapshots); not an exact restore |
| `Mod+Shift+l` | **Lock now** with swaylock, bypassing the [idle gate](USAGE.md#idle-and-locking) |
| `Mod+Shift+p` | Pin/unpin the focused window across workspaces on its monitor |
| `Mod+Ctrl+p` | Toggle Picture-in-Picture between a tile and sticky floating overlay |
| Drag floating border / `Mod` + left or right drag | Resize from border / move or resize inside the window |

### Capture, media and appearance

| Keys | Action |
|---|---|
| `Mod+s` / `Mod+Shift+s` | Region / full screenshot to file and clipboard |
| `Mod+Ctrl+s` | Start region recording with wf-recorder; press again to stop |
| `Mod+PgDn` / `Mod+PgUp` | Play/pause / next track |
| `XF86AudioRaiseVolume` / `XF86AudioLowerVolume` / `XF86AudioMute` | Raise / lower by 5 / toggle mute |
| `XF86MonBrightnessUp` / `XF86MonBrightnessDown` | Brightness ±5% |
| `Mod+n` / `Mod+w` | Toggle gammastep / pick wallpaper |
| `Mod+m` | Toggle Hermes follow: queued alerts can switch focus after a warning |

## Terminal multiplexer — tmux

Use the [tmux cheat sheet](../TMUX.md) for the `Ctrl+a` prefix, Alt shortcuts,
splitting, copy mode, plugins and agent menus. `Ctrl+a A` runs `tmux-agents`;
[`tai`](../README.md#project-sessions) is a separate command.

## Shell — Fish

[Interactive Fish config](../.config/fish/config.fish) binds `Ctrl+G` to
`cmdgen` when Hermes is available. Review generated commands before running
them. With `fzf --fish` support, `Ctrl+T` inserts a path, `Ctrl+R` searches
history and `Alt+C` changes directory. Sway mirrors primary selections to
the clipboard using `wl-paste`; tmux has its own copy bindings.

## Editor — Neovim

[Neovim config](../.config/nvim/init.lua) uses `,` as leader. Plugin and LSP
bindings depend on the relevant integration being available for the buffer.

| Keys | Action |
|---|---|
| `;` / `,Space` | Command line / clear search highlights |
| `Ctrl+h/j/k/l` | Move between splits |
| `]q` / `[q` | Next / previous quickfix entry |
| `]d` / `[d` / `,dl` | Next / previous diagnostic / diagnostics to location list |
| `Ctrl+/` | Toggle terminal from normal or terminal mode |
| `Esc` in terminal mode | Leave terminal input mode |
| `gd` / `gD` / `K` | Definition / declaration / hover |
| `grr` / `grn` / `gra` | References / rename / code action |
| `]h` / `[h` | Next / previous hunk |
| `,hs` / `,hr` / `,hp` | Stage / reset / preview hunk |
| `,hb` / `,tb` / `,hd` | Full blame line / toggle inline blame / diff file |
| `,gs` / `,gd` | Fugitive status / vertical diff |
| `,ff` / `,fg` / `,fb` / `,fh` | Files / live grep / buffers / help tags |
| `,gf` / `,gt` / `,gc` / `,gb` | Git files / status / commits / buffer commits |
| `,f` | Format buffer or selection on demand |
