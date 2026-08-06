# Arch Linux — With extra sauce!!

**TechHeart build sheet**

The USB stick holds the **only** key that opens this disk. No stick, no key, no decryption — and there is no passphrase that unlocks the drive, because no such keyslot exists.

On top of that: Btrfs with bootable GRUB snapshots, Plymouth, DedSec GRUB, KDE Plasma 6 **and** Hyprland from one install.

> **This is the same system `techheart-arch-install.sh` builds, done by hand.**
> Every command here matches what the script runs. If the two ever disagree,
> the script is correct — it is the tested one.

---

## The architecture (the "why" segment)

```
INTERNAL DISK
 ├─ p1   1 GiB    EF00   FAT32    →  /boot     GRUB + kernels + initramfs
 └─ p2   100%     8309   LUKS2    →  cryptroot →  Btrfs @ @home @snapshots @log @cache

USB STICK  (any size — 1 GB is plenty)
 ├─ p1   128 MiB  8300   ext4     →  LABEL=THKEY   /crypto_keyfile.bin  (4096 bytes)
 └─ p2   rest     8300   ext4     →  LABEL=THDATA  logs + recovery card
```

**The chain:**

1. GRUB and the kernel load from the unencrypted `/boot` on the internal disk.
2. The initramfs mounts the filesystem labelled `THKEY`, reads `/crypto_keyfile.bin` off it, and uses those 4096 bytes to open `cryptroot`. No stick → no key → boot stops dead.
3. One line on the kernel command line does the whole job. There is no `/etc/crypttab.initramfs` — see Part 10.

**Why there is exactly one keyslot.** `luksFormat` is handed only the keyfile, so a passphrase keyslot is never created. Nothing you can type will open this volume. That is the design, not a limitation.

**Why a label rather than a UUID.** Any stick labelled `THKEY` carrying that file boots the machine, so a spare is a four-minute job instead of a single point of failure. Part 21 covers making one — do it the same day.

> ⚠️ **The keyfile is plaintext on the stick.** Anyone holding the stick holds the key. This protects against disk theft, resale, RMA and laptop-alone seizure — not against losing a bag with both in it. Keep them apart. If you want a genuine second factor, add a passphrase-protected LUKS container on the stick instead; that is a different build and not what the installer does.

**Why `/boot` stays on the internal disk.** Putting the ESP on the stick protects against exactly one thing: an attacker with unsupervised physical access tampering with your initramfs. Real threat for some people, not for most. What it costs is steep and constant — kernel updates that fail when the stick is out, USB enumeration races during early boot, firmware quirks with removable media, and every recovery path funnelled through one small object you can lose. It also adds **nothing** to the requirement that matters: the stick is mandatory because it holds the only key, and that is true regardless of where the bootloader lives. Kernels are not secrets. Your data is.

> ⚠️ **Snapshots do not contain kernels.** `/boot` is a separate FAT32 partition, outside the Btrfs volume, so a snapshot boots with your *current* kernel. That is why we install `linux-lts` as a second kernel, and why Part 15 documents the kernel-mismatch recovery. Be upfront about this on camera.

---

## Pre-flight

- A UEFI machine. Secure Boot **off**.
- The internal disk you're about to erase.
- A USB stick — **any size**, it only stores 128 MiB plus a log partition. Small and forgettable is fine; it is not boot hardware.
- A second stick with the Arch ISO.
- Passwords for root and your user. These are ordinary login passwords — they have nothing to do with the disk.

> 🚨 **Identify your sticks before you start.** Unplug every USB device you don't need — especially any Ventoy or multiboot stick. Run `lsblk -o NAME,SIZE,MODEL,LABEL` with only the ISO stick in, then plug in the key stick and run it again. The device that *appeared* is your key stick. Writing to the wrong one destroys whatever was on it.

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
KEYPART="${USB}${UP}1"     # ext4, LABEL=THKEY, holds the keyfile
DATAPART="${USB}${UP}2"    # ext4, LABEL=THDATA, logs + recovery card

