# Arch Linux — with extra sauce

**TechHeart build reference** · companion to `techheart-arch-install.sh`

A laptop whose disk can only be unlocked by a USB stick. No stick, no key, no boot — and no passphrase exists that can open it, because no passphrase keyslot is ever created.

On top of that: Btrfs with bootable snapshots in the GRUB menu, one-command rollback, an LTS fallback kernel, hibernation into encrypted swap, KDE Plasma, and your choice of Hyprland rice.

---

## Quick start

```bash
# From the official Arch ISO, booted in UEFI mode, as root:
curl -fsSL techheart.life/arch | bash
```

Then after first boot, **connect to the internet**, log in and run:

```bash
techheart-postinstall
```

Both steps are required. The installer builds the system; the post-install script does snapshots, themes and Hyprland.

---

## The architecture

```
INTERNAL DISK
 ├─ p1   1 GiB    EF00   FAT32    →  /boot     GRUB + kernels + initramfs
 └─ p2   100%     8309   LUKS2    →  cryptroot →  Btrfs

USB KEY STICK  (any size)
 ├─ p1   128 MiB  ext4   LABEL=THKEY    /crypto_keyfile.bin  (4096 random bytes)
 └─ p2   rest     ext4   LABEL=THDATA   logs + recovery card
```

**Btrfs subvolumes:** `@` `@home` `@snapshots` `@log` `@cache` — plus `@swap` when hibernation is enabled.

`@log` and `@cache` are deliberately outside snapshots. grub-btrfs boots snapshots read-only over an overlayfs, and a system that cannot write `/var/log` fails on startup. Keeping `@cache` out means the pacman package cache **survives a rollback**, which is the escape hatch when a rollback crosses a kernel update.

---

## How the unlock actually works

One line on the kernel command line, straight out of `systemd-cryptsetup-generator(8)`:

```
rd.luks.name=<ROOT_UUID>=cryptroot
rd.luks.key=<ROOT_UUID>=/crypto_keyfile.bin:LABEL=THKEY
rd.luks.options=<ROOT_UUID>=keyfile-timeout=15s
```

The `:LABEL=THKEY` suffix is the whole trick: it tells the initramfs to **mount that filesystem first**, then read the key off it. This is the most widely deployed USB-key LUKS setup on Linux and it appears verbatim as the example in systemd's own manual.

`mkinitcpio.conf`:

```bash
MODULES=(ext4 btrfs usb_storage uas xhci_pci)
HOOKS=(base systemd plymouth autodetect microcode modconf kms keyboard
       sd-vconsole block sd-encrypt filesystems fsck grub-btrfs-overlayfs)
```

- **`ext4`** — the initramfs has to *mount* the stick to read a file off it. Forgetting this looks exactly like a wrong key.
- **`usb_storage uas xhci_pci`** — `autodetect` trims these; `MODULES` forces them in.
- **`systemd`, not `udev`** — gives `sd-encrypt`, the only hook that understands `rd.luks.key=…:LABEL=…`.
- **`grub-btrfs-overlayfs` last** — lets a read-only snapshot boot writable.

There is **no `/etc/crypttab.initramfs`**. The ArchWiki is explicit that `rd.luks.*` and `crypttab.initramfs` conflict: when both are present, systemd activates only the devices named on the kernel command line.

---

## Why exactly one keyslot

`luksFormat` is given **only** the keyfile:

```bash
cryptsetup luksFormat --type luks2 \
  --cipher aes-xts-plain64 --key-size 512 --hash sha512 --pbkdf argon2id \
  --batch-mode --key-file /run/keymnt/crypto_keyfile.bin /dev/sdX2
```

No passphrase prompt appears, so no passphrase keyslot is created. Verify:

```bash
cryptsetup luksDump /dev/sdX2 | grep -A2 '^Keyslots:'
# Slot 0 and nothing else.
```

**The demo:** pull the stick and boot. After 15 seconds the initramfs politely offers a passphrase prompt. Type anything. Type everything. Nothing works — there is nothing behind that prompt. From a live ISO you can prove it directly:

```bash
cryptsetup open /dev/sdX2 test        # "No key available with this passphrase."
```

---

## ⚠️ What the key stick does NOT do

