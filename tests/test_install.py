"""Exercise installer migrations and OS routing without touching the real home."""
import os
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile
import unittest

REPO = Path(__file__).resolve().parent.parent
DEFINITIONS = (REPO / 'install').read_text().split('# --- Main ---')[0]
PACKAGE_FIXTURE = r'''
    mkdir -p "$HOME/repo/packages"
    cp "$dir/packages/names.awk" "$HOME/repo/packages/"
    dir="$HOME/repo"
    printf '  # group\n\n  fish \t# shell\n  missing-package  \n\t tree-sitter-cli  # parser tool' > "$dir/packages/$list.txt"
'''


def link_snapshot():
    """Verify a fresh CI install and emit only its sorted backup inventory."""
    home = Path.home()
    links = {name: name for name in (
        '.vimrc', '.tmux.conf', '.gitconfig', 'bin', '.config/fish',
        '.config/opencode/opencode.json', '.pi/agent/models.json', '.pi/agent/settings.json',
    )}
    links['.config/mise/conf.d/dot-files.toml'] = '.config/mise/config.toml'
    if sys.platform == 'darwin':
        links['Library/Application Support/com.mitchellh.ghostty/config'] = '.config/ghostty/config'
    else:
        links['.config/ghostty'] = '.config/ghostty'

    for parent in ('.pi', '.pi/agent', '.config/mise'):
        if (home / parent).is_symlink():
            sys.exit(f'Expected a real directory at {home / parent}')
    for dst, src in links.items():
        link, source = home / dst, REPO / src
        if source.is_symlink() or not link.is_symlink() or not link.exists() or not link.samefile(source):
            sys.exit(f'Expected {link} to be a symlink to {source}')

    for parent in sorted({(home / name).parent for name in links}):
        for path in sorted(parent.iterdir()):
            if '-backup' in path.name or '.backup' in path.name:
                print(path)


