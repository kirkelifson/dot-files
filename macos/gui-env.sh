#!/bin/bash
# Set the macOS launchd GUI environment to match the dot-files fish config.
#
# Why: apps launched from Finder/Dock inherit launchd's environment, which on
# macOS is nearly bare (/usr/bin:/bin:/usr/sbin:/sbin). Anything that spawns
# non-interactive shells from a GUI app — e.g. the Hermes desktop app's
# background shells — inherits that minimal env, because fish's config.fish
# only runs for fish shells. `launchctl setenv` fixes it at the source: every
# GUI-launched app (after a relaunch) gets this PATH.
#
# The lists below MUST match the `gui-env:` / `gui-env-var:` marker block in
# .config/fish/config.fish (same tokens, same order, same `?` flags). A
# drift self-check below diffs them on every run and warns on any mismatch —
# edit both files or neither.
#
# Run by the LaunchAgent below (RunAtLoad = at every login) and by `install`.
# Idempotent: safe to run any time; takes effect for apps launched AFTER it.
# launchctl setenv verified live 2026-12-30 (launchd GUI-spawned probe saw
# this PATH) — the mechanism is not deprecated on current macOS.

set -euo pipefail

# Canonical GUI PATH entries, in order — identical tokens to the `gui-env:`
# marker lines in config.fish. A trailing `?` = include only if the path
# exists at run time (mirrors the if-guards in config.fish's PATH section).
# Hardcoded /opt/homebrew matches config.fish; deriving the prefix for Intel
# Macs is a separate open SUGGESTIONS.md item.
GUI_PATH_ENTRIES=(
    '$HOME/bin'
    '$HOME/.local/bin'
    '$HOME/.cargo/bin'
    '$HOME/.bun/bin'
    '$HOME/.docker/bin'
    '/opt/homebrew/bin?'
    '/opt/homebrew/sbin?'
    '/opt/homebrew/opt/openjdk/bin?'
    '/Applications/Visual Studio Code.app/Contents/Resources/app/bin?'
    '$HOME/.opencode/bin'
    '$HOME/.grok/bin?'
    '$HOME/.lmstudio/bin?'
    '$HOME/.local/share/mise/shims?'
    '/usr/local/bin'
    '/System/Cryptexes/App/usr/bin'
    '/usr/bin'
    '/bin'
    '/usr/sbin'
    '/sbin'
)

# Env vars set for GUI apps, as "NAME value" tokens — identical to the
# `gui-env-var:` marker lines in config.fish, which mirror its `set -gx`
# values. Values may carry fish-style single quotes; they are stripped
# before `launchctl setenv` below.
GUI_ENV_VARS=(
    'EDITOR nvim'
    'VISUAL nvim'
    'BUNDLER_EDITOR nvim'
    'LANG en_US.UTF-8'
    'LC_ALL en_US.UTF-8'
    'LANGUAGE en_US.UTF-8'
    "FZF_DEFAULT_COMMAND 'fd --type f'"
)

warn() { printf 'WARNING (gui-env.sh): %s\n' "$*" >&2; }

# --- Drift self-check: the lists above vs the markers in config.fish --------
# The repo-relative default is correct whether run from `install`, the
# LaunchAgent, or by hand; GUI_ENV_CONFIG_FISH exists for tests.
CONFIG_FISH="${GUI_ENV_CONFIG_FISH:-$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)/.config/fish/config.fish}"

entries_nl=""
for e in "${GUI_PATH_ENTRIES[@]}"; do
    entries_nl+="$e"$'\n'
done
vars_nl=""
for v in "${GUI_ENV_VARS[@]}"; do
    vars_nl+="$v"$'\n'
done

if [ ! -f "$CONFIG_FISH" ]; then
    warn "config.fish not found at $CONFIG_FISH — skipping the PATH/env drift self-check."
else
    # `|| true`: under pipefail, a grep with no matches would otherwise be
    # fatal (its exit 1 propagates through the pipeline).
    path_markers="$(grep '^# gui-env: ' "$CONFIG_FISH" | sed 's/^# gui-env: //' || true)"
    var_markers="$(grep '^# gui-env-var: ' "$CONFIG_FISH" | sed 's/^# gui-env-var: //' || true)"
    # $( ) strips the trailing newline; re-add so diffs line up with the
    # newline-terminated lists built above.
    if [ -n "$path_markers" ]; then
        path_markers+=$'\n'
    fi
    if [ -n "$var_markers" ]; then
        var_markers+=$'\n'
    fi
    if [ -z "$path_markers" ] && [ -z "$var_markers" ]; then
        warn "no gui-env markers found in config.fish — cannot verify PATH/env sync (re-add the marker block next to its PATH section)."
    fi
    if ! diff <(printf '%s' "$entries_nl") <(printf '%s' "$path_markers") >/dev/null; then
        warn "PATH drift between macos/gui-env.sh and config.fish markers — edit both or neither:"
        { diff <(printf '%s' "$entries_nl") <(printf '%s' "$path_markers") | sed 's/^/    /'; } >&2 || true
    fi
    if ! diff <(printf '%s' "$vars_nl") <(printf '%s' "$var_markers") >/dev/null; then
        warn "env-var drift between macos/gui-env.sh and config.fish markers — edit both or neither:"
        { diff <(printf '%s' "$vars_nl") <(printf '%s' "$var_markers") | sed 's/^/    /'; } >&2 || true
    fi
fi

# --- Apply: build the PATH, then set env ------------------------------------
GUI_PATH=""
for entry in "${GUI_PATH_ENTRIES[@]}"; do
    p="${entry%\?}"                # strip the trailing `?`, if any
    p="${p/\$HOME/$HOME}"
    if [ "$entry" != "${entry%\?}" ] && [ ! -e "$p" ]; then
        continue                   # `?` entry whose path does not exist
    fi
    GUI_PATH="${GUI_PATH:+$GUI_PATH:}$p"
done

launchctl setenv PATH "$GUI_PATH"
for var in "${GUI_ENV_VARS[@]}"; do
    name="${var%% *}"
    value="${var#* }"
    if [ "${value#\'}" != "$value" ] && [ "${value%\'}" != "$value" ]; then
        value="${value#\'}"
        value="${value%\'}"
    fi
    launchctl setenv "$name" "$value"
done

# Install the LaunchAgent so this runs at every login (RunAtLoad).
PLIST_LABEL="dev.marg.gui-env"
PLIST_DIR="$HOME/Library/LaunchAgents"
PLIST="$PLIST_DIR/$PLIST_LABEL.plist"
SELF="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/$(basename "${BASH_SOURCE[0]}")"

if [ "${1:-}" = "no-agent" ]; then
    exit 0   # just set the env, don't touch the LaunchAgent
fi

mkdir -p "$PLIST_DIR"
if [ ! -f "$PLIST" ] || ! grep -qF "$SELF" "$PLIST"; then
    cat > "$PLIST" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>Label</key>
    <string>$PLIST_LABEL</string>
    <key>ProgramArguments</key>
    <array>
        <string>/bin/bash</string>
        <string>$SELF</string>
        <string>no-agent</string>
    </array>
    <key>RunAtLoad</key>
    <true/>
</dict>
</plist>
EOF
    echo "installed $PLIST"
fi

# Load it for the current session (login already handles future sessions).
launchctl bootstrap "gui/$(id -u)" "$PLIST" 2>/dev/null || \
    launchctl kickstart -k "gui/$(id -u)/$PLIST_LABEL" 2>/dev/null || true

echo "launchd GUI environment set. Relaunch GUI apps (incl. Hermes Desktop) to inherit it."
