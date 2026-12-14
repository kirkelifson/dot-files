#!/usr/bin/env bash
# arch/test/test-local-drives.sh — offline harness for arch/local-drives.
#
# NEVER RUNS IN CI (same self-guard convention as the rest of arch/test/).
# Exercises template + apply end-to-end against stubbed lsblk/blkid/systemd
# (via PATH) and a scratch fstab (via FSTAB_FILE/DRIVES_FILE/ALLOW_NON_ROOT,
# the test hooks documented in the tool header).
#
# The fixture is SYNTHETIC (C0DE…/DEAD… uuids, made-up labels) so this file
# stays safe to commit — a real machine's IDs, names, or model strings must
# never end up in the repo.
set -euo pipefail
[[ -n ${CI:-} ]] && { echo "REFUSING TO RUN: local test harness must never run in CI." >&2; exit 1; }

DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
TOOL="$DIR/../local-drives"
[[ -x $TOOL ]] || { echo "FAIL: $TOOL missing or not executable" >&2; exit 1; }

T="$(mktemp -d)"
trap 'rm -rf "$T"' EXIT
STUB="$T/stub"; mkdir -p "$STUB"

# Shellcheck cannot see these; none are misspelled: TOOL STUB
fail() { echo "FAIL: $*" >&2; exit 1; }

# Fixture shape: Linux root/ESP (mounted), a Windows NVMe whose BitLocker
# partition must exclude the WHOLE disk (its unmounted EFI partition must
# never be mounted), four data disks of mixed naming, a mountable data
# vfat, an already-mounted partition, swap, and an unformatted partition.
cat > "$STUB/lsblk" <<'EOF'
#!/usr/bin/env bash
# Real `lsblk -r` shape: single-space separator, empty fields = one space,
# content spaces escaped as \x20 (labels "big media" etc.).
printf '%s\n' \
"/dev/nvme0n1      " \
"/dev/nvme0n1p1 vfat ESP /boot nvme0n1 BE00-0001" \
"/dev/nvme0n1p2 btrfs  root nvme0n1 11112222-3333-4444-5555-666677778888" \
"/dev/nvme1n1      " \
"/dev/nvme1n1p1 vfat WIN-ESP  nvme1n1 AAAA-1111" \
"/dev/nvme1n1p3 BitLocker   nvme1n1 BBBB-2222" \
"/dev/sda      " \
"/dev/sda1    sda " \
"/dev/sda2 ntfs cold\x20storage  sda C0DE0001C0DE0001" \
"/dev/sdb1 ntfs big\\x20media  sdb C0DE0002C0DE0002" \
"/dev/sdc2 ntfs small\\x20media  sdc C0DE0003C0DE0003" \
"/dev/sdd2 ntfs stuff  sdd C0DE0004C0DE0004" \
"/dev/sde1 vfat DATASTICK  sde DEAD-0001" \
"/dev/sdf1 ntfs already /run/media/you/already sdf AAAA-BEEF" \
"/dev/sdg1 swap   sdg 7777-8888"
EOF
cat > "$STUB/blkid" <<'EOF'
#!/usr/bin/env bash
# blkid -U <uuid>
u=${3##*=}
case "$u" in
  C0DE0001C0DE0001|C0DE0002C0DE0002|C0DE0003C0DE0003|C0DE0004C0DE0004|DEAD-0001|DEADBEEF12345678|DEAD-BEEF)
    exit 0 ;;
  *) exit 1 ;;
esac
EOF
for s in systemctl mount systemd-escape mkdir findmnt; do
  if [[ $s == systemctl ]]; then
    # Log every call so the assertions below can check unit ordering.
    printf '#!/usr/bin/env bash\necho "$*" >> %q\nexit 0\n' "$T/calls.log" > "$STUB/systemctl"
  elif [[ $s == systemd-escape ]]; then
    # systemd-escape -p --suffix=<sfx> <path> → <path-escaped>.<sfx>
    cat > "$STUB/systemd-escape" <<'SC'