echo "ESP=$ESP   ROOT=$LUKSPART   KEY=$KEYPART   DATA=$DATAPART"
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

Re-run the `DP`/`UP` block above after this so `ESP`, `LUKSPART`, `KEYPART` and `DATAPART` pick up the resolved paths.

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

### 3c — The stick: key partition + log partition

```bash
cfdisk "$USB"
```

1. Choose **gpt**.
2. **[ New ]** → size `128M` → Enter. Leave the default **Linux filesystem** type.
3. **[ New ]** again on the free space → accept the rest of the stick → Enter.
4. **[ Write ]** → `yes` → **[ Quit ]**.

Partition 1 holds the keyfile. Partition 2 is plain ext4 for the install log and
the recovery card — readable from any machine without decrypting anything, which
is the copy you will actually be able to reach when the laptop will not boot.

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
├─sdb1   128M part Linux filesystem
└─sdb2  28.8G part Linux filesystem
```

Only the **EFI System** line is a hard requirement. If you would like the internal
LUKS partition typed accurately anyway — nice on camera, no effect on anything:

```bash
sgdisk -t 2:8309 "$DISK"    # internal partition 2 -> Linux LUKS
partprobe "$DISK"
```

> 🚨 **Look at the device names in that output, not just the types.** `sdb` must be the key stick. If the sizes don't match what you expect, stop and re-run Part 0.

Now make the filesystems. The **labels are load-bearing** — the initramfs finds the
key by label, so a typo here is a machine that will not boot:

```bash
mkfs.fat -F32 -n EFI   "$ESP"
mkfs.ext4 -L THKEY     "$KEYPART"
mkfs.ext4 -L THDATA    "$DATAPART"

blkid "$ESP" "$KEYPART" "$DATAPART"
# ESP must be TYPE="vfat"; the stick partitions TYPE="ext4"
# with LABEL="THKEY" and LABEL="THDATA" exactly.
```

> 🎥 **Camera note:** the key itself is 4 KiB. Any spare stick works, and making three identical backups costs nothing.

---

# PART 4 — The keyfile

4096 bytes of pure entropy on the stick. This is the only thing that will ever
open the disk:

```bash
mkdir -p /run/keymnt
mount "$KEYPART" /run/keymnt

dd if=/dev/urandom of=/run/keymnt/crypto_keyfile.bin \
   bs=4096 count=1 conv=fsync status=progress
chmod 600 /run/keymnt/crypto_keyfile.bin
sync
```

### ✅ Gate — do not proceed until both pass

```bash
stat -c%s /run/keymnt/crypto_keyfile.bin     # must print exactly 4096
blkid -s LABEL -o value "$KEYPART"           # must print exactly THKEY
```

If the size is anything other than 4096, delete it and run the `dd` again. If the
label is wrong, `e2label "$KEYPART" THKEY` fixes it without touching the file.

> ⚠️ **Never re-run the `dd` above once you have reached Part 5.** It generates a fresh key and orphans the volume already keyed to the old one.

---

# PART 5 — LUKS2 on the internal disk, keyed only by that file

`luksFormat` is handed **only** the keyfile, so no passphrase keyslot is ever
created:

```bash
cryptsetup luksFormat --type luks2 \
  --cipher aes-xts-plain64 --key-size 512 --hash sha512 --pbkdf argon2id \
  --key-file /run/keymnt/crypto_keyfile.bin \
  "$LUKSPART"
# Type YES in capitals. Note there is NO passphrase prompt — the file is the key.
```

> ⚠️ **`YES` must be capitals.** Lowercase `yes` aborts the command and writes nothing —
> and the verification below will then report "not a valid LUKS device." Watch this
> command's output before running the next one.

**Prove the keyfile opens it, and that there is exactly one keyslot, before
building anything on top:**

```bash
cryptsetup open --test-passphrase --key-file /run/keymnt/crypto_keyfile.bin "$LUKSPART" \
  && echo "keyfile verified"

