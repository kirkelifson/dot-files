"""Supervise a fresh QEMU install. All state belongs to this one run."""
from contextlib import contextmanager
import os
from pathlib import Path
import platform
import re
import secrets
import shutil
import signal
import subprocess
import sys
import time
import uuid

from qmp import QMP

HERE = Path(__file__).resolve().parent
STATE = HERE / 'vm'
START = time.monotonic()
PORTS = {}


def stage(message):
    print(f'[{time.monotonic() - START:6.1f}s] {message}', flush=True)


def firmware():
    for directory in ('/usr/share/edk2/x64', '/usr/share/OVMF', '/usr/share/ovmf',
                      '/usr/share/qemu', '/opt/homebrew/share/qemu'):
        for suffix in ('.4m.fd', '.4M.fd', '_4M.fd', '.fd'):
            code = Path(directory, 'OVMF_CODE' + suffix)
            template = Path(directory, 'OVMF_VARS' + suffix)
            if code.is_file() and template.is_file():
                return code, template
        code = Path(directory, 'edk2-x86_64-code.fd')
        template = Path(os.environ.get('VM_OVMF_VARS', Path(directory, 'edk2-i386-vars.fd')))
        if code.is_file() and template.is_file():
            if code.stat().st_size + template.stat().st_size not in (2**21, 2**22):
                raise RuntimeError('Incompatible edk2 code and vars sizes')
            return code, template
    raise RuntimeError('No matching OVMF code/vars pair; see arch/test/README.md (VM_OVMF_VARS)')


def machine():
    for tool in ('qemu-system-x86_64', 'qemu-img', 'ssh', 'tesseract'):
        if not shutil.which(tool):
            raise RuntimeError(f'Missing {tool}')
    if 'eng' not in subprocess.check_output(['tesseract', '--list-langs'], text=True).splitlines():
        raise RuntimeError('Install English Tesseract data')
    if platform.system() == 'Darwin':
        accel, cpu = 'tcg,thread=multi', 'max'
    elif platform.machine() == 'x86_64' and os.access('/dev/kvm', os.R_OK | os.W_OK):
        accel, cpu = 'kvm', 'host'
    else:
        raise RuntimeError('Native Linux tests require x86_64 KVM')
    smp = int(os.environ.get('VM_SMP', '8'))
    mem = int(os.environ.get('VM_MEM', '8192'))
    code, template = firmware()
    stage(f'{accel}, {smp} CPUs, {mem} MiB, {code}')
    return ['qemu-system-x86_64', '-machine', 'q35', '-accel', accel, '-cpu', cpu,
            '-smp', str(smp), '-m', str(mem), '-display', 'none', '-monitor', 'none',
            '-drive', f'if=pflash,format=raw,readonly=on,file={code}',
            '-drive', 'if=pflash,format=raw,file=vars.fd', '-pidfile', 'qemu.pid',
            '-drive', 'if=none,id=disk,format=qcow2,file=disk.qcow2',
            '-device', 'virtio-blk-pci,drive=disk,serial=kit-disposable',
            '-device', 'qemu-xhci', '-device', 'usb-kbd',
            '-nic', 'user,model=virtio-net-pci,hostfwd=tcp:127.0.0.1:0-:22,hostfwd=tcp:127.0.0.1:0-:8631',
            '-qmp', 'unix:qmp.sock,server=on,wait=off'], template


def forwarded_ports(text):
    # Let QEMU bind free ports atomically, then get them from its private QMP.
    rows = re.findall(r'TCP\[HOST_FORWARD\]\s+\d+\s+127\.0\.0\.1\s+(\d+)\s+\S+\s+(\d+)\s', text)
    ports = {guest: host for host, guest in rows}
    if set(ports) != {'22', '8631'} or len(rows) != 2:
        raise ValueError('Missing or ambiguous loopback forwards')
    return ports


@contextmanager
def launch(command):
    process = subprocess.Popen(command, cwd=STATE, stdin=subprocess.DEVNULL)
    try:
        q = QMP(str(STATE / 'qmp.sock'))
        if process.poll() is not None:
            raise RuntimeError('QEMU failed to start; check loopback port availability')
        info = q.cmd('human-monitor-command', **{'command-line': 'info usernet'})
        PORTS.update(forwarded_ports(info['return']))
        yield q
        if process.wait(timeout=150) != 0:
            raise RuntimeError('Unexpected QEMU exit')
    finally:
        PORTS.clear()
        if process.poll() is None:
            process.terminate()
            try:
                process.wait(timeout=15)
            except subprocess.TimeoutExpired:
                process.kill()
                process.wait()


