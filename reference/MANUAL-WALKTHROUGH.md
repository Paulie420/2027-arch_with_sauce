# Arch Linux — With extra sauce!!

**TechHeart build sheet**

The USB stick holds an encrypted vault, and inside that vault is the **only** key that opens this disk. No stick, no key, no decryption — there is no passphrase that unlocks the drive, because no such keyslot exists. And the stick alone isn't enough either: the vault needs your passphrase.

On top of that: Btrfs with bootable GRUB snapshots, Plymouth "Optimus", DedSec GRUB, KDE Plasma 6 **and** Hyprland from one install.

---

## The architecture (the "why" segment)

```
INTERNAL DISK
 ├─ p1   1 GiB    EF00   FAT32    →  /boot     GRUB + kernels + initramfs
 └─ p2   100%     8309   LUKS2    →  cryptroot →  Btrfs @ @home @snapshots @log @cache

USB STICK  (any size — 1 GB is plenty)
 └─ p1   128 MiB  8309   LUKS2    →  usbvault  raw 4 KiB root key inside
```

**Two factors, chained:**

1. GRUB and the kernel load from the unencrypted `/boot` on the internal disk.
2. The initramfs opens `usbvault` with **your passphrase**. No stick → the device never appears → boot stops dead.
3. The decrypted vault's first 4096 bytes **are** the key to `cryptroot`. Not a file on a filesystem — raw bytes inside the encrypted container.

**Why this is genuinely two-factor:** `cryptroot` has exactly **one keyslot**, and its key material is those 4096 random bytes. The passphrase you type is the *vault's* passphrase and is never tested against the root header at all. Without the stick there is no vault, so the correct passphrase opens nothing. There is no second door to root — not a fallback we hope fails, just no door.

**Why `/boot` stays on the internal disk.** Putting the ESP on the stick protects against exactly one thing: an attacker with unsupervised physical access to the machine tampering with your initramfs. Real threat for some people, not for most. What it costs is steep and constant — kernel updates that fail when the stick is out, USB enumeration races during early boot, firmware quirks with removable media, and every recovery path funnelled through one small object you can lose. It also adds **nothing** to the requirement that matters here: the stick is mandatory because it holds the only key, and that's true regardless of where the bootloader lives. Kernels are not secrets. Your data is.

> ⚠️ **Snapshots do not contain kernels.** `/boot` is a separate FAT32 partition, outside the Btrfs volume, so a snapshot boots with your *current* kernel. That's why we install `linux-lts` as a second kernel, and why Part 15 documents the kernel-mismatch recovery. Be upfront about this on camera.

---

## Pre-flight

- A UEFI machine. Secure Boot **off**.
- The internal disk you're about to erase.
- A USB stick — **any size**, it only stores 128 MiB. Small and forgettable is fine; it's no longer boot hardware.
- A second stick with the Arch ISO.
- A passphrase you will not forget. Write it down somewhere physical until it's muscle memory.

> 🚨 **Identify your sticks before you start.** Unplug every USB device you don't need — especially any Ventoy or multiboot stick. Run `lsblk -o NAME,SIZE,MODEL,LABEL` with only the ISO stick in, then plug in the key stick and run it again. The device that *appeared* is your key stick. Writing to the wrong one destroys whatever was on it and leaves you with a vault UUID that doesn't match your config.

> 💡 **Leave the ISO stick plugged in for the whole install.** Arch's live environment usually copies itself to RAM, but that isn't guaranteed on every setup — and if it hasn't, pulling the medium mid-`pacstrap` corrupts the install. To check: `mount | grep archiso`. If `/run/archiso/bootmnt` is still mounted from the USB device, it must stay in. Not worth the risk either way; use `by-id` names below instead of removing the stick.

---

# PART 0 — Variables

Placeholders are in `<ANGLE_BRACKETS>`. Set these once and every later command just works.

```bash
# ─── THE INTERNAL DISK (gets wiped, becomes 100% encrypted) ───────────────
DISK=/dev/nvme0n1          # or /dev/sda — CHECK THIS TWICE

# ─── THE KEY STICK (gets wiped, becomes your boot device) ─────────────────
USB=/dev/sdb               # CHECK THIS THREE TIMES

# NVMe/eMMC partitions are p1/p2; SATA/USB are just 1/2. Handles both.
[[ "$DISK" =~ (nvme|mmcblk) ]] && DP="p" || DP=""
[[ "$USB"  =~ (nvme|mmcblk) ]] && UP="p" || UP=""

ESP="${DISK}${DP}1"        # /boot — unencrypted EFI partition
LUKSPART="${DISK}${DP}2"   # the encrypted blob
VAULT="${USB}${UP}1"       # encrypted vault on the stick

echo "ESP=$ESP   ROOT=$LUKSPART   VAULT=$VAULT"
```

Verify those three are what you expect **before** running anything destructive:

```bash
lsblk -o NAME,SIZE,TYPE,MODEL "$DISK" "$USB"
```

### Safer: pick the devices by ID, not by letter

`/dev/sdX` is assigned in USB enumeration order and can change between boots. `/dev/disk/by-id/` names carry the model and serial number and never move — which makes it impossible to confuse your key stick with the Ventoy stick you booted from.

```bash
ls -l /dev/disk/by-id/ | grep -v part
```

Find your internal disk (usually `ata-*` or `nvme-*`) and your key stick (`usb-*`). Note that a Ventoy stick announces itself as `usb-Ventoy_*` — that is the one to leave alone. Then resolve them once:

```bash
DISK=$(readlink -f /dev/disk/by-id/ata-<YOUR_INTERNAL_DISK>)
USB=$(readlink -f /dev/disk/by-id/usb-<YOUR_KEY_STICK>)
echo "DISK=$DISK   USB=$USB"
```

Re-run the `DP`/`UP` block above after this so `ESP`, `LUKSPART` and `VAULT` pick up the resolved paths.

> 🎥 **Camera note worth keeping in:** every "I wiped the wrong drive" story starts with someone trusting a device letter. Thirty seconds with `by-id` removes the entire class of mistake.

Fill these in before you start:

| Placeholder | Example |
|---|---|
| `<TIMEZONE>` | `America/Los_Angeles` |
| `<HOSTNAME>` | `techheart` |
| `<USERNAME>` | `paulie420` |

---

# PART 1 — Live ISO prep

