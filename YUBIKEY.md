# YubiKey (C Bio — FIDO Edition) on Arch + macOS

Setup notes and recovery for the YubiKey C Bio (fingerprint) across the two
machines in this dot-files ecosystem: `arch-desktop` (unattended kit) and the
Mac. Read the model card once — most surprises below exist because of it.

## The hardware, briefly

- **FIDO only**: FIDO2/WebAuthn (hardware-bound passkeys) + FIDO U2F. There is
  **no** OTP, no PIV/CCID, no challenge-response — `ykman`'s "PC/SC not
  available" warning is expected noise, and macOS smart-card login or
  anything PIV-based is out of scope by design.
- **Always Require UV is on permanently** (firmware): every operation demands
  the fingerprint or the PIN. A bare touch on the metal never authenticates.
- **Fingerprints live in the key** (up to 5). Enroll once, anywhere; templates
  do not sync. Damp/atypical presentation causes misses faster than you think
  — enroll 2–3 fingers at different angles.
- **Throttle & recovery**: 3 consecutive fingerprint misses ⇒ biometrics
  blocked until the **PIN** is verified. Re-plug *may* clear it; the PIN
  always does (`ykman fido access verify-pin`). The PIN has its own budget
  (8 attempts), and a completely wiped FIDO app is a deliberate
  `ykman fido reset`-style operation, not an accident.

## 1. First-touch setup (every platform, once)

```bash
ykman fido info                       # device seen; state of PIN/fingerprints
ykman fido access change-pin          # set PIN — Bio refuses fingerprint UV without one
ykman fido fingerprints add "index"   # press-and-hold; repeat at angles; add a 2nd finger
ykman fido fingerprints list
```

## 2. 1Password (both machines)

Two things people conflate:

- **App unlock stays password-based** (arch: Master Password only; macOS: it
  stays your password or Touch ID/Apple Watch). There is no YubiKey unlock
  for the desktop app.
- **Account sign-in on a NEW device / browser**: the key works as 2FA there
  (replaces TOTP codes). Register it once per environment:

  1. Open <https://my.1password.com> in a browser (Chrome/Firefox/Safari on
     the machine you want covered), sign in with Secret Key + password.
  2. Name (top right) → **Manage Account** → **More Actions → Manage
     Two-Factor Authentication → Add a Security Key**.
  3. Touch + scan when the browser prompts (alwaysUV ⇒ the Bio asks for the
     fingerprint, PIN as fallback). Save the passkey prompt if offered.
  4. Sign out and back in on that browser to prove the flow. Repeat on other
     machines/browsers worth covering; add a second key or keep TOTP enabled
     as a spare factor BEFORE removing other factors.

## 3. Arch (arch-desktop)

- Packages: `libfido2`, `pam-u2f`, `yubikey-manager` (already in
  `packages/pacman.txt`; post-install installs them with the batch).
- **Automated**: `sudo TARGET_USER=<user> bash post-install.sh` — once
  packages exist and the key is plugged in, the "YubiKey sudo (pam_u2f)"
  step offers the guided path: registers the key for the user (interactive
  fingerprint scan), then writes the sudo PAM lines, then optionally arms
  sddm. Re-runs are no-ops; every PAM edit leaves a `.yubikey.bak`.
- **Manual equivalent** (origin/appid derive from the hostname, currently
  `arch-desktop`):

  ```bash
  mkdir -p ~/.config/Yubico
  pamu2fcfg -V -o "pam://$(hostname -s)" -i "pam://$(hostname -s)" \
      > ~/.config/Yubico/u2f_keys        # touch + fingerprint scan (~30s window)
  # second key later: same with -n >> (the -n is mandatory; file stays one line)
  ```

  `/etc/pam.d/sudo` — three `sufficient` lines FIRST (each is one fingerprint
  chance; password fallback is the `include system-auth` line below them):

  ```
  auth       sufficient   pam_u2f.so cue userverification=required origin=pam://arch-desktop appid=pam://arch-desktop [cue_prompt=Scan your finger — attempt 1 of 3]
  auth       sufficient   pam_u2f.so cue userverification=required origin=pam://arch-desktop appid=pam://arch-desktop [cue_prompt=Try again — attempt 2 of 3]
  auth       sufficient   pam_u2f.so cue userverification=required origin=pam://arch-desktop appid=pam://arch-desktop [cue_prompt=Last chance — attempt 3 of 3]
  ```

  **Never** make this `required` and never delete the include: remote sudo
  (Moonlight terminal, ssh) cannot see a USB key on the host — without the
  password fallback you would have to walk to the physical machine to
  administer it. Optional physical-2FA arm for the *login greeter*
  (`/etc/pam.d/sddm`, line above the `include system-login`):

  ```
  auth       required     pam_u2f.so nouserok cue userverification=required origin=pam://arch-desktop appid=pam://arch-desktop
  ```

