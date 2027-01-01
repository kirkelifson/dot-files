#!/usr/bin/env python3
"""Read-only Arch kit checks. Use --prepared after build-iso.sh --prep-only."""
import argparse
import json
import os
from pathlib import Path
import re
import subprocess
import sys

parser = argparse.ArgumentParser(description=__doc__)
parser.add_argument("--prepared", action="store_true", help="also check a freshly generated ISO profile")
args = parser.parse_args()
repo = Path(__file__).resolve().parents[2]
live = repo / "arch/iso/airootfs/root"
profile = live / "archinstall-config"
errors = []

def check(cond, msg):
    print(("PASS: " if cond else "FAIL: ") + msg)
    if not cond:
        errors.append(msg)

def repo_list(path):
    entries = (line.partition("#")[0].strip() for line in (repo / path).read_text().splitlines())
    return [entry for entry in entries if entry]

def config_object(obj):
    if any(key.lower().endswith("password") for key in obj):
        check(False, "archinstall config must not contain password fields")
    return obj

# Check paths, not contents: never scan credential files or VM keys.
# Account credentials are supplied at boot only.
forbidden = subprocess.check_output([
    "git", "ls-files", "--", "arch/**/user_credentials.json", "arch/test/keys/", "arch/test/vm/",
    "arch/iso/airootfs/root/archinstall-config/", "arch/iso/airootfs/root/.ssh/",
], cwd=repo, text=True).splitlines()
check(not forbidden, f"no credentials or generated profile files tracked (found: {forbidden})")

# The live ~/.config dirs are symlinks INTO this repo, so a stray
# `ln -sfn ~/.config/<name>/config ~/.config/<name>/config` writes through
# the dir symlink and clobbers the tracked file with a self-referential
# symlink (seen live: the mako config became a link to itself and mako
# silently fell back to stock defaults). No tracked config file may be a link.
tracked_cfg = subprocess.check_output(["git", "ls-files", "--", ".config/", ".pi/"],
                                      cwd=repo, text=True).splitlines()
cfg_links = [t for t in tracked_cfg if (repo / t).is_symlink()]
check(not cfg_links, f"tracked .config//.pi files are regular files, not symlinks (found: {cfg_links})")

# Always validate the source, even when checking the generated copy below.
source = repo / "arch/archinstall/user_configuration.json"
cfg = json.loads(source.read_text(), object_hook=config_object)
check(not {"users", "!users", "auth_config"}.intersection(cfg), "no baked-in user accounts")
check(bool(cfg.get("hostname")), "config has hostname")
check(bool(cfg.get("bootloader_config", {}).get("bootloader")), "bootloader_config present")
check(cfg.get("locale_config", {}).get("kb_layout") == "us", "keyboard layout us")
check(cfg.get("services") == ["NetworkManager"], "only NetworkManager enabled; sddm left to post-install")

# Match installer.py: full-line comments only, and no implicit trimming.
hosts = [line for line in (live / "hostnames.txt").read_text().splitlines()
         if line and not line.startswith("#")]
check(len(set(hosts)) >= 100, "at least 100 unique hostname suggestions")
check(len(hosts) == len(set(hosts)), "no duplicate hostname suggestions")
check(all(re.fullmatch(r"[a-z0-9](?:[a-z0-9-]{0,61}[a-z0-9])?", host) for host in hosts),
      "all hostname suggestions are lowercase DNS labels")

dc = cfg.get("disk_config", {})
check(dc.get("config_type") == "default_layout", "disk_config.config_type = default_layout")
mods = dc.get("device_modifications", [])
check(len(mods) == 1, "exactly one target device")
check(bool(mods) and mods[0].get("device") == "/dev/REPLACED-BY-AUTOSTART",
      "the install device is a placeholder, never a real disk")