cryptsetup luksDump "$LUKSPART" | grep -A2 '^Keyslots:'
# Slot 0 and nothing else. A second slot here means something added
# an independent way in — start Part 5 over.
```

```bash
cryptsetup open --key-file /run/keymnt/crypto_keyfile.bin "$LUKSPART" cryptroot

ls -l /dev/mapper/            # cryptroot
```

> 🎥 **The proof shot.** Try to open the root volume with a passphrase. There is no
> keyslot it can match, so it fails no matter what you type:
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
ESP="${DISK}${DP}1"; LUKSPART="${DISK}${DP}2"
KEYPART="${USB}${UP}1"; DATAPART="${USB}${UP}2"
ROOT_UUID=$(blkid -s UUID -o value "$LUKSPART")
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

Grab the root UUID. **Never** append raw `blkid` output into a config file.

```bash
ROOT_UUID=$(blkid -s UUID -o value "$LUKSPART")
echo "ROOT_UUID=$ROOT_UUID"
# Must be non-empty. If it is blank, STOP.
```

### 10a — There is no `/etc/crypttab.initramfs`

This build puts the whole chain on the **kernel command line** instead, which is
the configuration documented in `systemd-cryptsetup-generator(8)`.

> ⚠️ **Do not create `/etc/crypttab.initramfs`.** The ArchWiki is explicit that
> `rd.luks.*` and `crypttab.initramfs` conflict: when any `rd.luks.*` parameter is
> present, systemd activates **only** the devices named on the kernel command line
> and logs *"Not creating device 'X' because it was not specified on the kernel
> command line."* Pick one mechanism. This build picks `rd.luks.*`.

Three parameters do the whole job (they go into GRUB in Part 11):

```
rd.luks.name=<ROOT_UUID>=cryptroot
rd.luks.key=<ROOT_UUID>=/crypto_keyfile.bin:LABEL=THKEY
rd.luks.options=<ROOT_UUID>=keyfile-timeout=15s
```

- **`rd.luks.name`** names the opened volume `cryptroot`.
- **`rd.luks.key`** is the interesting one: the `:LABEL=THKEY` suffix tells the
  generator to mount the filesystem labelled `THKEY` *first*, then read
  `/crypto_keyfile.bin` off it, then unlock. Because it matches on **label**, any
  spare stick you make later works with no reconfiguration.
- **`rd.luks.options=…keyfile-timeout=15s`** means a missing stick gives up after
  15 seconds instead of hanging forever. It then offers a passphrase prompt that
  **cannot** succeed, because no passphrase keyslot exists. That is the demo.

### 10b — mkinitcpio

```bash
vim /etc/mkinitcpio.conf
```

```bash
MODULES=(ext4 btrfs usb_storage uas xhci_pci)
BINARIES=()
FILES=()
HOOKS=(base systemd plymouth autodetect microcode modconf kms keyboard sd-vconsole block sd-encrypt filesystems fsck grub-btrfs-overlayfs)
```

- **`ext4` is the module people forget**, and its absence looks exactly like a
  wrong key. The initramfs has to *mount* the key stick to read a file off it —
  unlike a raw-bytes design, a filesystem driver is mandatory here.
- `usb_storage uas xhci_pci` — the USB stack. `autodetect` trims aggressively and
  will happily leave these out; `MODULES` forces them in.
- `systemd` (not `udev`) gives us `sd-encrypt`, the only hook that understands
  `rd.luks.key=UUID=/path:LABEL=…`.
- `plymouth` right after `systemd`; `sd-encrypt` **after** `block`;
  `grub-btrfs-overlayfs` **last**, so read-only snapshots can boot.

> NVIDIA: also add `nvidia nvidia_modeset nvidia_uvm nvidia_drm` to `MODULES`.

```bash
mkinitcpio -P
```

**Verify the modules actually landed inside the image before you ever reboot:**

```bash
lsinitcpio -l /boot/initramfs-linux.img | grep -E 'ext4|usb_storage'
```

> 💡 A blank result is not automatically a failure: if your kernel has these
> built in rather than as modules, they will not appear as files. Check with
> `grep -E 'CONFIG_EXT4_FS=|CONFIG_USB_STORAGE=' /proc/config.gz` (via `zgrep`)
> — `=y` means built in and you are fine. `=m` with nothing in the initramfs
> means fix it now, not at 2am.

---

# PART 11 — GRUB on the internal disk

GRUB installs to the **internal** ESP, not the stick. The stick holds the key and
nothing else — see the architecture note at the top for why.

```bash
vim /etc/default/grub
```

Find each of these lines and set them as shown. They are scattered through the
file and most are commented out — uncomment as needed. Substitute your real
`ROOT_UUID` in the first one:

```bash
GRUB_CMDLINE_LINUX="rd.luks.name=<ROOT_UUID>=cryptroot rd.luks.key=<ROOT_UUID>=/crypto_keyfile.bin:LABEL=THKEY rd.luks.options=<ROOT_UUID>=keyfile-timeout=15s"
GRUB_CMDLINE_LINUX_DEFAULT="loglevel=3 quiet splash rd.udev.log_level=3 vt.global_cursor_default=0"
GRUB_PRELOAD_MODULES="part_gpt part_msdos"
GRUB_TIMEOUT=5
GRUB_GFXMODE=1920x1080,auto
```

> 💡 **That is the one place in the whole install where a UUID is typed by hand,
> three times.** Rather than retyping it, build the line in the shell and let it
> substitute for you:
> ```bash
> printf 'GRUB_CMDLINE_LINUX="rd.luks.name=%s=cryptroot rd.luks.key=%s=/crypto_keyfile.bin:LABEL=THKEY rd.luks.options=%s=keyfile-timeout=15s"\n' \
>   "$ROOT_UUID" "$ROOT_UUID" "$ROOT_UUID"
> ```
> Then paste that single line in, replacing the existing `GRUB_CMDLINE_LINUX=`.

If you enabled hibernation, `GRUB_CMDLINE_LINUX_DEFAULT` also needs
`resume=UUID=<ROOT_UUID> resume_offset=<OFFSET>` appended — see Part 13.

Also confirm `GRUB_DISABLE_SUBMENU` is left commented out — the snapshot list *is* a submenu, so disabling submenus hides it.

Save with `:wq`, then read it back on camera:

```bash
grep -E '^GRUB_(CMDLINE|PRELOAD|TIMEOUT|GFXMODE|DISABLE_SUBMENU)' /etc/default/grub
```

`GRUB_CMDLINE_LINUX` carries the entire unlock chain — the volume name, the keyfile path with its `LABEL=` lookup, and the timeout. That is the configuration documented in `systemd-cryptsetup-generator(8)`, and it is why the verification below matters so much: those parameters are the only thing standing between you and a boot that cannot unlock.

> 🚫 **Do NOT add `root=` or `rootflags=` by hand.** `grub-mkconfig` generates both from `/etc/fstab`. Adding them manually duplicates the parameters and hangs the boot.

Install in **removable mode**, because NVRAM boot entries pointing at removable media are unreliable:

```bash
grub-install --target=x86_64-efi --efi-directory=/boot --bootloader-id=GRUB --recheck
# Belt and braces: also install to the removable-media fallback path. Some
# firmware forgets or mangles NVRAM entries; every firmware boots this path.
grub-install --target=x86_64-efi --efi-directory=/boot --removable
grub-mkconfig -o /boot/grub/grub.cfg
```

That writes `/boot/EFI/GRUB/grubx64.efi`, the fallback `/boot/EFI/BOOT/BOOTX64.EFI`, and registers an NVRAM boot entry.

**Verify:**

```bash
ls /boot/EFI/GRUB/grubx64.efi                               # must exist
ls /boot/EFI/BOOT/BOOTX64.EFI                               # removable fallback
efibootmgr -v | grep -i grub                                # NVRAM entry registered
grep -o 'rootflags=[^ ]*' /boot/grub/grub.cfg | sort -u     # subvol=@ and NO subvolid
grep -c 'root=UUID' /boot/grub/grub.cfg                     # non-zero
grep -c "rd.luks.key=$ROOT_UUID" /boot/grub/grub.cfg        # must be non-zero
grep -c 'LABEL=THKEY' /boot/grub/grub.cfg                   # must be non-zero
```

> ⚠️ The last two are the ones that matter. If `rd.luks.key` or `LABEL=THKEY` is
> missing from `grub.cfg`, the machine will boot to an initramfs emergency shell
> no matter how correct everything else is.

---

# PART 12 — Sanity check before first boot

`/boot` is an ordinary internal partition, so there's no removable-media guard to install. Instead, verify the three things that must be true before you reboot:

```bash
# 1. The unlock chain is on the kernel command line
grep -o 'rd.luks[^ ]*' /boot/grub/grub.cfg | sort -u
#    Expect all three: rd.luks.name, rd.luks.key (with :LABEL=THKEY), rd.luks.options

