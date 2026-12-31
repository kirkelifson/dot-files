# tmux cheat sheet

Prefix: **Ctrl+a** (`C-a`), then release and press the next key. `M-` means
Alt/Meta. [`.tmux.conf`](.tmux.conf) starts windows and panes at 1, renumbers
windows and enables the mouse. Helpers must be on the tmux server's PATH.
Use `C-a ?` to see the bindings actually loaded, including plugins.

## Custom bindings

| Keys | Action |
|---|---|
| Alt + arrows | Focus a pane without the prefix |
| `M-1` … `M-9`, `M-Tab` | Select window by number, or next window |
| `C-a C-a` / `C-a a` | Last window / send the prefix through (nested tmux) |
| `C-a r` / `C-a R` | Reload config / reload and run `tmux-fit-layout` |
| `C-a h/j/k/l` | Focus left/down/up/right (repeatable) |
| `C-a H/J/K/L` | Resize 5 cells in that direction (repeatable) |
| `C-a \|` / `C-a _` | Split beside / below, re-running the pane's **start command** in its current directory. A shell gets another shell, not a copy of its foreground job. |
| `C-a -` | Plain split below (no duplicate command) |
| `C-a c` | New window in this pane's directory |
| `C-a B` | Break pane into a window without following it (`!` follows) |
| `C-a f` | Run `tmux-sessionizer` in a new window to pick a project |
| `C-a s` / `C-a Backspace` | Preview recent sessions and switch / return to the last session |
| `C-a C-f` | Search pane titles and visible text across sessions, then jump |
| `C-a A` | Create or attach the current directory's [`tmux-agents`](bin/tmux-agents) session (`agent`, `agents`, `git`, `monitor`, `debug` windows) |
| `C-a e` | Switch Agent menu: Claude, OpenCode, Gemini, Grok, Hermes, monitor or ops. **Kills the old process** (`respawn-pane -k`); also revives dead panes. |
| `C-a G` / `C-a M` / `C-a D` | Select an existing `git` / `monitor` / `debug` window by name |
| `C-a W` | Create or reuse a branch worktree and open its `tmux-agents` session |
| `C-a T` / `C-a V` | Tile the current window / main pane with a vertical stack |

On attach, [`tmux-fit-layout`](bin/tmux-fit-layout) targets only the `agents`
window of `*-agents` sessions: tiled at 180 columns or wider, main-vertical
otherwise. [`tai`](README.md#project-sessions) is a separate shell command
with its own single-window layout and resize hook.

## Built-in shortcuts

After `C-a`:

| Key | Action |
|---|---|
| `"` / `%` | Plain split below / beside |
| `1` … `9`, `n` / `p` | Window by number, next / previous |
| `o` / `;` / `q` | Next pane / last pane / show pane numbers |
| `z` / `Space` | Zoom pane / cycle layouts |
| `{` / `}` / `!` | Swap pane with previous / next, or break into a new window |
| `x` / `&` | Kill pane / window (confirm) |
| `,` / `$` / `w` | Rename window / session, or show tree |
| `d` | Detach without ending the session |
| `[` / `]` | Enter copy mode / paste tmux buffer |

## Copy mode

`v` starts a selection, `V` selects a line, `Ctrl+v` toggles rectangle mode,
`y` copies and exits. `/` searches, `n`/`N` repeat, `q` exits. Plain mouse
drag selects within a pane; release copies **without exiting** copy mode.
Shift-drag may bypass tmux in the terminal. System clipboard output uses
`pbcopy` on macOS, otherwise `wl-copy` on Wayland when available or `xclip`
with X11. This doesn't by itself forward a remote clipboard.

## Persistence and status

With TPM, tmux-resurrect and tmux-continuum installed, `C-a C-s` saves and
`C-a C-r` restores. Continuum is configured for 15-minute saves and restore
on server startup. Expect layouts and working directories, not live
processes or agent conversations. `./install --link-only` skips plugin setup.

`^A`, `COPY` and `ZOOM` show prefix, copy and zoom state. The status line
also reports Git state, dead panes and failed units. For recognized agents,
a red `●` means waiting, accent `●` working and dim `○` idle. Red window
entries can also signal a bell.
