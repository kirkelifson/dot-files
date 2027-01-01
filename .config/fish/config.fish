# Managed by dot-files (see AGENTS.md): env vars + PATH live here and in
# ~/.config/fish/local.fish (gitignored, machine-local — e.g. Docker
# Desktop's PATH edits belong there, never tracked with a hardcoded /Users
# path).

# Fish configuration

# Environment variables
set -gx EDITOR nvim
set -gx VISUAL $EDITOR
set -gx BUNDLER_EDITOR $EDITOR
set -gx BUNDLE_IGNORE_FUNDING_REQUESTS true
set -gx PS_FORMAT "pid,user:20,cmd:200,etime,pcpu,rss"

# ssh-agent (systemd user service) — CLI shells that don't inherit systemd env
if test -z "$SSH_AUTH_SOCK" -a -S "$XDG_RUNTIME_DIR/ssh-agent.socket"
    set -gx SSH_AUTH_SOCK "$XDG_RUNTIME_DIR/ssh-agent.socket"
end

# Locale
set -gx LC_ALL en_US.UTF-8
set -gx LANG en_US.UTF-8
set -gx LANGUAGE en_US.UTF-8

# fzf + fd
set -gx FZF_DEFAULT_COMMAND 'fd --type f'
set -gx FZF_CTRL_T_COMMAND "$FZF_DEFAULT_COMMAND"

# bat: man pager with syntax highlighting + fzf file previews
if type -q bat
    set -gx MANPAGER "sh -c 'col -bx | bat -l man -p'"
    set -gx FZF_DEFAULT_OPTS '--preview "bat --color=always --line-range :200 {}"'
end

# Disable greeting
set -g fish_greeting

# Secret environment variables (API keys, tokens) — kept outside the repo
# Create ~/.fish_secrets and add: set -gx MY_API_KEY "value"
if test -f $HOME/.fish_secrets
    source $HOME/.fish_secrets
end

# Detect platform once
set -l os (uname -s)

# --- PATH Management ---

# Common paths
fish_add_path $HOME/bin
fish_add_path $HOME/.local/bin
fish_add_path $HOME/.cargo/bin
# ghcup/bin appears once ghcup installs a tool (mise's ghc/cabal/shellcheck
# live in shims; `ghcup install hls` is what creates this directory)
fish_add_path $HOME/.ghcup/bin
fish_add_path $HOME/.bun/bin
fish_add_path $HOME/.docker/bin

# Arch desktop tools also work on Linux machines using this Sway/Waybar setup.
if test "$os" = Linux
    fish_add_path --path --move "$HOME/bin/arch"
end

# FreeBSD packages install outside the base system PATH.
if test "$os" = FreeBSD
    fish_add_path /usr/local/bin /usr/local/sbin
end

# Homebrew (macOS only)
if test "$os" = Darwin
    set -gx HOMEBREW_NO_ENV_HINTS 1 # hide auto-update/hint noise
    fish_add_path /opt/homebrew/bin /opt/homebrew/sbin
    fish_add_path /opt/homebrew/opt/openjdk/bin
    fish_add_path "/Applications/Visual Studio Code.app/Contents/Resources/app/bin"
end

fish_add_path -a $HOME/.lmstudio/bin

# mise - only load if devenv is not active
# Shims-first instead of `mise activate`: shims resolve tool versions per-project
# at exec time and work identically in non-interactive children (Hermes terminal,
# editors, cron). `mise activate` exports raw install dirs into child PATH, where
# they sit AFTER /usr/bin and go stale (old versions) — so `mise exec`/shims fail
# to win resolution and macOS system Ruby 2.6 answers instead.
if type -q mise; and not set -q DEVENV_PROFILE; and not set -q DEVENV_ROOT
    fish_add_path -g $HOME/.local/share/mise/shims
end