# 2. The key stick is still labelled correctly
blkid -s LABEL -o value "$KEYPART"          # must print THKEY

# 3. Both kernels and their initramfs images exist
ls -l /boot/vmlinuz-linux /boot/vmlinuz-linux-lts \
      /boot/initramfs-linux.img /boot/initramfs-linux-lts.img

# 4. GRUB is installed and knows where root is
ls /boot/EFI/GRUB/grubx64.efi
grep -o 'rootflags=[^ ]*' /boot/grub/grub.cfg | sort -u
```

If check 1 comes back empty, **stop.** Go back to Part 11 — those parameters are the entire unlock chain, and without them you will land in an initramfs emergency shell that you cannot log into (the initramfs has no root password, so you will see *"Cannot open access to console, the root account is locked"*).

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
umount /run/keymnt
reboot
```

**Leave the stick in.** You should get: GRUB → Plymouth splash → SDDM. **Nothing to type at all** — that is the point.

### The demo everyone came for

1. Shut down. **Pull the stick.** Power on. GRUB loads normally, Plymouth starts — then it waits 15 seconds and offers a passphrase prompt. Type anything you like, for as long as you like. There is nothing behind it.
2. Insert the stick, power on. Straight through to the login screen with no typing.
3. The flex — from a live ISO **with the stick out**, prove there is no door:
   ```bash
   cryptsetup luksDump <INTERNAL_DISK>2 | grep -A2 '^Keyslots:'   # exactly one slot
   cryptsetup open <INTERNAL_DISK>2 test                          # every passphrase FAILS
   ```
   That is the receipt, and it is the whole thesis on screen. There is no passphrase that opens this disk — not a forgotten one, not a weak one. The keyslot simply does not exist.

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