class InstallTests(unittest.TestCase):
    def run_shell(self, body, *, expected_status=0):
        with tempfile.TemporaryDirectory() as temp:
            home = Path(temp)
            definitions = home / 'definitions'
            definitions.write_text(DEFINITIONS)
            env = os.environ.copy()
            env.update(HOME=temp, TMPDIR=temp, CI='', DOTFILES_CI='')
            result = subprocess.run(
                ['bash', '-c', 'source "$1"; dir="$2"; ' + body,
                 'test', str(definitions), str(REPO)],
                env=env, cwd=temp, stdin=subprocess.DEVNULL, capture_output=True, text=True,
            )
            self.assertEqual(result.returncode, expected_status, result.stdout + result.stderr)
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

    def test_ci_and_link_only_skip_downloads_and_system_setup(self):
        self.run_shell('''
            mkdir "$HOME/stubs"
            for cmd in git curl sudo fish vim mise bun brew apt-get pkg pacman launchctl; do
                printf '#!/bin/sh\nprintf "%%s\\n" "$0" >> "$HOME/unexpected"\nexit 1\n' > "$HOME/stubs/$cmd"
                chmod +x "$HOME/stubs/$cmd"
            done
            repo="$HOME/checkout"
            mkdir -p "$repo/bin" "$repo/.pi/agent" "$repo/.config/"{fish,mise,opencode,ghostty}
            mkdir -p "$repo/tests"
            cp "$dir/install" "$repo/"
            cp "$dir/tests/test_install.py" "$repo/tests/"
            touch "$repo/.vimrc" "$repo/.tmux.conf" "$repo/.gitconfig" "$repo/.config/mise/config.toml"
            touch "$repo/.pi/agent/"{models,settings}.json "$repo/.config/opencode/opencode.json" "$repo/.config/ghostty/config"
            touch "$HOME/.vimrc"
            export PATH="$HOME/stubs:$PATH"
            for pass in 1 2; do
                if [ "$pass" = 1 ]; then
                    CI=true bash "$repo/install"
                else
                    bash "$repo/install" --link-only
                fi
                python3 "$repo/tests/test_install.py" --link-snapshot > "$HOME/snapshot.$pass"
                grep -Fxq "$HOME/.vimrc-backup" "$HOME/snapshot.$pass"
            done
            cmp "$HOME/snapshot.1" "$HOME/snapshot.2"
            test ! -e "$HOME/unexpected"
            test -d "$HOME/.vim/undo"
            # An existing but wrong target inside the repo must fail too.
            ln -sfn "$repo/.tmux.conf" "$HOME/.vimrc"
            if python3 "$repo/tests/test_install.py" --link-snapshot 2> "$HOME/err"; then exit 1; fi
            grep -Fq '.vimrc' "$HOME/err"
        ''')

    def test_vim_packages_pinned_warn_and_never_abort(self):
        # Plugins are pinned to SHAs: a fresh clone checks out the pin, an
        # existing clone fetches the pin and re-checkouts it. Sierra's first
        # clone fails (transient network error): setup must warn and keep
        # going — a plugin problem must never abort the whole install — and
        # a re-run pins the missing one. Both plugins end up at the exact
        # commit pinned in install's heredoc.
        self.run_shell('''
            git() {
                case "$1" in
                    clone)
                        url="$3"; dest="$4"
                        echo "${url##*/}" >> "$HOME/clones"
                        if [ "${url##*/}" = Sierra ] && [ ! -f "$HOME/retry" ]; then
                            touch "$HOME/retry"; return 1
                        fi
                        mkdir -p "$dest/.git" ;;
                    -C)
                        case "$3" in
                            fetch) test "$5" = origin && test -n "$6"
                                echo "fetch $6" >> "$HOME/log" ;;
                            checkout) echo "checkout ${@: -1}" >> "$HOME/log" ;;
                        esac ;;
                esac
            }
            setup_vim_packages || exit 1
            test ! -e "$HOME/.vim/pack/bundle/start/Sierra/.git"  # warned, kept going
            setup_vim_packages || exit 1          # retry clones only the miss
            test -d "$HOME/.vim/pack/bundle/start/Sierra/.git"
            test -d "$HOME/.vim/pack/bundle/start/lightline.vim/.git"
            grep -Fx 'checkout 2ec52616385b50f9580176d83209810549128402' "$HOME/log" >/dev/null
            grep -Fx 'checkout 255f61db1a4cc36ee11eb479261d6bc471ed0819' "$HOME/log" >/dev/null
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
            mkdir -p "$HOME/stubs" "$HOME/.config/fish" "$HOME/.local/share"
            ln -s "$dir/bin" "$HOME/bin"
            ln -s "$dir/.config/fish/config.fish" "$HOME/.config/fish/config.fish"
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

    def test_package_ci_requires_exact_names_even_on_empty_query(self):
        for catalog in ('', 'fish\nmissing-package-extra\ntree-sitter-cli\n'):
            with self.subTest(catalog=catalog):
                output = self.run_shell('list=freebsd\n' + PACKAGE_FIXTURE + f'''
                    printf '%s' '{catalog}' | awk -v check=FreeBSD -f "$dir/packages/names.awk" - "$dir/packages/freebsd.txt"
                ''', expected_status=1)
                self.assertIn('::error::FreeBSD package not found: missing-package\n', output)
                self.assertNotIn('#', output)
        self.run_shell('list=apt\n' + PACKAGE_FIXTURE + r'''
            printf 'fish\nmissing-package\ntree-sitter-cli\n' | awk -v check=apt -f "$dir/packages/names.awk" - "$dir/packages/apt.txt"
        ''')

    def test_freebsd_package_routing_and_unavailable_package(self):
        output = self.run_shell('list=freebsd\n' + PACKAGE_FIXTURE + r'''
            os=FreeBSD
            run_as_root() { "$@"; }
            pkg() {
                case "$1" in
                    update) return 0 ;;
                    rquery)
                        printf '%s\n' "$*" >> "$HOME/queries"
                        printf 'fish\nmissing-package-extra\ntree-sitter-cli\n' ;;
                    install) printf '%s\n' "$*" > "$HOME/installed" ;;
                esac
            }
            fish() { :; }; git() { :; }; vim() { :; }; tmux() { :; }
            fzf() { :; }; fd() { :; }; mise() { :; }; curl() { :; }
            install_system_packages
            test "$(cat "$HOME/queries")" = 'rquery -a %n'
            grep -qx 'install -y fish tree-sitter-cli' "$HOME/installed"
            install_mise_runtimes
        ''')
        self.assertIn('missing-package (skipped)', output)
        self.assertIn('automatic runtime installs are skipped', output)

    def test_freebsd_rejects_empty_or_failed_catalog_before_install(self):
        for query in ('return 0', 'echo fish; return 1'):
            with self.subTest(query=query):
                output = self.run_shell('list=freebsd\n' + PACKAGE_FIXTURE + '''
                    run_as_root() { if [ "$2" = install ]; then exit 99; fi; }
                    pkg() { ''' + query + '''; }
                    install_freebsd_packages 2>&1
                ''', expected_status=1)
                self.assertIn('FreeBSD package catalog', output)

    def test_apt_package_routing_and_unavailable_package(self):
        output = self.run_shell('list=apt\n' + PACKAGE_FIXTURE + '''
            os=Linux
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
            grep -qx 'install -y fish tree-sitter-cli' "$HOME/installed"
        ''')
        self.assertIn('missing-package (skipped)', output)

    def test_apt_skips_update_when_everything_installed(self):
        # dpkg -s works without apt lists, so a machine that already has
        # every apt.txt entry must not pay an `apt-get update` on every run
        self.run_shell('list=apt\n' + PACKAGE_FIXTURE + '''
            os=Linux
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
        self.run_shell('list=pacman\n' + PACKAGE_FIXTURE + r'''
            os=Linux
            sudo() { "$@"; }
            pacman() {
                case "$1" in
                    -Qq) printf 'bash\nmissing-package\n' ;;
                    -S) printf '%s\n' "$*" > "$HOME/installed"; cat > "$HOME/stdin" ;;
                esac
            }
            git() { :; }
            # a host with apt-get on PATH (ubuntu CI) otherwise wins the
            # elif chain before pacman is ever consulted — hide it so the
            # pacman branch is the one under test
            command() { [ "$2" != apt-get ]; }
            install_system_packages
            grep -qx -e '-S --needed --noconfirm -' "$HOME/installed"
            printf 'fish\ntree-sitter-cli\n' | cmp - "$HOME/stdin"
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

    def test_llama_router_agent_invokes_kit_script_on_darwin_only(self):
        # Darwin: setup_llama_router_macos must exec the repo's
        # macos/llama-router.sh (stubbed in the temp cwd — run_shell sets
        # $0='test', so the function resolves the script against it).
        self.run_shell('''
            os=Darwin
            mkdir -p macos
            cat > macos/llama-router.sh <<'EOF'
#!/bin/sh
printf '%s\n' "$*" >> "$HOME/llama-router-calls"
EOF
            setup_llama_router_macos
            test -s "$HOME/llama-router-calls"
        ''')
        # Linux/FreeBSD: silent no-op, nothing invoked.
        self.run_shell('''
            os=Linux
            setup_llama_router_macos
        ''')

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
                    # bare name + a version that has DRIFTED from any pin in
                    # bun-globals.txt (as after `bun update -g`): the install
                    # probe must still recognize it instead of re-adding the
                    # stale pinned version
                    add) n="${@: -1}"; printf '%s@9.9.9\n' "${n%@*}" >> "$HOME/installed-list" ;;
                esac
            }
            install_bun_globals
            install_bun_globals   # idempotent: everything reported installed
            expected=$(grep -Evc '^#|^$' "$dir/bun-globals.txt")
            [ "$(wc -l < "$HOME/installed-list")" -eq "$expected" ]
        ''')

    def test_uncommitted_changes_ci_proceeds_and_non_ci_aborts_on_eof(self):
        dirty = '''
            dir="$HOME/repo"
            git init -q "$dir"
            touch "$dir/untracked"
        '''
        self.assertIn('uncommitted changes', self.run_shell(dirty + 'CI=1 check_uncommitted_changes'))
        # An `if` around a subshell would suppress set -e inside the function.
        output = self.run_shell(dirty + 'check_uncommitted_changes', expected_status=1)
        self.assertIn('Aborting.', output)

    def test_agent_parent_link_cannot_replace_source_with_self_link(self):
        self.run_shell('''
            dir="$HOME/repo"
            mkdir -p "$dir/.config/opencode" "$HOME/.config"
            src="$dir/.config/opencode/opencode.json"
            echo tracked > "$src"
            ln -s "$dir/.config/opencode" "$HOME/.config/opencode"
            link_agent_configs
            test ! -L "$src"
            echo tracked | cmp - "$src"
            test ! -e "$src-backup"
        ''')

    def test_agent_links_preserve_sources_and_local_state(self):
        # Never use the checkout as the fixture: the self-link regression
        # would replace tracked files via an existing parent symlink.
        for layout in ('fresh', 'local', 'legacy', 'external', 'linked-agent'):
            with self.subTest(layout=layout):
                self.run_shell('layout=' + layout + r'''
                    dir="$HOME/repo"
                    mkdir -p "$dir/bin" "$dir/.pi/agent" "$dir/.config/opencode"
                    for file in models.json settings.json; do
                        echo "tracked $file" > "$dir/.pi/agent/$file"
                    done
                    echo tracked > "$dir/.config/opencode/opencode.json"
                    case "$layout" in
                        local) mkdir -p "$HOME/.pi/agent" ;;
                        legacy) ln -s "$dir/.pi" "$HOME/.pi" ;;
                        external) mkdir -p "$HOME/external/agent"; ln -s "$HOME/external" "$HOME/.pi" ;;
                        linked-agent)
                            mkdir -p "$HOME/.pi" "$HOME/external/agent"
                            ln -s "$HOME/external/agent" "$HOME/.pi/agent" ;;
                    esac
                    if [ "$layout" != fresh ]; then echo state > "$HOME/.pi/agent/sentinel"; fi
                    case "$layout" in
                        local|external|linked-agent) echo local > "$HOME/.pi/agent/settings.json" ;;
                    esac
                    for pass in 1 2; do
                        link_dotfiles
                        link_agent_configs
                        test ! -e "$HOME/.pi-backup"
                        test -L "$HOME/.config/opencode/opencode.json"
                        test "$HOME/.config/opencode/opencode.json" -ef "$dir/.config/opencode/opencode.json"
                        if [ "$layout" != fresh ]; then grep -qx state "$HOME/.pi/agent/sentinel"; fi
                        case "$layout" in
                            legacy) test "$(readlink "$HOME/.pi")" = "$dir/.pi" ;;
                            external) test "$(readlink "$HOME/.pi")" = "$HOME/external" ;;
                            linked-agent) test "$(readlink "$HOME/.pi/agent")" = "$HOME/external/agent" ;;
                            *) test ! -L "$HOME/.pi"; test ! -L "$HOME/.pi/agent" ;;
                        esac
                        for file in models.json settings.json; do
                            src="$dir/.pi/agent/$file"
                            dst="$HOME/.pi/agent/$file"
                            test -f "$src"
                            test ! -L "$src"
                            echo "tracked $file" | cmp - "$src"
                            if [ "$layout" = fresh ] || [ "$layout" = local ]; then
                                test -L "$dst"
                                test "$dst" -ef "$src"
                            fi
                        done
                        if [ -d "$HOME/external" ]; then
                            test ! -e "$HOME/external/agent/models.json"
                            grep -qx local "$HOME/external/agent/settings.json"
                        fi
                        if [ "$layout" = local ]; then
                            grep -qx local "$HOME/.pi/agent/settings.json-backup"
                            test ! -e "$HOME/.pi/agent/settings.json-backup.1"
                        fi
                    done
                ''')

    def test_configure_opencode_service_sets_once_and_skips_when_absent(self):
        self.run_shell(r'''
            mkdir -p "$HOME/stubs"
            cat > "$HOME/stubs/opencode" <<'EOF'
#!/bin/sh
printf '%s\n' "$*" >> "$HOME/opencode-calls"
if [ "$1 $2" = "service get" ] && [ -f "$HOME/configured" ]; then
    printf '{\n  "password": "host-local",\n  "hostname": "0.0.0.0"\n}\n'
fi
if [ "$1 $2" = "service set" ]; then touch "$HOME/configured"; fi
EOF
            chmod +x "$HOME/stubs/opencode"
            PATH="$HOME/stubs:$PATH"
            configure_opencode_service
            grep -qx 'service set hostname 0.0.0.0' "$HOME/opencode-calls"
            # already configured: a re-run must not touch the service again
            : > "$HOME/opencode-calls"
            configure_opencode_service
            ! grep -q 'service set' "$HOME/opencode-calls"
            # no opencode binary: silent no-op (PATH stripped so the real
            # opencode from the invoking environment can't leak in)
            rm "$HOME/stubs/opencode"
            hash -r
            mkdir "$HOME/empty-path"
            PATH="$HOME/empty-path"
            configure_opencode_service
            ! grep -q 'service set' "$HOME/opencode-calls"
        ''')


if __name__ == '__main__':
    if sys.argv[1:] == ['--link-snapshot']:
        link_snapshot()
    else:
        unittest.main()