parts = mods[0].get("partitions", []) if mods else []
check(len(parts) == 2, "two partitions (ESP + root)")
if len(parts) == 2:
    esp, root = parts
    check(esp.get("fs_type") == "fat32", "ESP fs_type fat32")
    check(esp.get("mountpoint") == "/boot", "ESP mounted /boot")
    check("esp" in [f.lower() for f in esp.get("flags", [])],
          "ESP has the 'esp' flag (archinstall 4.x is_efi check — prevents 'Could not detect EFI system partition')")
    check("boot" in [f.lower() for f in esp.get("flags", [])], "ESP has boot flag")
    check(root.get("fs_type") == "btrfs", "root fs btrfs")
    encryption = cfg.get("disk_encryption", {})
    check(encryption.get("encryption_type") == "luks", "archinstall encryption type is luks")
    check(root.get("obj_id") != esp.get("obj_id") and
          encryption.get("partitions") == [root.get("obj_id")],
          "LUKS selects only the btrfs root obj_id, never the ESP")
    check(root.get("mountpoint") is None,
          "root partition has no direct mountpoint (btrfs subvolumes carry it)")
    subvols = root.get("btrfs", [])
    names = {s.get("name"): s.get("mountpoint") for s in subvols}
    check(names.get("@") == "/", "@ subvolume mounted /")
    check(names.get("@home") == "/home", "@home mounted /home")
    check(names.get("@log") == "/var/log", "@log mounted /var/log (churn out of snapshots)")
    check(names.get("@pkg") == "/var/cache/pacman/pkg", "@pkg mounted /var/cache (churn out of snapshots)")
    for p in (esp, root):
        check(p.get("status") == "create", "partition status create")
        check(bool(p.get("obj_id")), "partition obj_id present")
        for key in ("start", "size"):
            check(key in p and "unit" in p[key] and "sector_size" in p[key],
                  f"{key} uses archinstall 4.x Size serialization")

# Check the actual early refusal, not a comment mentioning CI. Never invoke
# local harness entry points to test their guards.
def ci_guarded(path):
    if not path.is_file():
        return False
    lines = (line.strip() for line in path.read_text().splitlines())
    first = next((line for line in lines if line and not line.startswith(("#", "set ", "trap "))), "")
    refusal = ("[[ -n ${CI:-} ]] && {", "[[ -z ${CI:-} ]] || {")
    return first.replace('"', '').startswith(refusal) and re.search(r"; exit [1-9][0-9]*; \}", first)

for script in ("run-vm-test.sh", "setup-installed.sh", "test-local-drives.sh"):
    check(ci_guarded(repo / "arch/test" / script),
          f"arch/test/{script} has the never-run-in-CI guard")

# build-iso.sh replaces the source fallback with this list. Check both.
bootstrap = repo_list("arch/iso/packages-bootstrap.txt")
check(sorted(bootstrap) == ["git", "networkmanager", "openssh"],
      "packages-bootstrap.txt contains only git, networkmanager and openssh")
check(sorted(cfg.get("packages", [])) == sorted(bootstrap), "source fallback matches bootstrap")

if args.prepared:
    generated = profile / source.name
    regular = not profile.is_symlink() and not generated.is_symlink() and generated.is_file()
    check(regular and list(profile.iterdir()) == [generated], "only the generated config is present")
    if regular:
        check(json.loads(generated.read_text()) == dict(cfg, packages=bootstrap),
              "generated config preserves the source and injects the exact bootstrap list")
    keys = repo / "arch/ssh/authorized_keys"
    baked = live / ".ssh/authorized_keys"
    check(not baked.is_symlink() and baked.is_file() and keys.is_file() and keys.stat().st_size > 0 and
          baked.read_bytes() == keys.read_bytes(), "live SSH keys match the supplied public keys")

pacman = repo_list("packages/pacman.txt")
for p in ("sddm", "sway", "firefox", "chromium"):
    check(p in pacman, f"{p} in packages/pacman.txt (post-install batch)")

# AUR packages list (installed by post-install via paru; CI can't check the AUR)
aur = f"{repo}/packages/aur.txt"
check(os.path.exists(aur), "packages/aur.txt exists")
if os.path.exists(aur):
    check("1password" in repo_list(aur),
          "packages/aur.txt includes 1password")