```bash
# Bigger console font so the video is readable
setfont ter-132b

# Confirm UEFI, not legacy BIOS. Must print 64.
cat /sys/firmware/efi/fw_platform_size

# Network — ethernet is usually already up. For Wi-Fi:
iwctl
# > station wlan0 scan
# > station wlan0 get-networks
# > station wlan0 connect <SSID>
# > exit
ping -c3 archlinux.org

timedatectl set-ntp true

# Fastest mirrors — this genuinely speeds up pacstrap
reflector --country 'United States' --age 12 --protocol https \
          --sort rate --save /etc/pacman.d/mirrorlist
```

---

# PART 2 — Identify the disks (do this slowly, on camera)

```bash
lsblk -o NAME,SIZE,TYPE,MODEL,SERIAL,MOUNTPOINTS
```

Confirm `$DISK` is the internal drive and `$USB` is the stick. **Everything on both is about to be destroyed.**

---

# PART 3 — Partition

We'll use **cfdisk** — a full-screen partition editor with menus, so you can see the layout as you build it instead of trusting a wall of flags.

### 3a — Wipe both devices

```bash
wipefs -af "$DISK"
wipefs -af "$USB"
```

### 3b — The internal disk: ESP + encrypted root

```bash
cfdisk "$DISK"
```

1. Choose **gpt** when it asks for a label type.
2. Highlight **Free space** → **[ New ]** → size `1G` → Enter. Set **[ Type ]** → **EFI System**.
3. Highlight the remaining **Free space** → **[ New ]** → accept the full size → Enter. Leave the type as the default **Linux filesystem**.
4. **[ Write ]** → type `yes` → **[ Quit ]**.

> Some cfdisk builds offer a **Linux LUKS** type and some don't. It makes no difference — the type code is metadata that nothing in this build reads. `cryptsetup` writes its header into the partition's data area, and `blkid` recognises `crypto_LUKS` from that header's magic bytes, not from the GPT entry. Default is fine.

> ⚠️ **Partition 1's type MUST be "EFI System".** UEFI firmware decides whether a partition is bootable by reading this type code — nothing else. Get it wrong and it will format fine, GRUB will install fine and report success, and the machine simply won't list it in the boot menu. There is no error message anywhere.

### 3c — The stick: one small vault

```bash
cfdisk "$USB"
```

1. Choose **gpt**.
2. **[ New ]** → size `128M` → Enter. Leave the default **Linux filesystem** type.
3. **[ Write ]** → `yes` → **[ Quit ]**.

The rest of the stick stays unallocated. It's a key, not a drive.

### 3d — Verify before moving on

```bash
lsblk -o NAME,SIZE,TYPE,PARTTYPENAME "$DISK" "$USB"
```

Expected:

```
sda    238.5G disk
├─sda1     1G part EFI System          ← must say EFI System
└─sda2 237.5G part Linux filesystem    ← type is cosmetic, either is fine
sdb     28.9G disk
└─sdb1   128M part Linux filesystem
```

Only the **EFI System** line is a hard requirement. If you'd like the LUKS partitions labelled accurately anyway — nice on camera, no effect on anything — you can retype them without touching data:

```bash
sgdisk -t 2:8309 "$DISK"    # internal partition 2 -> Linux LUKS
sgdisk -t 1:8309 "$USB"     # stick partition 1    -> Linux LUKS
partprobe "$DISK" "$USB"
```

> 🚨 **Look at the device names in that output, not just the types.** `sdb` must be the key stick. If the sizes don't match what you expect, stop and re-run Part 0 — writing the vault to the wrong stick means the UUID baked into your config later won't exist, and the machine will drop into an initramfs emergency shell you can't log into.

```bash
mkfs.fat -F32 -n EFI "$ESP"
blkid "$ESP"                    # must report TYPE="vfat"
```

> 🎥 **Camera note:** the stick uses 128 MiB and nothing else. Any spare stick works, and making three identical backups costs nothing.

---

# PART 4 — The vault

Create the encrypted container on the stick. **This passphrase is the one you'll type at every boot.**

```bash
cryptsetup luksFormat --type luks2 \
  --cipher aes-xts-plain64 --key-size 512 --hash sha512 --pbkdf argon2id \
  "$VAULT"
# Type YES in capitals, then your passphrase twice.

cryptsetup open "$VAULT" usbvault
```

Now fill the vault with pure entropy. This is the disk key — it is never a file, it never touches a filesystem, it exists only inside the encrypted container:

```bash
dd if=/dev/urandom of=/dev/mapper/usbvault bs=4096 count=1 conv=fsync status=progress
```

### ✅ Gate — do not proceed until all three pass

Part 5 reads its key from `/dev/mapper/usbvault`. If that device isn't open, `luksFormat` aborts and writes **nothing** — and the next command will tell you the disk "is not a valid LUKS device."

```bash
blkid "$VAULT"                  # must report TYPE="crypto_LUKS"
ls -l /dev/mapper/usbvault      # must exist
dd if=/dev/mapper/usbvault bs=4096 count=1 2>/dev/null | wc -c    # must print 4096
```

If the mapper device is missing — new shell, closed vault, interrupted step — just reopen it. The key is already written to the stick and survives:

```bash
cryptsetup open "$VAULT" usbvault
```

> ⚠️ **Never re-run the `dd` above once you've reached Part 5.** It generates a fresh key and orphans any volume already keyed to the old one.

---

# PART 5 — LUKS2 on the internal disk, keyed only by the vault

```bash
cryptsetup luksFormat --type luks2 \
  --cipher aes-xts-plain64 --key-size 512 --hash sha512 --pbkdf argon2id \
  --key-file /dev/mapper/usbvault --keyfile-size 4096 \
  "$LUKSPART"
# Type YES in capitals. Note there is NO passphrase prompt — the vault is the key.
```

> ⚠️ **`YES` must be capitals.** Lowercase `yes` aborts the command and writes nothing —
> and the verification below will then report "not a valid LUKS device." Same outcome if
> the vault isn't open: cryptsetup can't read the key, aborts, and leaves the disk untouched.
> Watch this command's output before running the next one.

**Prove it has exactly one keyslot before going further:**

```bash
cryptsetup luksDump "$LUKSPART" | grep -A2 '^Keyslots:'
# Slot 0 and nothing else. A second slot here means something added
# an independent way in — start Part 5 over.
```

```bash
cryptsetup open --key-file /dev/mapper/usbvault --keyfile-size 4096 \
  "$LUKSPART" cryptroot

ls -l /dev/mapper/            # usbvault + cryptroot
```