# --- macOS GUI env sync (parsed by macos/gui-env.sh — edit both or neither) ---
# gui-env.sh diffs the marker lines below against its own lists on every run
# and warns when they disagree, so keep them identical. `gui-env:` lines are
# the PATH entries macOS GUI apps get (same tokens/order as the PATH section
# above; `?` = gui-env.sh includes it only if the dir exists). `gui-env-var:`
# lines mirror the `set -gx` values set in this file.
# gui-env: $HOME/bin
# gui-env: $HOME/.local/bin
# gui-env: $HOME/.cargo/bin
# gui-env: $HOME/.bun/bin
# gui-env: $HOME/.docker/bin
# gui-env: /opt/homebrew/bin?
# gui-env: /opt/homebrew/sbin?
# gui-env: /opt/homebrew/opt/openjdk/bin?
# gui-env: /Applications/Visual Studio Code.app/Contents/Resources/app/bin?
# gui-env: $HOME/.grok/bin?
# gui-env: $HOME/.lmstudio/bin?
# gui-env: $HOME/.local/share/mise/shims?
# gui-env: /usr/local/bin
# gui-env: /System/Cryptexes/App/usr/bin
# gui-env: /usr/bin
# gui-env: /bin
# gui-env: /usr/sbin
# gui-env: /sbin
# gui-env-var: EDITOR nvim
# gui-env-var: VISUAL nvim
# gui-env-var: BUNDLER_EDITOR nvim
# gui-env-var: LANG en_US.UTF-8
# gui-env-var: LC_ALL en_US.UTF-8
# gui-env-var: LANGUAGE en_US.UTF-8
# gui-env-var: FZF_DEFAULT_COMMAND 'fd --type f'

# --- Command aliases (available in scripts and interactive shells) ---

alias be='bundle exec'
alias goodcop='rubocop -Pfs'

switch $os
    case Linux
        alias apt='sudo apt'
        alias aptitude='sudo aptitude'
        alias apt-get='sudo apt-get'
        alias ifconfig='sudo ifconfig'
        alias open='xdg-open'
    case FreeBSD
        alias md5sum='md5 -q'
    case Darwin
        alias brew-restart='brew services restart'
        alias brew-start='brew services start'
        alias brew-stop='brew services stop'
        alias brew-update='brew update; brew upgrade -y --greedy; brew doctor; brew cleanup' # --greedy includes auto_updates casks (antigravity-cli)
        alias md5sum='md5 -q'
end