# sway config sanity: exists, autostarts the bar, pins VRR display mode
sway_cfg = f"{repo}/arch/sway/config"
check(os.path.exists(sway_cfg), "arch/sway/config exists")
if os.path.exists(sway_cfg):
    sc = open(sway_cfg).read()
    # Line must END in the waybar binary; a PATH= env prefix (bin/arch
    # helpers) is allowed — a bare "exec waybar" substring check false-fails.
    check(re.search(r"^exec .* waybar$", sc, re.M) is not None,
          "sway config autostarts waybar")
    check("adaptive_sync on" in sc, "sway config enables VRR (adaptive_sync)")
    check("shot-region" in sc, "sway config binds screenshot scripts")
    check("rec-region" in sc, "sway config binds the rec-region script")
    check("$mod+Shift+n" in sc, "sway config binds the note scratchpad")
    check("sway-session save" in sc, "sway config binds sway-session save")
    check("sway-session restore" in sc, "sway config binds sway-session restore")
    check('swaymsg -t subscribe' in sc and 'sway-session" save' in sc,
          "sway shutdown-event subscriber saves the window snapshot")
    check("import-environment WAYLAND_DISPLAY" in sc,
          "Sway publishes WAYLAND_DISPLAY for display-less Hermes launches")

check(os.access(repo / "bin/arch/hermes-sway", os.X_OK), "hermes-sway launcher is executable")

# waybar wifi module: script shipped AND wired in the bar config — either one
# alone ships a module that silently renders nothing
check(os.path.exists(f"{repo}/bin/arch/waybar-wifi"), "bin/arch/waybar-wifi exists")
waybar_cfg = f"{repo}/.config/waybar/config"
check(os.path.exists(waybar_cfg), ".config/waybar/config exists")
if os.path.exists(waybar_cfg):
    check("arch/waybar-wifi" in open(waybar_cfg).read(),
          "waybar config wires the wifi module (custom/wifi)")

# waybar llama module: script shipped AND wired in the bar config — either one
# alone ships a module that silently renders nothing
check(os.path.exists(f"{repo}/bin/arch/waybar-llama"), "bin/arch/waybar-llama exists")
if os.path.exists(waybar_cfg):
    check("arch/waybar-llama" in open(waybar_cfg).read(),
          "waybar config wires the llama module (custom/llama)")

# Disk selection and sizing are exercised with inert fixtures in test_arch_iso.py.
check((live / "installer.py").is_file() and
      re.search(r"^python3 .*?/root/installer\.py\b", (live / "autostart.sh").read_text(), re.M),
      "autostart launches the shipped installer on the live image")

# llama.cpp router: the pull manifest and the serving preset must cover the
# same model set — a model listed in models.txt but absent from models.ini
# would be downloaded by bin/arch/llama-pull and then never served.
llama_dir = f"{repo}/arch/llama"
if os.path.isdir(llama_dir):
    model_ids = set()
    for line in open(f"{llama_dir}/models.txt"):
        line = line.split("#", 1)[0].strip()
        if line:
            model_ids.add(line.split()[0])
    ini_ids = set(re.findall(r"^\[([^\]]+)\]", open(f"{llama_dir}/models.ini").read(), re.M))
    ini_ids.discard("*")  # global defaults section, not a model
    check(model_ids == ini_ids,
          f"arch/llama/models.txt model set == models.ini presets "
          f"(txt-only: {sorted(model_ids - ini_ids)}, ini-only: {sorted(ini_ids - model_ids)})")
    check("llama-cpp" in pacman, "llama-cpp in packages/pacman.txt (router runtime)")
    check("ggml-hip" in pacman, "ggml-hip in packages/pacman.txt (ROCm backend)")
    post = open(f"{repo}/arch/post-install.sh").read()
    check("llama-router.service" in post, "post-install enables llama-router.service")
    check("llama-pull" in post, "post-install points at bin/arch/llama-pull for GGUFs")
    check("policies.json" in post, "post-install writes the Firefox previous-session policy")
    check("hibernate-setup" in post, "post-install enables hibernation (bin/arch/hibernate-setup)")
    check("sway-session-save.timer" in post, "post-install links the sway session-save user timer")

print()
if errors:
    print(f"{len(errors)} check(s) FAILED"); sys.exit(1)
print("all arch-kit config checks passed")