def ssh(endpoint, command, *, data=None, timeout=25):
    user = 'root' if endpoint == 'live' else 'vmtest'
    port = PORTS['8631' if endpoint == 'desktop' else '22']
    alias = 'live' if endpoint == 'live' else 'installed'
    args = ['ssh', '-F', '/dev/null', '-T', '-oBatchMode=yes', '-oIdentitiesOnly=yes',
            '-oConnectTimeout=6', '-oServerAliveInterval=15', '-oLogLevel=ERROR',
            '-oHostKeyAlias=' + alias, '-oUserKnownHostsFile=' + str(STATE / 'known_hosts'),
            '-oStrictHostKeyChecking=' + ('accept-new' if endpoint == 'live' else 'yes'),
            '-i', str(STATE / 'key'), '-p', port, f'{user}@127.0.0.1', command]
    p = subprocess.run(args, input=data or b'', capture_output=True, timeout=timeout)
    if p.returncode and timeout > 30:
        print(p.stdout[-1500:].decode(errors='replace'), p.stderr[-500:].decode(errors='replace'), file=sys.stderr)
    p.check_returncode()
    return p.stdout.decode(errors='replace')


def wait_for(read, seconds, label, interval=2):
    deadline = time.monotonic() + seconds
    reported = -30.0  # first progress line at 30s
    while time.monotonic() < deadline:
        waited = seconds - (deadline - time.monotonic())
        if waited - reported >= 30:
            stage(f'waiting for {label} ({waited:.0f}s elapsed)')
            reported = waited
        try:
            result = read()
            if result:
                return result
        except subprocess.TimeoutExpired:
            pass  # transient ssh stall: keep polling until the deadline
        except subprocess.CalledProcessError as error:
            if error.returncode != 255:  # ssh connection not ready vs. failed command
                raise
        time.sleep(interval)
    raise TimeoutError('Timed out waiting for ' + label)


def install(q, password, luks):
    # Read the actual tty. OCR is needed only in the initramfs, before SSH.
    for prompt, answer in [('Hostname for the new system', 'kit-test'), ('Disks to PROTECT', ''),
                           ('Type the device to wipe', '/dev/vda'), ('Retype the device path', '/dev/vda'),
                           ('Desktop username:', 'vmtest'), ('Login password:', password),
                           ('Confirm Login password:', password), ('LUKS passphrase:', luks),
                           ('Confirm LUKS passphrase:', luks), ('Press Enter to start wiping /dev/vda', '')]:
        wait_for(lambda: prompt in ssh('live', 'cat /dev/vcs1'),
                 900 if prompt.startswith('Hostname') else 45, prompt, 1)
        q.type_line(answer)
    stage('Installing to the disposable disk')
    result = wait_for(lambda: ssh('live', 'if test -f /run/arch-kit.result; then cat /run/arch-kit.result; fi').strip(),
                      2700, 'live installer exit', 10)
    if result != '0':
        raise RuntimeError(f'Live installer failed (status {result})')


def unlock(q, luks):
    def prompt():
        # A failed screendump or OCR pass is transient: return None and keep
        # polling instead of aborting a 600s wait on one bad frame.
        try:
            if not q.screendump(str(STATE / 'unlock.png')):
                return None
            text = subprocess.run(['tesseract', str(STATE / 'unlock.png'), 'stdout', '--psm', '6'],
                                  capture_output=True, text=True, timeout=20).stdout
        except (OSError, subprocess.SubprocessError):
            return None
        return re.search(r'passphrase|pass phrase|unlock (?:disk|volume)|password for (?:disk|volume)', text, re.I)
    wait_for(prompt, 600, 'encrypted-root prompt', 3)
    q.type_line(luks)


def boot_id(value, old=None):
    value = str(uuid.UUID(value.strip()))
    if value == old:
        raise ValueError('SSH returned on the previous boot')
    return value


def check_post(log):
    outcomes = re.findall(r'post-install summary: \d+ warn\(s\), (\d+) fail\(s\)', log)
    if outcomes != ['0'] or 'Done. Next: reboot' not in log:
        raise ValueError('Missing or unsuccessful post-install completion')


def smoke(command, template, image):
    shutil.copyfile(template, STATE / 'vars.fd')
    # The live session never touches the disk: keep it small instead of sparse-64G.
    subprocess.run(['qemu-img', 'create', '-f', 'qcow2', str(STATE / 'disk.qcow2'), '2G'], check=True)
    with launch([*command, '-cdrom', str(image), '-boot', 'once=d']) as q:
        wait_for(lambda: ssh('live', 'true') is not None, 900, 'live ISO ssh')
        stage('Asserting the live guest over SSH (never OCR)')
        # autostart may lag sshd on fast boots (page-cache-warm ISO boots in
        # ~25s): poll guest-side instead of failing the first reachable instant.
        # installer.py is deliberately NOT +x on the live image (autostart runs
        # it via python3; profiledef only grants 755 to autostart.sh).
        ssh('live', 'for i in $(seq 1 60); do '
                    'test -s /root/.ssh/authorized_keys && pgrep -f autostart.sh >/dev/null '
                    '&& test -s /root/installer.py && exit 0; sleep 5; done; exit 1',
            timeout=330)
        stage('Live boot verified; powering off')
        ssh('live', 'systemctl poweroff --no-block')
    stage('Smoke validation passed')