Once booted, the disk key lives in kernel memory. **Removing the stick does nothing to a running machine.** It stays fully decrypted through screen locks, user switching and suspend-to-RAM.

The stick is required to *start* the system, not to keep it secure while it runs. To actually protect the data, power off — or hibernate.

**Hibernation is the safer sleep mode here.** The swapfile lives inside the encrypted volume, so the hibernation image is encrypted like everything else, and `resume_offset` points into that volume — meaning the initramfs must unlock with the keyfile before it can resume. Suspend-to-RAM keeps the key live in memory; hibernate does not.

---

## ⚠️ Backups — do this the day you install

There is no passphrase. Lose every copy of the keyfile and the data is gone, permanently.

Because the key is found by **LABEL**, any stick labelled `THKEY` carrying that file will boot the machine. Spares are trivial:

```bash
sgdisk --zap-all /dev/sdX
sgdisk -n 1:0:+128M -t 1:8300 /dev/sdX
mkfs.ext4 -L THKEY /dev/sdX1
mkdir -p /mnt/new /mnt/old
mount /dev/sdX1 /mnt/new && mount /dev/sdY1 /mnt/old
cp /mnt/old/crypto_keyfile.bin /mnt/new/ && chmod 600 /mnt/new/crypto_keyfile.bin
umount /mnt/new /mnt/old
```

Never plug two `THKEY` sticks in at once — an ambiguous label is a coin flip.

Also worth doing:

```bash
# encrypted offsite copy of the key
gpg --symmetric --cipher-algo AES256 -o ~/key.gpg /path/to/crypto_keyfile.bin

# LUKS header backup — protects against header corruption, which no key survives
sudo cryptsetup luksHeaderBackup /dev/sdX2 --header-backup-file ~/hdr.img
gpg --symmetric --cipher-algo AES256 ~/hdr.img && shred -u ~/hdr.img
```

A header backup contains a live keyslot. Treat it as key material.

**Emergency access from an Arch ISO:**

```bash
mkdir -p /k && mount /dev/sdY1 /k
cryptsetup open --key-file /k/crypto_keyfile.bin /dev/sdX2 cryptroot
mount -o subvol=@ /dev/mapper/cryptroot /mnt
mount /dev/sdX1 /mnt/boot
arch-chroot /mnt
```

The full recovery card with your real device paths and UUIDs is written to `/root/RECOVERY.txt` **and** to the stick's `THDATA` partition, where it is readable from any machine without decrypting anything.

---

## Snapshots and rollback

The post-install script wires up snapper + snap-pac + grub-btrfs. Three details decide whether it works:

**1. `/.snapshots` must be the `@snapshots` subvolume.** Snapper insists on creating its own, so it gets created, deleted, and replaced with the real mount.

```bash
findmnt /.snapshots        # must show subvol=/@snapshots
```

**2. grub-btrfs needs to be told about the separate `/boot`.**

```bash
GRUB_BTRFS_OVERRIDE_BOOT_PARTITION_DETECTION="true"
```

`/boot` is FAT32, outside the Btrfs volume. Auto-detection is unreliable there, and when it guesses wrong it prints `No snapshots found. Nothing to do. Abort.` and generates an empty menu.

**3. A snapshot must exist *before* `grub-mkconfig` runs.** It generates nothing when there is nothing to list.

Snapshots appear in a **submenu** near the bottom of the GRUB screen. Easy to miss if you are scanning for a flat list.

### Rolling back

Booting a snapshot from GRUB is a **non-persistent test drive** over an overlayfs — nothing survives a reboot. That is the point: verify the snapshot is good before committing.

To commit, use `snapper-rollback`:

```bash
snapper list
sudo snapper-rollback <N>
reboot
```

Plain `snapper rollback` fails on this layout with *"Cannot detect ambit since default subvolume is unknown"* — its ambit detection relies on the Btrfs default subvolume, which a `subvol=@` layout never sets. Wrong tool, not a bug.

**The `subvolid` trap:** `genfstab -U` writes both `subvolid=NNN` and `subvol=/@`. `subvolid` pins one specific *numeric* subvolume; rollback creates a **new** `@` with a new number. Leave it in and your rollback reports success, reboots, and changes nothing. The installer strips it and asserts it is gone.

