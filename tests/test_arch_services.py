"""Exercise Arch setup and verifier sections offline, without an installed guest."""
from pathlib import Path
import shutil
import subprocess
import tempfile
import unittest

ROOT = Path(__file__).resolve().parent.parent
POST = (ROOT / 'arch/post-install.sh').read_text()
VERIFY = (ROOT / 'arch/verify-install.sh').read_text()


def section(script, start, end):
    return script[script.index(start):script.index(end, script.index(start))]


class ArchServices(unittest.TestCase):
    def setUp(self):
        temp = tempfile.TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        self.home = Path(temp.name)
        self.tools = self.home / 'tools'
        self.tools.mkdir()
        # Do not put the real sudo, systemctl, git or provisioning tools on PATH.
        for tool in 'awk basename cat cmp cut dirname grep head ls mktemp python3 sed tr'.split():
            (self.tools / tool).symlink_to(shutil.which(tool))
        self.tree = self.home / 'dot-files'
        (self.tree / 'arch').mkdir(parents=True)
        for name in ('install', 'arch/post-install.sh', 'arch/verify-install.sh'):
            (self.tree / name).write_text('# fixture\n')
            (self.tree / name).chmod(0o755)

    def run_bash(self, script, *args, status=0, stdin='', **env):
        script = script.replace('/home/$TARGET_USER', '$HOME')
        result = subprocess.run([shutil.which('bash'), '-c', script, 'fixture', *args],
                                env=dict(PATH=str(self.tools), HOME=str(self.home),
                                         TMPDIR=str(self.home), USER='tester', TARGET_USER='tester',
                                         VIRT='kvm', **env), cwd=self.home,
                                capture_output=True, text=True, input=stdin)
        log = result.stdout + result.stderr
        self.assertEqual(result.returncode, status, log)
        return log

    def verify(self, snippet, *args, **opts):
        if args == ('--vm',):
            opts.setdefault('stdin', 'inert input token\n')
        return self.run_bash(self.stub + VERIFY.split('hdr "Secure Boot"')[0]
                             + snippet + '\nexit "$FAIL"', *args, **opts)

    stub = '''
        systemd-detect-virt() { echo "${DETECT:-$VIRT}"; return "${DETECT_RC:-0}"; }
        getent() { echo 'tester:x:1000:1000::/home/tester:/usr/bin/fish'; }
        sudo() {
            local token
            if [[ $1 != -kS || $2 != -p || $3 != '' || $* == *token* ]]; then return 7; fi
            shift 3
            IFS= read -r token || return 7
            [[ $token == 'inert input token' ]] || return 7
            case "$1" in
                test) return 0 ;;
                efibootmgr|nft|sshd|ss|bootctl) "$@" ;;
                *) echo "sudo $*" >&2; return 99 ;;
            esac
        }
    '''

    def test_vm_stdin_not_exported_or_required_for_normal_run(self):
        self.verify(':', '--vm', status=2, stdin='')
        self.verify(':', '--vm', status=2, stdin='\n')
        log = self.verify('''
            ss() { export -p; }
            privileged ss || exit 7
            privileged ss || exit 7
        ''', '--vm')
        self.assertNotIn('inert input token', log)
        self.verify('IFS= read -r line && [[ $line == sentinel ]] || exit 7', stdin='sentinel\n')

    def test_checkout_mode_requires_explicit_guest(self):
        snippet = section(VERIFY, 'hdr "Dot-files"', 'hdr "Gaming runtime"')
        self.verify(snippet, '--vm')
        self.verify(snippet, status=1)
        for args in (('--vm', '--vm'), ('--unknown',)):
            self.verify(snippet, *args, status=2)
        for opts in ({'DETECT': 'none'}, {'DETECT': 'vmware'}, {'DETECT_RC': '1'}):
            self.verify(snippet, '--vm', status=2, **opts)
        (self.tree / 'install').unlink()
        self.verify(snippet, '--vm', status=1, DETECT='qemu')

    def test_post_install_tree_never_pulls_in_vm(self):
        # Run only target validation/checkout, never the package steps.
        script = (self.stub + 'sudo() { echo "sudo $*"; return 99; }\n' + POST.split('[[ $EUID')[0]
                  + section(POST, 'step "Target user:', 'step "Multilib')
                  + section(POST, 'step "Dot-files:', '# Preflight:'))
        log = self.run_bash(script, DOTFILES_VM_TEST='1')
        self.assertNotIn('git ', log)
        self.run_bash(script, DOTFILES_VM_TEST='1', DETECT='none', status=1)
        self.run_bash(script, status=1)  # a normal run must reject a gitless checkout
        (self.tree / 'install').unlink()
        self.run_bash(script, DOTFILES_VM_TEST='1', status=1)

    def test_guest_dotfiles_installer_is_noninteractive_and_required(self):
        script = POST.split('[[ $EUID')[0] + '''
            sudo() { echo "$*"; return "${INSTALL_RC:-0}"; }
        ''' + section(POST, ': > "$FIRST_RUN_STAMP"', '# Dark theme').split('\n', 2)[2]
        self.assertIn('DOTFILES_CI=1', self.run_bash(script, DOTFILES_VM_TEST='1'))
        self.run_bash(script, DOTFILES_VM_TEST='1', INSTALL_RC='7', status=1)
        self.assertNotIn('DOTFILES_CI=1', self.run_bash(script))

    def test_vm_skips_only_absent_amd_not_packages_or_probe_errors(self):
        snippet = '''
            pacman() { [[ $2 != "${MISSING:-}" ]]; }
            lspci() { echo "00:03.0 0300: ${GPU:-1234}:1111"; return "${PCI_RC:-0}"; }
            lsmod() { echo 'amdgpu 123'; }
            vulkaninfo() { echo "${VULKAN:-RADV}"; }
            wlr-randr() { return 1; }
        ''' + section(VERIFY, 'hdr "GPU ', 'hdr "sway WM"')
        self.assertIn('SKIP', self.verify(snippet, '--vm'))
        self.verify(snippet, '--vm', MISSING='lib32-vulkan-radeon', status=1)
        self.verify(snippet, '--vm', PCI_RC='1', status=1)
        self.verify(snippet, GPU='1234', VULKAN='llvmpipe', status=2)
        self.verify(snippet, '--vm', GPU='1002', VULKAN='llvmpipe', status=1)
        self.verify(snippet, GPU='1002')
        self.verify(snippet, GPU='1002', VULKAN='llvmpipe', status=1)

    def test_firmware_entry_must_be_active_and_in_boot_order(self):
        preset = self.home / 'linux.preset'
        preset.write_text("PRESETS=('default' 'fallback')\n")
        snippet = '''
            bootctl() { echo 'systemd-boot'; return "${BOOTCTL_RC:-0}"; }
            efibootmgr() {
                echo "BootOrder: ${ORDER:-000A}"
                echo "Boot000A${ACTIVE-*} Linux Boot Manager    HD(1,GPT)"
                return "${EFI_RC:-0}"
            }
        ''' + section(VERIFY, 'hdr "Dual boot', 'hdr "Filesystem').replace('/etc/mkinitcpio.d', '.').replace('/boot', './esp')
        self.verify(snippet, '--vm')
        for opts in ({'ACTIVE': ''}, {'ORDER': '000B'}, {'EFI_RC': '1'}, {'BOOTCTL_RC': '1'}):
            self.verify(snippet, '--vm', status=1, **opts)
        preset.write_text("# PRESETS=('default' 'fallback')\nPRESETS=('default')\n")
        self.verify(snippet, '--vm', status=1)

    def test_enable_user_units_offline_by_real_name(self):
        units = self.home / 'units'
        units.mkdir()
        name = 'app-dev.lizardbyte.app.Sunshine.service'
        (units / name).touch()
        script = POST.split('[[ $EUID')[0] + '''
            id() { echo 1000; }
            install() { :; }
            sudo() {
                echo "$*" >> "$HOME/calls"
                [[ $* == *'-u tester '* && $* == *'SYSTEMCTL_INSTALL_CLIENT_SIDE=1 '* &&
                   $* == *'--no-reload enable '* && $* != *--now* ]]
            }
        ''' + section(POST, '# Autostart with the session', '# BT audio A2DP-only drop-in:')
        script = script.replace('/usr/lib/systemd/user', str(units)).replace('/run/user', './runtime')
        for unit in (name, 'sunshine.service'):
            (self.home / 'calls').write_text('')
            self.assertNotIn('could not enable', self.run_bash(script))
            calls = (self.home / 'calls').read_text()
            for required in (unit, 'pipewire.socket', 'pipewire-pulse.socket', 'wireplumber.service'):
                self.assertIn('enable ' + required + '\n', calls)
            self.assertNotIn(' --now', calls)
            (units / unit).rename(units / 'sunshine.service')

    def test_enabled_units_not_aliases_or_failed_sockets(self):
        snippet = '''
            pacman() { :; }
            systemctl() {
                local unit="${!#}"
                case "$*" in
                  *is-enabled*)
                    [[ $unit != "${DISABLED:-}" ]] || { echo disabled; return 1; }
                    case "$unit" in
                      app-*) [[ ${LEGACY:-} ]] && return 1 ;;
                      sunshine.service) [[ ${LEGACY:-} ]] || { echo alias; return; } ;;
                    esac
                    echo enabled ;;
                  *is-failed*) [[ $unit == "${FAILED:-}" ]] ;;
                  *is-active*) [[ $unit != "${INACTIVE:-pipewire.service}" ]] ;;
                  *) return 1 ;;
                esac
            }
        ''' + section(VERIFY, 'SUNSHINE_UNIT=', 'hdr "Timers / maintenance"')
        self.verify(snippet, '--vm')
        self.verify(snippet, '--vm', LEGACY='1')
        self.verify(snippet, status=1)  # hardware still expects running PipeWire
        for unit in ('app-dev.lizardbyte.app.Sunshine.service', 'pipewire.socket',
                     'pipewire-pulse.socket', 'wireplumber.service'):
            self.verify(snippet, '--vm', DISABLED=unit, status=1)
        self.verify(snippet, '--vm', INACTIVE='pipewire.socket', status=1)
        self.verify(snippet, '--vm', FAILED='pipewire.service', status=1)

    def test_keyboard_rebuilt_even_when_fallback_exists(self):
        script = POST.split('[[ $EUID')[0] + f'TREE="{ROOT}"\n' + '''
            mkinitcpio() { echo "rebuild $*"; return "${MK_RC:-0}"; }
        ''' + section(POST, 'step "Fallback initramfs', 'step "Boot order:')
        script = script.replace('/etc/mkinitcpio.d/', './').replace('/etc/mkinitcpio.conf', './hooks').replace('/boot/', './')
        conf = self.home / 'hooks'
        (self.home / 'linux.preset').write_text("PRESETS=('default' 'fallback')\n")
        (self.home / 'initramfs-linux-fallback.img').write_text('previous')
        conf.write_text('# keyboard\nHOOKS=(base udev autodetect encrypt filesystems) # keyboard\n')
        self.assertIn('rebuild -P', self.run_bash(script))
        self.assertIn('keyboard autodetect', conf.read_text())
        conf.write_text('HOOKS=(base udev sd-encrypt filesystems)\n')
        self.run_bash(script, MK_RC='1', status=1)
        self.assertIn('keyboard sd-encrypt', conf.read_text())
        conf.write_text('# HOOKS=(keyboard)\nHOOKS=(base udev filesystems)\n')
        self.run_bash(script, status=1)

    def test_sshd_policy_and_listener_are_effective(self):
        config = ("port 8631\nallowusers tester\npermitrootlogin no\npasswordauthentication no\n"
                  "kbdinteractiveauthentication no\npubkeyauthentication yes\nx11forwarding no\nmaxauthtries 3")
        listening = 'LISTEN 0 128 0.0.0.0:8631 0.0.0.0:* users:(("sshd",pid=1,fd=3))'
        stubs = '''
            systemctl() { :; }
            ss() { echo "$LISTENERS"; }
            sshd() { [[ $1 == -T || $1 == -G ]] || return 7; echo "$CONFIG"; return "${SSH_RC:-0}"; }
        '''
        snippet = stubs + section(VERIFY, 'hdr "SSH (', '[[ -s "$HOME/.ssh/authorized_keys"')
        snippet = snippet.replace('/etc/ssh/', './')
        self.verify(snippet, '--vm', CONFIG=config, LISTENERS=listening)
        for invalid in (config + '\nport 22', config + '\nallowusers other',
                        config.replace('no', 'yes'), config.replace('kbdinteractiveauthentication no',
                                                                     'kbdinteractiveauthentication yes')):
            self.verify(snippet, '--vm', CONFIG=invalid, LISTENERS=listening, status=1)
        for invalid in (listening.replace('sshd', 'other'), listening + '\n' + listening.replace('8631', '22')):
            self.verify(snippet, '--vm', CONFIG=config, LISTENERS=invalid, status=1)
        self.verify(snippet, '--vm', CONFIG=config, LISTENERS=listening, SSH_RC='1', status=1)
        post = POST.split('[[ $EUID')[0] + stubs + '''
            systemctl() { echo "ctl: $*"; [[ $1 != "${UNSUPPORTED:-}" ]]; }
        ''' + section(POST, "SSH_CONFIG=$(sshd -T |", 'step "nftables:')
        self.assertIn('ctl: enable sshd.service', self.run_bash(post, CONFIG=config, LISTENERS=listening))
        fallback = self.run_bash(post, CONFIG=config, LISTENERS=listening, UNSUPPORTED='reload')
        self.assertIn('--kill-whom=main --signal=HUP', fallback)
        self.assertNotIn('ctl:', self.run_bash(post, CONFIG=config + '\nport 22', LISTENERS=listening, status=1))

    def test_firewall_replaces_only_stock_and_never_flushes_live_custom_rules(self):
        script = POST.split('[[ $EUID')[0] + '''
            pacman() { [[ $* == '-Qii nftables' ]] || return 1; echo "${CATALOG:-$STATE $NFT_CONF}"; }
            nft() { echo "nft: $*" >&2; if [[ $* == 'list ruleset' ]]; then echo "${LIVE:-}"; fi; }
            systemctl() { echo "ctl: $*"; }
        ''' + section(POST, 'step "nftables:', 'step "sway config:')
        script = script.replace('/etc/nftables.conf', './nftables.conf')
        conf = self.home / 'nftables.conf'
        stock = 'table inet filter { }\n'
        custom = '# Managed by dot-files arch/post-install.sh\nchain output { policy accept; }\n'
        for text, state, live in ((custom, 'MODIFIED', ''), (stock, 'UNMODIFIED', 'table ip local { }'),
                                  ('# policy accept;\n', 'UNKNOWN', '')):
            conf.write_text(text)
            log = self.run_bash(script, STATE=state, LIVE=live)
            self.assertEqual(conf.read_text(), text)
            self.assertNotIn('nft: -f', log)
            self.assertNotIn('ctl: enable', log)
        for row in ('UNMODIFIED ./nftables.conf', 'Backup Files    : ./nftables.conf [unmodified]'):
            conf.write_text(stock)
            log = self.run_bash(script, CATALOG=row)
            self.assertIn('policy drop;', conf.read_text())
            self.assertIn('ctl: enable --now nftables.service', log)
        for row in ('Backup Files : ./nftables.conf [modified]', 'Backup Files : ./different.conf [unmodified]'):
            conf.write_text(custom)
            self.assertNotIn('nft: -f', self.run_bash(script, CATALOG=row))
            self.assertEqual(conf.read_text(), custom)

    def test_live_firewall_must_match_kit_and_be_enabled(self):
        rules = section(POST, 'table inet filter {', '\nEOF')
        snippet = '''
            nft() { if [[ ${DENIED:-} ]]; then echo 'Operation not permitted' >&2; return 1; fi; echo "$LIVE"; }
            systemctl() { [[ $1 != "${DISABLED:-}" ]]; }
        ''' + section(VERIFY, 'hdr "Firewall', "printf '\\n\\033[1mResult:")
        self.verify(snippet, '--vm', LIVE=rules)
        # nft lists sorted/line-wrapped sets with numeric priorities and protocols.
        self.verify(snippet, '--vm', LIVE=rules.replace('priority filter', 'priority 0')
                    .replace('47998-48002, 48010, 5353', '5353, 47998-48002, 48010')
                    .replace(', 172.16', ',\n  172.16').replace('l4proto ipv6-icmp', 'l4proto 58'))
        for invalid in ('', 'set private_v4', rules.replace('policy drop;', 'policy accept;'),
                        rules.replace('8631, ', ''), rules.replace('10.0.0.0/8', '0.0.0.0/0'),
                        rules.replace('ip saddr @private_v4 tcp', 'tcp'),
                        rules.replace('ct state invalid drop', 'accept')):
            self.verify(snippet, '--vm', LIVE=invalid, status=1)
        for state in ('is-active', 'is-enabled'):
            self.verify(snippet, '--vm', LIVE=rules, DISABLED=state, status=1)
        self.verify(snippet, '--vm', DENIED='1', status=1)
        self.assertIn('permi', self.verify(snippet, DENIED='1').lower())

    def test_uuid_mounts_and_exact_btrfs_root(self):
        snippet = '''
            findmnt() {
                case "$*" in
                    *--fstab*' -M /') echo "UUID=root btrfs rw,subvol=${SUBVOL:-/@}" ;;
                    *--fstab*' -M /boot') echo 'UUID=ABC-123 vfat rw' ;;
                    *' -M /') echo "${ROOT_UUID:-root} btrfs ${FSROOT:-/@} rw,subvol=/@" ;;
                    *' -M /boot') echo "${BOOT_UUID:-ABC-123} ${TYPE:-vfat} / rw"; return "${BOOT_RC:-0}" ;;
                    *) return 1 ;;
                esac
            }
        ''' + section(VERIFY, 'hdr "Filesystem', 'hdr "Time"').replace('/etc/fstab', 'fstab')
        (self.home / 'fstab').write_text('# /dev/nvme0n1\n')
        self.verify(snippet, '--vm')
        self.verify(snippet, SUBVOL='@')
        for opts in ({'SUBVOL': '@home'}, {'FSROOT': '/@home'}, {'ROOT_UUID': 'other'},
                     {'TYPE': 'btrfs'}, {'BOOT_UUID': 'other'}, {'BOOT_RC': '1'}):
            self.verify(snippet, '--vm', status=1, **opts)


if __name__ == '__main__':
    unittest.main()