- **Bar monitoring (sway/waybar)**: `bin/arch/waybar-yubikey` (dot-files, already
  wired in `.config/waybar/config`). Always-on 🔑; dimmed when unplugged;
  🔐 + one sticky notification while biometrics are blocked, and the PIN
  window opens itself the moment the blocked state is detected (systemd
  user `yk-pin-watch.service`, ~5s probes; 5-min cooldown after a window
  closed without a good PIN so it can't nag). A bar click opens/focuses the
  window manually and bypasses the cooldown. The window is big and floating
  (sway `for_window` rule for `app_id="yubikey-pin"`); PIN entry is hidden
  by ykman's own prompt — `ykman fido access verify-pin` (3 wrong PINs
  closes it).
- **sudo recovery choreography**: blocked key → `ykman fido access
  verify-pin` (or the bar click) → working again; the PAM module itself
  never blocks sudo — worst case is the password (root shell stays a
  required safety net while editing any PAM file: `sudo -s` in a spare
  terminal).

## 4. macOS

- Packages: `ykman` + `pam-u2f` — NOT in the Brewfile, install manually:
  `brew install ykman pam-u2f` (the formula
  ships the module at `$(brew --prefix)/opt/pam-u2f/lib/pam/pam_u2f.so`).

  ```bash
  brew bundle --file=Brewfile          # or brew install ykman pam-u2f
  ```

- Enroll per machine (keys are registered against `pam://<hostname>`; the
  Mac's own name, from `scutil --get LocalHostName`):

  ```bash
  mkdir -p ~/.config/Yubico
  pamu2fcfg -V -o "pam://$(scutil --get LocalHostName)" \
      -i "pam://$(scutil --get LocalHostName)" > ~/.config/Yubico/u2f_keys
  ```

  macOS Homebrew's bottles are ad-hoc signed; if sudo ever rejects loading
  the module, fix the signature in place
  (`codesign -f -s - "$(brew --prefix)/opt/pam-u2f/lib/pam/pam_u2f.so"`).
- `/etc/pam.d/sudo` — same 3-line stack, but the FULL module path (Homebrew
  does not ship into `/usr/lib/pam`):

  ```
  auth       sufficient   $(brew --prefix)/opt/pam-u2f/lib/pam/pam_u2f.so cue userverification=required origin=pam://<LocalHostName> appid=pam://<LocalHostName> [cue_prompt=Scan your finger — attempt 1 of 3]
  ```
  (×3 attempts, matching the Arch stack.) Keep a root shell open (`sudo -s`)
  while editing PAM on macOS too; revert = restore from the `.bak`. System
  login/boot cannot use FIDO on macOS at all — Touch ID covers the quick
  session unlock; the YubiKey's macOS coverage is sudo, browser 1Password
  sign-ins, and account 2FA.
- The Mac also runs Moonlight **against** arch-desktop (Sunshine): nothing
  YubiKey-side changes — keep the key with the laptop (or plugged into the
  Mac) and arch-desktop's sudo falls back to the password; there is no
  USB-forwarding through Moonlight.

## 5. Pitfall inventory (stuff that actually bit)

- **Wrong-finger runs** burn the 3-strike biometrics budget fast — then all
  scans fail instantly until the PIN is verified. `ykman fido info` says
  "blocked until PIN is verified" when this is your state.
- **`ConnectionFailure: Wrong channel` tracebacks** = two processes opened
  the key mid-exchange (a poller colliding with a scan or a PIN flow). The
  contention discipline in `bin/arch/waybar-yubikey` handles this: probes
  stand down whenever anything holds the key's hidraw node (`fuser` on the
  sysfs-resolved node), and the PIN window retries HID failures free — they
  never register on the key, so no attempt budget is ever burned.
- **pamu2fcfg timeout** (`FIDO_ERR_USER_ACTION_TIMEOUT`) = you didn't
  complete the touch/scan inside ~30s. Nothing was written; re-run.
- **`-V` belongs on both sides**: register with `pamu2fcfg -V` (mirrors
  `userverification=required`), otherwise a future key without alwaysUV
  could pass with a bare touch.
- **authfile is single-user** at `~/.config/Yubico/u2f_keys` — one line,
  appended entries need `pamu2fcfg -n`, and this file never leaves the
  machine it was registered on.
- **The origin/appid are baked into BOTH sides** — the PAM lines
  (`origin=pam://arch-desktop`) and the authfile credential registered under
  that same string. Re-registering under a different hostname string means
  updating both sides (this is why the PAM lines are literals, not
  `$(hostname)` substitutions at ask-time).
- **PC/SC warning from ykman is noise** on this FIDO-only key.
- **Editing PAM** on either platform: open a root shell FIRST (`sudo -s`),
  change, test on a NEW terminal, keep the `.bak` file until verified.
