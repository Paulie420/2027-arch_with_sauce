<div align="center">

```
 ████████╗███████╗ ██████╗██╗  ██╗██╗  ██╗███████╗ █████╗ ██████╗ ████████╗
 ╚══██╔══╝██╔════╝██╔════╝██║  ██║██║  ██║██╔════╝██╔══██╗██╔══██╗╚══██╔══╝
    ██║   █████╗  ██║     ███████║███████║█████╗  ███████║██████╔╝   ██║
    ██║   ██╔══╝  ██║     ██╔══██║██╔══██║██╔══╝  ██╔══██║██╔══██╗   ██║
    ██║   ███████╗╚██████╗██║  ██║██║  ██║███████╗██║  ██║██║  ██║   ██║
    ╚═╝   ╚══════╝ ╚═════╝╚═╝  ╚═╝╚═╝  ╚═╝╚══════╝╚═╝  ╚═╝╚═╝  ╚═╝   ╚═╝
```

# Arch Linux — with extra sauce

**An Arch installer where a USB stick is the only key that exists.**

[techheart.life](https://techheart.life) · v3.0

</div>

---

A laptop whose encrypted disk cannot be opened by any password — because no password exists. The LUKS2 root volume has exactly **one keyslot**, and the key that fits it is 4096 random bytes on a USB stick on your keyring.

Stick in → silent boot, nothing to type. Stick out → no key → no boot.

On top of that: Btrfs with bootable snapshots in the GRUB menu, one-command rollback, an LTS fallback kernel, hibernation into encrypted swap, KDE Plasma, your pick of Hyprland rice, and a boot-to-login-screen theme.

---

## Quick start

**1. Install** — from the official Arch ISO, booted UEFI, as root:

```bash
curl -fsSL techheart.life/arch | bash
```

**2. Post-install** — after first boot, log in as your user and run:

```bash
techheart-postinstall
```

Both steps are required. The installer builds the system; the post-install adds snapshots, rollback, themes and Hyprland. It is already in your `PATH`, and your new machine will remind you until you run it.

### In a hurry

```bash
# take the default answer to every question
curl -fsSL techheart.life/arch | bash -s -- -y
```

> Flags go **after `bash -s --`**, not after the URL. Piping means bash reads the
> script from stdin, and `-s --` is what tells it the rest of the words are
> arguments for the script rather than for bash.
>
> `… | bash -y` does **not** work — bash consumes its own arguments before the
> script starts and rejects `-y` as an invalid bash option. If that is easy to
> forget, download first and flags behave exactly as you would expect:
>
> ```bash
> curl -fsSL techheart.life/arch -o th.sh
> bash th.sh -y
> ```

`-y` still asks for the two disks, your username, your passwords, and the typed `ERASE` — there is no safe default for "which device do I wipe". Supply those on the command line too and it runs unattended:

```bash
curl -fsSL techheart.life/arch | bash -s -- -y \
  --disk=/dev/nvme0n1 --key=/dev/sda \
  --hostname=techheart --username=paul --password='...' --force
```

Full flag list: `--help`.

> `techheart.life/arch` is a redirect to the raw file in this repo — GitHub
> stays the single source of truth, and `-L` (the `L` in `-fsSL`) follows it.
> If the site is ever down, the long form works directly:
> `curl -fsSL https://raw.githubusercontent.com/Paulie420/2027-arch_with_sauce/main/techheart-arch-install.sh | bash`

### Prefer to read before you run

Sensible. It wipes two devices.

```bash
curl -fsSL techheart.life/arch -o th.sh
less th.sh
bash th.sh
```

> **Is `curl … | bash` safe here?** The usual objection is that a piped script
> cannot ask you anything — its own source code is sitting on stdin, so the
> first `read` swallows the rest of the file. Both scripts open `/dev/tty` on
> file descriptor 3 and take every prompt from there, so stdin is never read
> and the pipe is genuinely safe. If there is no terminal at all, they say so
> and stop rather than misbehaving.
>
> That handles the mechanics. It does not change the fact that you are running
> code you have not read, from a URL, as root, on a machine that is about to
> have two disks erased. Reading it first is the better habit.

---

## 📖 Documentation

**[The owner's manual (PDF)](docs/TechHeart-Arch-Guide.pdf)** — the one to read. The installer also drops a copy on your desktop.

| | |
|---|---|
| [docs/USER-GUIDE.md](docs/USER-GUIDE.md) | The same manual, in Markdown |
| [reference/BUILD-REFERENCE.md](reference/BUILD-REFERENCE.md) | Why each decision was made — the technical companion |
| [reference/MANUAL-WALKTHROUGH.md](reference/MANUAL-WALKTHROUGH.md) | Every step by hand, no scripts |
| [article/](article/) | The write-up |

---

## What you get

**Encryption**
- LUKS2, `aes-xts-plain64`, 512-bit key, argon2id
- Exactly one keyslot, and it is the keyfile — verified by the installer before anything is built on top
- The key is found by filesystem **label**, so spare sticks are a four-minute job
- Fails closed: no stick, 15-second timeout, then a passphrase prompt nothing can satisfy

**Filesystem**
- Btrfs: `@` `@home` `@snapshots` `@log` `@cache` (+ `@swap` for hibernation)
- zstd:3 compression, `discard=async` on SSDs
- `@log` and `@cache` deliberately outside snapshots — read-only snapshots need a writable `/var/log`, and an untouched package cache is the escape hatch when a rollback crosses a kernel update

**Snapshots** — reachable three ways, all the same data
- **GRUB menu** — a "TechHeart Snapshots" submenu; booting one is a read-only test drive
- **CLI** — `snapper list` → `sudo snapper-rollback <N>` → reboot
- **GUI** — Btrfs Assistant
- Automatic before/after every pacman transaction, plus hourly

**Boot**
- Both `linux` and `linux-lts`, so there is always a second entry that boots
- Plymouth splash covering the whole silent boot — Optimus, Hexagon, Cuts, Deus Ex, Sphere
- DedSec GRUB theme, ~20 styles
- SDDM login theme — Catppuccin, Sugar Candy, Astronaut, Corners

**Desktop**
- KDE Plasma, optionally alongside Hyprland (HyDE / ML4W / end-4 / plain)
- Catppuccin, Nordic, Dracula, Tokyo Night or Gruvbox
- Generated wallpapers, packaged so they actually appear in KDE's picker

**Details that save you an evening**
- Wi-Fi joined with `iwctl` in the ISO is carried over to NetworkManager, so the new install is online at first boot
- Browsers picked during install are queued and built by the post-install — you are not asked twice
- The post-install asks for your password **once**
- `subvolid=` is stripped from `fstab` and asserted gone, because leaving it makes every rollback silently do nothing
- Recovery card with your real paths and UUIDs, written to `/root` and to a plain-ext4 partition on the key stick, readable from any machine

---

## Requirements

- UEFI (64-bit), x86_64 — aarch64 is refused unless you pass `--allow-unsupported-arch`, and is untested
- Official Arch Linux ISO
- **Two** USB sticks: one for the ISO, one to become the key
- An internet connection

**Both the internal disk and the key stick are completely erased.**

---

## ⚠️ Before you use this

**There is no passphrase.** Lose every copy of the keyfile and the data is gone — permanently, mathematically, no recovery. That is the design, not a limitation.

**Make a spare key stick the day you install.** `/root/RECOVERY.txt` has the four commands, pre-filled with your device paths. Section 3 of the guide covers spares, encrypted offsite copies and LUKS header backups.

**Removing the stick from a running machine does nothing.** Once booted, the disk key lives in kernel memory; the system stays decrypted through screen locks, user switching and suspend-to-RAM. The stick starts the system, it does not guard it while it runs. Power off — or hibernate, which is the safer sleep mode here because the hibernation image lands in encrypted swap and resuming needs the stick again.

---

## Repository layout

```
techheart-arch-install.sh        the installer (run from the Arch ISO)
techheart-arch-postinstall.sh    the post-install (run after first boot)
docs/
  TechHeart-Arch-Guide.pdf       the owner's manual
  USER-GUIDE.md                  its Markdown source
  build-pdf.py                   Markdown -> styled HTML -> PDF
reference/
  BUILD-REFERENCE.md             design decisions and rationale
  MANUAL-WALKTHROUGH.md          the same install, done by hand
article/
  arch-usb-key.md                the write-up
```

---

## License

MIT — see [LICENSE](LICENSE). Fork it, break it, make it yours.

The themes and dotfile projects it offers to install are separately licensed by their own authors.

---

<div align="center">

**[techheart.life](https://techheart.life)** — TechHeart OUT!

</div>
