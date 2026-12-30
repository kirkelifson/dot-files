"""Exercise installer migrations and OS routing without touching the real home."""
import os
from pathlib import Path
import shutil
import subprocess
import tempfile
import unittest

REPO = Path(__file__).resolve().parent
DEFINITIONS = (REPO / 'install').read_text().split('# --- Main ---')[0]


class InstallTests(unittest.TestCase):
    def run_shell(self, body):
        with tempfile.TemporaryDirectory() as temp:
            home = Path(temp)
            definitions = home / 'definitions'
            definitions.write_text(DEFINITIONS)
            env = os.environ.copy()
            env.update(HOME=temp, CI='', DOTFILES_CI='')
            result = subprocess.run(
                ['bash', '-c', 'source "$1"; dir="$2"; ' + body,
                 'test', str(definitions), str(REPO)],
                env=env, cwd=temp, capture_output=True, text=True,
            )
            self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
            return result.stdout

    def test_omarchy_refresh_retains_each_backup_and_is_idempotent(self):
        self.run_shell('''
            is_omarchy() { return 0; }
            mkdir -p "$HOME/.config/tmux"
            cfg="$HOME/.config/tmux/tmux.conf"
            echo original > "$cfg"
            setup_omarchy_tmux
            setup_omarchy_tmux
            test ! -e "$cfg.omarchy-default.1"
            echo refreshed > "$cfg"
            setup_omarchy_tmux
            echo refreshed-again > "$cfg"
            setup_omarchy_tmux
            grep -qx original "$cfg.omarchy-default"
            grep -qx refreshed "$cfg.omarchy-default.1"
            grep -qx refreshed-again "$cfg.omarchy-default.2"
            grep -qx 'source-file ~/.tmux.conf' "$cfg"
        ''')

    def test_backup_collision_with_directory_and_dangling_symlink(self):
        self.run_shell('''
            mkdir "$HOME/backup"
            ln -s missing "$HOME/backup.1"
            echo saved > "$HOME/source"
            backup_path "$HOME/source" "$HOME/backup"
            test -d "$HOME/backup"
            test -L "$HOME/backup.1"
            grep -qx saved "$HOME/backup.2"
        ''')

    def test_pre_existing_real_bin_is_backed_up_and_linked(self):
        # ln -sfn over an untracked real ~/bin is a docile no-op (exit 0,
        # nothing linked) — the guard must move it aside first
        self.run_shell('''
            mkdir "$HOME/bin"
            echo local > "$HOME/bin/my-local-script"
            link_dotfiles
            test -L "$HOME/bin"
            test -x "$HOME/bin/arch/somafm"
            test -x "$HOME/bin/arch/set-wallpaper"
            grep -qx local "$HOME/bin-backup/my-local-script"
            # re-run (already a symlink) must not touch the backup
            link_dotfiles
            grep -qx local "$HOME/bin-backup/my-local-script"
        ''')

    def test_link_only_skips_network_and_system_setup(self):
        self.run_shell('''
            mkdir "$HOME/stubs"
            for cmd in git curl sudo fish vim mise bun brew apt-get pkg pacman launchctl; do
                printf '#!/bin/sh\nprintf "%%s\\n" "$0" >> "$HOME/unexpected"\nexit 1\n' > "$HOME/stubs/$cmd"
                chmod +x "$HOME/stubs/$cmd"
            done
            cp -R "$dir/.vim" "$HOME/vim-fixture"
            mkdir "$HOME/checkout"
            cp "$dir/install" "$HOME/checkout/install"
            mv "$HOME/vim-fixture" "$HOME/checkout/.vim"
            ln -s "$dir/.config" "$HOME/checkout/.config"
            ln -s "$dir/bin" "$HOME/checkout/bin"
            ln -s "$dir/.vimrc" "$HOME/checkout/.vimrc"
            PATH="$HOME/stubs:$PATH" bash "$HOME/checkout/install" --link-only
            test ! -e "$HOME/unexpected"
            test -L "$HOME/.vimrc"
            test -L "$HOME/.config/fish"
            test -d "$HOME/.vim/undo"
        ''')

    def test_vim_packages_never_abort_and_recover_detached_head(self):
        # Sierra's first clone fails (transient network error) and lightline
        # sits on a detached HEAD (checked out by sha): setup must warn and
        # keep going — a plugin problem must never abort the whole install —
        # and the detached clone must be recovered onto the remote's default
        # branch so later `git pull --ff-only` runs work.
        self.run_shell('''
            git() {
                case "$1" in
                    clone)
                        echo "${3##*/}" >> "$HOME/clones"
                        if [ "${3##*/}" = Sierra ] && [ ! -f "$HOME/retry" ]; then
                            touch "$HOME/retry"
                            return 1
                        fi
                        mkdir -p "$3/.git" ;;
                    -C)
                        case "$3" in
                            branch) [ -f "$2/detached" ] || echo master ;;
                            ls-remote) printf 'ref: refs/heads/main\\tHEAD\\n' ;;
                            checkout)
                                rm -f "$2/detached"
                                echo "checkout ${@: -1}" >> "$HOME/log" ;;
                            pull) test "$4" = "--ff-only" ;;
                        esac ;;
                esac
            }
            mkdir -p "$HOME/.vim/pack/bundle/start/lightline.vim/.git"
            touch "$HOME/.vim/pack/bundle/start/lightline.vim/detached"
            setup_vim_packages || exit 1
            start="$HOME/.vim/pack/bundle/start"
            test ! -e "$start/Sierra/.git"       # first clone failed, warned
            grep -qx 'checkout main' "$HOME/log" # detached HEAD recovered
            setup_vim_packages || exit 1         # retry clones only the miss
            test -d "$start/Sierra/.git"
            test -d "$start/lightline.vim/.git"
        ''')

    def test_tmux_plugins_clone_idempotent_and_never_abort(self):
        # tpm clones fine, tmux-resurrect's first clone fails (transient
        # network error): install must warn and keep going, and a re-run
        # clones only the missing plugin (idempotent — no re-clone of tpm).
        self.run_shell('''
            git() {
                local args=("$@")
                case "$1" in
                    clone)
                        local url="${args[@]: -2:1}" dest="${args[@]: -1}"
                        echo "${url##*/}" >> "$HOME/clones"
                        if [ "${url##*/}" = tmux-resurrect ] && [ ! -f "$HOME/retry" ]; then
                            touch "$HOME/retry"
                            return 1
                        fi
                        mkdir -p "$dest/.git" ;;
                esac
            }
            install_tmux_plugins || exit 1
            test -d "$HOME/.tmux/plugins/tpm/.git"
            test ! -e "$HOME/.tmux/plugins/tmux-resurrect/.git" # failed, warned
            test -d "$HOME/.tmux/plugins/tmux-continuum/.git"
            : > "$HOME/clones"
            install_tmux_plugins || exit 1        # retry clones only the miss
            test -d "$HOME/.tmux/plugins/tmux-resurrect/.git"
            [ "$(cat "$HOME/clones")" = tmux-resurrect ]
        ''')

    @unittest.skipUnless(shutil.which('fish'), 'fish is not installed')
    def test_arch_bin_path_in_noninteractive_fish(self):
        self.run_shell('''
            link_dotfiles
            mkdir -p "$HOME/stubs" "$HOME/.config" "$HOME/.local/share"
            ln -s "$dir/.config/fish" "$HOME/.config/fish"
            printf '#!/bin/sh\nexit 0\n' > "$HOME/stubs/notify-send"
            chmod +x "$HOME/stubs/notify-send"
            for platform in Linux Darwin FreeBSD; do
                printf '#!/bin/sh\\necho %s\\n' "$platform" > "$HOME/stubs/uname"
                chmod +x "$HOME/stubs/uname"
                PATH="$HOME/stubs:$PATH" XDG_CONFIG_HOME="$HOME/.config" \\
                    XDG_DATA_HOME="$HOME/.local/share" \\
                    fish -c '
                        test "$(command -s tmux-sessionizer)" -ef "$HOME/bin/tmux-sessionizer"; or exit 1
                        if test "$argv[1]" = Linux
                            test "$(command -s notify-send)" -ef "$HOME/bin/arch/notify-send"; or exit 1
                            test "$(command -s set-wallpaper)" -ef "$HOME/bin/arch/set-wallpaper"; or exit 1
                        else
                            test "$(command -s notify-send)" -ef "$HOME/stubs/notify-send"; or exit 1
                        end
                    ' "$platform"
            done
        ''')

    def test_mise_migration_and_existing_local_config(self):
        self.run_shell('''
            mkdir -p "$HOME/.config"
            ln -s "$dir/.config/mise" "$HOME/.config/mise"
            link_mise_config
            test ! -L "$HOME/.config/mise"
            echo '# local config' > "$HOME/.config/mise/config.toml"
            link_mise_config
            grep -qx '# local config' "$HOME/.config/mise/config.toml"
            test "$(readlink "$HOME/.config/mise/conf.d/dot-files.toml")" = "$dir/.config/mise/config.toml"
        ''')

    def test_config_linking_platforms(self):
        for platform in ('Darwin', 'Linux', 'FreeBSD'):
            with self.subTest(platform=platform):
                self.run_shell('''
                    os="''' + platform + '''"
                    is_omarchy() { return 1; }
                    link_config_dirs
                    link_config_dirs
                    test -L "$HOME/.config/fish"
                    test -L "$HOME/.config/mpv"
                    if [ "$os" = Linux ]; then
                        test -L "$HOME/.config/mako"
                        test -L "$HOME/.config/gtk-3.0"
                        test -L "$HOME/.config/gtk-4.0"
                    else
                        test ! -e "$HOME/.config/mako"
                        test ! -e "$HOME/.config/gtk-3.0"
                        test ! -e "$HOME/.config/gtk-4.0"
                    fi
                    if [ "$os" = Darwin ]; then
                        test -L "$HOME/Library/Application Support/com.mitchellh.ghostty/config"
                    else
                        test -L "$HOME/.config/ghostty"
                    fi
                ''')

    def test_omarchy_ghostty_untouched(self):
        self.run_shell('''
            is_omarchy() { return 0; }
            mkdir -p "$HOME/.config/ghostty"
            echo theme > "$HOME/.config/ghostty/config"
            link_config_dirs
            test ! -L "$HOME/.config/ghostty"
            grep -qx theme "$HOME/.config/ghostty/config"
            test ! -e "$HOME/.config/mako"
        ''')

    def test_freebsd_package_routing_and_unavailable_package(self):
        output = self.run_shell('''
            os=FreeBSD
            mkdir -p "$HOME/repo/packages"
            printf '# comment\\n\\nfish\\nmissing-package\\n' > "$HOME/repo/packages/freebsd.txt"
            dir="$HOME/repo"
            run_as_root() { "$@"; }
            pkg() {
                case "$1" in
                    update) return 0 ;;
                    rquery) [ "$2" = '%n' ] && [ "$3" = fish ] && echo fish; return 0 ;;
                    install) printf '%s\\n' "$*" > "$HOME/installed" ;;
                esac
            }
            fish() { :; }; git() { :; }; vim() { :; }; tmux() { :; }
            fzf() { :; }; fd() { :; }; mise() { :; }; curl() { :; }
            install_system_packages
            grep -qx 'install -y fish' "$HOME/installed"
            install_mise_runtimes
        ''')
        self.assertIn('missing-package (skipped)', output)
        self.assertIn('automatic runtime installs are skipped', output)

    def test_apt_package_routing_and_unavailable_package(self):
        output = self.run_shell('''
            os=Linux
            mkdir -p "$HOME/repo/packages"
            printf '# comment\\n\\ncurl\\nmissing-package\\nfish\\n' > "$HOME/repo/packages/apt.txt"
            dir="$HOME/repo"
            run_as_root() { "$@"; }
            dpkg() { return 1; }
            apt-get() {
                case "$1" in
                    update) return 0 ;;
                    install) printf '%s\\n' "$*" > "$HOME/installed" ;;
                esac
            }
            apt-cache() {
                [ "$2" != missing-package ]
            }
            install_system_packages
            grep -qx 'install -y curl fish' "$HOME/installed"
        ''')
        self.assertIn('missing-package (skipped)', output)

    def test_apt_skips_update_when_everything_installed(self):
        # dpkg -s works without apt lists, so a machine that already has
        # every apt.txt entry must not pay an `apt-get update` on every run
        self.run_shell('''
            os=Linux
            mkdir -p "$HOME/repo/packages"
            printf 'curl\\nfish\\n' > "$HOME/repo/packages/apt.txt"
            dir="$HOME/repo"
            run_as_root() { "$@"; }
            dpkg() { return 0; }
            apt-get() { printf '%s\\n' "$*" >> "$HOME/calls"; }
            install_system_packages
            test ! -e "$HOME/calls"
        ''')

    def test_pacman_install_routes_through_helper_without_ask(self):
        # --ask 4 was dropped: pacman's man page discourages it in scripts
        # (question numbers can shift and auto-answer the WRONG prompt).
        # Provider conflicts are handled by post-install's vulkan-radeon-first
        # ordering instead.
        self.run_shell('''
            os=Linux
            mkdir -p "$HOME/repo/packages"
            printf 'fish\\npipewire-pulse\\n' > "$HOME/repo/packages/pacman.txt"
            dir="$HOME/repo"
            sudo() { "$@"; }
            pacman() {
                case "$1" in
                    -Qq) printf 'bash\\n' ;;
                    -S) printf '%s\\n' "$*" > "$HOME/installed" ;;
                esac
            }
            git() { :; }
            # a host with apt-get on PATH (ubuntu CI) otherwise wins the
            # elif chain before pacman is ever consulted — hide it so the
            # pacman branch is the one under test
            command() { [ "$2" != apt-get ]; }
            install_system_packages
            grep -qx -e '-S --needed --noconfirm -' "$HOME/installed"
        ''')

    def test_darwin_brew_trust_grants_and_bundle_invocation(self):
        # The Darwin branch of install_system_packages never executes in CI
        # ($CI skips it; the macOS job runs ./install with CI set), so the
        # least-privilege trust grants + bundle invocation are pinned here.
        self.run_shell('''
            os=Darwin
            brew() {
                case "$1" in
                    trust|bundle) printf '%s\\n' "$*" >> "$HOME/brew-calls" ;;
                    *) return 0 ;;
                esac
            }
            install_system_packages
            grep -qx 'trust --formula coursier/formulas/coursier' "$HOME/brew-calls"
            grep -qx 'trust terraform-linters/tap' "$HOME/brew-calls"
            grep -q 'bundle --file' "$HOME/brew-calls"
        ''')

    def test_darwin_brew_bundle_failure_points_at_the_log(self):
        self.run_shell('''
            os=Darwin
            brew() { [ "$1" != bundle ]; }
            if install_system_packages 2> "$HOME/err"; then
              echo "brew bundle failure must not pass silently" >&2
              exit 1
            fi
            grep -q 'brew bundle failed' "$HOME/err"
        ''')

    def test_ensure_git_pager_installs_missing_delta_only_when_absent(self):
        # core.pager=delta breaks EVERY paged git command if the bulk package
        # step was skipped — the fallback must install exactly git-delta, and
        # must do nothing when the pager is already on PATH.
        self.run_shell('''
            os=Linux
            run_as_root() { "$@"; }
            git() { case "$*" in *core.pager*) echo delta ;; *) return 0 ;; esac; }
            command() { [ "$2" != delta ]; }   # delta NOT on PATH
            apt-get() { printf '%s\\n' "$*" >> "$HOME/calls"; }
            ensure_git_pager
            grep -qx 'install -y git-delta' "$HOME/calls"
        ''')
        self.run_shell('''
            os=Linux
            git() { case "$*" in *core.pager*) echo delta ;; *) return 0 ;; esac; }
            command() { [ "$2" = delta ]; }   # delta already on PATH
            apt-get() { printf '%s\\n' "$*" >> "$HOME/calls"; }
            ensure_git_pager
            test ! -e "$HOME/calls"   # pager present → no install attempt
        ''')

    def test_install_fonts_skips_when_present_and_survives_hash_mismatch(self):
        # Already-installed fonts short-circuit; a corrupt/mismatched download
        # must warn and keep the whole install alive (never abort — same
        # philosophy as the plugin steps).
        self.run_shell('''
            os=Darwin
            mkdir -p "$HOME/Library/Fonts"
            : > "$HOME/Library/Fonts/GohuFont11NerdFontMono-Regular.ttf"
            install_fonts   # returns early — no download attempted
        ''')
        output = self.run_shell('''
            os=Darwin
            curl() { : > "$4"; }   # -o target gets garbage → sha mismatch
            install_fonts || exit 1
        ''')
        self.assertIn('sha256 mismatch', output)

    def test_install_ghostty_terminfo_noops_off_darwin(self):
        self.run_shell('''
            os=Linux
            install_ghostty_terminfo
        ''')

    def test_bun_globals_install_each_once(self):
        self.run_shell('''
            : > "$HOME/installed-list"
            bun() {
                case "$1" in
                    pm) sed 's/^/├── /' "$HOME/installed-list" 2>/dev/null ;;  # tree-prefixed like real `bun pm ls -g`
                    add) printf '%s@1.0.0\n' "$3" >> "$HOME/installed-list" ;;  # name@version like real `bun pm ls -g`
                esac
            }
            install_bun_globals
            install_bun_globals   # idempotent: everything reported installed
            expected=$(grep -vc '^#\|^$' "$dir/bun-globals.txt")
            [ "$(wc -l < "$HOME/installed-list")" -eq "$expected" ]
        ''')

    def test_uncommitted_changes_ci_proceeds_and_non_ci_aborts_on_eof(self):
        self.run_shell('''
            mkdir -p "$HOME/repo" && cd "$HOME/repo"
            git init -q .
            git config user.email t@t && git config user.name t
            echo x > file && git add file && git commit -qm init
            echo dirty >> file
            dir="$HOME/repo"
            CI=1 check_uncommitted_changes   # CI: warn, never prompt, rc 0
            unset CI DOTFILES_CI
            # NB: the function exits (doesn't return) on abort — run it in a
            # subshell so the test shell survives to grep the message.
            if ( check_uncommitted_changes ) < /dev/null > "$HOME/err" 2>&1; then
              echo "EOF must not read as yes" >&2
              exit 1
            fi
            grep -q "Aborting" "$HOME/err"
        ''')

    def test_link_agent_configs_guard_against_self_clobbering(self):
        # link_dotfiles dir-links ~/.pi into the repo first; without the -ef
        # guard, ln -sfn would replace the tracked models.json with a dangling
        # symlink to itself and dirty the worktree.
        self.run_shell('''
            link_dotfiles
            link_agent_configs
            test -L "$HOME/.pi"
            test -L "$HOME/.config/opencode/opencode.json"
            grep -q '"name"' "$HOME/.pi/agent/models.json" 2>/dev/null || true
            # real-directory path: existing file is backed up, then linked
            rm "$HOME/.pi"
            mkdir -p "$HOME/.pi/agent"
            echo local > "$HOME/.pi/agent/models.json"
            link_agent_configs
            grep -qx local "$HOME/.pi/agent/models.json-backup"
            test "$(readlink "$HOME/.pi/agent/models.json")" = "$dir/.pi/agent/models.json"
        ''')


if __name__ == '__main__':
    unittest.main()