def clear_stale_state():
    """Smoke never depends on a previous run: drop its runtime state but keep
    iso/ and key/ so a failed smoke can rerun without rebuilding the ISO."""
    pid_file = STATE / 'qemu.pid'
    if pid_file.is_file():
        try:
            os.kill(int(pid_file.read_text()), 0)
        except (ValueError, ProcessLookupError):
            pass  # stale pid
        else:
            sys.exit('A guest from a previous run is still alive; stop it first')
        pid_file.unlink()
    for name in ('vars.fd', 'disk.qcow2', 'qmp.sock', 'known_hosts'):
        (STATE / name).unlink(missing_ok=True)


def run(command, template, image):
    shutil.copyfile(template, STATE / 'vars.fd')
    subprocess.run(['qemu-img', 'create', '-f', 'qcow2', str(STATE / 'disk.qcow2'), '64G'], check=True)
    password, luks = secrets.token_hex(12), secrets.token_hex(12)
    login = (password + '\n').encode()
    with launch([*command, '-cdrom', str(image), '-boot', 'once=d']) as q:
        install(q, password, luks)
        stage('Preparing SSH on the verified mounts')
        ssh('live', 'bash -s', data=(HERE / 'setup-installed.sh').read_bytes(), timeout=120)
        public = ssh('live', 'cat /mnt/etc/ssh/ssh_host_ed25519_key.pub').strip()
        if not re.fullmatch(r'ssh-ed25519 [A-Za-z0-9+/=]+( [^\n]*)?', public):
            raise ValueError('Expected the installed SSH host public key')
        with (STATE / 'known_hosts').open('a') as out:
            out.write(f'installed {public}\n')
        ssh('live', 'systemctl poweroff --no-block')

    stage('Booting the encrypted disk with the original NVRAM')
    with launch(command) as q:
        unlock(q, luks)
        read_id = 'cat /proc/sys/kernel/random/boot_id'
        before = boot_id(wait_for(lambda: ssh('first', read_id), 600, 'first disk boot'))
        stage('Running post-install on the supplied checkout')
        ssh('first', 'mkdir dot-files && tar -C dot-files -xf -',
            data=(STATE / 'tree.tar').read_bytes(), timeout=120)
        # --wait propagates the real service exit. No log polling or reusable
        # status marker: losing the connection also fails the run.
        log = ssh('first', "sudo -kS -p '' systemd-run --wait --collect --pipe --unit=kit-post "
                  "--setenv=TARGET_USER=vmtest --setenv=DOTFILES_VM_TEST=1 "
                  "bash /home/vmtest/dot-files/arch/post-install.sh", data=login, timeout=3600)
        (STATE / 'post-install.log').write_text(log)
        check_post(log)
        print(log.split('post-install summary:')[-1].strip())
        stage('Requesting clean reboot over hardened SSH')
        ssh('desktop', "sudo -kS -p '' systemctl reboot --no-block", data=login)
        unlock(q, luks)
        after = boot_id(wait_for(lambda: ssh('desktop', read_id), 600, 'second disk boot'), before)
        stage(f'Boot ID {before} -> {after}; verifying as desktop user')
        log = ssh('desktop', 'systemctl is-system-running --wait >/dev/null; '
                  'bash ~/dot-files/arch/verify-install.sh --vm', data=login, timeout=300)
        print(log)
        (STATE / 'verify.log').write_text(log)
        ssh('desktop', "sudo -kS -p '' systemctl poweroff --no-block", data=login)
    stage('Full guest validation passed')


def main():
    if os.environ.get('CI') or sys.argv[1:] not in (['preflight'], ['smoke'], ['all']):
        sys.exit('Local only: run-vm-test.sh {preflight|smoke|all}')
    command, template = machine()
    if sys.argv[1] == 'preflight':
        return
    image, = (STATE / 'iso').glob('*.iso')
    if not (STATE / 'key').is_file() or not image.stat().st_size or STATE.is_symlink():
        sys.exit('Build a fresh test image with arch/build-iso.sh --vm')
    if sys.argv[1] == 'smoke':
        clear_stale_state()
    elif any(os.path.lexists(STATE / name) for name in ('qemu.pid', 'vars.fd', 'disk.qcow2', 'qmp.sock', 'known_hosts')):
        sys.exit('Refusing to reuse guest state; prepare a fresh VM workspace')
    for sig in (signal.SIGHUP, signal.SIGTERM):
        signal.signal(sig, lambda *_: sys.exit(1))
    if sys.argv[1] == 'smoke':
        smoke(command, template, image)
    else:
        run(command, template, image)


if __name__ == '__main__':
    try:
        main()
    except (RuntimeError, ValueError, OSError, subprocess.SubprocessError) as exc:
        sys.exit(f'VM validation failed: {exc}')
