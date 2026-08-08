# Arch Linux — with extra sauce

## The owner's manual

**TechHeart** · v3.0 · [techheart.life](https://techheart.life)

You have a laptop whose disk cannot be unlocked by any password, because no password exists. It is unlocked by a USB stick. This guide explains what you are holding, how to live with it day to day, and how to get out of trouble.

Read the first three sections today. Come back to the rest when you need them.

---

## Contents

1. [Read this first](#1-read-this-first)
2. [Installing](#2-installing)
3. [Make a spare key — today](#3-make-a-spare-key--today)
4. [How the unlock actually works](#4-how-the-unlock-actually-works)
5. [What the key stick does NOT do](#5-what-the-key-stick-does-not-do)
6. [Snapshots and rollback](#6-snapshots-and-rollback)
7. [Themes, wallpapers and the look](#7-themes-wallpapers-and-the-look)
8. [Package management and the AUR](#8-package-management-and-the-aur)
9. [Hibernation and sleep](#9-hibernation-and-sleep)
10. [Day-to-day maintenance](#10-day-to-day-maintenance)
11. [When it goes wrong](#11-when-it-goes-wrong)
12. [Command reference card](#12-command-reference-card)

---

## 1. Read this first

Three facts, in order of how badly they will hurt if you skip them.

**There is no password for your disk.** The encrypted root volume has exactly one keyslot, and the key that fits it is a 4096-byte random file on your USB stick. Not a password derived from a file. The file itself. Nothing you can type will ever open that volume.

**Lose every copy of that file and the data is gone. Permanently.** Not "call support" gone. Not "boot a recovery ISO" gone. Mathematically gone. This is not a bug — it is the entire design, and it is why the setup is worth having. Section 3 tells you how to make a spare in about four minutes. Do it today.

**The install is in two parts.** The installer builds the system. The post-install script — `techheart-postinstall` — sets up snapshots, rollback, themes and Hyprland. Skipping the second part leaves you with a plain KDE desktop and no safety net.

Your machine will remind you about the second part until you run it: a popup a few seconds into the desktop, a banner in every terminal you open, and a message on the console login screen. All three switch off together the moment the post-install finishes.

---

## 2. Installing

### What you need

- A machine that boots UEFI (not legacy BIOS / CSM)
- The official Arch Linux ISO on a USB stick
- **A second USB stick** — this becomes your key. Any size. It gets erased.
- An internet connection

Both the internal disk and the key stick are **completely erased**. Nothing on either survives.

### Getting online in the live ISO

Ethernet usually just works. For Wi-Fi:

```bash
iwctl
[iwd]# station wlan0 scan
[iwd]# station wlan0 get-networks
[iwd]# station wlan0 connect "Your Network Name"
[iwd]# exit
```

**You only have to do this once.** The installer copies whatever `iwctl` learned into the installed system as a NetworkManager profile, so your new Arch install rejoins the same Wi-Fi automatically on first boot. That matters, because the post-install script needs the network — and configuring Wi-Fi on a fresh machine with no browser and no docs open is exactly the kind of small friction that stops people finishing.

### Running the installer

From the Arch ISO, as root:

```bash
curl -fsSL techheart.life/arch | bash
```

That short link is a redirect to the raw file on GitHub, which stays the single source of truth. The `L` in `-fsSL` is what follows it. If the site is ever unreachable, the same file directly:

```bash
curl -fsSL https://raw.githubusercontent.com/Paulie420/2027-arch_with_sauce/main/techheart-arch-install.sh | bash
```

> **Why a pipe is safe here, when usually it is not.**
> The standard objection to `curl … | bash` is that the script cannot ask you anything: its own source code is on standard input, so the first prompt swallows the rest of the file and the install dies somewhere unrecognisable.
>
> Both scripts sidestep that by opening `/dev/tty` on file descriptor 3 and reading every prompt from there. Standard input is never touched. If there is no terminal to open at all, they print an explanation and exit instead of guessing.
>
> That is the mechanical problem solved. The trust problem is not: you are still running unread code, as root, on a machine about to have two disks erased. Reading it first is the better habit.
> ```bash
> curl -fsSL techheart.life/arch -o th.sh
> less th.sh
> bash th.sh
> ```

### After it finishes

The installer offers to power off. Take it. Pull the *Arch installer* stick, leave the *key* stick in, press the power button. A cold start proves the machine boots from its own disk with nothing but the key.

Then log in and run:

```bash
techheart-postinstall
```

It is already in your `PATH`. Run it as **your user**, not root — it calls `sudo` when it needs to. It asks for your password up front and keeps the sudo ticket warm, so most steps do not stop to ask again. The AUR builds will ask again regardless: `makepkg` and `paru` drop and re-acquire privileges themselves, and anything routed through polkit has its own dialog and its own timeout.

---

## 3. Make a spare key — today

The initramfs finds the key by **filesystem label**, not by device or serial number. That is deliberate, and it is what makes spares trivial: any stick labelled `THKEY` carrying `/crypto_keyfile.bin` will boot your machine. No reconfiguration, no re-enrolment, nothing to change on the laptop.

Plug in a blank stick, find its device node with `lsblk`, and:

```bash
sudo sgdisk --zap-all /dev/sdX
sudo sgdisk -n 1:0:+128M -t 1:8300 /dev/sdX
sudo mkfs.ext4 -L THKEY /dev/sdX1

sudo mkdir -p /mnt/new /mnt/old
sudo mount /dev/sdX1 /mnt/new
sudo mount /dev/disk/by-label/THKEY /mnt/old      # your current key
sudo cp /mnt/old/crypto_keyfile.bin /mnt/new/
sudo chmod 600 /mnt/new/crypto_keyfile.bin
sudo umount /mnt/new /mnt/old
```

Replace `/dev/sdX` with the real device. Check it twice — this erases it.

> **Never plug two `THKEY` sticks in at the same time.** Two filesystems with the same label is an ambiguous match, and which one wins is a coin flip. Keep the spare somewhere else, which is the point of a spare anyway.

### An encrypted offsite copy

A stick in a drawer is a stick in a burgled house. Keep a copy somewhere else, encrypted:

```bash
gpg --symmetric --cipher-algo AES256 -o ~/key.gpg /mnt/old/crypto_keyfile.bin
```

Put `key.gpg` in cloud storage, in email to yourself, wherever. It is useless without the passphrase you just typed — so use a real one, and make sure you can remember it in two years.

### Back up the LUKS header

The header holds the keyslot. Corrupt the header and *no* key opens the volume, spare or not.

```bash
sudo cryptsetup luksHeaderBackup /dev/nvme0n1p2 --header-backup-file ~/hdr.img
gpg --symmetric --cipher-algo AES256 ~/hdr.img
shred -u ~/hdr.img
```

Your real device path is in `/root/RECOVERY.txt`.

> **A header backup contains a live keyslot.** Anyone holding the header backup *and* your keyfile can open your disk, even if you later change the key. Treat `hdr.img.gpg` as key material.

### Where the recovery card is

The installer writes `/root/RECOVERY.txt` with your actual device paths, UUIDs and every command above pre-filled. A copy also goes on the key stick's second partition (`THDATA`), which is plain ext4 — readable from any Linux machine without decrypting anything. That is the copy you will actually be able to reach when the laptop will not boot.

---

## 4. How the unlock actually works

Worth understanding, because when something breaks this is the chain you debug.

### One keyslot, no passphrase

The installer runs `cryptsetup luksFormat` and hands it **only** a keyfile:

```bash
cryptsetup luksFormat --type luks2 \
  --cipher aes-xts-plain64 --key-size 512 --hash sha512 --pbkdf argon2id \
  --batch-mode --key-file /run/keymnt/crypto_keyfile.bin /dev/nvme0n1p2
```

No passphrase is prompted for, so no passphrase keyslot is created. Check it any time:

```bash
sudo cryptsetup luksDump /dev/nvme0n1p2 | grep -A2 '^Keyslots:'
```

Slot 0, and nothing else. **If you ever see a second slot, something added an independent way in.** Find out what before you do anything else.

### The kernel command line does the work

Three parameters, straight out of `systemd-cryptsetup-generator(8)`:

```
rd.luks.name=<UUID>=cryptroot
rd.luks.key=<UUID>=/crypto_keyfile.bin:LABEL=THKEY
rd.luks.options=<UUID>=keyfile-timeout=15s
```

The `:LABEL=THKEY` suffix is the whole trick. It tells the initramfs to **mount that filesystem first**, read `/crypto_keyfile.bin` off it, then unlock. This is not a clever hack — it is the example in systemd's own manual.

### The initramfs has to be able to mount a USB stick

```bash
MODULES=(ext4 btrfs usb_storage uas xhci_pci)
HOOKS=(base systemd plymouth autodetect microcode modconf kms keyboard
       sd-vconsole block sd-encrypt filesystems fsck grub-btrfs-overlayfs)
```

- **`ext4`** — the key partition is ext4 and has to be *mounted* to read a file off it. Leaving this out looks exactly like a wrong key, which is why people chase it for hours.
- **`usb_storage uas xhci_pci`** — `autodetect` trims drivers for hardware not in use at build time; `MODULES` forces them in.
- **`systemd`, not `udev`** — gives you `sd-encrypt`, the only hook that understands `rd.luks.key=…:LABEL=…`.
- **`grub-btrfs-overlayfs` last** — lets a read-only snapshot boot writable.

There is deliberately **no `/etc/crypttab.initramfs`**. When both it and `rd.luks.*` are present, systemd activates only the devices named on the kernel command line, and the resulting error message points nowhere useful.

### When the stick is not there

The initramfs waits 15 seconds for a filesystem labelled `THKEY`, gives up, and offers a passphrase prompt. That prompt is a formality — there is no passphrase keyslot behind it. It fails closed.

---

## 5. What the key stick does NOT do

This is the part people get wrong, so it gets its own section.

**Pulling the stick out of a running machine does nothing at all.**

Once the volume is unlocked, the disk key lives in kernel memory. Your machine stays fully decrypted through:

- screen locks
- user switching
- suspend-to-RAM (closing the lid)
- pulling the stick out and throwing it in a river

The stick is required to **start** the system, not to keep it safe while it runs. If you close the lid at a café and walk away, an attacker with your laptop has a running, decrypted machine behind a lock screen — and lock screens are not a serious boundary.

**To actually protect the data: power off, or hibernate.** See section 9.

---

## 6. Snapshots and rollback

### Yes, they are in the GRUB menu

After the post-install runs, you have **three** ways to reach the same snapshots. Use whichever suits the mess you are in.

#### The GRUB menu

Reboot, and near the bottom of the GRUB screen is a submenu called **"TechHeart Snapshots"**. Highlight it, press Enter, and pick one. It is a submenu, not a flat list — easy to miss if you are scanning for individual entries.

Booting a snapshot from GRUB is a **read-only test drive**. It runs over an overlayfs, so the system is usable and writable, but *nothing survives the reboot*. That is the point: boot the snapshot, confirm it is actually the state you want, then reboot and commit to it properly. This is the mode to use when the machine will not boot normally.

#### The terminal

```bash
snapper list                      # every snapshot, with numbers and descriptions
sudo snapper-rollback 42          # commit to snapshot 42
reboot
```

#### The GUI

**Btrfs Assistant**, installed by the post-install, is in your application menu. Same snapshots, browse-and-restore interface, and it can diff two snapshots to show you exactly what changed.

### When snapshots are taken

- **Before and after every `pacman` transaction** — that is `snap-pac`. Install something that breaks your system and the "before" state is already saved.
- **Hourly**, by `snapper-timeline.timer`.
- **Whenever you ask**: `sudo snapper -c root create -d "before I do something stupid"`

Retention is tuned to keep 5 hourly, 7 daily, 2 weekly, 2 monthly and at most 20 numbered snapshots. Old ones are cleaned up automatically.

### What is and is not in a snapshot

The Btrfs layout is:

```
@           →  /              snapshotted
@home       →  /home          NOT snapshotted
@snapshots  →  /.snapshots    the snapshots themselves
@log        →  /var/log       NOT snapshotted
@cache      →  /var/cache     NOT snapshotted
@swap       →  /swap          NOT snapshotted (hibernation only)
```

**Your home directory is not snapshotted.** A rollback will not undo a deleted document, and — just as importantly — will not undo three days of work either. Snapshots are for the *system*. Use real backups for your data.

`@log` is excluded because a read-only snapshot that cannot write `/var/log` fails at startup. `@cache` is excluded so the pacman package cache **survives a rollback** — which is the escape hatch in the next paragraph.

### Rolling back across a kernel update

`/boot` is a separate FAT32 partition, outside Btrfs. It is not in any snapshot. So if you roll back across a kernel update, `/boot/vmlinuz-linux` is *newer* than the kernel modules the rollback restored, and the running kernel cannot find its modules — no Wi-Fi, no graphics, sometimes no boot at all.

The fix, and the reason `@cache` is excluded:

```bash
# Boot the linux-lts entry from GRUB, then:
ls /usr/lib/modules/                                  # what the rollback restored
sudo pacman -U /var/cache/pacman/pkg/linux-<VERSION>-x86_64.pkg.tar.zst
sudo mkinitcpio -P
sudo grub-mkconfig -o /boot/grub/grub.cfg
```

The LTS kernel is installed alongside the main one precisely so there is always a second entry that boots.

### Why `snapper-rollback` and not `snapper rollback`

Plain `snapper rollback` fails on this layout with *"Cannot detect ambit since default subvolume is unknown"*. Its ambit detection relies on the Btrfs default subvolume, which a `subvol=@` layout never sets. Wrong tool for this layout, not a bug. `snapper-rollback` (the AUR package) does the right thing.

### Try it once, while nothing is at stake

```bash
sudo pacman -S cowsay      # snap-pac takes a before/after pair
snapper list               # note the PRE number
sudo snapper-rollback <N>
reboot
which cowsay               # gone
```

Ten minutes now beats learning this at 2am.

---

## 7. Themes, wallpapers and the look

Everything in this section is installed by the post-install script, and all of it is optional and re-runnable — run `techheart-postinstall` again any time to change your mind.

### Boot splash (Plymouth)

Because the stick unlocks the disk with no typing, the boot splash covers the **entire** boot: firmware handoff straight through to the login screen, uninterrupted. It is the most-seen piece of theming on the machine.

The post-install offers Optimus (the TechHeart pick), Hexagon, Cuts, Deus Ex, Sphere, and plain Spinner. There are 200+ more at [github.com/adi1090x/plymouth-themes](https://github.com/adi1090x/plymouth-themes).

```bash
plymouth-set-default-theme --list          # what you have
sudo plymouth-set-default-theme -R optimus # switch (-R rebuilds the initramfs)
```

### GRUB menu (DedSec)

The DedSec theme ships around twenty styles — `hackerden` is closest to the TechHeart palette. Re-run its installer to change style:

```bash
cd ~/dedsec-grub-theme && sudo python3 dedsec-theme.py --install
```

### Login screen (SDDM)

Choose from Catppuccin, Sugar Candy, Astronaut or Corners. **Preview before you log out** — a broken SDDM theme means a black login screen, and fixing that from a TTY is an annoying way to spend an evening:

```bash
sddm-greeter-qt6 --test-mode --theme /usr/share/sddm/themes/<name>
```

If it looks wrong:

```bash
sudo rm /etc/sddm.conf.d/10-theme.conf     # back to Breeze
```

### Desktop (KDE)

The post-install installs the packages for Catppuccin Mocha, Nordic, Dracula, Tokyo Night or Gruvbox. It installs them — **you apply them**, in *System Settings → Colors & Themes*. Then set Kvantum as your application style under *Appearance → Application Style*.

*Get New Global Themes* in that same dialog has hundreds more.

### Where your wallpapers are

The post-install generates four wallpapers matching whichever theme you chose. They go in two places, for two different reasons:

**In KDE's wallpaper picker.** Right-click the desktop → *Configure Desktop and Wallpaper*, and they are in the list as "TechHeart …". They live in `~/.local/share/wallpapers/` as proper Plasma wallpaper packages — a directory with a `metadata.json` and the image inside `contents/images/`. Loose `.png` files dropped anywhere do *not* show up in that list, which is why they are packaged.

**As plain files** in `~/Pictures/Wallpapers/TechHeart/`, for anything that wants a path to an image — the Sugar Candy SDDM theme's `Background=` setting, a Hyprland `hyprpaper` config, another machine.

### The clock: 12-hour or 24-hour

The post-install asks, and defaults to 12-hour.

Plasma's own default is "whatever the locale says", and plenty of ordinary locales say 24-hour — so picking `en_GB` or `de_DE` during installation quietly gets you a 24-hour clock you never chose. Answering this question sets it outright, independent of your locale, so your dates keep formatting the way your locale intends while the clock reads how you want it.

To change it later, right-click the clock → *Configure Digital Clock* → *Appearance* → *Time display*.

This is one of the few things that genuinely cannot be done by the installer. The setting belongs to the clock widget, and lives in `~/.config/plasma-org.kde.plasma.desktop-appletsrc` — a file Plasma creates the first time you log into a desktop, which is long after the installer has finished. It is also why the post-install talks to the running Plasma over D-Bus rather than editing that file: `plasmashell` holds the panel layout in memory and writes it back out when it exits, so a file edited underneath a live session is thrown away at your next logout.

### Hyprland

The post-install offers ML4W, or plain Hyprland. It runs **last**, deliberately: the ML4W installer offers to reboot when it finishes, and by that point everything else is already saved, so accepting is safe.

HyDE and end-4 were offered in earlier versions and were removed on purpose. Tested on real hardware, ML4W was the only one that installed cleanly end to end — and three rices where two half-work is not more choice, it is three ways to end up with a broken desktop. Both are still a `git clone` away if you want them.

After installing, log out and pick Hyprland from the session menu at the login screen (bottom-left on most SDDM themes). **KDE is still there** — the two coexist, and you pick per login.

> ML4W leaves the GRUB, Plymouth and SDDM themes you chose earlier alone — it only adds the Hyprland session. Your KDE desktop is untouched and still there at the login screen.

---

## 8. Package management and the AUR

### pacman, for official packages

```bash
sudo pacman -Syu              # update everything — do this regularly
sudo pacman -S <package>      # install
sudo pacman -Rns <package>    # remove, with unused dependencies and config
pacman -Ss <search term>      # search
pacman -Qe                    # what you explicitly installed
```

**Never use `pacman -Sy <package>`** — a partial upgrade on Arch is how you break a system. Always `-Syu`.

### paru or yay, for the AUR

The Arch User Repository is user-submitted build recipes, not a curated repo. It is where Brave, Chrome, Vivaldi, Zen, the SDDM themes and the rollback tooling come from. You need a helper to build them.

The post-install asks which you want:

| | |
|---|---|
| **paru** | Rust, shows you the PKGBUILD before building by default, actively developed. The TechHeart default. |
| **yay** | Go, the one most guides and forum posts assume. Slightly softer defaults. |

Honestly, you cannot go wrong. The commands are the same:

```bash
paru -S <package>      # or: yay -S <package>
paru -Sua              # update AUR packages only
paru                   # update everything, repo and AUR
```

Which one you picked is recorded in `/etc/techheart/aur-helper`.

> **Both are built from source, never the `-bin` packages.** The prebuilt binaries link against `libalpm.so.XX` and stop working the next time pacman is upgraded. If you ever see `libalpm.so` errors from your helper, that is what happened — rebuild it from source.

**The AUR is not audited.** Anyone can submit a package. Read the PKGBUILD for anything you have not heard of; paru shows it to you by default for exactly this reason.

### Your browsers

You picked browsers during the install. The ones in the official repos (Firefox, Chromium, Falkon) were installed then and there. The AUR ones (Brave, Chrome, LibreWolf, Vivaldi, Zen) could not be — there was no AUR helper yet, and no system to build in — so they were queued in `/etc/techheart/aur-queue` and the post-install builds them without asking you again.

Building browsers from source takes a few minutes each. That is normal.

---

## 9. Hibernation and sleep

If you enabled hibernation, there is a swapfile inside the encrypted volume, in its own `@swap` subvolume, at least as large as your RAM.

**Hibernation is the safer sleep mode on this machine**, which surprises people:

| | Suspend-to-RAM (lid close) | Hibernate |
|---|---|---|
| Where state goes | RAM, powered | Encrypted swapfile on disk |
| Disk key | Live in memory | Gone — machine is off |
| Resuming needs the stick | No | **Yes** |
| Safe to leave in a bag | No | Yes |

```bash
systemctl hibernate
```

To make closing the lid hibernate rather than suspend, edit `/etc/systemd/logind.conf`:

```ini
HandleLidSwitch=hibernate
HandleLidSwitchExternalPower=suspend
```

Then `sudo systemctl restart systemd-logind`.

Day-to-day swap is handled by zram (compressed RAM, sized at half your memory up to 8 GB) regardless — the swapfile exists only for hibernation.

---

## 10. Day-to-day maintenance

### Things that run themselves

| What | When |
|---|---|
| `snapper-timeline.timer` | hourly snapshots |
| `snapper-cleanup.timer` | prunes old snapshots |
| `grub-btrfsd` | regenerates the GRUB snapshot submenu when snapshots change |
| `paccache.timer` | trims the package cache, keeping 5 versions |
| `reflector.timer` | refreshes your mirror list |
| `fstrim.timer` | weekly SSD trim |
| `firewalld` | firewall, on by default |

The package cache keeps **5** versions, not the usual 3, because kernel-mismatch recovery after a rollback depends on the old kernel still being cached.

### Things you should do

**Update regularly**, and read what you are agreeing to:

```bash
sudo pacman -Syu
```

Weekly is fine. Leaving it three months is how partial-upgrade problems start.

**Check the Arch news before big updates** — [archlinux.org/news](https://archlinux.org/news/). Manual-intervention notices go there, and they are rare and short.

**Check your snapshots are still reaching GRUB** occasionally:

```bash
sudo grep -c menuentry /boot/grub/grub-btrfs.cfg    # should be > 0
```

**Back up `/home`.** Snapshots are not backups: they live on the same disk, inside the same encrypted volume. A dead SSD takes every snapshot with it. `restic` and `borg` are installed if you took the Backup bundle.

---

## 11. When it goes wrong

### Boot problems

| Symptom | What is happening | Fix |
|---|---|---|
| Emergency shell, *"the root account is locked"* | Still in the **initramfs** — `cryptroot` never opened | Boot the ISO and check the stick's label and the UUID in `grub.cfg` match |
| Passphrase prompt **with the stick in** | initramfs cannot mount the stick | Confirm `ext4 usb_storage uas xhci_pci` in `MODULES`, then `mkinitcpio -P` |
| A passphrase actually **works** | A passphrase keyslot exists — someone or something added one | `cryptsetup luksDump`, then `luksKillSlot`. Never kill your last slot |
| `Not creating device 'X' because it was not specified on the kernel command line` | `rd.luks.*` and `crypttab.initramfs` both present | Delete `/etc/crypttab.initramfs`, regenerate `grub.cfg` |
| Boot hangs right after GRUB | Hand-added `root=` / `rootflags=` | Remove them; `grub-mkconfig` generates both |
| Machine boots the installer ISO again | Firmware boot order | Remove the ISO stick, or fix the order in firmware setup |

### Emergency access from an Arch ISO

The one to photograph and keep. Real paths are in `/root/RECOVERY.txt` and on the stick's `THDATA` partition.

```bash
mkdir -p /k && mount /dev/disk/by-label/THKEY /k
cryptsetup open --key-file /k/crypto_keyfile.bin /dev/nvme0n1p2 cryptroot
mount -o subvol=@ /dev/mapper/cryptroot /mnt
mount /dev/nvme0n1p1 /mnt/boot
arch-chroot /mnt
```

From there you can reinstall a kernel, fix `fstab`, rerun `mkinitcpio -P`, or regenerate GRUB.

### Snapshot problems

| Symptom | Fix |
|---|---|
| `No snapshots found. Nothing to do. Abort.` | `findmnt /.snapshots` (must show `subvol=/@snapshots`), then `snapper create`, then `grub-mkconfig -o /boot/grub/grub.cfg` |
| Snapshot submenu missing entirely | `GRUB_BTRFS_OVERRIDE_BOOT_PARTITION_DETECTION="true"` in `/etc/default/grub-btrfs/config` |
| GRUB menu never updates | `grub-btrfsd` is watching the Timeshift path — `systemctl edit --full grub-btrfsd`, set `--syslog /.snapshots` |
| Rollback "succeeds" but nothing changed | `subvolid=` is still in `/etc/fstab`. Strip it, regenerate GRUB |

> **The `subvolid` trap, in one paragraph:** `genfstab -U` writes both `subvolid=NNN` and `subvol=/@`. `subvolid` pins one specific *numeric* subvolume, and a rollback creates a **new** `@` with a new number. Leave `subvolid` in and your rollback reports success, reboots, and changes absolutely nothing. The installer strips it and then asserts it is gone.

### Desktop problems

| Symptom | Fix |
|---|---|
| Black screen at SDDM | GPU userspace missing — `mesa vulkan-icd-loader xorg-xwayland` plus your vendor's Vulkan driver |
| Broken/black SDDM **theme** | `sudo rm /etc/sddm.conf.d/10-theme.conf` from a TTY (Ctrl-Alt-F2) to fall back to Breeze |
| Hyprland missing from the session menu | `sudo pacman -S --needed hyprland xdg-desktop-portal-hyprland kitty` |
| Three-dot spinner at boot | Plymouth's default theme — re-run the post-install and pick one |
| Wallpapers not in the picker | They are packages under `~/.local/share/wallpapers/`; log out and back in if they were just created |
| `libalpm.so.XX` errors from paru/yay | You have the `-bin` package — rebuild from source |

### Where the logs are

```
/root/techheart-install.log          the installation transcript
~/techheart-postinstall.log          the post-install transcript
```

Both are also copied to the key stick's `THDATA` partition, under `techheart/` — readable from any machine, which is the copy that matters when the laptop will not boot.

---

## 12. Command reference card

```bash
# ── snapshots ───────────────────────────────────────────────────────────
snapper list                              # list them
sudo snapper -c root create -d "note"     # take one now
sudo snapper-rollback <N>                 # commit to one, then reboot
sudo snapper delete <N>                   # remove one
btrfs-assistant                           # the GUI

# ── check the encryption is what you think it is ────────────────────────
sudo cryptsetup luksDump /dev/nvme0n1p2 | grep -A2 '^Keyslots:'   # ONE slot
lsblk -f                                                          # the layout
findmnt /.snapshots /var/log /var/cache /boot                     # mounts

# ── packages ────────────────────────────────────────────────────────────
sudo pacman -Syu                          # update everything (never -Sy alone)
paru -Sua                                 # update AUR packages
sudo pacman -Rns <pkg>                    # remove cleanly
pacman -Qdtq | sudo pacman -Rns -         # remove orphans

# ── theming ─────────────────────────────────────────────────────────────
plymouth-set-default-theme --list
sudo plymouth-set-default-theme -R <name>
sddm-greeter-qt6 --test-mode --theme /usr/share/sddm/themes/<name>
sudo rm /etc/sddm.conf.d/10-theme.conf    # panic button for a broken theme

# ── network ─────────────────────────────────────────────────────────────
nmtui                                     # terminal Wi-Fi UI
nmcli connection show                     # saved networks
nmcli device wifi list                    # what is in range

# ── the whole thing again ───────────────────────────────────────────────
techheart-postinstall                     # re-runnable, every stage optional
```

---

## Where things live

| Path | What |
|---|---|
| `/root/RECOVERY.txt` | Your device paths, UUIDs, and every recovery command pre-filled |
| `/etc/techheart/config` | The choices you made during installation |
| `/etc/techheart/aur-helper` | Whether you chose paru or yay |
| `/etc/techheart/aur-queue` | AUR packages still waiting to be built (deleted once done) |
| `/etc/techheart/postinstall-done` | The marker that switches off the first-boot reminders |
| `~/.local/state/techheart/firstrun-shown` | Written the first time the welcome window opens, so it only ever opens once |
| `~/.config/plasma-org.kde.plasma.desktop-appletsrc` | Your panel layout, including the clock's 12/24-hour setting |
| `~/.local/share/wallpapers/` | Generated wallpapers, as Plasma packages |
| `~/Pictures/Wallpapers/TechHeart/` | The same wallpapers as plain PNGs |
| `THDATA` partition on the key stick | Logs and the recovery card, readable from anywhere |

---

## The short version

- **No password opens your disk.** Only the stick does.
- **Make a spare stick today.** Section 3. Four minutes.
- **Removing the stick from a running machine does nothing.** Power off or hibernate.
- **Snapshots are in the GRUB menu**, in `snapper list`, and in Btrfs Assistant.
- **Snapshots are not backups.** `/home` is not snapshotted. Back it up separately.
- **`sudo pacman -Syu`**, regularly. Never `-Sy` on its own.

---

**[github.com/Paulie420/2027-arch_with_sauce](https://github.com/Paulie420/2027-arch_with_sauce)** · [techheart.life](https://techheart.life)

**TechHeart OUT!**