> 🎥 **The proof shot.** Try the vault passphrase against the root volume directly. It fails, because it was never a root key:
> ```bash
> cryptsetup open "$LUKSPART" test
> # "No key available with this passphrase."
> ```

---

# PART 6 — Btrfs subvolumes

```bash
mkfs.btrfs -L ARCH /dev/mapper/cryptroot

mount /dev/mapper/cryptroot /mnt
btrfs subvolume create /mnt/@
btrfs subvolume create /mnt/@home
btrfs subvolume create /mnt/@snapshots
btrfs subvolume create /mnt/@log       # /var/log   — kept OUT of snapshots
btrfs subvolume create /mnt/@cache     # /var/cache — kept OUT of snapshots
btrfs subvolume list /mnt
umount /mnt
```

> 🎥 `@log` and `@cache` being separate is not cosmetic. grub-btrfs boots snapshots read-only over an overlayfs, and a system that can't write `/var/log` face-plants on startup. Keeping `@cache` out also means your pacman package cache survives a rollback — which Part 15 depends on.

```bash
OPTS="noatime,compress=zstd:3,space_cache=v2,discard=async"
# drop discard=async if the internal disk is a spinner

mount -o "$OPTS,subvol=@" /dev/mapper/cryptroot /mnt
mkdir -p /mnt/{boot,home,.snapshots,var/log,var/cache}

mount -o "$OPTS,subvol=@home"      /dev/mapper/cryptroot /mnt/home
mount -o "$OPTS,subvol=@snapshots" /dev/mapper/cryptroot /mnt/.snapshots
mount -o "$OPTS,subvol=@log"       /dev/mapper/cryptroot /mnt/var/log
mount -o "$OPTS,subvol=@cache"     /dev/mapper/cryptroot /mnt/var/cache

mount -o fmask=0077,dmask=0077 "$ESP" /mnt/boot

findmnt -R /mnt
```

---

# PART 7 — pacstrap

```bash
pacstrap -K /mnt \
  base base-devel linux-firmware \
  linux linux-headers linux-lts linux-lts-headers \
  intel-ucode amd-ucode \
  btrfs-progs cryptsetup \
  grub efibootmgr \
  mkinitcpio plymouth \
  networkmanager wpa_supplicant wireless-regdb \
  dosfstools e2fsprogs exfatprogs \
  sudo vim nano git wget curl rsync openssh \
  man-db man-pages texinfo \
  zsh zsh-completions \
  pipewire pipewire-alsa pipewire-pulse pipewire-jack wireplumber sof-firmware \
  mesa vulkan-icd-loader xorg-xwayland \
  sddm plasma-meta \
  konsole dolphin kate ark spectacle gwenview okular firefox \
  snapper snap-pac grub-btrfs inotify-tools \
  zram-generator reflector pacman-contrib firewalld \
  bluez bluez-utils \
  python terminus-font htop fastfetch smartmontools
```

**Why some of these are explicitly listed:**

| Package | If you leave it out |
|---|---|
| `sddm` | `plasma-meta` does **not** hard-depend on a display manager. You boot to a black TTY. |
| `wpa_supplicant` + `wireless-regdb` | The live ISO uses `iwd`, which does **not** carry over. No Wi-Fi on first boot. |
| `mesa` `vulkan-icd-loader` `xorg-xwayland` | SDDM/Plasma black screen or crash-loop. |
| `linux-lts` | No escape hatch when a kernel update or a snapshot goes sideways. |
| `snapper snap-pac grub-btrfs inotify-tools` | Installed now so the `grub-btrfs-overlayfs` hook exists before we build the initramfs. |
| `python` | The DedSec theme installer is a Python script. |

> ⚠️ **`wpa_supplicant` has an underscore; `wireless-regdb` has a hyphen.** Arch is
> inconsistent here and a single wrong character aborts the whole `pacstrap` with
> `target not found`. Catch typos before you commit — this resolves the list against the
> live repos without installing anything:
>
> ```bash
> pacman -Sp --print-format '%n' <paste the full package list here> >/dev/null && echo "ALL PACKAGE NAMES OK"
> ```
>
> If one is wrong it names the offender. Fix it and re-run before `pacstrap`.

**GPU driver — pick exactly one:**

```bash
# Intel
pacstrap /mnt vulkan-intel intel-media-driver

# AMD
pacstrap /mnt vulkan-radeon

# NVIDIA (read the Hyprland note in Part 19 first)
pacstrap /mnt nvidia-open-dkms nvidia-utils egl-wayland
```

---

# PART 8 — fstab

```bash
genfstab -U /mnt >> /mnt/etc/fstab
```

Now open it and make two edits by hand:

```bash
vim /mnt/etc/fstab
```

**Edit 1 — delete every `subvolid=NNN`.** Each Btrfs line arrives carrying *both* a numeric `subvolid` and a named `subvol`. Delete the `,subvolid=256` part (including the comma), leaving the named one:

```
BEFORE:  ...,ssd,discard=async,space_cache=v2,subvolid=256,subvol=/@,subvol=@  0 0
AFTER:   ...,ssd,discard=async,space_cache=v2,subvol=/@,subvol=@               0 0
```

> 🎥 **This one matters and it's invisible until it bites.** `subvolid` pins one specific *numeric* subvolume. Rollback works by making a **new** subvolume named `@` — new number. With `subvolid` still here, your rollback reports success and then boots the old system anyway.

**Edit 2 — confirm `/boot`.** It's an ordinary internal EFI partition now, so no special options are needed. Just check it's there:

```bash
grep subvol /mnt/etc/fstab      # ONLY subvol=/@ style entries, no subvolid
grep /boot  /mnt/etc/fstab      # one vfat line
```

---

# PART 9 — Into the chroot

```bash
arch-chroot /mnt
```

Re-declare the variables — the chroot is a fresh shell:

```bash
DISK=/dev/nvme0n1
USB=/dev/sdb
[[ "$DISK" =~ (nvme|mmcblk) ]] && DP="p" || DP=""
[[ "$USB"  =~ (nvme|mmcblk) ]] && UP="p" || UP=""
LUKSPART="${DISK}${DP}1"; ESP="${USB}${UP}1"; VAULT="${USB}${UP}2"
```

```bash
ln -sf /usr/share/zoneinfo/<TIMEZONE> /etc/localtime
hwclock --systohc
```