**Kernel mismatch after rollback:** snapshots do not contain kernels — `/boot` is outside the Btrfs volume. Roll back across a kernel update and `/boot/vmlinuz-linux` is newer than the modules the rollback restored. Boot the LTS entry, then reinstall the matching kernel from the cache that `@cache` preserved:

```bash
ls /usr/lib/modules/
sudo pacman -U /var/cache/pacman/pkg/linux-<VERSION>-x86_64.pkg.tar.zst
sudo mkinitcpio -P && sudo grub-mkconfig -o /boot/grub/grub.cfg
```

---

## Architecture support

Official Arch Linux is **x86_64 only**. The installer detects `uname -m` and:

- **x86_64** — supported and tested. `x86_64-efi` GRUB, `grubx64.efi`, Intel + AMD microcode.
- **aarch64** — asks you to type CONTINUE before proceeding. It will then use `arm64-efi` GRUB, `grubaa64.efi`, and skip microcode, but ARM Arch lives in separate projects (Arch Linux ARM, Arch Linux Ports, Archboot) with different repos and kernel package names. Untested. Expect to debug.
- Anything else — refuses.

---

## Troubleshooting

| Symptom | Cause | Fix |
|---|---|---|
| Emergency shell: *"the root account is locked"* | You are still in the **initramfs** — `cryptroot` never opened | Boot the ISO, check the key stick's UUID and label match what `grub.cfg` expects |
| Passphrase prompt appears **with the stick in** | initramfs cannot mount the stick | Confirm `ext4 usb_storage uas xhci_pci` in `MODULES`, rerun `mkinitcpio -P` |
| A passphrase actually **works** | a passphrase keyslot exists | `cryptsetup luksDump` → `luksKillSlot`. Never kill your last slot |
| `Not creating device 'X' because it was not specified on the kernel command line` | `rd.luks.*` and `crypttab.initramfs` both present | Delete `/etc/crypttab.initramfs`, regenerate grub.cfg |
| Boot hangs right after GRUB | hand-added `root=`/`rootflags=` | Remove them — `grub-mkconfig` generates both |
| `No snapshots found. Nothing to do. Abort.` | no snapshot yet, or `/.snapshots` unmounted | `findmnt /.snapshots`, `snapper create`, then `grub-mkconfig` |
| Snapshot submenu missing entirely | boot-partition detection | `GRUB_BTRFS_OVERRIDE_BOOT_PARTITION_DETECTION="true"` |
| GRUB menu never updates | `grub-btrfsd` watching the Timeshift path | `systemctl edit --full grub-btrfsd` → `--syslog /.snapshots` |
| Rollback "succeeds" but nothing changed | `subvolid=` still in fstab | Strip it, then `grub-mkconfig` |
| Hyprland missing from the login screen | no `/usr/share/wayland-sessions/hyprland.desktop` | `sudo pacman -S --needed hyprland xdg-desktop-portal-hyprland kitty` |
| Three-dot spinner at boot | Plymouth's default theme | Post-install step 5 replaces it with Optimus |
| Black screen at SDDM | GPU userspace missing | `mesa vulkan-icd-loader xorg-xwayland` + your vendor's vulkan driver |
| `libalpm.so.XX` errors from paru | you installed `paru-bin` | Rebuild `paru` from source |

---

## Verification checklist

```bash
# Exactly one keyslot on root
cryptsetup luksDump /dev/sdX2 | grep -A2 '^Keyslots:'

# No subvolid anywhere
grep subvolid /etc/fstab                        # no output

# Everything mounted where it should be
findmnt /.snapshots /var/log /var/cache /boot

# Snapshots reach GRUB
snapper list
sudo grep -c menuentry /boot/grub/grub-btrfs.cfg     # > 0

# Both desktops registered
ls /usr/share/wayland-sessions/
```

Then the real tests, in order:

1. Shut down, **pull the stick**, power on → 15s wait, then a prompt no passphrase can satisfy.
2. Stick back in → silent boot straight to the login screen.
3. From an ISO with the stick out, try that passphrase against the root partition directly → fails. That is the whole thesis, demonstrated.

---

**[techheart.life](https://techheart.life)** — write-ups, projects and the rest of the channel. Come say howdy.

**TechHeart OUT!**
