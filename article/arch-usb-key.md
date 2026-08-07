---
title: "I Built an Arch Linux Installer Where the USB Stick IS the Key"
date: 2026-08-03
tags: [arch, linux, luks, encryption, btrfs, hyprland, kde]
---

# I Built an Arch Linux Installer Where the USB Stick IS the Key

Howdy TechHearters.

Here's the pitch: a laptop that will not boot without a specific USB stick in it. Not "asks for a password as well." Not "falls back to a passphrase." **There is no passphrase.** The encrypted disk has exactly one keyslot, and the key that fits it is 4096 random bytes living on a stick on my keyring.

Pull the stick, and the machine is a very expensive brick.

Put it back in, and it boots silently to the login screen — no typing at all.

That's `techheart-arch-install.sh`, and it also gives you Btrfs snapshots you can boot from the GRUB menu, one-command rollback, hibernation into encrypted swap, KDE Plasma, and your pick of Hyprland setups. Free, open, run it yourself.

---

## Why bother?

Full-disk encryption on a laptop is table stakes. But the usual setup has a passphrase, and a passphrase is something you type — into a machine, at an airport, over a shoulder, into a keylogger.

A keyfile on removable media changes the shape of the problem. The thing that unlocks your disk is a physical object you control. Someone who steals the laptop gets a LUKS2 container with argon2id key derivation and no door.

And the demo is *satisfying*. Pull the stick, boot, and watch it beg for a password that cannot exist.

---

## How it actually works

Three moving parts.

**1. The disk gets exactly one keyslot.**

`cryptsetup luksFormat` is handed only a keyfile — no passphrase is ever prompted for, so no passphrase keyslot is ever created:

```bash
cryptsetup luksFormat --type luks2 \
  --cipher aes-xts-plain64 --key-size 512 --hash sha512 --pbkdf argon2id \
  --batch-mode --key-file /run/keymnt/crypto_keyfile.bin /dev/nvme0n1p2
```

Check it any time:

```bash
cryptsetup luksDump /dev/nvme0n1p2 | grep -A2 '^Keyslots:'
```

Slot 0, and nothing else.

**2. The initramfs mounts the stick and reads the key off it.**

One line on the kernel command line does the whole job:

```
rd.luks.key=<UUID>=/crypto_keyfile.bin:LABEL=THKEY
```

That `:LABEL=THKEY` suffix is the interesting bit. It tells systemd's cryptsetup generator to mount the filesystem labelled `THKEY` *first*, then read `/crypto_keyfile.bin` off it, then unlock. This isn't a clever hack — it's the example in systemd's own manual.

Using a **label** instead of a UUID is a deliberate choice: any stick labelled `THKEY` carrying that file will boot the machine. Spare keys become a four-minute job instead of a single point of failure.

**3. If the stick is missing, it fails closed.**

The initramfs waits 15 seconds, then offers a passphrase prompt. Type anything you like. There is nothing behind it.

---

## The part nobody tells you

**Pulling the stick out of a running machine does nothing.**

Once the disk is unlocked, the key lives in kernel memory. Your machine stays fully decrypted through screen locks, user switching and suspend-to-RAM. The stick is required to *start* the system, not to keep it safe while it's running.

If you want the data actually protected, power off — or hibernate. And hibernation here is the *safer* sleep mode, which surprises people: the swapfile lives inside the encrypted volume, so the hibernation image is encrypted too, and resuming needs the key stick exactly like booting does. Suspend-to-RAM keeps the key live in memory. Hibernate doesn't.

---

## Snapshots you can boot into

Arch breaks sometimes. That's the deal.

The setup puts root on Btrfs with subvolumes, wires up snapper and snap-pac so **every pacman transaction** gets a before-and-after snapshot, and hooks grub-btrfs so those snapshots show up as bootable GRUB entries.

Update eats your desktop? Reboot, pick yesterday's snapshot from the menu, confirm it's good, and commit the rollback with one command.

Three details make or break this, and I got all three wrong before I got them right:

- `/var/log` and `/var/cache` must be **outside** snapshots. Snapshots boot read-only over an overlayfs, and a system that can't write its logs face-plants on startup.
- grub-btrfs needs `GRUB_BTRFS_OVERRIDE_BOOT_PARTITION_DETECTION="true"` when `/boot` is a separate partition, or it silently generates an empty menu.
- `genfstab` writes `subvolid=` alongside `subvol=`, which pins a *numeric* subvolume. Rollback creates a new one. Leave `subvolid` in and your rollback reports success and changes absolutely nothing.

