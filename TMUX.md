# TMUX cheat sheet

Every keybinding currently defined in this repo's `.tmux.conf`, plus the
built-in defaults that still apply, with the ones worth living in called out.

Prefix is `C-a` (Ctrl+a), not the default `C-b`. The status bar shows `^A`
when the prefix is held — if a stuck keypress ever looks like a hung
terminal, look there.

> This file restates `.tmux.conf`. The config file is the source of truth —
> update this doc when you change a binding.

## Custom bindings (defined in .tmux.conf)

| Keys | Action |
|---|---|
| `Alt` + arrow keys | Move between panes — no prefix, repeatable on hold |
| `M-1` … `M-9` | Jump to window 1–9 — no prefix (numbering starts at 1 here) |
| `M-Tab` | Next window — no prefix |
| `C-a` `C-a` | Jump to last window (toggle between two windows) |
| `C-a` `a` | Send prefix to the app (nested tmux needs this) |
| `C-a` `r` | Reload .tmux.conf |
| `C-a` `R` | Reload .tmux.conf AND re-fit the agents layout (`tmux-fit-layout`) |
| `C-a` `h` `j` `k` `l` | Move between panes (vim-style: left/down/up/right), repeatable on hold |
| `C-a` `H` `J` `K` `L` | Resize pane by 5, repeatable (hold prefix, keep tapping) |
| `C-a` `|` | Duplicate the focused pane side-by-side — same command, same cwd (tai agent panes duplicate into a second agent) |
| `C-a` `_` | Duplicate the focused pane stacked below (same helper) |
| `C-a` `-` | Split a plain stacked pane below the focused one (no Shift needed) |
| `C-a` `c` | New window, opening in the current pane's directory |
| `C-a` `B` | Break the focused pane out into its own window but stay where you are (`!` jumps there; the shell keeps its cwd either way) |
| `C-a` `f` | tmux-sessionizer — fuzzy-pick a project session in a new window |
| `C-a` `s` | Browse other sessions by recency. Up and Down preview the active pane, Enter switches, Esc cancels. |
| `C-a` `Backspace` | Switch straight back to the last session |
| `C-a` `C-f` | Fuzzy-search pane titles and visible screen text across sessions. Enter jumps to the selected pane. |
| `C-a` `A` | Launch the tai multi-agent layout (agent / grid / git / monitor / debug) for the current pane's directory |
| `C-a` `e` | Switch Agent menu: respawn the focused pane as Claude, OpenCode, Gemini, Grok, Hermes, monitor, or ops |
| `C-a` `G` / `M` / `D` | Jump to the git / monitor / debug window by name, regardless of index |
| `C-a` `W` | Prompt for a branch name, create a git worktree + its own agents session |
| `C-a` `T` | Tile all panes evenly (wide external display) |
| `C-a` `V` | One main pane + a stack beside it (laptop screen) |
| `C-a` `C-s` | Save session state (tmux-resurrect): sessions, windows, pane layouts, each pane's cwd |
| `C-a` `C-r` | Restore the last snapshot. You rarely need it: tmux-continuum auto-saves every 15 min and a fresh server (reboot) auto-restores — panes come back as fresh shells in their saved cwd |

Attaching auto-fits the agents window layout to the screen you attached from
(`tmux-fit-layout` via the client-attached hook) — `T`/`V` are the manual
overrides.

## Built-in defaults that still work

| Keys | Action |
|---|---|
| `C-a` `"` | Split pane horizontally (new pane below) |
| `C-a` `%` | Split pane vertically (side-by-side) |
| `C-a` `1`–`9` | Jump to window by number |
| `C-a` `n` / `p` | Next / previous window |
| `C-a` `o` | Next pane |
| `C-a` `;` | Last active pane |
| `C-a` `z` | Zoom the focused pane full-screen (toggle) |
| `C-a` `q` | Flash pane numbers to aim with |
| `C-a` `x` | Kill pane (confirm) |
| `C-a` `&` | Kill window |
| `C-a` `,` / `$` | Rename window / session |
| `C-a` `w` | Window-and-pane tree |
| `C-a` `d` | Detach (session keeps running) |
| `C-a` `[` | Enter copy mode (scrollback; vi keys) |
| `C-a` `]` | Paste buffer |
| `C-a` `{` / `}` | Swap pane with previous / next |
| `C-a` `!` | Break pane out into its own window (jumps to it) |
| `C-a` `m` | Toggle mouse mode |
| `C-a` `Space` | Cycle layouts |
| `C-a` `<` / `>` | Move window left/right in the list |

## Inside copy mode (`C-a` `[`)

| Keys | Action |
|---|---|
| `v` | Start selection |
| `V` | Select whole line |
| `Ctrl-v` | Rectangle selection |
| `y` | Yank into the system clipboard and exit |
| `Esc` / `q` | Exit |

Mouse: plain left-drag selects inside the pane and copy-on-release plants the
selection in the system clipboard without leaving copy mode (the view doesn't
snap to the bottom). Shift-drag bypasses tmux and selects across panes into
the terminal — use it only inside TUIs that grab the mouse; the pane-safe
fallback there is `C-a` `[` `v` `y`.

## The ones worth having memorized

Most-used day to day:

- `Alt` + arrows — pane movement with zero chords; the default way now
- `C-a` `|` / `_` / `-` — split, duplicating the pane (`|`/`_`) or plain
  (`-`); a second agent of the same kind is one keystroke
- `C-a` `hjkl` — pane movement with the same muscle memory as vim
- `M-1` … `M-9` — straight to window N, browser-style
- `C-a` `z` — zoom a pane; the fastest way to read agent output
- `C-a` `f` — sessionizer; one jump to any project
- `C-a` `A` — stand up the whole agent layout for the repo you're in
- `C-a` `HJKL` (repeatable) — when a split isn't the size you want, no
  re-splitting needed
- Mouse drag + release — copy to the system clipboard with zero mode changes

Useful but easy to miss:

- `C-a` `C-a` — flip between the last two windows (e.g. agent ↔ its git
  window) without typing the index
- `C-a` `G` / `M` / `D` — by-role jumps that survive renumbering
  (`renumber-windows` is on, so indexes shift)
- `C-a` `e` — swap which CLI runs in a pane in place; `respawn-pane -k`
  kills the old one, so same pane, new brain, same scrollback cwd
- `C-a` `W` — worktrees per branch instead of one checkout contended by
  parallel agents
- `C-a` `B` vs `!` — same break-out, but `B` keeps your focus where you
  were (stash a pane without following it)
- `C-a` `o` / `;` — cycling panes is faster than aiming hjkl on a
  two-pane window
- `C-a` `[` then `/` — search scrollback; `n`/`N` repeat forward/backward
- The status bar tells you state: `^A` prefix held, `COPY` in copy mode,
  `ZOOM` pane zoomed, left side shows session + host + the focused pane's
  directory; a red window entry = an agent in that window needs you (or rang
  the bell), health segment appears only on dead panes or failed units. Pane
  borders show agent state (bin/tmux-agent-state): red `● <app> needs you`
  is sticky — it stays until the agent starts a new turn or closes — accent
  `●` = working, dim `○` = idle at its prompt
- `C-a` `r` after editing `.tmux.conf` — no need to re-attach

---

Prefix choice rationale: `C-a` sits under the home row and matches screen's
historical prefix, so tmux/screen muscle memory transfers; `a` sends it
through when inside a nested tmux.