**Locale.** Open the file, find the `#en_US.UTF-8 UTF-8` line, and delete the leading `#`:

```bash
vim /etc/locale.gen
```

```bash
locale-gen
echo "LANG=en_US.UTF-8" > /etc/locale.conf
```

**Console.** `sd-vconsole` reads this file and the initramfs build warns if it's missing:

```bash
vim /etc/vconsole.conf
```

```ini
KEYMAP=us
FONT=ter-118b
```

**Hostname:**

```bash
echo "<HOSTNAME>" > /etc/hostname
vim /etc/hosts
```

```
127.0.0.1   localhost
::1         localhost
127.0.1.1   <HOSTNAME>.localdomain <HOSTNAME>
```

**Accounts:**

```bash
passwd                                    # root

useradd -m -G wheel,audio,video,storage,input -s /bin/zsh <USERNAME>
passwd <USERNAME>
```

**sudo for the wheel group.** Use `visudo` — it syntax-checks on save, so a typo can't lock you out:

```bash
EDITOR=vim visudo /etc/sudoers.d/10-wheel
```

```
%wheel ALL=(ALL:ALL) ALL
```

```bash
chmod 440 /etc/sudoers.d/10-wheel
visudo -c                                 # "parsed OK"
```

---

# PART 10 — The unlock chain

Grab both UUIDs. **Never** append raw `blkid` output into a config file — these are shell-sourced and raw output corrupts them.

```bash
ROOT_UUID=$(blkid -s UUID -o value "$LUKSPART")
VAULT_UUID=$(blkid -s UUID -o value "$VAULT")
echo "ROOT_UUID=$ROOT_UUID"
echo "VAULT_UUID=$VAULT_UUID"
# Both must be non-empty. If either is blank, STOP.
```

### 10a — `/etc/crypttab.initramfs`

This is the whole chain, in two lines. `mkinitcpio`'s `sd-encrypt` hook bakes this file into the initramfs as `/etc/crypttab`.

```bash
vim /etc/crypttab.initramfs
```

Type these two lines. Substitute the two UUIDs you just printed — this is the one place in the whole install where you type them by hand, so read them back carefully:

```
# name      backing device                    key                    options
usbvault    UUID=<VAULT_UUID>                 none                   luks
cryptroot   UUID=<ROOT_UUID>                  /dev/mapper/usbvault   luks,keyfile-size=4096
```

```bash
chmod 600 /etc/crypttab.initramfs
```

Line 1: open the vault, prompt for a passphrase (`none` means ask).
Line 2: open root, reading its key from the first 4096 bytes of the decrypted vault.

> 💡 **Typing UUIDs is the easiest place to fatfinger this whole build.** If you'd rather not, run this in a second TTY and copy from the output — or just paste the UUIDs in from `blkid` output on screen:
> ```bash
> blkid -s UUID -o value "$VAULT"   # line 1
> blkid -s UUID -o value "$LUKSPART" # line 2
> ```
> Then check your work character by character before saving.

### 10b — Guarantee the ordering

`systemd` should sequence these automatically. This drop-in makes it explicit and is harmless if redundant — cheap insurance on a chain where getting it wrong means an unbootable machine.

```bash
mkdir -p '/etc/systemd/system/systemd-cryptsetup@cryptroot.service.d'
vim '/etc/systemd/system/systemd-cryptsetup@cryptroot.service.d/10-vault-order.conf'
```

```ini
[Unit]
After=systemd-cryptsetup@usbvault.service
Requires=systemd-cryptsetup@usbvault.service
```

> ⚠️ Those single quotes around the path are required — `@` and the `.d` directory confuse the shell without them. And the directory name must match the volume name in `crypttab` exactly: `cryptroot`.

### 10c — mkinitcpio

```bash
vim /etc/mkinitcpio.conf
```

```bash
MODULES=(btrfs usb_storage uas xhci_pci)
BINARIES=()
FILES=(/etc/systemd/system/systemd-cryptsetup@cryptroot.service.d/10-vault-order.conf)
HOOKS=(base systemd plymouth autodetect microcode modconf kms keyboard sd-vconsole block sd-encrypt filesystems fsck grub-btrfs-overlayfs)
```

- `usb_storage uas xhci_pci` — the initramfs must see the stick's vault partition. `autodetect` trims aggressively and will happily leave these out; `MODULES` forces them in.
- No filesystem module is needed for the key — the vault is raw bytes, not a file.
- `systemd` (not `udev`) gives us `sd-encrypt`, the only hook that reads `crypttab.initramfs`.
- `plymouth` right after `systemd`; `sd-encrypt` **after** `block`; `grub-btrfs-overlayfs` **last**.

> NVIDIA: also add `nvidia nvidia_modeset nvidia_uvm nvidia_drm` to `MODULES`.

```bash
mkinitcpio -P
```

**Verify the chain actually landed inside the image before you ever reboot:**

```bash
lsinitcpio -l /boot/initramfs-linux.img | grep -E 'crypttab|cryptsetup@cryptroot'
# Expect: etc/crypttab  AND  the 10-vault-order.conf drop-in
```

If `etc/crypttab` isn't in there, nothing downstream will work. Fix it now, not at 2am.

---

# PART 11 — GRUB on the stick

> ⚠️ **Do not add `rd.luks.*` kernel parameters.** The ArchWiki is explicit: using
> `rd.luks.*` together with `/etc/crypttab.initramfs` causes conflicts. When any
> `rd.luks.*` parameter is present, systemd activates **only** the devices named on the
> kernel command line and logs *"Not creating device 'X' because it was not specified on
> the kernel command line."* Part 10 already defines both devices by UUID, with the
> keyfile and its size. The command line must stay out of it.

```bash
vim /etc/default/grub
```

Find each of these lines and set them as shown. They're scattered through the file and most are commented out — uncomment as needed.

```bash
GRUB_CMDLINE_LINUX=""
GRUB_CMDLINE_LINUX_DEFAULT="loglevel=3 quiet splash rd.udev.log_level=3 vt.global_cursor_default=0"
GRUB_PRELOAD_MODULES="part_gpt part_msdos"
GRUB_TIMEOUT=5
GRUB_GFXMODE=1920x1080,auto
```

Also confirm `GRUB_DISABLE_SUBMENU` is left commented out — the snapshot list *is* a submenu, so disabling submenus hides it.

Save with `:wq`, then read it back on camera:

