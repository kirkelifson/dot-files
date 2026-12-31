# YubiKey Bio (FIDO Edition) — Arch and macOS

This key supports FIDO2/WebAuthn and U2F, not PIV smart-card login or OTP.
Fingerprint templates stay on the key. A PC/SC warning from `ykman` by
itself doesn't mean FIDO failed.

## Prerequisites and first use

- **Arch:** [packages/pacman.txt](packages/pacman.txt) lists `libfido2`,
  `pam-u2f` and `yubikey-manager` for the full install, not the live ISO.
- **macOS:** install manually with `brew install ykman pam-u2f`.
  Neither is in the Brewfile. Check that
  `ykman` and `pamu2fcfg` are on PATH before continuing.

Inspect first. Set a PIN and enroll fingers only if needed; use the device
prompts, never pass a PIN on the command line.

```bash
ykman fido info
ykman fido access change-pin
ykman fido fingerprints add index
ykman fido fingerprints list
```

Enroll a spare finger. After repeated failed scans, check `ykman fido info`.
If biometrics are blocked pending PIN verification, use
`ykman fido access verify-pin`. PIN retries are limited. Stop rather than
guess; a FIDO reset destroys credentials. Keep another sign-in method.

## 1Password

Register the key **once per account** under Manage Account → Manage
Two-Factor Authentication → Add a Security Key in the web app. Keep a
second key or authenticator available and test sign-in in a new browser.
This protects account sign-in; it doesn't replace desktop app unlock or
set up PAM.

## Optional fingerprint sudo

**Before editing PAM**, keep a working root shell (`sudo -s`) open in a
separate terminal and back up each file you will change. Keep existing
password authentication intact: a fingerprint is an alternative for sudo,
not an additional requirement. SSH and Moonlight don't forward the client's
USB key here. Test both the key and password fallback in a **new** terminal
with `sudo -k && sudo true` before closing the recovery shell. Restore the
backup from that shell if either fails.

### Arch

During [post-install](arch/README.md), plug in the key and opt in at the
YubiKey prompt. Enter skips it. The script uses the first component of
`/etc/hostname`, reuses a nonempty `~/.config/Yubico/u2f_keys` or enrolls
with `pamu2fcfg -V`, and prepends three `sufficient` attempts to
`/etc/pam.d/sudo` if `pam_u2f.so` isn't already present. It saves
`.yubikey.bak` copies before PAM edits. An existing mapping isn't checked
against the current hostname; verify it after a rename or restore.

The separate SDDM prompt adds `required ... nouserok` for mapped users:
**password and key** at the greeter. Leave it off unless you have a tested
recovery path. For manual sudo-only setup, use the procedure below rather
than rerunning all of post-install.

### macOS

Check that `/etc/pam.d/sudo` includes `sudo_local` before using
`/etc/pam.d/sudo_local`; preserve any existing local entries and back it up
if present. If the include or module is missing, stop and check the system's
PAM setup. Find the **actual** module path with `brew list pam-u2f` and
verify that `pam_u2f.so` exists. This is not a boot or login configuration.

### Manual enrollment (Bash, as the target user)

The origin and app ID must match on the registration and PAM sides. Run
**one** host lookup for the current platform:

- Arch: `host=$(cut -d. -f1 /etc/hostname)`
- macOS: `host=$(scutil --get LocalHostName)`

For the **first** registration only, protect existing mappings and install
only a successful, nonempty result:

```bash
(
  set -eu
  umask 077
  : "${host:?set the short hostname first}"
  dir="$HOME/.config/Yubico"
  mkdir -p "$dir"
  tmp=$(mktemp "$dir/enroll.XXXXXXXX")
  trap 'rm -f "$tmp"' EXIT
  pamu2fcfg -V -o "pam://$host" -i "pam://$host" > "$tmp"
  test -s "$tmp"
  ln "$tmp" "$dir/u2f_keys"
)
```

For a second key, back up the mapping and use `pamu2fcfg -n -V` with the
same origin and app ID to append a credential **on the same user line**.
Don't overwrite the original file on a timeout.

PAM template (not a shell command):

```text
auth sufficient MODULE cue userverification=required origin=pam://HOST appid=pam://HOST
```

Replace `HOST` twice with the **literal** short name used above. Replace
`MODULE` with `pam_u2f.so` on Arch or the **literal absolute path** on macOS
(e.g. `/opt/homebrew/opt/pam-u2f/lib/pam/pam_u2f.so` if verified). PAM
doesn't expand `$(brew --prefix)`, variables or `~`. Put the line before
password authentication in the Arch sudo stack or the included macOS local
stack. One line gives one attempt; Arch's guided setup adds three. Don't
remove the normal password fallback.

## Waybar recovery (Arch)

[`waybar-yubikey`](bin/arch/waybar-yubikey) reports 🔑 present, 🔒 absent
or 🔐 blocked. Click to request a PIN window. The optional
[`yk-pin-watch.service`](arch/systemd/user/yk-pin-watch.service) also tries
to open one automatically, with a five-minute cooldown after window exit.
Treat it as a convenience: the hidraw probe can check the wrong path,
notifications can repeat and the window PID is unreliable. If status looks
wrong or you see “Wrong channel”, close competing prompts and use the
`ykman` checks above directly.