> 🎥 Nice beat: with the stick in there is no prompt at all — the splash runs straight through to the login screen. Pull the stick and the same splash is what the (futile) passphrase prompt renders on top of, because systemd's password agent routes through Plymouth automatically. No `plymouth-encrypt` hook, no extra config.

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

### Hyprland — ML4W

This is what the post-install script uses, and the only rice that installed
cleanly end to end on real hardware. HyDE and end-4 were both tried and both
broke somewhere; they are a `git clone` away if you want to experiment, but
they are not the documented path.

```bash
curl -fsSL https://ml4w.com/os/stable -o /tmp/ml4w-install.sh
head -1 /tmp/ml4w-install.sh          # sanity-check it is a script, not a 403 page
bash /tmp/ml4w-install.sh
```

**Prompts worth narrating:**
- **SDDM: NO.** We already have it, themed in Part 18/19.
- **NVIDIA: YES** if applicable — it handles `nvidia_drm.modeset=1` and the DRM bits.
- Let it install its fonts, wallpapers and settings apps.

ML4W leaves the GRUB, Plymouth and SDDM themes alone — it only adds the
Hyprland session, so the KDE desktop you just themed is untouched.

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

### 1. Make a spare key stick — do this the same day

The initramfs finds the key by **filesystem label**, not by device or UUID. That is
what makes spares trivial: any stick labelled `THKEY` carrying `/crypto_keyfile.bin`
boots your machine, with no reconfiguration anywhere.