```bash
grep -E '^GRUB_(CMDLINE|PRELOAD|TIMEOUT|GFXMODE|DISABLE_SUBMENU)' /etc/default/grub
```

`GRUB_CMDLINE_LINUX` is deliberately empty. The entire unlock chain lives in `crypttab.initramfs` — one place, by UUID, with the keyfile and its size. That's the supported configuration and it's why the Part 10 `lsinitcpio` check matters so much: it's the only thing standing between you and a boot that can't unlock.

> 🚫 **Do NOT add `root=` or `rootflags=` by hand.** `grub-mkconfig` generates both from `/etc/fstab`. Adding them manually duplicates the parameters and hangs the boot.

Install in **removable mode**, because NVRAM boot entries pointing at removable media are unreliable:

```bash
grub-install --target=x86_64-efi --efi-directory=/boot --bootloader-id=GRUB --recheck
grub-mkconfig -o /boot/grub/grub.cfg
```

That writes `/boot/EFI/GRUB/grubx64.efi` and registers an NVRAM boot entry pointing at it.

**Verify:**

```bash
ls /boot/EFI/GRUB/grubx64.efi                               # must exist
efibootmgr -v | grep -i grub                                # NVRAM entry registered
grep -o 'rootflags=[^ ]*' /boot/grub/grub.cfg | sort -u     # subvol=@ and NO subvolid
grep -c 'root=UUID' /boot/grub/grub.cfg                     # non-zero
grep -c 'rd.luks' /boot/grub/grub.cfg                       # must be 0
```

---

# PART 12 — Sanity check before first boot

`/boot` is an ordinary internal partition, so there's no removable-media guard to install. Instead, verify the three things that must be true before you reboot:

```bash
# 1. The unlock chain is inside the initramfs
lsinitcpio -l /boot/initramfs-linux.img | grep -E 'crypttab|cryptsetup@cryptroot'

# 2. Both kernels and their initramfs images exist
ls -l /boot/vmlinuz-linux /boot/vmlinuz-linux-lts \
      /boot/initramfs-linux.img /boot/initramfs-linux-lts.img

# 3. GRUB is installed and knows where root is
ls /boot/EFI/GRUB/grubx64.efi
grep -o 'rootflags=[^ ]*' /boot/grub/grub.cfg | sort -u
```