#!/usr/bin/env bash
pfx=""; sfx=""
for a in "$@"; do
  case "$a" in --suffix=*) sfx=${a#--suffix=} ;; /*) pfx=$a ;; esac
done
esc=$(printf '%s' "$pfx" | sed 's|^/||; s|/|-|g')
printf '%s.%s\n' "$esc" "$sfx"
SC
  elif [[ $s == findmnt ]]; then
    printf '#!/usr/bin/env bash\nif [[ $1 == --fstab ]]; then exec %q "$@"; fi\necho ntfs3\n' \
      "$(command -v findmnt)" > "$STUB/findmnt"
  else
    printf '#!/usr/bin/env bash\necho "%s $*" > /dev/null\nexit 0\n' "$s" > "$STUB/$s"
  fi
done
chmod +x "$STUB/lsblk" "$STUB/blkid" "$STUB/systemctl" "$STUB/mount" "$STUB/systemd-escape" "$STUB/mkdir" "$STUB/findmnt"

env_run() { # env_run <out-file> <args...>
  local out=$1; shift
  env -i HOME="$T" PATH="$STUB:/usr/bin:/bin" ALLOW_NON_ROOT=1 \
    DRIVES_FILE="$T/tsv" FSTAB_FILE="$T/fstab" \
    "$TOOL" "$@" 2> "$out"
}

# --- fixture fstab + drive list ----------------------------------------
cat > "$T/fstab" <<'EOF'
# Static information about the filesystems.
UUID=11112222-3333-4444-5555-666677778888	/	btrfs	rw,relatime 0 0
UUID=BE00-0001	/boot	vfat	rw,relatime 0 2
EOF

env_run "$T/err" template --uid 1000 --gid 1000 "$T/tsv" \
  || fail "template exited non-zero"

grep -q 'C0DE0001C0DE0001	/mnt/cold_storage	ntfs3	.*uid=1000,gid=1000,umask=0022' "$T/tsv" \
  || fail "cold_storage row missing/malformed: $(cat "$T/tsv")"
[[ $(stat -c %a "$T/tsv") == 644 ]] \
  || fail "drive list must be 644 so 'local-drives list' works without sudo"
grep -q 'C0DE0002C0DE0002	/mnt/big_media	ntfs3	' "$T/tsv" \
  || fail "escaped-space label not slugified: $(cat "$T/tsv")"
grep -q 'C0DE0003C0DE0003	/mnt/small_media	ntfs3	' "$T/tsv" \
  || fail "small_media row missing"
grep -q 'C0DE0004C0DE0004	/mnt/stuff	ntfs3	' "$T/tsv" \
  || fail "stuff row missing"
grep -q 'DEAD-0001	/mnt/datastick	vfat	.*uid=1000' "$T/tsv" \
  || fail "data vfat row missing"
if grep -q 'AAAA-1111' "$T/tsv"; then fail "Windows-disk EFI partition must be excluded"; fi
if grep -q 'BBBB-2222' "$T/tsv"; then fail "BitLocker row must be excluded"; fi
if grep -q '7777-8888' "$T/tsv"; then fail "swap must be excluded"; fi
if grep -q 'AAAA-BEEF' "$T/tsv"; then fail "already-mounted partition must be excluded"; fi
if grep -q 'BE00-0001\|11112222' "$T/tsv"; then fail "mounted / and /boot must be excluded"; fi
[[ "$(grep -c $'\t' "$T/tsv")" -eq 5 ]] || fail "expected 5 candidate rows, got $(grep -c $'\t' "$T/tsv")"

env_run "$T/err" template "$T/tsv" \
  && fail "template must refuse to overwrite an existing list"

env_run "$T/err" apply \
  && fail "apply must refuse while the REVIEW marker is present"

# Confirm the list: drop header comments + delete the REVIEW marker.
grep -v '^#' "$T/tsv" > "$T/reviewed.tsv" && mv "$T/reviewed.tsv" "$T/tsv"
env_run "$T/err" apply || { cat "$T/err" >&2; fail "apply failed after review"; }

blk() { awk '/^# >>> local-drives/,/^# <<< local-drives/' "$T/fstab"; }
[[ $(blk | grep -c ' 0 0$') -eq 5 ]] || fail "expected 5 fstab rows in the managed block"
grep -q 'UUID=C0DE0001C0DE0001 /mnt/cold_storage ntfs3 rw,nofail,x-systemd.automount,x-systemd.idle-timeout=600,uid=1000,gid=1000,umask=0022 0 0' "$T/fstab" \
  || fail "fstab row shape unexpected: $(blk | head -3)"
grep -q 'UUID=11112222-3333-4444-5555-666677778888' "$T/fstab" \
  || fail "pre-existing fstab content was not preserved"
[[ -f "$T/fstab.pre-local-drives" ]] || fail "one-shot pre-apply backup not created"

cp "$T/fstab" "$T/fstab.snapshot"
env_run "$T/err" apply || { cat "$T/err" >&2; fail "idempotent re-apply failed"; }
cmp "$T/fstab" "$T/fstab.snapshot" || fail "re-apply modified fstab (not idempotent)"

# Replace a bad drive (new UUID), delete one row, add one row.
sed -i 's/C0DE0001C0DE0001/DEADBEEF12345678/' "$T/tsv"
grep -v 'C0DE0003C0DE0003' "$T/tsv" > "$T/next.tsv" && mv "$T/next.tsv" "$T/tsv"
printf 'UUID=DEAD-BEEF\t/mnt/newdisk\tbtrfs\trw,nofail,x-systemd.automount,x-systemd.idle-timeout=600\n' >> "$T/tsv"
env_run "$T/err" apply || { cat "$T/err" >&2; fail "apply after drive replace failed"; }
if grep -q 'C0DE0001C0DE0001' "$T/fstab"; then fail "replaced drive UUID still in fstab"; fi
grep -q 'UUID=DEADBEEF12345678 /mnt/cold_storage' "$T/fstab" || fail "replacement UUID not added"
if grep -q 'C0DE0003' "$T/fstab"; then fail "deleted row still mounted"; fi
if grep -q '/mnt/small_media' "$T/fstab"; then fail "deleted row's mountpoint still in fstab"; fi
grep -q 'UUID=DEAD-BEEF /mnt/newdisk' "$T/fstab" || fail "appended row missing"
grep -q 'UUID=BE00-0001	/boot' "$T/fstab" || fail "fstab outside the block was touched"
[[ $(blk | grep -c ' 0 0$') -eq 5 ]] || fail "expected 5 rows after replace/remove/add"

env_run "$T/err" list | grep '/mnt/cold_storage' > /dev/null \
  || fail "list does not show rows"
line=$(env_run "$T/err" list | grep ' /mnt/cold_storage ')
if [[ $(grep -o ntfs3 <<<"$line" | wc -l) -ne 1 ]]; then
  fail "list row must state the fs type exactly once, got: $line"
fi

# Activation must be systemd-driven, never mount -a: a direct mount would
# strand the .automount units dead (no idle unmount). Assert every automount
# row got its unit started, and the stray direct .mount was stopped before
# its automount was armed.
grep -F 'daemon-reload' "$T/calls.log" > /dev/null || fail "apply skipped daemon-reload"
for u in mnt-cold_storage mnt-big_media mnt-stuff mnt-newdisk; do
  grep -F "start $u.automount" "$T/calls.log" > /dev/null \
    || fail "automount unit for $u was never started (calls: $(grep -c . "$T/calls.log"))"
done
stop_line=$(grep -nF 'stop mnt-cold_storage.mount' "$T/calls.log" | head -1 | cut -d: -f1)
start_line=$(grep -nF 'start mnt-cold_storage.automount' "$T/calls.log" | head -1 | cut -d: -f1)
if [[ -z $stop_line || -z $start_line || $stop_line -ge $start_line ]]; then
  fail "direct .mount must be stopped before arming the automount wrapper"
fi
if grep -qF 'mount -a' "$T/calls.log"; then fail "apply must not call mount -a"; fi

# Preserve fstab escaping on write, and pass the decoded path to systemd.
printf '%s\t%s\t%s\t%s' 'UUID=BAD0-0001' '/mnt/Media\040Library' 'vfat' 'nofail' >> "$T/tsv"
env_run "$T/err" apply || { cat "$T/err" >&2; fail "apply refused a detached drive"; }
grep -Fx 'UUID=BAD0-0001 /mnt/Media\040Library vfat nofail 0 0' "$T/fstab" > /dev/null \
  || fail "escaped mountpoint missing from fstab"
grep -Fx 'start mnt-Media Library.mount' "$T/calls.log" > /dev/null \
  || fail "mountpoint was not decoded for activation"

# findmnt may return success while reporting a parse error on stderr.
printf 'malformed row\n' >> "$T/fstab"
cp "$T/fstab" "$T/fstab.invalid"
: > "$T/calls.log"
if env_run "$T/err" apply; then fail "apply accepted a malformed fstab"; fi
grep -F 'generated fstab failed validation' "$T/err" > /dev/null \
  || fail "fstab validation failure wasn't reported"
cmp "$T/fstab" "$T/fstab.invalid" || fail "failed validation replaced the fstab"
[[ ! -s "$T/calls.log" ]] || fail "a mount was activated after failed validation"

echo "PASS: local-drives template/apply/list + opt-in, replace, remove, add, idempotency, escaped paths, validation"