Partition a blank stick exactly as in Part 3c, then:

```bash
sudo mkdir -p /mnt/new /mnt/old
sudo mount <SPARE_STICK>1 /mnt/new
sudo mount /dev/disk/by-label/THKEY /mnt/old       # your current key

sudo cp /mnt/old/crypto_keyfile.bin /mnt/new/
sudo chmod 600 /mnt/new/crypto_keyfile.bin
sudo umount /mnt/new /mnt/old
```

> ⚠️ **Never plug two `THKEY` sticks in at once.** Two filesystems with the same
> label is an ambiguous match and which one wins is a coin flip. One on the
> keyring, one in a drawer, one off-site — which is the point of a spare anyway.

### 2. Encrypted offsite copy of the key

A stick in a drawer is a stick in a burgled house.

```bash
sudo mount /dev/disk/by-label/THKEY /mnt/old
gpg --symmetric --cipher-algo AES256 -o ~/crypto_keyfile.bin.gpg \
    /mnt/old/crypto_keyfile.bin
sudo umount /mnt/old
```

Put `crypto_keyfile.bin.gpg` in cloud storage, in email to yourself, wherever. It
is useless without the passphrase you just typed — so use a real one, and make
sure you can still remember it in two years.

> ⚠️ **The keyfile on the stick is plaintext.** Anyone who takes the stick has
> the key. The GPG passphrase protects the *offsite copy*, not the stick.

### 3. LUKS header backup

Protects against header corruption, which no key can survive:

```bash
sudo cryptsetup luksHeaderBackup <INTERNAL_DISK>2 \
  --header-backup-file ~/luks-header-$(date +%F).img
gpg --symmetric --cipher-algo AES256 ~/luks-header-*.img
shred -u ~/luks-header-*.img
```

> ⚠️ A header backup contains a live keyslot. Anyone holding the header backup
> *and* your keyfile can open the disk, even if you later rotate the key. Treat
> the encrypted image as key material.

### Emergency access from a live ISO

```bash
mkdir -p /run/keymnt
mount /dev/disk/by-label/THKEY /run/keymnt
cryptsetup open --key-file /run/keymnt/crypto_keyfile.bin \
  <INTERNAL_DISK>2 cryptroot
mount -o subvol=@ /dev/mapper/cryptroot /mnt
mount <INTERNAL_DISK>1 /mnt/boot
arch-chroot /mnt
```

### Rotating the key

There is no passphrase to change. Rotating means generating a new keyfile, adding
it to the header, and removing the old one — and every spare stick must be
updated, or it stops working:

```bash
# new key material on the mounted stick
sudo dd if=/dev/urandom of=/run/keymnt/crypto_keyfile.new bs=4096 count=1 conv=fsync
sudo cryptsetup luksAddKey <INTERNAL_DISK>2 /run/keymnt/crypto_keyfile.new \
  --key-file /run/keymnt/crypto_keyfile.bin
sudo cryptsetup luksRemoveKey <INTERNAL_DISK>2 \
  --key-file /run/keymnt/crypto_keyfile.bin
sudo mv /run/keymnt/crypto_keyfile.new /run/keymnt/crypto_keyfile.bin
```

> ⚠️ Between `luksAddKey` and `luksRemoveKey` there are briefly **two** keyslots.
> Confirm the new key opens the volume before removing the old one, and copy the
> new keyfile to every spare stick the same day.

---

# TROUBLESHOOTING CORNER

