#!/usr/bin/env python3
"""check-configs.py — CI-safe sanity checks for the arch install kit.

Runs in CI (fast, read-only). Validates:
  - JSON validity of the archinstall configs
  - disk layout schema sanity for archinstall 4.x (config_type, ESP flags)
  - required config keys present (hostname, bootloader_config, locale_config)
  - no plaintext password fields committed
  - test harness files exist and carry the CI guard
"""
import json, re, subprocess, sys, os

repo = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
errors = []

def git_tracked(rel):
    """True if the path is tracked (or would be committed) by git."""
    r = subprocess.run(["git", "ls-files", "--", rel], cwd=repo,
                       capture_output=True, text=True)
    return bool(r.stdout.strip())

def check(cond, msg):
    print(("PASS: " if cond else "FAIL: ") + msg)
    if not cond:
        errors.append(msg)

cfg_path = f"{repo}/arch/archinstall/user_configuration.json"
# NOTE: validate the SOURCE, not the gitignored airootfs copy build-iso.sh
# generates — validating a build artifact let it silently drift from the
# source (the copy lost its disk_encryption block unnoticed).
cfg = json.load(open(cfg_path))
check(bool(cfg.get("hostname")), "config has hostname")
check(bool(cfg.get("bootloader_config", {}).get("bootloader")), "bootloader_config present")
check(cfg.get("locale_config", {}).get("kb_layout") == "us", "keyboard layout us")
check(bool(cfg.get("services")), "services enabled (sddm/NetworkManager)")

dc = cfg.get("disk_config", {})
check(dc.get("config_type") == "default_layout", "disk_config.config_type = default_layout")
mods = dc.get("device_modifications", [])
check(len(mods) == 1, "exactly one target device")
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
        check("obj_id" in p, "partition obj_id present")
        for key in ("start", "size"):
            check(key in p and "unit" in p[key] and "sector_size" in p[key],
                  f"{key} uses archinstall 4.x Size serialization")

# credentials must never be committed (they live locally, gitignored, for builds)
for p in ("arch/archinstall/user_credentials.json",
          "arch/iso/airootfs/root/archinstall-config/user_credentials.json"):
    check(not git_tracked(p), f"{p} not tracked by git")

# plaintext password markers must never appear in tracked files
scan = subprocess.run(["git", "ls-files", "arch/"], cwd=repo,
                      capture_output=True, text=True).stdout.split()
for rel in scan:
    path = os.path.join(repo, rel)
    if not os.path.isfile(path):
        continue
    content = open(path, errors="ignore").read()
    if rel.endswith("check-configs.py"):
        continue
    if rel.endswith(".example"):
        # template file: fine as long as it still holds the placeholder
        check('"CHANGE_ME"' in content, f"{rel} is the placeholder template")
        continue
    check("'!password'" not in content,
          f"{rel} has no plaintext '!password' field")

# test harness: every bash entry point carries the CI guard
for script in ("run-vm-test.sh", "fill-pkg-cache.sh", "setup-installed.sh"):
    path = f"{repo}/arch/test/{script}"
    check(os.path.exists(path), f"arch/test/{script} exists")
    if os.path.exists(path):
        content = open(path).read()
        check("CI:-}" in content or "CI" in content and "REFUSING" in content,
              f"arch/test/{script} has the never-run-in-CI guard")

# Browser/desktop packages are post-install territory now — the baked list is
# a MINIMAL bootstrap (network+ssh+git) so the unattended install stays fast.
pkgs = cfg.get("packages", [])
check(sorted(pkgs) == ["git", "networkmanager", "openssh"],
      f"baked archinstall list is the minimal bootstrap (got {pkgs})")
check("sddm" not in cfg.get("services", []),
      "sddm NOT in archinstall services (enabled by post-install instead)")

def repo_list(path):
    return {l.split("#", 1)[0].strip() for l in open(f"{repo}/{path}")
            if l.split("#", 1)[0].strip()}

pacman = repo_list("packages/pacman.txt")
for p in ("sddm", "sway", "firefox", "chromium"):
    check(p in pacman, f"{p} in packages/pacman.txt (post-install batch)")

# AUR packages list (installed by post-install via paru; CI can't check the AUR)
aur = f"{repo}/packages/aur.txt"
check(os.path.exists(aur), "packages/aur.txt exists")
if os.path.exists(aur):
    check("1password" in open(aur).read(),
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

# waybar wifi module: script shipped AND wired in the bar config — either one
# alone ships a module that silently renders nothing
check(os.path.exists(f"{repo}/bin/arch/waybar-wifi"), "bin/arch/waybar-wifi exists")
waybar_cfg = f"{repo}/.config/waybar/config"
check(os.path.exists(waybar_cfg), ".config/waybar/config exists")
if os.path.exists(waybar_cfg):
    check("arch/waybar-wifi" in open(waybar_cfg).read(),
          "waybar config wires the wifi module (custom/wifi)")

# autostart.sh size query must be disk-only (-d): without it, lsblk lists
# partitions too and int() chokes on multi-line output (real bug, fixed 2026-11)
autostart = f"{repo}/arch/iso/airootfs/root/autostart.sh"
check('"-d"' in open(autostart).read(), "autostart.sh lsblk size query is disk-only (-d)")
at = open(autostart).read()
check("total_bytes // (1024 * 1024)" in at,
      "autostart.sh computes root size from the ACTUAL disk (no 1TB assumption)")
check('mod["device"] = target' in at, "autostart.sh patches the target device into the config")

# The baked device is a placeholder: autostart always overwrites it from the
# user-typed target. It must never name a real disk, or an unpatched run
# could aim at the wrong drive (e.g. the Windows NVMe).
cfg = json.load(open(f"{repo}/arch/archinstall/user_configuration.json"))
dev = cfg["disk_config"]["device_modifications"][0]["device"]
check(dev.startswith("/dev/REPLACED"),
      f"baked device is the autostart placeholder (got '{dev}')")
check(not os.path.exists(f"{repo}/arch/iso/airootfs/root/archinstall-config/user_disk_layout.json"),
      "no stale v3 user_disk_layout.json in the ISO tree")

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
