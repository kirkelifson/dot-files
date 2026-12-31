#!/usr/bin/env bash
# Prepare the live profile, then build in a disposable amd64 container
# (docker where present — CI runners — else podman).
# --prep-only and --prep-vm stop before the container for native Arch builders.
set -euo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")"
case ${1:-} in
  ''|--shell|--prep-only) key=ssh/authorized_keys; out=iso/out ;;
  --vm|--prep-vm)
    [[ -z ${CI:-} ]] || { echo 'VM builds are local only.' >&2; exit 1; }
    mkdir -m 700 test/vm || { echo 'Refusing to replace an existing test/vm.' >&2; exit 1; }
    if [[ $1 == --prep-vm ]]; then
      mv ../tree.tar test/vm/tree.tar
    else
      python3 snapshot.py vm > test/vm/tree.tar
    fi
    ssh-keygen -q -t ed25519 -N '' -C arch-vm-test -f test/vm/key
    key=test/vm/key.pub; out=test/vm/iso ;;
  *) echo "usage: $0 [--shell|--prep-only|--vm|--prep-vm]" >&2; exit 2 ;;
esac

for file in "$key" archinstall/user_configuration.json iso/packages-bootstrap.txt \
  iso/airootfs/root/{autostart.sh,hostnames.txt,installer.py}; do
  [[ -s $file ]] || { echo "Missing arch/$file" >&2; exit 1; }
done

# These are generated paths. Never glob-copy credentials, even if left by
# a previous version of this builder. The live driver asks on tty1 instead.
root=iso/airootfs/root
for dir in "$root/archinstall-config" "$root/.ssh"; do
  [[ ! -L $dir ]] || { echo "Unexpected symlink: $dir" >&2; exit 1; }
  mkdir -p "$dir"
done
rm -f "$root/archinstall-config/"*.json
python3 - <<'PY'
import json
from pathlib import Path
cfg = json.loads(Path('archinstall/user_configuration.json').read_text())
packages = [s.split('#', 1)[0].strip() for s in Path('iso/packages-bootstrap.txt').read_text().splitlines()]
cfg['packages'] = [p for p in packages if p]
if set(cfg['packages']) != {'git', 'openssh', 'networkmanager'} or cfg['services'] != ['NetworkManager']:
    raise SystemExit('Unexpected bootstrap packages/services')
if {'users', '!users', 'auth_config', 'encryption_password', '!root-password', 'root_enc_password'} & cfg.keys():
    raise SystemExit('Account configuration belongs on the live console, never in the ISO')
Path('iso/airootfs/root/archinstall-config/user_configuration.json').write_text(json.dumps(cfg, indent=2))
PY
install -m 600 "$key" "$root/.ssh/authorized_keys"
ln -sfn /usr/share/zoneinfo/UTC iso/airootfs/etc/localtime
mkdir -p "$out"
if [[ ${1:-} == --prep-* ]]; then
  echo "Profile ready: $PWD/iso; output directory: $PWD/$out"
  exit 0
fi

# Cache downloads, not the mkarchiso work tree (including its run-once stamps).
mkdir -p iso/.pkg-cache
if command -v docker >/dev/null; then
  container=(docker)
else
  command -v podman >/dev/null || { echo 'Container build needs docker or podman.' >&2; exit 1; }
  if [[ $(podman info --format '{{.Host.Security.Rootless}}') == true ]]; then
    # Rootless podman cannot bind-mount /dev into mkarchiso's airootfs
    # chroot. Only the build container is elevated; prep stays user-owned
    # (same interactive-sudo model as the native builder path).
    echo 'Rootless podman cannot run mkarchiso; elevating the container via sudo.'
    container=(sudo podman)
  else
    container=(podman)
  fi
fi
# The work tree lives on a tmpfs: mkarchiso re-reads and re-compresses it
# repeatedly and throws it away after every build. 12g is a ceiling, not a
# reservation; this profile's work tree peaks around 4g. exec must be
# explicit: docker/podman default tmpfs mounts to noexec, and mkarchiso
# pacstraps + chroots into the airootfs under /work, so a noexec work tree
# fails every pacman hook with "call to execv failed (Permission denied)"
# and the build dies on the missing initramfs.
# shellcheck disable=SC2054  # /work:... is docker/podman tmpfs syntax
args=(--rm --platform linux/amd64 --privileged --security-opt seccomp=unconfined
      --tmpfs /work:rw,exec,nosuid,nodev,size=12g
      -v "$PWD/iso:/profile:ro" -v "$PWD/$out:/out" -v "$PWD/iso/.pkg-cache:/var/cache/pacman/pkg")
if [[ ${1:-} == --shell ]]; then
  exec "${container[@]}" run -it "${args[@]}" archlinux:latest bash
fi
"${container[@]}" run "${args[@]}" archlinux:latest bash -euo pipefail -c '
  pacman -Syu --noconfirm --disable-sandbox archiso >/dev/null
  cd /profile
  mkarchiso -v -w /work -o /out .
'
echo "ISO output: $PWD/$out"
ls -lh "$out"/*.iso