| Symptom | Cause | Fix |
|---|---|---|
| **Install-time:** `Device /dev/XXX is not a valid LUKS device` | `luksFormat` never completed, so there's no header to read | Confirm you typed `YES` in capitals and that the keyfile exists (`stat -c%s /run/keymnt/crypto_keyfile.bin` = 4096), then re-run Part 5's `luksFormat` |
| **Install-time:** device letters aren't what you expected | USB enumeration order isn't stable, and two sticks are plugged in | `lsblk -o NAME,SIZE,TYPE,FSTYPE,MODEL` — identify by MODEL and SIZE, never by letter. Re-set the Part 0 variables |
| **Install-time:** `Failed to open key file` during `luksFormat` | the key stick isn't mounted | `mount "$KEYPART" /run/keymnt`, then retry. Do **not** re-run the Part 4 `dd` |
| **Internal disk not listed in the BIOS boot menu at all** | partition 1 isn't typed **EFI System** | `sgdisk -p <INTERNAL_DISK>` — Code column must be `EF00`. Fix non-destructively: `sgdisk -t 1:ef00 <INTERNAL_DISK> && partprobe <INTERNAL_DISK>` |
| Stick not listed, and partition 1 *is* EF00 | ThinkPad firmware settings | F1 → Security → Secure Boot **Disabled**; Startup → UEFI/Legacy Boot → **UEFI Only**; Startup → USB UEFI BIOS Support → **Enabled**. Use a direct USB-A port, not a dock or hub |
| **Emergency shell: "Cannot open access to console, the root account is locked"** | You are still in the **initramfs** — `cryptroot` never opened, so the real root (with your password) was never reached | Almost always the stick: wrong label, missing keyfile, or `ext4` absent from the initramfs. Boot the ISO and check `blkid -s LABEL -o value <STICK>1` prints `THKEY` |
| **Label mismatch** — stick rebuilt or relabelled | the cmdline matches `LABEL=THKEY` exactly | `e2label <STICK>1 THKEY`. No reinstall and no config change — the label is the whole lookup. If no surviving copy of the keyfile exists, the data is gone |
| "No bootable device" | firmware boot order, or Secure Boot on | Boot menu → pick the internal disk. Disable Secure Boot. Confirm `/boot/EFI/GRUB/grubx64.efi` exists and `efibootmgr -v` lists it |
| Drops straight to emergency shell, stick present | `ext4` missing from the initramfs, so the stick cannot be mounted | `lsinitcpio -l /boot/initramfs-linux.img \| grep ext4` — if absent and your kernel does not build it in, add it to `MODULES` and rerun `mkinitcpio -P` |
| Stick mounts, root doesn't open | wrong keyfile, or it was regenerated after `luksFormat` | `cryptsetup open --test-passphrase --key-file /run/keymnt/crypto_keyfile.bin <INTERNAL_DISK>2` from a live ISO. If that fails, this keyfile is not the one the header was built with |
| `Not creating device 'X' because it was not specified on the kernel command line` | `/etc/crypttab.initramfs` exists alongside the `rd.luks.*` params | Delete `/etc/crypttab.initramfs`, `mkinitcpio -P`, `grub-mkconfig -o /boot/grub/grub.cfg`. See the warning in Part 10a |
| Emergency shell; the stick never appears at all | slow USB enumeration — the stick wasn't ready when systemd looked | Raise the timeout in `rd.luks.options=…keyfile-timeout=15s`, or add `rootdelay=5` to `GRUB_CMDLINE_LINUX_DEFAULT`. Try a USB 2 port; some xHCI controllers enumerate late |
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
grep -o 'rd.luks[^ ]*' /boot/grub/grub.cfg | sort -u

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

1. Shut down, **pull the stick**, power on → GRUB loads, waits 15 seconds, then offers a passphrase prompt nothing can satisfy.
2. Stick in, power on → straight to the login screen, nothing typed at all.
3. From a live ISO with the stick out, `luksDump` shows exactly one keyslot, and `cryptsetup open` fails for every passphrase you try → **there is no door**. That's the whole thesis, demonstrated.

---

# SUGGESTED CHAPTER MARKERS

| Time | Chapter |
|---|---|
| 0:00 | Howdy TechHearters — what we're building |
| 0:00 | The architecture: the stick IS the front door |
| 0:00 | Partitioning |
| 0:00 | Building the key stick |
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

**[techheart.life](https://techheart.life)** — write-ups, projects and the rest of the channel. Come say howdy.

**TechHeart OUT!**
