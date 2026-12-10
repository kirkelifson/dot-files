function tmux-quit --description 'Show running panes, confirm, then kill a tmux session'
    set -l session $argv[1]

    # Default: the session of the current pane, if inside tmux
    if test -z "$session"
        if set -q TMUX
            set session (command tmux display-message -p '#S')
        else
            echo 'tmux-quit: no session given and not inside tmux' >&2
            return 1
        end
    end

    if not command tmux has-session -t "$session" 2>/dev/null
        echo "tmux-quit: no tmux session '$session'" >&2
        return 1
    end

    echo "Panes in '$session':"
    for line in (command tmux list-panes -t "$session" -F '#{pane_pid}|#{window_index}.#{pane_index}|#{pane_current_command}|#{pane_current_path}')
        set -l parts (string split '|' -- $line)
        printf '  %s  %s  (%s)\n' $parts[2] $parts[3] $parts[4]
        __tmux_quit_tree $parts[1] 1
    end
    read -l -P "Kill session '$session'? [y/N] " answer
    if test "$answer" = 'y'
        command tmux kill-session -t "$session"
    else
        echo "tmux-quit: left '$session' running"
        return 1
    end
end

# Children of the pane's shell, recursively, so foreground TUI tools and
# agents (hermes, lazygit, nested shells...) are named, not just "fish".
function __tmux_quit_tree --argument-names pid depth
    if test $depth -gt 4
        return
    end
    for kid in (command pgrep -P $pid)
        set -l args (command ps -ww -o args= -p $kid 2>/dev/null | string trim | string join ' ')
        test -n "$args"; or continue
        # The managed Hermes launcher execs Python with an inline bootstrap.
        # Its entry point is near the end of argv, so match before truncating.
        if string match -qr '^(?:[^[:space:]]*/)?python[0-9.]* -I -c import os, re, sys.*from hermes_cli[.]main import main' -- "$args"
            set args hermes
        end
        printf '%s└─ %s\n' (string repeat --count $depth -- '  ') (string sub -l 100 -- "$args")
        __tmux_quit_tree $kid (math $depth + 1)
    end
end