If `etc/crypttab` is missing from check 1, **stop.** Go back to Part 10 — that file is the entire unlock chain, and without it you will land in an initramfs emergency shell that you cannot log into (the initramfs has no root password, so you'll see *"Cannot open access to console, the root account is locked"*).

---

# PART 13 — Services, zram, reboot

```bash
systemctl enable NetworkManager sddm firewalld bluetooth fstrim.timer systemd-timesyncd
```

**zram swap:**

```bash
vim /etc/systemd/zram-generator.conf
```

```ini
[zram0]
zram-size = min(ram / 2, 8192)
compression-algorithm = zstd
```

**Package cache depth.** Part 15's kernel recovery reinstalls an older kernel straight from the cache, so keep more than the default three:

```bash
vim /etc/conf.d/pacman-contrib
```

Find the `PACCACHE_ARGS=` line (it ships commented out), uncomment it, and set:

```ini
PACCACHE_ARGS="-k5"
```

`paccache.service` already passes `-r` itself, so this carries only the `-k` flag.

```bash
grep '^PACCACHE_ARGS' /etc/conf.d/pacman-contrib    # must print PACCACHE_ARGS="-k5"
```

> The `^` in that grep matters — without it you'll match the explanatory comment in the file and think it worked.

```bash
exit                      # leave the chroot
umount -R /mnt
cryptsetup close cryptroot
cryptsetup close usbvault
reboot
```

**Leave the stick in.** You should get: GRUB → Optimus splash → passphrase prompt → SDDM.

### The demo everyone came for

1. Shut down. **Pull the stick.** Power on. GRUB loads normally, Plymouth starts — and then it stops. The vault device never appears, so there is nothing to unlock and nothing to type into. Boot dead-ends.
2. Insert the stick, power on, and at the passphrase prompt type it wrong a few times. Nothing.
3. Type it right. Straight in.
4. The flex — from a live ISO **with the stick out**, try that same passphrase directly against the root partition:
   ```bash
   cryptsetup luksDump <INTERNAL_DISK>2 | grep -A2 '^Keyslots:'   # exactly one slot
   cryptsetup open <INTERNAL_DISK>2 test                          # your passphrase FAILS
   ```
   That's the receipt, and it's the whole thesis on screen. The passphrase you type every day is not a root key and never was — it only ever opened the vault. No vault, no key, no disk.

---

# PART 14 — Snapshots in the GRUB menu

### 14a — Hand `/.snapshots` to snapper

Snapper insists on creating its own `.snapshots` subvolume; we already have `@snapshots`. The dance:

```bash
sudo umount /.snapshots
sudo rm -r /.snapshots
sudo snapper -c root create-config /
sudo btrfs subvolume delete /.snapshots
sudo mkdir /.snapshots
sudo mount -a
sudo chmod 750 /.snapshots
sudo chown :wheel /.snapshots

findmnt /.snapshots        # MUST show subvol=/@snapshots
```

If `findmnt` prints nothing, stop — grub-btrfs will find zero snapshots and everything below fails silently.

### 14b — Tame snapper

```bash
sudo vim /etc/snapper/configs/root
```

```ini
ALLOW_GROUPS="wheel"
SYNC_ACL="yes"
TIMELINE_CREATE="yes"
TIMELINE_MIN_AGE="1800"
TIMELINE_LIMIT_HOURLY="5"
TIMELINE_LIMIT_DAILY="7"
TIMELINE_LIMIT_WEEKLY="2"
TIMELINE_LIMIT_MONTHLY="2"
TIMELINE_LIMIT_YEARLY="0"
NUMBER_LIMIT="20"
NUMBER_LIMIT_IMPORTANT="10"
```

```bash
sudo systemctl enable --now snapper-timeline.timer snapper-cleanup.timer
```

### 14c — Tell grub-btrfs about the separate `/boot`

```bash
sudo vim /etc/default/grub-btrfs/config
```

Set these three (all present in the file, some commented):

```bash
GRUB_BTRFS_OVERRIDE_BOOT_PARTITION_DETECTION="true"
GRUB_BTRFS_SUBMENUNAME="TechHeart Snapshots"
GRUB_BTRFS_LIMIT="25"
```

```bash
grep -E '^GRUB_BTRFS_(OVERRIDE|SUBMENUNAME|LIMIT)' /etc/default/grub-btrfs/config
```

`/boot` is a FAT32 partition on a *different physical device* from the Btrfs volume. grub-btrfs' auto-detection is documented as unreliable in that situation, and when it guesses wrong it prints `No snapshots found. Nothing to do. Abort.` and generates an empty menu. This flag ends the guessing.

### 14d — Create a snapshot **before** generating grub.cfg

grub-btrfs generates nothing when there's nothing to list. Order matters:

```bash
sudo snapper -c root create -d "TechHeart base install"
snapper list                 # you must see a numbered entry, not just row 0
```

```bash
sudo grub-mkconfig -o /boot/grub/grub.cfg 2>&1 | tee /tmp/grub-gen.log
grep -i -A6 'Grub-btrfs' /tmp/grub-gen.log
```

Look for **`Found N snapshot(s)`**. If it says `No snapshots found`, go back to 14a.

```bash
sudo grep -c menuentry /boot/grub/grub-btrfs.cfg     # must be > 0
```

### 14e — The daemon

```bash
systemctl cat grub-btrfsd | grep ExecStart
# EXPECTED (snapper default):  /usr/bin/grub-btrfsd --syslog /.snapshots
```

If it instead says `--timeshift-auto`, that's the Timeshift variant and it will never see snapper's snapshots:

```bash
sudo systemctl edit --full grub-btrfsd
#   ExecStart=/usr/bin/grub-btrfsd --syslog /.snapshots
```

```bash
sudo systemctl enable --now grub-btrfsd
systemctl status grub-btrfsd --no-pager
```

Live test:

```bash
sudo pacman -S cowsay                                # snap-pac fires pre + post
snapper list
journalctl -u grub-btrfsd -n 20 --no-pager           # daemon regenerated the menu
sudo grep -c menuentry /boot/grub/grub-btrfs.cfg     # count went up
```

> 🎥 It's a **submenu** — one line near the bottom of the GRUB screen named "TechHeart Snapshots". Highlight it, press Enter, *then* you see the list. Very easy to miss if you're scanning the main menu for a flat list.

---

# PART 15 — Rollback

Booting a snapshot from GRUB gives you a **non-persistent overlayfs** — a live-CD-style test drive. Nothing survives a reboot. That's the point: you verify the snapshot is good *before* committing.

To commit, use `snapper-rollback`. (Plain `snapper rollback` fails here with "Cannot detect ambit since default subvolume is unknown" — its classic-ambit mechanism relies on the Btrfs *default subvolume*, which a `subvol=@` layout never sets. Wrong tool for this layout, not a bug.)

```bash
paru -S snapper-rollback
sudo mkdir -p /btrfsroot
sudo vim /etc/snapper-rollback.conf
```

```ini
[root]
subvol_main      = @
subvol_snapshots = @snapshots
mountpoint       = /btrfsroot
dev              = /dev/mapper/cryptroot
```

```bash
snapper list                       # note the PRE number from the cowsay install
sudo snapper-rollback <N>          # type CONFIRM
reboot
which cowsay                       # gone
```

It renames the live `@` to `@.<timestamp>` (your undo button — delete it later with `btrfs subvolume delete`) and creates a fresh writable `@` from the snapshot. Because fstab says `subvol=@` with **no `subvolid`**, the next boot picks it up automatically.

**GUI option:**

```bash
sudo pacman -S btrfs-assistant || paru -S btrfs-assistant
```

### Kernel mismatch after a rollback

Snapshots don't contain kernels. If you roll back *across* a kernel update, `/boot/vmlinuz-linux` is newer than the modules in `/usr/lib/modules` that the rollback restored. Symptoms: missing modules, no Wi-Fi, no GPU.

The fix, which is why `@cache` is excluded from snapshots — your package cache survived:

```bash
# 1. At GRUB, boot the linux-lts entry (it's unaffected)
# 2. Find the kernel version the rolled-back system expects:
ls /usr/lib/modules/
# 3. Reinstall that exact kernel from the cache:
ls /var/cache/pacman/pkg/linux-*
sudo pacman -U /var/cache/pacman/pkg/linux-<VERSION>-x86_64.pkg.tar.zst
sudo mkinitcpio -P
sudo grub-mkconfig -o /boot/grub/grub.cfg
```

---

# PART 16 — AUR helper

```bash
sudo pacman -Syu

# Build paru from source, NOT paru-bin — the binary package chases
# libalpm.so.XX and breaks after pacman upgrades.
git clone https://aur.archlinux.org/paru.git ~/paru
cd ~/paru && makepkg -si
```

---

# PART 17 — Plymouth "Optimus"

The theme lives in **pack_3**. Sparse-checkout so you pull 2 MB instead of the whole repo:

```bash
cd ~
git clone --depth 1 --filter=blob:none --sparse \
  https://github.com/adi1090x/plymouth-themes.git
cd plymouth-themes
git sparse-checkout set pack_3/optimus
ls pack_3/optimus/optimus.plymouth      # confirm it's there
```

The theme's descriptor hardcodes `ImageDir=/usr/share/plymouth/themes/optimus`, so the destination path has to be exactly that:

```bash
sudo cp -r pack_3/optimus /usr/share/plymouth/themes/
sudo plymouth-set-default-theme -R optimus      # -R rebuilds the initramfs

plymouth-set-default-theme                       # should print: optimus
```

Preview it without rebooting:

```bash
sudo plymouthd --debug --tty=/dev/tty2 ; sudo plymouth --show-splash
sleep 8 ; sudo plymouth --quit
```

> 🎥 Nice beat: the Optimus splash is what your **vault passphrase prompt** renders on top of. systemd's password agent routes through Plymouth automatically — no `plymouth-encrypt` hook, no extra config.

---

# PART 18 — DedSec GRUB theme

Development moved to GitLab; the old GitHub repo is archived.

```bash
cd ~
git clone --depth 1 https://gitlab.com/VandalByte/dedsec-grub-theme.git
cd dedsec-grub-theme
sudo python3 dedsec-theme.py --install
```

Interactive — it asks for **style**, **icon** (color/white) and **resolution** (1080p/1440p/4k), then writes `GRUB_THEME=` and re-runs `grub-mkconfig` for you.

Styles: `brainwash` `compact` `comments` `firewall` `fuckery` `hackerden` `legion` `lovetrap` `mashup` `reaper` `redskull` `stalker` `spam` `spyware` `strike` `sitedown` `trolls` `tremor` `unite` `wannacry` `wrench`

`hackerden` is the closest match to the TechHeart palette. `sitedown` and `brainwash` also shoot well.

```bash
grep '^GRUB_THEME' /etc/default/grub
sudo grep -c menuentry /boot/grub/grub-btrfs.cfg    # confirm snapshots survived
```

Uninstall if you hate it: `sudo python3 dedsec-theme.py --uninstall`

---

# PART 19 — Two desktops, one install

### KDE Plasma 6 — Catppuccin Mocha

```bash
paru -S catppuccin-gtk-theme-mocha papirus-icon-theme \
        catppuccin-cursors-mocha ttf-jetbrains-mono-nerd
sudo pacman -S kvantum
paru -S kvantum-theme-catppuccin-git
```

**System Settings → Colors & Themes** → apply Catppuccin Mocha (global theme, icons, cursors), then set Kvantum as the application style.

### Hyprland — JaKooLit's rice

```bash
git clone --depth=1 https://github.com/JaKooLit/Arch-Hyprland.git ~/Arch-Hyprland
cd ~/Arch-Hyprland
chmod +x install.sh
./install.sh
```

**Prompts worth narrating:**
- **SDDM: NO.** We already have it. Say **YES** to the SDDM *theme* if you want JaKooLit's login screen over Breeze.
- **NVIDIA: YES** if applicable — it handles `nvidia_drm.modeset=1` and the DRM bits.
- Let it install its fonts, wallpapers, and `wallust` dynamic theming.

```bash
ls /usr/share/wayland-sessions/     # plasma + hyprland both registered
```

Log out, pick your session at SDDM. Two desktops, one install, zero conflicts.

---

# PART 20 — Hygiene

```bash
sudo systemctl enable --now reflector.timer      # mirror refresh
sudo systemctl enable --now paccache.timer       # cache trim (keeps 5, per Part 13)
sudo systemctl enable --now firewalld
sudo firewall-cmd --state
```

---

# PART 21 — Backup & recovery (⚠️ the most important part of this video)

The stick is now a single point of failure for *booting* and for *decrypting*. Lose it with no backup and the data is gone — mathematically, permanently. Do all three of these today.

### 1. Clone the vault partition — do this the same day

The vault is only 128 MiB, so this takes seconds. A byte-for-byte copy keeps the UUID identical, which is what `crypttab.initramfs` matches on — so a clone is a drop-in replacement with **no config changes at all**:

```bash
sudo dd if=<STICK>1 of=~/thvault-$(date +%F).img bs=4M status=progress conv=fsync
gpg --symmetric --cipher-algo AES256 ~/thvault-*.img
shred -u ~/thvault-*.img
```

Write it to a spare stick (partition it exactly as in Part 3c first):

```bash
sudo dd if=thvault-<DATE>.img of=<SPARE_STICK>1 bs=4M status=progress conv=fsync
sync
```

> ⚠️ **Clones share the vault's UUID, so never plug two in at once** — `/dev/disk/by-uuid/` becomes ambiguous and the boot can pick the wrong one. One on the keyring, one in a drawer, one off-site.

> The vault is still encrypted with your passphrase, so a stolen clone is not immediately game over — but treat the image as key material regardless.

### 2. Offline copy of the root key

```bash
sudo cryptsetup open <STICK>1 usbvault
sudo dd if=/dev/mapper/usbvault bs=4096 count=1 of=~/rootkey.bin
gpg --symmetric --cipher-algo AES256 ~/rootkey.bin
shred -u ~/rootkey.bin
sudo cryptsetup close usbvault
```

Different passphrase from the vault. Different location.

### 3. LUKS header backup

Protects against header corruption, which no key can survive:

```bash
sudo cryptsetup luksHeaderBackup <INTERNAL_DISK>2 \
  --header-backup-file ~/luks-header-$(date +%F).img
gpg --symmetric --cipher-algo AES256 ~/luks-header-*.img
shred -u ~/luks-header-*.img
```

> ⚠️ A header backup contains a live keyslot. If you ever rotate the key, an old header backup will still unlock the drive.

### Emergency access from a live ISO

```bash
cryptsetup open <STICK>1 usbvault                       # your vault passphrase
cryptsetup open --key-file /dev/mapper/usbvault --keyfile-size 4096 \
  <INTERNAL_DISK>2 cryptroot
mount -o subvol=@ /dev/mapper/cryptroot /mnt
mount <INTERNAL_DISK>1 /mnt/boot
arch-chroot /mnt
```

### Rotating the passphrase

Changes the vault's passphrase only. The root key is untouched, so nothing else needs regenerating:

```bash
sudo cryptsetup luksChangeKey <STICK>1
```

---

# TROUBLESHOOTING CORNER

| Symptom | Cause | Fix |
|---|---|---|
| **Install-time:** `Device /dev/XXX is not a valid LUKS device` | `luksFormat` never completed, so there's no header to read | Check `ls -l /dev/mapper/usbvault` (Part 5 needs it open), confirm you typed `YES` in capitals, then re-run Part 5's `luksFormat` |
| **Install-time:** device letters aren't what you expected | USB enumeration order isn't stable, and two sticks are plugged in | `lsblk -o NAME,SIZE,TYPE,FSTYPE,MODEL` — identify by MODEL and SIZE, never by letter. Re-set the Part 0 variables |
| **Install-time:** `Failed to open key file` during `luksFormat` | the vault isn't open | `cryptsetup open "$VAULT" usbvault`, then retry. Do **not** re-run the Part 4 `dd` |
| **Internal disk not listed in the BIOS boot menu at all** | partition 1 isn't typed **EFI System** | `sgdisk -p <INTERNAL_DISK>` — Code column must be `EF00`. Fix non-destructively: `sgdisk -t 1:ef00 <INTERNAL_DISK> && partprobe <INTERNAL_DISK>` |
| Stick not listed, and partition 1 *is* EF00 | ThinkPad firmware settings | F1 → Security → Secure Boot **Disabled**; Startup → UEFI/Legacy Boot → **UEFI Only**; Startup → USB UEFI BIOS Support → **Enabled**. Use a direct USB-A port, not a dock or hub |
| **Emergency shell: "Cannot open access to console, the root account is locked"** | You are still in the **initramfs** — `cryptroot` never opened, so the real root (with your password) was never reached | Almost always a vault UUID mismatch: the `VAULT_UUID` in `crypttab.initramfs` doesn't exist on the plugged-in stick. Boot the ISO, `blkid` the stick, compare. See "vault UUID mismatch" below |
| **Vault UUID mismatch** — config points at a stick you overwrote or rebuilt | `crypttab.initramfs` hardcodes the UUID captured in Part 10 | Boot the ISO, open the *correct* vault, chroot in, re-run Part 10 with the real UUID, `mkinitcpio -P`. If no surviving vault opens root, the key is gone — reinstall |
| "No bootable device" | firmware boot order, or Secure Boot on | Boot menu → pick the internal disk. Disable Secure Boot. Confirm `/boot/EFI/GRUB/grubx64.efi` exists and `efibootmgr -v` lists it |
| Passphrase prompt never appears; drops to emergency shell | `crypttab` didn't make it into the initramfs | `lsinitcpio -l /boot/initramfs-linux.img \| grep crypttab` — if absent, check `sd-encrypt` is in HOOKS, rerun `mkinitcpio -P` |
| Vault opens, root doesn't | ordering, or wrong keyfile size | Confirm the Part 10b drop-in is inside the initramfs; confirm `keyfile-size=4096` in `crypttab.initramfs` |
| `Not creating device 'X' because it was not specified on the kernel command line` | `rd.luks.*` params present alongside `crypttab.initramfs` | Empty `GRUB_CMDLINE_LINUX`, `grub-mkconfig -o /boot/grub/grub.cfg`. See the warning in Part 11 |
| Emergency shell; vault device never appears | slow USB enumeration — the stick wasn't ready when systemd looked | Add `rootdelay=5` to `GRUB_CMDLINE_LINUX_DEFAULT`. Try a USB 2 port; some xHCI controllers enumerate late |
| `Failed to open key file` | initramfs can't see the stick | Confirm `usb_storage uas xhci_pci` in `MODULES`, rerun `mkinitcpio -P` |
| Boot hangs right after GRUB | hand-added `root=`/`rootflags=` in `/etc/default/grub` | Remove them — `grub-mkconfig` generates both |
| `No snapshots found. Nothing to do. Abort.` | no snapshot exists yet, or `/.snapshots` unmounted | `findmnt /.snapshots`, then `snapper create`, then `grub-mkconfig` |
| Snapshot submenu missing entirely | boot-partition detection | `GRUB_BTRFS_OVERRIDE_BOOT_PARTITION_DETECTION="true"` |
| GRUB menu never updates on new snapshots | `grub-btrfsd` watching the Timeshift path | `systemctl edit --full grub-btrfsd` → `--syslog /.snapshots` |
| Snapshot boots read-only / broken | `grub-btrfs-overlayfs` missing, or `/var/log` not separate | Re-check `HOOKS` and `findmnt /var/log` |
| Rollback "succeeds" but nothing changed | `subvolid=` still in fstab | `vim /etc/fstab`, delete every `,subvolid=NNN`, then `grub-mkconfig -o /boot/grub/grub.cfg` |
| `grep PACCACHE_ARGS` shows only a comment line | the assignment line was never written | `vim /etc/conf.d/pacman-contrib`, add `PACCACHE_ARGS="-k5"`, verify with `grep '^PACCACHE_ARGS'` |
| `snapper rollback` → "Cannot detect ambit" | wrong tool for a `subvol=@` layout | Use `snapper-rollback <N>` |
| Black screen at SDDM | GPU userspace missing | `mesa vulkan-icd-loader xorg-xwayland` + your vendor's vulkan driver |
| No Wi-Fi after first boot | `iwd` didn't carry over from the ISO | `wpa_supplicant` + `NetworkManager` |
| `libalpm.so.XX` errors from paru | `paru-bin` | Rebuild `paru` from source |

---

# FINAL VERIFICATION CHECKLIST

```bash
# Exactly one keyslot on root  (substitute YOUR internal disk here)
cryptsetup luksDump <INTERNAL_DISK>2 | grep -A2 '^Keyslots:'

# The internal disk has no ESP — no vfat, no EFI partition, just crypto_LUKS
lsblk -o NAME,SIZE,FSTYPE,PARTTYPENAME /dev/nvme0n1

# The stick's partition 1 IS an ESP — firmware reads this and nothing else
lsblk -o NAME,SIZE,FSTYPE,PARTTYPENAME <INTERNAL_DISK>   # p1 must say "EFI System"

# No rd.luks parameters leaked into the boot config
grep -c 'rd.luks' /boot/grub/grub.cfg                   # 0

# No subvolid anywhere
grep subvolid /etc/fstab                                # no output

# Chain is inside the initramfs
lsinitcpio -l /boot/initramfs-linux.img | grep -E 'crypttab|cryptsetup@cryptroot'

# Everything mounted where it should be
findmnt /.snapshots /var/log /var/cache /boot

# Snapshots reach GRUB
snapper list
sudo grep -c menuentry /boot/grub/grub-btrfs.cfg        # > 0

# Services
systemctl is-enabled grub-btrfsd snapper-timeline.timer sddm NetworkManager

# Both desktops
ls /usr/share/wayland-sessions/

```

Then the real tests, in order:

1. Shut down, **pull the stick**, power on → GRUB loads, then boot dead-ends with no way in.
2. Stick in, wrong passphrase → no entry.
3. Stick in, right passphrase → desktop.
4. From a live ISO with the stick out, try that passphrase against the root partition directly → **fails**. That's the whole thesis, demonstrated.

---

# SUGGESTED CHAPTER MARKERS

| Time | Chapter |
|---|---|
| 0:00 | Howdy TechHearters — what we're building |
| 0:00 | The architecture: the stick IS the front door |
| 0:00 | Partitioning |
| 0:00 | Building the vault |
| 0:00 | LUKS2 with exactly one keyslot |
| 0:00 | Btrfs subvolumes |
| 0:00 | pacstrap |
| 0:00 | fstab and the `subvolid` trap |
| 0:00 | The two-line unlock chain |
| 0:00 | 🔥 First boot — pull the stick |
| 0:00 | Snapshots in the GRUB menu |
| 0:00 | Rollback demo |
| 0:00 | Optimus, DedSec, Catppuccin |
| 0:00 | Hyprland rice |
| 0:00 | Backups — do not skip this |
| 0:00 | TechHeart OUT! |

---

**20forbeers.com:1337** — the most active BBS in the world. Come say howdy.

**TechHeart OUT!**