# --- Interactive only ---
if status is-interactive
    # Cmdgen: turn English on the commandline into a shell command (Ctrl+G)
    if type -q hermes
        bind \cg cmdgen
    end

    # fzf keybindings and completion
    if type -q fzf; and fzf --help | string match -q -- '*--fish*'
        fzf --fish | source
    end

    # direnv
    if type -q direnv
        direnv hook fish | source
    end

    # zoxide (smarter cd)
    if type -q zoxide
        zoxide init fish | source
    end

    # Increase open file limit (default 256 on macOS is too low for dev)
    if test (ulimit -n) -lt 4096
        ulimit -n 4096
    end

    # Per-machine settings
    if test -f $HOME/.config/fish/local.fish
        source $HOME/.config/fish/local.fish
    end

    # Commands whose non-zero exit is expected — skip prompt repopulation for these.
    # Each entry is a regex matched against the full command string.
    set -g __failed_cmd_no_reload \
        '^bundle outdated'

    # Log failed commands to a separate file for analysis, then remove from fish history.
    # Prior successful runs of the same command are preserved: we collect all timestamps
    # before deleting, then write back every entry except the most recent (failed) one.
    # The failed command is pre-populated in the next prompt so you can edit and retry.
    # Exit code 130 (Ctrl+C) is intentional and skipped.
    function __log_failed_commands --on-event fish_postexec
        set -l exit_code $status  # capture before any other command overwrites it
        set -l cmd $argv[1]
        if test $exit_code -ne 0; and test -n "$cmd"; and test $exit_code -ne 130
            printf "%s\t%d\t%s\n" (date -u +"%Y-%m-%dT%H:%M:%SZ") $exit_code "$cmd" \
                >> $HOME/.local/share/fish/failed_history

            # Collect timestamps of every occurrence, most recent first
            set -l timestamps (builtin history search --exact --case-sensitive --show-time="%s " -- "$cmd" 2>/dev/null \
                | string replace -r ' .*' '')

            builtin history delete --exact --case-sensitive -- "$cmd"

            # Restore all occurrences except the most recent (the failed one)
            if test (count $timestamps) -gt 1
                for ts in $timestamps[2..]
                    printf "- cmd: %s\n  when: %s\n" "$cmd" "$ts" \
                        >> $HOME/.local/share/fish/fish_history
                end
                builtin history merge
            end

            # Skip repopulation for commands whose failure is expected
            for pattern in $__failed_cmd_no_reload
                if string match -rq -- $pattern $cmd
                    return
                end
            end

            commandline -r -- "$cmd"
        end
    end

    # --- Abbreviations (expand inline so you see the full command) ---
    abbr -a g git
    abbr -a gst git status
    abbr -a gd git diff
    # colored git diff straight to less (bypasses delta; args = paths or refs)
    function gdl --description 'git diff (colored) piped to less'
        git -c color.ui=always diff $argv | command less -R
    end
    abbr -a gdc git diff --cached
    abbr -a gl git lg
    abbr -a gco git checkout
    abbr -a gpu git push
    abbr -a gpl git pull
    abbr -a ga git add
    abbr -a gci git commit --verbose
    abbr -a gca git commit --amend
    abbr -a gcane git commit --amend --no-edit

    abbr -a ts tmux-sessionizer
    # distraction: play the active yt-menu playlist (shuffled) on the desk;
    # on the TV the same name runs via `tv distraction` (Sunshine/Moonlight,
    # premium cookies — resolves from the same yt-menu playlists file)
    if type -q yt-menu
        abbr -a distraction 'yt-menu distraction'
    end
    # terminal scrolling spectrogram (cava raw -> renderer); the GLSL window
    # version is still around: cava -p ~/.config/cava/config-spectrogram
    if type -q cava-spectrogram
        abbr -a cspec 'cava -p ~/.config/cava/config-raw | cava-spectrogram'
    end
    abbr -a bi bundle install
    abbr -a rc bin/rails console
    abbr -a rs bin/rails server
    abbr -a rr bin/rails routes
    abbr -a rdb bin/rails db

    # --- Aliases ---

    alias clbin="curl -F 'clbin=<-' https://clbin.com"
    alias coverage-web="ruby -run -e httpd coverage -p 3005"
    alias cp='cp -Rv'
    alias dev='bin/dev'
    alias dog='bat'
    alias egrep='egrep --color=auto -n'
    alias gdb='gdb -q'
    alias grep='grep --color=auto -n'
    alias less='less -R'
    alias mv='mv -v'
    alias search='rg -C3'
    alias strings='strings -a'
    # alias vim='nvim'
    alias tmux='tmux -2 -u'
    alias jsc="env NODE_NO_READLINE=1 rlwrap node"

    # Batch git operations across repos in current directory
    alias fetch-all='find . -maxdepth 2 -name .git -type d -execdir git fetch --all --prune \;'
    alias pull-all='find . -maxdepth 2 -name .git -type d -execdir git pull \;'

    # ls via eza (identical on macOS, Linux, and FreeBSD)
    if type -q eza
        alias ls='eza -l --git --time-style=relative'
    end

    # terminal file manager (Mod+Shift+f opens it in a dedicated foot window)
    if type -q yazi
        alias y='yazi'
    end

    # Platform-specific ps aliases
    switch $os
        case Linux
            alias ps='ps aux --forest'
        case Darwin FreeBSD
            alias ps="ps -eo pid,args,etime,%cpu,rss"
    end
end

# >>> grok installer >>>
fish_add_path $HOME/.grok/bin
# <<< grok installer <<<