Keeping `@cache` outside snapshots has a second payoff: your pacman package cache survives a rollback, so if you roll back across a kernel update you can reinstall the matching kernel from disk instead of hunting for it.

---

## Just run it

From the official Arch ISO, booted UEFI, with networking up:

```bash
curl -fsSL techheart.life/arch | bash
```

There are no flags to learn and nothing to configure first. It asks everything up front — disks, hostname, timezone, GPU, browser, desktop, hibernation, package bundles — shows you a full summary, and writes **nothing** until you type `ERASE`.

Devices are listed by serial-number ID rather than `/dev/sdX`, because those letters shuffle between boots and that's how people wipe the wrong disk. Ventoy sticks get flagged in red. Ask me how I know.

You won't need to reconnect to Wi-Fi, either. Whatever you joined with `iwctl` in the live ISO gets copied into the installed system as a NetworkManager profile, so the new machine is online the moment it boots. Small thing. It's also the difference between finishing the setup and putting it off until the weekend.

After first boot, run:

```bash
techheart-postinstall
```

It's already in your `PATH`, and the machine nags you until you run it — a banner in every terminal you open, a message on the console login, and a window a few seconds into the desktop. All of them switch off together the moment it finishes.

That step does snapshots, rollback tooling, Plymouth, GRUB theming, KDE themes, SDDM themes, generated wallpapers, and optionally the ML4W Hyprland desktop alongside KDE. It asks for your password at the top and keeps the sudo ticket warm from there, so the ordinary steps don't stop to ask again — though the AUR builds still will, because makepkg and paru handle privileges on their own terms and polkit ignores sudo's timer entirely. Browsers you picked during the install are already queued, so it doesn't ask you twice for those.

On Hyprland: earlier versions offered four rices. Three of them broke somewhere on real hardware, so now it offers the one that didn't. Fewer choices that work beats more choices that don't.

---

## Things it does that I wish more installers did

- **Validates every package name against the repos before touching a disk.** A typo shouldn't surface 40 packages into an install.
- **Proves the key works before building anything on top of it.** Format, verify the round trip, count the keyslots, *then* make a filesystem.
- **Checks the unlock chain actually landed in the initramfs.** A missing `ext4` module looks exactly like a wrong key — and the check accounts for drivers built into the kernel rather than shipped as modules, which is a false-failure I shipped once and had to go back and fix.
- **Writes a recovery card to the stick's second partition**, readable from any machine without decrypting anything, containing your real UUIDs and the exact commands to chroot in.
- **Leaves everything mounted when it fails**, and tells you the cleanup commands.
- **Actually applies the themes it installs.** This one I got wrong first: the post-install used to install a pile of theme packages and then print "now go and enable these in System Settings", which looks identical to a script that did nothing. It now generates the Plasma colour scheme itself and applies the lot — colours, icons, cursors, widget style, GTK — then prints what it *actually* set, not what it installed.
- **Builds the wallpapers as Plasma wallpaper packages**, because loose PNGs dropped in `/usr/share/wallpapers` never show up in KDE's picker. That's why the first version's wallpapers were invisible.

---

## Fair warnings

**Lose every copy of the keyfile and your data is gone.** Permanently. There is no passphrase, no recovery question, no support line. The script writes a recovery card telling you how to make spares. Make one the same day. Put it in a drawer.

**The keyfile is plaintext on the stick.** Someone who steals the laptop *and* the stick has everything. Keep them apart. This protects against disk theft, resale, RMA, and laptop-alone seizure — not against losing the bag with both in it.

**x86_64 only.** Official Arch is x86_64. The installer detects your architecture; on aarch64 it explains what will differ and makes you type `CONTINUE` before it will go on, because half-supporting an untested architecture on a script that wipes disks is worse than declining. Anything else, it refuses outright.

---

## Get it

- Installer + post-install: **[github.com/Paulie420/2027-arch_with_sauce](https://github.com/Paulie420/2027-arch_with_sauce)**
- One-liner: `curl -fsSL techheart.life/arch | bash`
- The owner's manual (PDF): [techheart.life/arch/guide](https://techheart.life/arch/guide)

Read the script before you run it. It's commented throughout and it wipes two disks — you should want to know what it does. I'd say that about anyone's install script, including mine.

If it breaks on your hardware, tell me. The log lands on the key stick's second partition, which makes bug reports easy.

**[techheart.life](https://techheart.life)** — write-ups, projects and the rest of the channel. Come say howdy.

**TechHeart OUT!**
