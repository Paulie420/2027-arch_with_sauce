#!/usr/bin/env bash
#
#  ████████╗███████╗ ██████╗██╗  ██╗██╗  ██╗███████╗ █████╗ ██████╗ ████████╗
#     ██║   █████╗  ██║     ███████║███████║█████╗  ███████║██████╔╝   ██║
#     ██║   ██╔══╝  ██║     ██╔══██║██╔══██║██╔══╝  ██╔══██║██╔══██╗   ██║
#     ██║   ███████╗╚██████╗██║  ██║██║  ██║███████╗██║  ██║██║  ██║   ██║
#
#  Arch Linux — with extra sauce
#
#  LUKS2 root with exactly ONE keyslot, and that keyslot is a 4 KiB keyfile
#  living on a USB stick. No stick -> no key -> no boot. There is no passphrase
#  that opens the disk, because no passphrase keyslot is ever created.
#
#  Unlock uses the configuration documented in systemd-cryptsetup-generator(8):
#      rd.luks.name=<uuid>=cryptroot
#      rd.luks.key=<uuid>=/crypto_keyfile.bin:LABEL=THKEY
#  The ":LABEL=" suffix tells the initramfs to mount that filesystem first and
#  read the key off it. This is the most widely deployed USB-key LUKS setup on
#  Linux and appears verbatim as the example in systemd's own manual.
#
#  Run from the official Arch ISO, as root, in UEFI mode:
#
#      curl -fsSL techheart.life/arch | bash
#
#  techheart.life/arch is a redirect to the raw file on GitHub, which is the
#  single source of truth; -L is what follows it. Prompts are read from
#  /dev/tty on FD 3, never from stdin, which is what makes the pipe safe:
#  stdin is this script's own source. To pass flags through the pipe, bash
#  needs -s -- first:
#
#      curl -fsSL techheart.life/arch | bash -s -- -y
#
#  NOT "| bash -y": bash consumes its own arguments before this script runs,
#  so -y would be read as a bash option and rejected. Downloading first
#  (curl -o th.sh && bash th.sh -y) avoids the whole question.
#
#  Flags:
#      -y, --defaults       take the default answer to every question that has
#                           one. You still choose the two disks, the username
#                           and the passwords, and you still type ERASE.
#      --disk=/dev/X        preselect the internal disk
#      --key=/dev/Y         preselect the key stick
#      --hostname=NAME      preselect the hostname
#      --username=NAME      preselect the username
#      --password=PASS      set BOTH passwords (root and user)
#      --root-password=PASS set the root password separately
#      --force              skip the typed ERASE confirmation
#      --no-pdf             do not fetch the PDF guide onto the desktop
#
#      -y with all of the above is a fully unattended install.
#
#  techheart.life   |   TechHeart OUT!
#
set -Eeuo pipefail

VERSION="3.0"
REPO_RAW="https://raw.githubusercontent.com/Paulie420/2027-arch_with_sauce/main"
REPO_URL="https://github.com/Paulie420/2027-arch_with_sauce"
EXTRA_PKGS=()
BROWSER_REPO=()
BROWSER_AUR=()
BUNDLE_PKGS=()
HAVE_DATA=0
HIBERNATE=0
SWAP_GB=0
PI_NOTE=""
GRUB_TARGET=""; EFI_STUB=""; EFI_FALLBACK=""; UCODE_PKGS=()
KEYLABEL="THKEY"
DATALABEL="THDATA"
KEYFILE_NAME="crypto_keyfile.bin"
LOG="/tmp/techheart-install.log"

# ── command line ────────────────────────────────────────────────────────────
# Parsed before anything prints, so --defaults can change what the first
# screen says. Unknown flags are fatal rather than ignored: a typo in an
# unattended run must not silently turn into an interactive prompt at 3am.
TH_YES=0; TH_FORCE=0; TH_PDF=1; TH_ALLOW_ARCH=0
PRE_DISK=""; PRE_KEY=""; PRE_HOST=""; PRE_USER=""; PRE_PASS=""; PRE_ROOTPASS=""

# Help text lives here, not in a sed over "$0". Piped into bash, "$0" is
# "bash" — reading the flag list back out of the file only works when there
# IS a file, which is exactly the case `curl | bash` does not have.
usage() {
  cat <<'USAGE'
  TechHeart Arch installer

  Run from the official Arch ISO, as root, in UEFI mode:

      curl -fsSL techheart.life/arch | bash

  To pass flags through a pipe, bash needs -s -- first:

      curl -fsSL techheart.life/arch | bash -s -- -y

  NOT "| bash -y" — bash reads its own arguments before this script starts,
  and would reject -y as an invalid bash option. If that is easy to forget,
  download it first and the flags behave normally:

      curl -fsSL techheart.life/arch -o th.sh
      bash th.sh -y

  If techheart.life is unreachable, the same file straight from GitHub:

      curl -fsSL https://raw.githubusercontent.com/Paulie420/2027-arch_with_sauce/main/techheart-arch-install.sh | bash

  Flags:
      -y, --defaults       take the default answer to every question that has
                           one. You still choose the two disks, the username
                           and the passwords, and you still type ERASE.
      --disk=/dev/X        preselect the internal disk
      --key=/dev/Y         preselect the key stick
      --hostname=NAME      preselect the hostname
      --username=NAME      preselect the username
      --password=PASS      set BOTH passwords (root and user)
      --root-password=PASS set the root password separately
      --force              skip the typed ERASE confirmation
      --no-pdf             do not fetch the PDF guide onto the desktop
      --allow-unsupported-arch   proceed on aarch64 (untested)

      -y with all of the above is a fully unattended install.

  https://github.com/Paulie420/2027-arch_with_sauce
USAGE
}

for _a in "$@"; do
  case $_a in
    -y|--defaults|--yes)        TH_YES=1 ;;
    --force)                    TH_FORCE=1 ;;
    --no-pdf)                   TH_PDF=0 ;;
    --allow-unsupported-arch)   TH_ALLOW_ARCH=1 ;;
    --disk=*)                   PRE_DISK=${_a#*=} ;;
    --key=*)                    PRE_KEY=${_a#*=} ;;
    --hostname=*)               PRE_HOST=${_a#*=} ;;
    --username=*)               PRE_USER=${_a#*=} ;;
    --password=*)               PRE_PASS=${_a#*=} ;;
    --root-password=*)          PRE_ROOTPASS=${_a#*=} ;;
    -h|--help) usage; exit 0 ;;
    *) printf 'Unknown option: %s   (try --help)\n' "$_a" >&2; exit 2 ;;
  esac
done
[[ -n $PRE_PASS && -z $PRE_ROOTPASS ]] && PRE_ROOTPASS="$PRE_PASS"

# Decide about colour BEFORE touching stdout. The tee redirect below replaces
# stdout with a pipe, so any `[[ -t 1 ]]` test after it is always false — which
# is exactly how a working theme ends up rendering in monochrome.
TH_TTY=0
[[ -t 1 ]] && TH_TTY=1

# Colour goes to the screen; the log gets a clean, greppable copy.
exec > >(tee >(sed -u 's/\x1b\[[0-9;]*[mK]//g' >> "$LOG")) 2>&1

# Read every prompt from the real terminal on FD 3, not stdin. This is what
# makes `curl ... | bash` work: when piped, stdin is the script itself, so
# unguarded `read` calls would consume source code instead of keystrokes.
#
# The open is tried in a subshell first: /dev/tty can pass a -r test and still
# fail to open when there is no controlling terminal, and a failed `exec`
# redirection under `set -e` kills the script before it can say why.
if [[ -r /dev/tty ]] && (exec 3</dev/tty) 2>/dev/null; then
  exec 3</dev/tty
elif [[ -t 0 ]]; then
  # No /dev/tty, but stdin is a real terminal — safe to prompt on it.
  exec 3<&0
else
  # Piped AND no controlling terminal. Falling back to stdin here would make
  # the first prompt swallow the rest of this script, and the install would
  # fail somewhere unrecognisable. Stop while the message still makes sense.
  echo "This installer needs a terminal to ask questions on, and there is none." >&2
  echo "Run it from a real console:" >&2
  echo "    curl -fsSL techheart.life/arch -o th.sh && bash th.sh" >&2
  exit 1
fi

# ═══════════════════════════════════════════════════════════════════════════
#  TechHeart terminal theme — pure bash, zero dependencies.
#
#  Deliberately NOT figlet / toilet / lolcat / gum: none of them ship on the
#  Arch ISO, and installing packages purely for decoration before we wipe
#  disks would add a failure mode for looks. Everything below is 24-bit ANSI
#  and bash arithmetic.
# ═══════════════════════════════════════════════════════════════════════════
TH_COLOR=$TH_TTY
[[ -n ${NO_COLOR:-} ]] && TH_COLOR=0
case ${TERM:-} in dumb) TH_COLOR=0 ;; esac
# The Arch ISO console reports TERM=linux and renders 24-bit colour fine.

if (( TH_COLOR )); then
  B=$'\e[1m'; DIM=$'\e[2m'; R=$'\e[0m'
  CY=$'\e[38;2;34;211;238m'; OR=$'\e[38;2;251;146;60m'
  RD=$'\e[38;2;244;63;94m';  GN=$'\e[38;2;74;222;128m'
  YL=$'\e[38;2;250;204;21m'
  GY=$'\e[38;2;110;110;130m'
else
  B=""; DIM=""; R=""; CY=""; OR=""; RD=""; GN=""; YL=""; GY=""
fi

# Horizontal blend across an ASCII string.
blend() {
  local s r1 g1 b1 r2 g2 b2 n i r g b
  s=$1; r1=$2; g1=$3; b1=$4; r2=$5; g2=$6; b2=$7
  if (( ! TH_COLOR )); then printf '%s\n' "$s"; return; fi
  n=${#s}; (( n < 2 )) && n=2
  for (( i=0; i<${#s}; i++ )); do
    r=$(( r1 + (r2-r1)*i/(n-1) )); g=$(( g1 + (g2-g1)*i/(n-1) )); b=$(( b1 + (b2-b1)*i/(n-1) ))
    printf '\e[38;2;%d;%d;%dm%s' "$r" "$g" "$b" "${s:i:1}"
  done
  printf '\e[0m\n'
}

# Vertical blend over whole lines. Never slices a character, so box-drawing
# glyphs survive even when the ISO's locale is plain C.
vblend() {
  local -n _ls=$1; local r1=$2 g1=$3 b1=$4 r2=$5 g2=$6 b2=$7
  local n=${#_ls[@]} i r g b
  (( n < 2 )) && n=2
  for (( i=0; i<${#_ls[@]}; i++ )); do
    if (( TH_COLOR )); then
      r=$(( r1 + (r2-r1)*i/(n-1) )); g=$(( g1 + (g2-g1)*i/(n-1) )); b=$(( b1 + (b2-b1)*i/(n-1) ))
      printf '\e[38;2;%d;%d;%dm%s\e[0m\n' "$r" "$g" "$b" "${_ls[i]}"
    else
      printf '%s\n' "${_ls[i]}"
    fi
  done
}

# shellcheck disable=SC2034  # consumed via nameref in vblend
TH_ART=(
'  ████████╗███████╗ ██████╗██╗  ██╗██╗  ██╗███████╗ █████╗ ██████╗ ████████╗'
'  ╚══██╔══╝██╔════╝██╔════╝██║  ██║██║  ██║██╔════╝██╔══██╗██╔══██╗╚══██╔══╝'
'     ██║   █████╗  ██║     ███████║███████║█████╗  ███████║██████╔╝   ██║   '
'     ██║   ██╔══╝  ██║     ██╔══██║██╔══██║██╔══╝  ██╔══██║██╔══██╗   ██║   '
'     ██║   ███████╗╚██████╗██║  ██║██║  ██║███████╗██║  ██║██║  ██║   ██║   '
'     ╚═╝   ╚══════╝ ╚═════╝╚═╝  ╚═╝╚═╝  ╚═╝╚══════╝╚═╝  ╚═╝╚═╝  ╚═╝   ╚═╝   '
)
# shellcheck disable=SC2034  # consumed via nameref in vblend
TH_ART_SMALL=(
'   _____         _   _  _                 _   '
'  |_   _|__  __ | |_| || |___ __ _ _ _ __| |_ '
'    | |/ -_)/ _|| ` | __ / -_) _` | `_/ _|  _|'
'    |_|\___|\__||_|_|_||_\___\__,_|_| \__|\__|'
)

# Reveal whole lines one at a time. Multibyte-safe (never slices a character)
# and it reads as a machine booting rather than a wall of text appearing.
vreveal() {
  local -n _ls=$1; local r1=$2 g1=$3 b1=$4 r2=$5 g2=$6 b2=$7 delay=${8:-0.045}
  local n=${#_ls[@]} i r g b
  (( n < 2 )) && n=2
  for (( i=0; i<${#_ls[@]}; i++ )); do
    if (( TH_COLOR )); then
      r=$(( r1 + (r2-r1)*i/(n-1) )); g=$(( g1 + (g2-g1)*i/(n-1) )); b=$(( b1 + (b2-b1)*i/(n-1) ))
      printf '\e[38;2;%d;%d;%dm%s\e[0m\n' "$r" "$g" "$b" "${_ls[i]}"
    else
      printf '%s\n' "${_ls[i]}"
    fi
    (( TH_COLOR )) && sleep "$delay"
  done
  return 0
}

# Typewriter reveal for a single ASCII line.
tw() {
  local s=$1 c=${2:-$CY} i
  if (( ! TH_COLOR )); then printf '%s\n' "$s"; return 0; fi
  printf '%s' "$c"
  for (( i=0; i<${#s}; i++ )); do printf '%s' "${s:i:1}"; sleep 0.006; done
  printf '%s\n' "$R"
  return 0
}

banner() {
  clear 2>/dev/null || true
  local cols=${COLUMNS:-$(tput cols 2>/dev/null || echo 80)}
  echo
  if (( cols >= 78 )); then
    vreveal TH_ART       34 211 238 251 146 60
  else
    vreveal TH_ART_SMALL 34 211 238 251 146 60
  fi
  echo
  blend "        A R C H   L I N U X   ·   E X T R A   S A U C E" 34 211 238 251 146 60
  printf '%s\n' "${GY}       LUKS2 · USB keyfile · Btrfs snapshots · KDE + Hyprland${R}"
  printf '%s\n' "${GY}       v${VERSION}  ·  techheart.life${R}"
  echo
}

# ── section rail ───────────────────────────────────────────────────────────
TH_STEP=0
TH_STEPS=18
TH_OPEN=0
step() {
  (( TH_OPEN )) && printf '%s\n' "${GY}  └──────${R}"
  TH_STEP=$((TH_STEP+1)); TH_OPEN=1
  local tag; printf -v tag '[%02d/%02d]' "$TH_STEP" "$TH_STEPS"
  echo
  blend "  ┌─ ${tag}  $1" 34 211 238 192 132 252
  printf '%s\n' "${GY}  │${R}"
}
say()   { printf '%s\n' "${GY}  │${R}  $*"; }
ok()    { printf '%s\n' "${GY}  │${R}  ${GN}✔${R} $*"; }
warn()  { printf '%s\n' "${GY}  │${R}  ${YL}▲${R} $*"; }
info()  { printf '%s\n' "${GY}  │${R}  ${DIM}$*${R}"; }
rule()  { printf '%s\n' "${GY}  │${R}"; }

# Progress bar for phases where we know the step count.
bar() { # bar CURRENT TOTAL "label"
  local cur=$1 tot=$2 lbl=$3 w=32 f i out=""
  (( tot < 1 )) && tot=1
  f=$(( cur*w/tot ))
  for (( i=0; i<w; i++ )); do (( i<f )) && out+="█" || out+="░"; done
  printf '\r%s  %s%s%s %3d%%  %s\033[K' "${GY}  │${R}" "$CY" "$out" "$R" "$(( cur*100/tot ))" "$lbl"
  # Explicit return: a bare trailing (( )) that evaluates false would return 1
  # and trip the ERR trap mid-install.
  if (( cur >= tot )); then echo; fi
  return 0
}

die()   { printf '\n%s\n' "  ${RD}${B}┌─ FATAL ─────────────────────────────────────────${R}" >&2
          printf '%s\n'   "  ${RD}${B}│${R}  $*" >&2
          printf '%s\n'   "  ${RD}${B}│${R}" >&2
          printf '%s\n'   "  ${RD}${B}│${R}  Log: ${LOG}" >&2
          printf '%s\n'   "  ${RD}${B}│${R}  Mounts and mappings are left in place for inspection." >&2
          printf '%s\n'   "  ${RD}${B}│${R}  Clean up:  umount -R /mnt /run/keymnt; cryptsetup close cryptroot" >&2
          printf '%s\n\n' "  ${RD}${B}└─────────────────────────────────────────────────${R}" >&2
          exit 1; }

trap 'die "Aborted on line $LINENO. See the log for the last command."' ERR

pause() {
  (( TH_YES )) && { printf '%s\n' "  ${DIM}--defaults: starting…${R}"; return 0; }
  printf '%s' "  ${DIM}Press any key to begin…${R}"; read -u 3 -rsn1 _; echo
}

# A laptop console is ~25 lines. Anything longer scrolls the top away before
# it can be read, so long screens are broken into pages the user releases.
more() {
  # The closing screens are the one place --defaults still stops: they carry
  # the recovery information, and scrolling it past an unattended run would
  # defeat the point of printing it.
  printf '\n%s' "  ${OR}${B}[ MORE ]${R} ${DIM}press any key…${R}"
  read -u 3 -rsn1 _ 2>/dev/null || true
  printf '\r\033[K'
}

ask() { # ask VAR "prompt" [default]
  local __v=$1 __p=$2 __d=${3-} __in
  # --defaults answers anything that HAS a default. It still prints the
  # question and the answer, so the transcript reads the same on video.
  if (( TH_YES )) && [[ -n $__d ]]; then
    printf '%s\n' "  ${OR}?${R} $__p ${DIM}[$__d]${R}: ${GN}${__d}${R} ${DIM}(auto)${R}"
    printf -v "$__v" '%s' "$__d"
    return 0
  fi
  if [[ -n $__d ]]; then
    read -u 3 -rp "  ${OR}?${R} $__p ${DIM}[$__d]${R}: " __in
    __in=${__in:-$__d}
  else
    while :; do
      read -u 3 -rp "  ${OR}?${R} $__p: " __in
      [[ -n $__in ]] && break
      warn "Cannot be empty."
    done
  fi
  printf -v "$__v" '%s' "$__in"
}

ask_opt() { # ask_opt VAR "prompt"   (blank answer allowed)
  local __v=$1 __p=$2 __in
  if (( TH_YES )); then
    printf '%s\n' "  ${OR}?${R} $__p ${DIM}(blank = none)${R}: ${DIM}(auto: none)${R}"
    printf -v "$__v" '%s' ""
    return 0
  fi
  read -u 3 -rp "  ${OR}?${R} $__p ${DIM}(blank = none)${R}: " __in || __in=""
  printf -v "$__v" '%s' "$__in"
}

ask_secret() { # ask_secret VAR "label" [preset]
  local __v=$1 __l=$2 __preset=${3-} a b
  # A password supplied on the command line is used as-is; there is nothing to
  # confirm against, so the double-entry check is skipped for it.
  if [[ -n $__preset ]]; then
    [[ ${#__preset} -ge 6 ]] || die "Password given on the command line is under 6 characters."
    printf '%s\n' "  ${OR}?${R} $__l: ${DIM}(taken from the command line)${R}"
    printf -v "$__v" '%s' "$__preset"
    return 0
  fi
  while :; do
    read -u 3 -rsp "  ${OR}?${R} $__l: " a; echo
    read -u 3 -rsp "  ${OR}?${R} $__l (again): " b; echo
    [[ -z $a ]]            && { warn "Cannot be empty.";      continue; }
    [[ $a != "$b" ]]       && { warn "They don't match.";     continue; }
    [[ ${#a} -lt 6 ]]      && { warn "Use at least 6 chars."; continue; }
    break
  done
  printf -v "$__v" '%s' "$a"
}

confirm_typed() { # confirm_typed WORD "prompt"
  local w=$1 p=$2 in
  # --defaults does NOT cover this one. Everything else is a preference;
  # this is the gate in front of erasing two devices. --force is explicit.
  if (( TH_FORCE )); then
    printf '%s\n' "  ${RD}${B}!${R} $p  ${YL}--force given — proceeding.${R}"
    return 0
  fi
  read -u 3 -rp "  ${RD}${B}!${R} $p  Type ${B}${w}${R} to proceed: " in
  [[ $in == "$w" ]]
}

# ─────────────────────────────────────────────────────────────────── preflight ──
preflight() {
  step "PREFLIGHT"

  [[ $EUID -eq 0 ]] || die "Run as root (you are $(whoami))."
  ok "Running as root"

  # ── architecture ──────────────────────────────────────────────────────
  # Official Arch Linux ships x86_64 only. aarch64 lives in separate projects
  # (Arch Linux ARM, Arch Linux Ports, Archboot) with different repos, no
  # microcode packages, and arm64-efi GRUB. The layout below adapts, but it
  # has never been tested on ARM — so it is opt-in rather than automatic.
  ARCH=$(uname -m)
  case $ARCH in
    x86_64)
      GRUB_TARGET="x86_64-efi"; EFI_STUB="grubx64.efi"; EFI_FALLBACK="BOOTX64.EFI"
      UCODE_PKGS=(intel-ucode amd-ucode)
      ok "Architecture: x86_64"
      ;;
    aarch64)
      GRUB_TARGET="arm64-efi"; EFI_STUB="grubaa64.efi"; EFI_FALLBACK="BOOTAA64.EFI"
      UCODE_PKGS=()
      warn "Architecture: aarch64 — UNTESTED."
      info "This installer was written and proven on x86_64. On ARM it will use"
      info "arm64-efi GRUB and skip microcode, but package names, kernel names"
      info "and boot behaviour differ between ARM Arch projects."
      info "Expect to debug. Do not run this on a machine holding real data."
      echo
      (( TH_ALLOW_ARCH )) || die "Refusing to continue on aarch64 without --allow-unsupported-arch"
      warn "Continuing on aarch64 at your request."
      ;;
    *)
      die "Unsupported architecture: ${ARCH}. This installer targets x86_64 (aarch64 is experimental)."
      ;;
  esac

  [[ -d /sys/firmware/efi ]] || die "Not booted in UEFI mode. Reboot the ISO in UEFI, disable CSM/Legacy."
  local bits; bits=$(cat /sys/firmware/efi/fw_platform_size 2>/dev/null || echo "?")
  [[ $bits == "64" ]] || die "Firmware reports ${bits}-bit EFI; this installer needs 64-bit."
  ok "UEFI mode, 64-bit"

  grep -qi 'arch' /etc/os-release || warn "This doesn't look like the Arch ISO — continuing anyway."

  for b in cryptsetup sgdisk mkfs.btrfs mkfs.ext4 pacstrap arch-chroot genfstab \
           blkid lsblk partprobe curl lsinitcpio; do
    command -v "$b" >/dev/null || die "Missing required tool: $b"
  done
  ok "All required tools present"

  if ! ping -c1 -W3 archlinux.org >/dev/null 2>&1; then
    die "No network. Bring it up first (ethernet, or 'iwctl' for Wi-Fi), then re-run."
  fi
  ok "Network is up"

  local mem_kb; mem_kb=$(awk '/MemTotal/{print $2}' /proc/meminfo)
  (( mem_kb > 1800000 )) || warn "Under 2 GB RAM — pacstrap may struggle."
  ok "RAM: $(( mem_kb / 1024 )) MB"

  timedatectl set-ntp true >/dev/null 2>&1 || true
  ok "Clock synchronised"
}

# ──────────────────────────────────────────────────────────── device selection ──
# Prints "byid|devnode|size|model" for each whole disk, one per line.
enumerate_disks() {
  local link target name size model rm
  for link in /dev/disk/by-id/*; do
    [[ -e $link ]] || continue
    case $link in *-part*) continue ;; esac
    case ${link##*/} in wwn-*|md-*|dm-*|lvm-*) continue ;; esac
    target=$(readlink -f "$link") || continue
    [[ -b $target ]] || continue
    name=${target##*/}
    [[ -e /sys/block/$name ]] || continue
    size=$(lsblk -dno SIZE "$target" 2>/dev/null | tr -d ' ')
    [[ -z $size || $size == "0B" ]] && continue
    model=$(lsblk -dno MODEL "$target" 2>/dev/null | sed 's/[[:space:]]\+$//')
    rm=$(lsblk -dno RM "$target" 2>/dev/null | tr -d ' ')
    printf '%s|%s|%s|%s|%s\n' "${link##*/}" "$target" "$size" "${model:-unknown}" "$rm"
  done | sort -u
}

# Some VM disks and odd controllers have no /dev/disk/by-id entry at all.
enumerate_disks_fallback() {
  local name size model rm
  while read -r name size rm model; do
    [[ -z $size || $size == "0B" ]] && continue
    printf '%s|/dev/%s|%s|%s|%s\n' "(no by-id)" "$name" "$size" "${model:-unknown}" "$rm"
  done < <(lsblk -dno NAME,SIZE,RM,MODEL -e 7,11)
}

pick_device() { # pick_device VAR "title" "hint" [preselected /dev node]
  local __v=$1 title=$2 hint=$3 pre=${4-}
  local -a rows=()
  mapfile -t rows < <(enumerate_disks)
  (( ${#rows[@]} )) || mapfile -t rows < <(enumerate_disks_fallback)
  (( ${#rows[@]} )) || die "No usable block devices found."

  # --disk= / --key= skip the menu entirely, but only after proving the node
  # is a real whole disk. A typo here would otherwise erase the wrong device.
  if [[ -n $pre ]]; then
    [[ -b $pre ]] || die "--disk/--key: ${pre} is not a block device."
    local prow="" row byid node size model rm
    for row in "${rows[@]}"; do [[ $row == *"|${pre}|"* ]] && prow=$row; done
    [[ -n $prow ]] || die "--disk/--key: ${pre} is not a whole disk this installer can use."
    IFS='|' read -r byid node size model rm <<<"$prow"
    say "${B}${title}${R}"
    ok "Preselected: ${node}  ${DIM}${size}  ${model}${R}"
    printf -v "$__v" '%s' "$node"
    printf -v "${__v}_BYID"  '%s' "$byid"
    printf -v "${__v}_SIZE"  '%s' "$size"
    printf -v "${__v}_MODEL" '%s' "$model"
    return 0
  fi

  echo
  say "${B}${title}${R}"
  info "$hint"
  echo
  printf '     %-3s %-12s %-9s %-22s %s\n' "#" "DEVICE" "SIZE" "MODEL" "BY-ID"
  printf '     %s\n' "$(printf '─%.0s' {1..88})"

  local i=0 byid node size model rm flag
  for row in "${rows[@]}"; do
    IFS='|' read -r byid node size model rm <<<"$row"
    i=$((i+1))
    flag=""
    [[ $rm == "1" ]] && flag="${OR}[removable]${R}"
    [[ $byid == *Ventoy* || $byid == *VENTOY* ]] && flag="${RD}[VENTOY — probably your installer!]${R}"
    printf '     %-3s %-12s %-9s %-22s %s %s\n' \
      "$i" "${node##*/}" "$size" "${model:0:22}" "${DIM}${byid:0:34}${R}" "$flag"
  done
  echo

  local choice
  while :; do
    ask choice "Select 1-${i}"
    [[ $choice =~ ^[0-9]+$ ]] && (( choice >= 1 && choice <= i )) && break
    warn "Enter a number between 1 and ${i}."
  done
  IFS='|' read -r byid node size model rm <<<"${rows[$((choice-1))]}"
  printf -v "$__v" '%s' "$node"
  printf -v "${__v}_BYID" '%s' "$byid"
  printf -v "${__v}_SIZE" '%s' "$size"
  printf -v "${__v}_MODEL" '%s' "$model"
}

part_suffix() { [[ $1 =~ (nvme|mmcblk|loop) ]] && printf 'p' || printf ''; }

select_devices() {
  step "SELECT DEVICES"
  say "Every device below will be listed by its ${B}serial-number ID${R}, not by"
  say "/dev/sdX — those letters shuffle between boots and are how people wipe"
  say "the wrong disk."
  echo
  warn "Both selected devices will be COMPLETELY ERASED."

  pick_device DISK "① THE INTERNAL DISK  (Arch goes here)" \
    "Usually the largest, non-removable device." "$PRE_DISK"

  pick_device USB  "② THE KEY STICK  (holds the unlock key)" \
    "A small removable device. NOT the stick you booted this ISO from." "$PRE_KEY"

  [[ $DISK != "$USB" ]] || die "You picked the same device twice."

  DP=$(part_suffix "$DISK"); UP=$(part_suffix "$USB")
  ESP="${DISK}${DP}1"
  LUKSPART="${DISK}${DP}2"
  KEYPART="${USB}${UP}1"
  DATAPART="${USB}${UP}2"       # logs + recovery card; may end up unused on tiny sticks

  # Refuse to touch anything currently in use by the live environment.
  local mounted
  mounted=$(lsblk -no MOUNTPOINT "$DISK" "$USB" 2>/dev/null | grep -v '^$' || true)
  if [[ -n $mounted ]]; then
    warn "These are mounted right now:"
    printf '      %s\n' $mounted
    confirm_typed "IGNORE" "That usually means you picked your live ISO." \
      || die "Good call. Re-run and choose different devices."
    umount -R $mounted 2>/dev/null || true
  fi
}

# ──────────────────────────────────────────────────────────────── config input ──
gather_config() {
  step "SYSTEM CONFIGURATION"

  if [[ -n $PRE_HOST ]]; then
    HOSTNAME_=$PRE_HOST; ok "Hostname: ${HOSTNAME_} ${DIM}(command line)${R}"
  else
    ask HOSTNAME_ "Hostname" "techheart"
  fi
  [[ $HOSTNAME_ =~ ^[a-zA-Z0-9-]+$ ]] || die "Hostname may only contain letters, digits and hyphens."

  # Username has no safe default — a machine full of accounts called "arch"
  # is not a default, it is a mistake. --username= is the unattended route.
  if [[ -n $PRE_USER ]]; then
    USERNAME_=$PRE_USER; ok "Username: ${USERNAME_} ${DIM}(command line)${R}"
    [[ $USERNAME_ =~ ^[a-z_][a-z0-9_-]*$ ]] || die "--username: invalid Linux user name."
  else
    while :; do
      ask USERNAME_ "Username"
      [[ $USERNAME_ =~ ^[a-z_][a-z0-9_-]*$ ]] && break
      warn "Lowercase letters, digits, hyphen and underscore only; must not start with a digit."
    done
  fi

  local guess; guess=$(curl -fsS --max-time 5 https://ipapi.co/timezone 2>/dev/null || echo "America/Los_Angeles")
  [[ -f /usr/share/zoneinfo/$guess ]] || guess="UTC"
  while :; do
    ask TIMEZONE_ "Timezone" "$guess"
    [[ -f /usr/share/zoneinfo/$TIMEZONE_ ]] && break
    warn "Unknown timezone. Try e.g. America/Los_Angeles, Europe/London."
  done

  ask KEYMAP_ "Console keymap" "us"
  while :; do
    ask LOCALE_ "Locale" "en_US.UTF-8"
    grep -qE "^#?${LOCALE_}( |\$)" /etc/locale.gen 2>/dev/null && break
    warn "Not found in locale.gen. Examples: en_US.UTF-8, de_DE.UTF-8, es_MX.UTF-8"
  done

  echo
  say "${B}Passwords${R}"
  info "There is NO disk passphrase in this design — the USB stick is the key."
  info "These are ordinary login passwords."
  echo
  ask_secret ROOT_PASS  "Root password"              "$PRE_ROOTPASS"
  ask_secret USER_PASS  "Password for ${USERNAME_}"  "$PRE_PASS"

  # ── GPU ──
  step "GRAPHICS"
  local pci; pci=$(lspci 2>/dev/null | grep -Ei 'vga|3d|display' || true)
  info "${pci:-  (could not read lspci)}"
  echo
  GPU_PKGS=()
  local detected=""
  # Word boundaries matter: "VGA compatible controller" contains "ati", which
  # naively matched ATI and mis-detected every Intel laptop as AMD.
  grep -qiE '\bnvidia\b'                       <<<"$pci" && detected="nvidia"
  grep -qiE '\b(amd|radeon|ati technologies)\b' <<<"$pci" && detected="amd"
  grep -qiE '\bintel\b'                        <<<"$pci" && detected="${detected:-intel}"

  say "1) Intel    2) AMD    3) NVIDIA    4) None / VM"
  local d=1
  case $detected in intel) d=1;; amd) d=2;; nvidia) d=3;; *) d=4;; esac
  [[ -n $detected ]] && info "Detected: ${detected}"
  local g; ask g "Choose 1-4" "$d"
  case $g in
    1) GPU_PKGS=(vulkan-intel intel-media-driver);           GPU_KIND="intel"  ;;
    2) GPU_PKGS=(vulkan-radeon);                             GPU_KIND="amd"    ;;
    3) GPU_PKGS=(nvidia-open-dkms nvidia-utils egl-wayland); GPU_KIND="nvidia" ;;
    *) GPU_PKGS=();                                          GPU_KIND="none"   ;;
  esac

  # ── Desktops ──
  step "DESKTOP"
  say "1) KDE Plasma only"
  say "2) KDE Plasma + Hyprland  ${DIM}(recommended)${R}"
  say "3) Minimal (no desktop)"
  echo
  info "KDE is installed now. Hyprland is installed AFTER first boot by the"
  info "post-install script, which offers HyDE, ML4W or end-4. Those must run"
  info "as your own user after boot. Picking 2 pre-selects Hyprland there."
  local dd; ask dd "Choose 1-3" "2"
  case $dd in
    1) DESKTOP="kde" ;;
    3) DESKTOP="min" ;;
    *) DESKTOP="both" ;;
  esac

  # ── browser ──
  if [[ $DESKTOP != "min" ]]; then
    step "WEB BROWSER"
    say "Pick one or more. Separate numbers with spaces, e.g. ${B}2 3${R}"
    echo
    say "   ${B}1${R})  Firefox          ${DIM}repo · installed now${R}"
    say "   ${B}2${R})  Brave            ${DIM}AUR  · built after first boot${R}"
    say "   ${B}3${R})  Chromium         ${DIM}repo · installed now${R}"
    say "   ${B}4${R})  Google Chrome    ${DIM}AUR  · built after first boot${R}"
    say "   ${B}5${R})  LibreWolf        ${DIM}AUR  · built after first boot${R}"
    say "   ${B}6${R})  Vivaldi          ${DIM}AUR  · built after first boot${R}"
    say "   ${B}7${R})  Zen Browser      ${DIM}AUR  · built after first boot${R}"
    say "   ${B}8${R})  Falkon           ${DIM}repo · Qt/KDE native${R}"
    say "   ${B}9${R})  None${R}"
    echo
    info "AUR browsers cannot be built during install (no AUR helper yet)."
    info "They are queued and installed by the post-install script."
    echo
    local bsel n bad
    while :; do
      ask bsel "Browser(s)" "1"
      BROWSER_REPO=(); BROWSER_AUR=(); bad=0
      for n in $bsel; do
        case $n in
          1) BROWSER_REPO+=(firefox) ;;
          2) BROWSER_AUR+=(brave-bin) ;;
          3) BROWSER_REPO+=(chromium) ;;
          4) BROWSER_AUR+=(google-chrome) ;;
          5) BROWSER_AUR+=(librewolf-bin) ;;
          6) BROWSER_AUR+=(vivaldi vivaldi-ffmpeg-codecs) ;;
          7) BROWSER_AUR+=(zen-browser-bin) ;;
          8) BROWSER_REPO+=(falkon) ;;
          9) : ;;
          *) warn "Not an option: $n"; bad=1 ;;
        esac
      done
      (( bad )) || break
    done
    (( ${#BROWSER_REPO[@]} )) && ok "Installing now: ${BROWSER_REPO[*]}"
    (( ${#BROWSER_AUR[@]}  )) && ok "Queued for post-install: ${BROWSER_AUR[*]}"
    (( ${#BROWSER_REPO[@]} + ${#BROWSER_AUR[@]} )) || warn "No browser selected."
  fi

  # ── hibernation ──
  step "HIBERNATION"
  local mem_gb; mem_gb=$(awk '/MemTotal/{printf "%d", ($2/1048576)+1}' /proc/meminfo)
  say "Suspend-to-disk needs a swapfile at least as large as RAM (${mem_gb} GiB here)."
  info "zram handles day-to-day swap either way; the file is only for hibernation."
  echo
  say "${B}Worth understanding before you choose:${R}"
  info "The swapfile lives INSIDE the encrypted volume, so a hibernated image"
  info "is encrypted like everything else, and resuming needs the key stick"
  info "exactly as booting does. Hibernate is the SAFER of the two sleep modes."
  info "Suspend-to-RAM keeps the disk key live in memory; hibernate does not."
  echo
  local h; ask h "Enable hibernation? (Y/n)" "Y"
  if [[ $h =~ ^[Yy] ]]; then
    HIBERNATE=1
    while :; do
      ask SWAP_GB "Swapfile size in GiB" "$mem_gb"
      [[ $SWAP_GB =~ ^[0-9]+$ ]] && (( SWAP_GB > 0 )) && break
      warn "Enter a whole number of GiB."
    done
    ok "Hibernation on — ${SWAP_GB} GiB swapfile in its own @swap subvolume"
  else
    HIBERNATE=0
    info "Hibernation off — zram only."
  fi

  ask MIRROR_COUNTRY "Mirror country for fast downloads" "United States"

  # ── power-user bundles ──
  step "POWER-USER BUNDLES"
  say "All groups are selected by default. Press Enter to take them all,"
  say "or type just the numbers you want, e.g. ${B}1 2 3${R}."
  say "${DIM}NFS / SMB / SSHFS mounting is already in the base set.${R}"
  echo
  say "   ${B}1${R})  Modern CLI       ${DIM}fd fzf bat eza jq tree ncdu tmux zoxide ripgrep${R}"
  say "   ${B}2${R})  Network tools    ${DIM}nmap tcpdump iperf3 mtr whois ethtool wireguard-tools${R}"
  say "   ${B}3${R})  System monitors  ${DIM}btop iotop lsof strace powertop${R}"
  say "   ${B}4${R})  Archives         ${DIM}7zip unrar unzip zip${R}"
  say "   ${B}5${R})  Media            ${DIM}mpv imagemagick yt-dlp${R}"
  say "   ${B}6${R})  Laptop power     ${DIM}tlp brightnessctl acpi  (drop on a desktop)${R}"
  say "   ${B}7${R})  Containers       ${DIM}docker docker-compose  (service left disabled)${R}"
  say "   ${B}8${R})  Backup           ${DIM}restic borg${R}"
  say "   ${B}9${R})  Extra fonts      ${DIM}JetBrains Mono Nerd, Noto CJK${R}"
  echo
  info "Every name is validated against the repos before anything installs,"
  info "and you get a full add/remove review on the next screen."
  echo
  local bun n
  ask bun "Bundles" "1 2 3 4 5 6 7 8 9"
  BUNDLE_PKGS=()
  for n in ${bun:-}; do
    case $n in
      1) BUNDLE_PKGS+=(fd fzf bat eza jq tree ncdu tmux zoxide ripgrep bash-completion) ;;
      2) BUNDLE_PKGS+=(nmap tcpdump iperf3 mtr whois ethtool wireguard-tools) ;;
      3) BUNDLE_PKGS+=(btop iotop lsof strace powertop) ;;
      4) BUNDLE_PKGS+=(7zip unrar unzip zip) ;;
      5) BUNDLE_PKGS+=(mpv imagemagick yt-dlp) ;;
      6) BUNDLE_PKGS+=(tlp brightnessctl acpi) ;;
      7) BUNDLE_PKGS+=(docker docker-compose) ;;
      8) BUNDLE_PKGS+=(restic borg) ;;
      9) BUNDLE_PKGS+=(ttf-jetbrains-mono-nerd noto-fonts-cjk) ;;
      *) warn "Not an option: $n" ;;
    esac
  done
  (( ${#BUNDLE_PKGS[@]} )) && ok "Added ${#BUNDLE_PKGS[@]} package(s) from bundles" \
                           || info "No bundles selected."

  # ── extra packages ──
  step "EXTRA PACKAGES"
  say "The base install already covers: kernels (linux + linux-lts), Btrfs,"
  say "LUKS, GRUB, NetworkManager, PipeWire, snapper/snap-pac/grub-btrfs,"
  say "zram, firewalld, and your desktop."
  echo
  info "Add anything else you want on first boot — repo packages only."
  info "e.g.  neovim tmux docker steam obs-studio thunderbird syncthing"
  echo
  ask_opt EXTRA_PKGS_RAW "Extra packages, space separated"
  read -r -a EXTRA_PKGS <<<"${EXTRA_PKGS_RAW:-}"
  (( ${#EXTRA_PKGS[@]} )) && ok "Queued ${#EXTRA_PKGS[@]} extra package(s)" \
                          || info "No extras — you can always add them later."
  info "AUR packages come later, via the post-install script."

}

# ─────────────────────────────────────────────────────────────────── the summary ──
show_summary() {
  step "REVIEW — NOTHING HAS BEEN WRITTEN YET"
  cat <<SUM

  ${B}INTERNAL DISK${R} ${RD}(will be erased)${R}
    device   ${DISK}   ${DIM}${DISK_SIZE}  ${DISK_MODEL}${R}
    by-id    ${DIM}${DISK_BYID}${R}
      ${ESP}   1 GiB   FAT32  ->  /boot
      ${LUKSPART}   rest    LUKS2  ->  cryptroot -> Btrfs

  ${B}KEY STICK${R} ${RD}(will be erased)${R}
    device   ${USB}   ${DIM}${USB_SIZE}  ${USB_MODEL}${R}
    by-id    ${DIM}${USB_BYID}${R}
      ${KEYPART}   128 MiB ext4 labelled ${KEYLABEL}
                        holding /${KEYFILE_NAME}  (4096 random bytes)
      ${USB}2   rest    ext4 labelled ${DATALABEL}
                        install + post-install logs, recovery card
                        ${DIM}(skipped on sticks under 512 MiB)${R}

  ${B}SYSTEM${R}
    hostname ${HOSTNAME_}
    user     ${USERNAME_}
    timezone ${TIMEZONE_}
    locale   ${LOCALE_}        keymap ${KEYMAP_}
    gpu      ${GPU_KIND}
    desktop  ${DESKTOP}

  ${B}SUBVOLUMES${R}  @  @home  @snapshots  @log  @cache$([[ $HIBERNATE -eq 1 ]] && printf '  @swap')
  ${B}HIBERNATE${R}   $([[ $HIBERNATE -eq 1 ]] && printf '%s GiB swapfile + resume support' "$SWAP_GB" || printf 'off (zram only)')
  ${B}UNLOCK${R}      root gets exactly ONE keyslot, and it is that keyfile.
              ${DIM}No passphrase will ever open this disk.${R}
              ${DIM}Boot is silent — no typing, as long as the stick is present.${R}

SUM
  confirm_typed "ERASE" "This destroys all data on BOTH devices." \
    || die "Cancelled. Nothing was written."
}

# ────────────────────────────────────────────────────────────────── partitioning ──
do_partition() {
  step "PARTITIONING"

  sgdisk --zap-all "$DISK" >/dev/null; wipefs -af "$DISK" >/dev/null
  sgdisk --clear \
    -n 1:0:+1G -t 1:ef00 -c 1:"EFI" \
    -n 2:0:0   -t 2:8309 -c 2:"cryptroot" "$DISK" >/dev/null
  ok "Internal disk partitioned"

  sgdisk --zap-all "$USB" >/dev/null; wipefs -af "$USB" >/dev/null

  # p1 holds the key. p2 takes the rest for logs and the recovery card, but
  # only if the stick is big enough to make that worthwhile.
  local usb_bytes; usb_bytes=$(blockdev --getsize64 "$USB")
  if (( usb_bytes > 536870912 )); then      # > 512 MiB
    sgdisk --clear \
      -n 1:0:+128M -t 1:8300 -c 1:"$KEYLABEL" \
      -n 2:0:0     -t 2:8300 -c 2:"$DATALABEL" "$USB" >/dev/null
    HAVE_DATA=1
    ok "Key stick partitioned (key + data)"
  else
    sgdisk --clear -n 1:0:+128M -t 1:8300 -c 1:"$KEYLABEL" "$USB" >/dev/null
    HAVE_DATA=0
    DATAPART=""
    warn "Stick under 512 MiB — skipping the log partition."
  fi

  partprobe "$DISK" "$USB" 2>/dev/null || true
  udevadm settle --timeout=15 || true
  sleep 2

  [[ -b $ESP      ]] || die "$ESP did not appear after partitioning."
  [[ -b $LUKSPART ]] || die "$LUKSPART did not appear after partitioning."
  [[ -b $KEYPART  ]] || die "$KEYPART did not appear after partitioning."
  ok "All three partitions present"

  mkfs.fat -F32 -n EFI "$ESP" >/dev/null
  [[ $(blkid -s TYPE -o value "$ESP") == "vfat" ]] || die "ESP did not format as vfat."
  ok "ESP formatted FAT32"

  # ext4, not vfat: we need real permissions so the keyfile can be mode 0600.
  mkfs.ext4 -q -L "$KEYLABEL" "$KEYPART"
  [[ $(blkid -s TYPE  -o value "$KEYPART") == "ext4"      ]] || die "Key partition did not format as ext4."
  [[ $(blkid -s LABEL -o value "$KEYPART") == "$KEYLABEL" ]] || die "Key partition label is not ${KEYLABEL}."
  ok "Key partition formatted ext4, labelled ${KEYLABEL}"

  if (( HAVE_DATA )); then
    [[ -b $DATAPART ]] || die "$DATAPART did not appear after partitioning."
    mkfs.ext4 -q -L "$DATALABEL" "$DATAPART"
    ok "Log partition formatted ext4, labelled ${DATALABEL}"
  fi

  lsblk -o NAME,SIZE,TYPE,FSTYPE,LABEL "$DISK" "$USB"
}

# ══════════════════════════════════════════════════════════════════════════════
#  THE CRITICAL SECTION
#
#  Create the keyfile and use it to format root as one uninterrupted operation,
#  then prove it round-trips before anything is built on top.
#
#  luksFormat is given ONLY the keyfile, so no passphrase keyslot is ever
#  created and no passphrase can ever open this volume.
# ══════════════════════════════════════════════════════════════════════════════
do_crypto() {
  step "ENCRYPTION"

  cryptsetup close cryptroot 2>/dev/null || true
  umount /run/keymnt 2>/dev/null || true

  mkdir -p /run/keymnt
  mount "$KEYPART" /run/keymnt || die "Could not mount the key partition."
  KEYPATH="/run/keymnt/${KEYFILE_NAME}"

  info "Generating 4096 bytes of key material…"
  dd if=/dev/urandom of="$KEYPATH" bs=4096 count=1 conv=fsync status=none \
    || die "Could not write the keyfile."
  chmod 600 "$KEYPATH"
  sync
  local sz; sz=$(stat -c%s "$KEYPATH")
  [[ $sz -eq 4096 ]] || die "Keyfile is $sz bytes, expected 4096."
  ok "Keyfile written (4096 bytes, mode 600)"

  info "Formatting root, keyed ONLY by that keyfile…"
  cryptsetup luksFormat --type luks2 \
    --cipher aes-xts-plain64 --key-size 512 --hash sha512 --pbkdf argon2id \
    --batch-mode --key-file "$KEYPATH" "$LUKSPART" \
    || die "luksFormat failed on $LUKSPART."
  ok "Root volume formatted"

  cryptsetup open --test-passphrase --key-file "$KEYPATH" "$LUKSPART" \
    || die "The keyfile does NOT open root. Refusing to continue."
  ok "Keyfile verified against root"

  local slots
  slots=$(cryptsetup luksDump "$LUKSPART" | grep -cE '^[[:space:]]+[0-9]+: luks2' || true)
  [[ $slots -eq 1 ]] || die "Root has $slots keyslots; expected exactly 1."
  ok "Root has exactly ONE keyslot — no passphrase can open it"

  cryptsetup open --key-file "$KEYPATH" "$LUKSPART" cryptroot \
    || die "Could not open cryptroot."
  [[ -b /dev/mapper/cryptroot ]] || die "/dev/mapper/cryptroot missing."
  ok "cryptroot open"

  ROOT_UUID=$(blkid -s UUID -o value "$LUKSPART")
  [[ -n $ROOT_UUID ]] || die "Could not read the root LUKS UUID."
  ok "root LUKS UUID ${ROOT_UUID}"
}

# ──────────────────────────────────────────────────────────────────────── btrfs ──
do_btrfs() {
  step "BTRFS SUBVOLUMES"

  mkfs.btrfs -f -L ARCH /dev/mapper/cryptroot >/dev/null
  mount /dev/mapper/cryptroot /mnt
  local sv svlist="@ @home @snapshots @log @cache"
  (( HIBERNATE )) && svlist="$svlist @swap"
  for sv in $svlist; do
    btrfs subvolume create "/mnt/$sv" >/dev/null
  done
  btrfs subvolume list /mnt
  umount /mnt
  ok "Subvolumes created"

  local rot opts
  rot=$(lsblk -dno ROTA "$DISK" | tr -d ' ')
  opts="noatime,compress=zstd:3,space_cache=v2"
  [[ $rot == "0" ]] && opts="${opts},discard=async"
  info "Mount options: $opts"

  mount -o "${opts},subvol=@" /dev/mapper/cryptroot /mnt
  mkdir -p /mnt/{boot,home,.snapshots,var/log,var/cache}
  mount -o "${opts},subvol=@home"      /dev/mapper/cryptroot /mnt/home
  mount -o "${opts},subvol=@snapshots" /dev/mapper/cryptroot /mnt/.snapshots
  mount -o "${opts},subvol=@log"       /dev/mapper/cryptroot /mnt/var/log
  mount -o "${opts},subvol=@cache"     /dev/mapper/cryptroot /mnt/var/cache
  if (( HIBERNATE )); then
    mkdir -p /mnt/swap
    # No compression on the swap mount; mkswapfile sets NODATACOW itself.
    mount -o noatime,subvol=@swap /dev/mapper/cryptroot /mnt/swap
  fi
  mount -o fmask=0077,dmask=0077 "$ESP" /mnt/boot

  findmnt -R /mnt
  mountpoint -q /mnt/boot || die "/mnt/boot is not mounted."
  ok "All filesystems mounted"
}

# ───────────────────────────────────────────────────────────────────── pacstrap ──
do_pacstrap() {
  step "INSTALLING BASE SYSTEM"

  # sd-vconsole warns during pacstrap if /etc/vconsole.conf is absent. Writing
  # it up front is harmless and keeps the log clean.
  mkdir -p /mnt/etc
  printf 'KEYMAP=%s\nFONT=ter-118b\n' "$KEYMAP_" > /mnt/etc/vconsole.conf

  info "Refreshing mirrors (${MIRROR_COUNTRY})…"
  reflector --country "$MIRROR_COUNTRY" --age 12 --protocol https \
            --sort rate --save /etc/pacman.d/mirrorlist 2>/dev/null \
    || warn "reflector failed; using the ISO's default mirrorlist."

  local pkgs=(
    base base-devel linux-firmware
    linux linux-headers linux-lts linux-lts-headers
    btrfs-progs cryptsetup
    grub efibootmgr
    mkinitcpio plymouth
    networkmanager wpa_supplicant wireless-regdb
    dosfstools e2fsprogs exfatprogs
    nfs-utils cifs-utils sshfs
    sudo vim nano git wget curl rsync openssh
    man-db man-pages texinfo
    zsh zsh-completions
    pipewire pipewire-alsa pipewire-pulse pipewire-jack wireplumber sof-firmware
    mesa vulkan-icd-loader xorg-xwayland
    snapper snap-pac grub-btrfs inotify-tools
    zram-generator reflector pacman-contrib firewalld
    bluez bluez-utils
    python terminus-font htop fastfetch smartmontools usbutils
    libnotify xdg-user-dirs
  )
  # kdialog powers the first-boot popup; xdg-user-dirs gives us a ~/Desktop
  # to drop the guide onto.
  [[ $DESKTOP != "min" ]] && pkgs+=( sddm plasma-meta konsole dolphin kate ark
                                     spectacle gwenview okular kdialog )
  (( ${#BROWSER_REPO[@]} )) && pkgs+=( "${BROWSER_REPO[@]}" )
  (( ${#UCODE_PKGS[@]} )) && pkgs+=( "${UCODE_PKGS[@]}" )
  (( ${#GPU_PKGS[@]}   )) && pkgs+=( "${GPU_PKGS[@]}" )
  (( ${#BUNDLE_PKGS[@]} )) && pkgs+=( "${BUNDLE_PKGS[@]}" )
  (( ${#EXTRA_PKGS[@]} )) && pkgs+=( "${EXTRA_PKGS[@]}" )

  # De-duplicate: a bundle may repeat something already in the base set.
  mapfile -t pkgs < <(printf '%s\n' "${pkgs[@]}" | awk '!seen[$0]++')

  # ── review / edit ──
  while :; do
    echo
    say "${B}Full package list — ${#pkgs[@]} packages${R}"
    printf '%s\n' "${pkgs[@]}" | sort | column -c 76 2>/dev/null \
      || printf '  %s\n' "${pkgs[@]}"
    echo
    (( ${#BROWSER_AUR[@]} )) && info "Queued for post-install (AUR): ${BROWSER_AUR[*]}"
    say "  ${B}a${R}) add    ${B}r${R}) remove    ${B}c${R}) continue"
    local act; ask act "Choose" "c"
    case ${act,,} in
      a) local add; ask_opt add "Packages to ADD"
         [[ -n $add ]] && { read -r -a _tmp <<<"$add"; pkgs+=( "${_tmp[@]}" ); } ;;
      r) local rm_; ask_opt rm_ "Packages to REMOVE"
         if [[ -n $rm_ ]]; then
           read -r -a _tmp <<<"$rm_"
           local keep=() p x drop
           for p in "${pkgs[@]}"; do
             drop=0
             for x in "${_tmp[@]}"; do [[ $p == "$x" ]] && drop=1; done
             (( drop )) || keep+=( "$p" )
           done
           pkgs=( "${keep[@]}" )
         fi ;;
      *) break ;;
    esac
  done

  info "Validating ${#pkgs[@]} package names against the repos…"
  pacman -Sy --noconfirm >/dev/null 2>&1 || true
  if ! pacman -Sp --print-format '%n' "${pkgs[@]}" >/dev/null 2>/tmp/pkgerr; then
    cat /tmp/pkgerr
    die "One or more package names did not resolve (see above)."
  fi
  ok "All package names valid"

  # snap-pac's pacman hook fires inside the chroot before any snapper config
  # exists, printing "fatal library error, lookup self". Harmless, but it looks
  # like a failure in the log. Disable the hook for the install transaction and
  # let the post-install script set snapper up properly.
  mkdir -p /mnt/etc/pacman.d/hooks
  ln -sf /dev/null /mnt/etc/pacman.d/hooks/05-snap-pac-pre.hook
  ln -sf /dev/null /mnt/etc/pacman.d/hooks/zz-snap-pac-post.hook

  pacstrap -K /mnt "${pkgs[@]}" || die "pacstrap failed."

  # Re-enable snap-pac now that the base system exists.
  rm -f /mnt/etc/pacman.d/hooks/05-snap-pac-pre.hook \
        /mnt/etc/pacman.d/hooks/zz-snap-pac-post.hook
  ok "Base system installed"
}

# ──────────────────────────────────────────────────────────────────────── fstab ──
do_fstab() {
  step "FSTAB"
  genfstab -U /mnt >> /mnt/etc/fstab

  # subvolid pins a NUMERIC subvolume. Rollback creates a new @ with a new
  # number — leave subvolid in and the rollback silently does nothing.
  sed -i 's/,subvolid=[0-9]\+//g' /mnt/etc/fstab

  # The key stick must never end up in fstab.
  sed -i "\|LABEL=${KEYLABEL}|d;\|LABEL=${DATALABEL}|d;\|/run/keymnt|d;\|/run/thdata|d" /mnt/etc/fstab

  grep -q 'subvolid' /mnt/etc/fstab && die "subvolid survived the strip — check /mnt/etc/fstab."
  ok "subvolid stripped"
  grep -q 'subvol=/@' /mnt/etc/fstab || die "No subvol= entries in fstab."
  grep -qE "${KEYLABEL}|${DATALABEL}" /mnt/etc/fstab && die "Key stick leaked into fstab."
  ok "fstab clean"
  grep -v '^#' /mnt/etc/fstab | grep -v '^$'
}

# ──────────────────────────────────────────────────────────────── chroot payload ──
do_chroot() {
  step "CONFIGURING THE INSTALLED SYSTEM"

  umask 077
  cat > /mnt/root/th.env <<ENV
HOSTNAME_='${HOSTNAME_}'
USERNAME_='${USERNAME_}'
TIMEZONE_='${TIMEZONE_}'
LOCALE_='${LOCALE_}'
KEYMAP_='${KEYMAP_}'
ROOT_UUID='${ROOT_UUID}'
KEYLABEL='${KEYLABEL}'
KEYFILE_NAME='${KEYFILE_NAME}'
GPU_KIND='${GPU_KIND}'
GRUB_TARGET='${GRUB_TARGET}'
EFI_STUB='${EFI_STUB}'
EFI_FALLBACK='${EFI_FALLBACK}'
DESKTOP='${DESKTOP}'
HIBERNATE='${HIBERNATE}'
SWAP_GB='${SWAP_GB}'
ROOT_PASS_B64='$(printf %s "$ROOT_PASS" | base64 -w0)'
USER_PASS_B64='$(printf %s "$USER_PASS" | base64 -w0)'
ENV
  chmod 600 /mnt/root/th.env

  cat > /mnt/root/th-chroot.sh <<'CHROOT'
#!/usr/bin/env bash
set -Eeuo pipefail
source /root/th.env

echo ":: timezone, locale, console"
ln -sf "/usr/share/zoneinfo/${TIMEZONE_}" /etc/localtime
hwclock --systohc || true   # no RTC in some VMs
sed -i "s/^#\(${LOCALE_}\)/\1/" /etc/locale.gen
locale-gen
printf 'LANG=%s\n' "$LOCALE_" > /etc/locale.conf
printf 'KEYMAP=%s\nFONT=ter-118b\n' "$KEYMAP_" > /etc/vconsole.conf

echo ":: hostname"
printf '%s\n' "$HOSTNAME_" > /etc/hostname
cat > /etc/hosts <<HOSTS
127.0.0.1   localhost
::1         localhost
127.0.1.1   ${HOSTNAME_}.localdomain ${HOSTNAME_}
HOSTS

echo ":: users"
ROOT_PASS=$(printf %s "$ROOT_PASS_B64" | base64 -d)
USER_PASS=$(printf %s "$USER_PASS_B64" | base64 -d)
printf 'root:%s\n' "$ROOT_PASS" | chpasswd
useradd -m -G wheel,audio,video,storage,input -s /bin/zsh "$USERNAME_"
printf '%s:%s\n' "$USERNAME_" "$USER_PASS" | chpasswd
printf '%%wheel ALL=(ALL:ALL) ALL\n' > /etc/sudoers.d/10-wheel
chmod 440 /etc/sudoers.d/10-wheel
visudo -c >/dev/null

echo ":: mkinitcpio"
# ext4        - the initramfs must MOUNT the key stick to read the keyfile.
#               This is the module people forget, and its absence looks
#               exactly like a wrong key.
# usb_storage - the USB stack itself; autodetect trims these out otherwise.
# uas, xhci_pci
MODS="ext4 btrfs usb_storage uas xhci_pci"
[[ $GPU_KIND == nvidia ]] && MODS="$MODS nvidia nvidia_modeset nvidia_uvm nvidia_drm"
sed -i "s|^MODULES=.*|MODULES=($MODS)|" /etc/mkinitcpio.conf
sed -i "s|^FILES=.*|FILES=()|" /etc/mkinitcpio.conf
# systemd (not udev) gives us sd-encrypt, the only hook that understands
# rd.luks.key=UUID=/path:LABEL=... ; sd-encrypt must come after block;
# grub-btrfs-overlayfs must be last so read-only snapshots can boot.
sed -i "s|^HOOKS=.*|HOOKS=(base systemd plymouth autodetect microcode modconf kms keyboard sd-vconsole block sd-encrypt filesystems fsck grub-btrfs-overlayfs)|" /etc/mkinitcpio.conf
grep -E '^(MODULES|FILES|HOOKS)=' /etc/mkinitcpio.conf

# No /etc/crypttab.initramfs in this design. The ArchWiki is explicit that
# rd.luks.* parameters and crypttab.initramfs conflict: when both are present,
# systemd activates ONLY the devices named on the kernel command line.
rm -f /etc/crypttab.initramfs

mkinitcpio -P

echo ":: verifying the initramfs can reach the key stick"
# Two subtleties here:
#  1. Never `pipeline | grep -q` under pipefail: grep exits at first match,
#     the producer takes SIGPIPE (141), and the check false-fails. List to a
#     file first, then grep the file.
#  2. A driver can be BUILT INTO the kernel instead of shipping as a .ko —
#     current Arch kernels build ext4 in. Built-in is better than a module;
#     check modules.builtin before declaring anything missing.
lsinitcpio -l /boot/initramfs-linux.img > /tmp/initrd-files.txt
has_feature() {  # has_feature <name-fragment, e.g. ext4 or usb-storage>
  grep -q "$1" /tmp/initrd-files.txt && return 0
  local mb
  for mb in /usr/lib/modules/*/modules.builtin; do
    grep -q "/$1.ko" "$mb" 2>/dev/null && return 0
  done
  return 1
}
if has_feature ext4; then
  echo "   ext4 available (module in image, or built into the kernel) - good"
else
  echo "FATAL: ext4 not in the initramfs and not built into the kernel"
  echo "       The initramfs cannot mount the key stick without it."
  exit 1
fi
if has_feature btrfs; then
  echo "   btrfs available - good"
else
  echo "FATAL: btrfs not in the initramfs and not built into the kernel."
  echo "       The root filesystem cannot be mounted without it."
  exit 1
fi
# Kernel module files use a hyphen: usb-storage.ko
if has_feature usb-storage || has_feature usb_storage; then
  echo "   usb storage support available - good"
else
  # Without USB storage the key stick is invisible in early boot: the machine
  # would brick on reboot. Better to stop here, where nothing is lost yet.
  echo "FATAL: usb_storage not found as a module or built-in."
  echo "       The initramfs would never see the key stick."
  exit 1
fi

RESUME_ARGS=""
if [[ $HIBERNATE == 1 ]]; then
  echo ":: swapfile for hibernation"
  # mkswapfile handles NODATACOW + no-compression itself (btrfs-progs >= 6.1).
  if btrfs filesystem mkswapfile --size "${SWAP_GB}g" /swap/swapfile \
     && swapon /swap/swapfile; then
    swapoff /swap/swapfile
    echo '/swap/swapfile none swap defaults 0 0' >> /etc/fstab
    RES_UUID=$(findmnt -no UUID -T /swap/swapfile || true)
    RES_OFF=$(btrfs inspect-internal map-swapfile -r /swap/swapfile || true)
    if [[ -n $RES_UUID && -n $RES_OFF ]]; then
      # With the systemd initramfs hook, resume= is honoured natively —
      # no extra 'resume' hook is needed.
      RESUME_ARGS=" resume=UUID=${RES_UUID} resume_offset=${RES_OFF}"
      echo "   swapfile ready: ${SWAP_GB}G, resume offset ${RES_OFF}"
    else
      echo "WARN: swapfile created but resume parameters could not be derived."
      echo "      Continuing WITHOUT hibernation support."
    fi
  else
    echo "WARN: swapfile creation or activation failed."
    echo "      Continuing WITHOUT hibernation - the install itself is fine."
    rm -f /swap/swapfile
  fi
fi

echo ":: grub"
# This is the configuration documented in systemd-cryptsetup-generator(8):
#   rd.luks.name=<uuid>=cryptroot        name the volume
#   rd.luks.key=<uuid>=/file:LABEL=X     mount LABEL=X, read /file off it
#   rd.luks.options=<uuid>=keyfile-timeout=15s
#      -> if the stick is absent, give up after 15s instead of hanging.
#         It then offers a passphrase prompt that CANNOT succeed, because no
#         passphrase keyslot exists. That is the demo.
CMD="rd.luks.name=${ROOT_UUID}=cryptroot"
CMD="$CMD rd.luks.key=${ROOT_UUID}=/${KEYFILE_NAME}:LABEL=${KEYLABEL}"
CMD="$CMD rd.luks.options=${ROOT_UUID}=keyfile-timeout=15s"
sed -i "s|^GRUB_CMDLINE_LINUX=.*|GRUB_CMDLINE_LINUX=\"${CMD}\"|" /etc/default/grub
sed -i "s|^GRUB_CMDLINE_LINUX_DEFAULT=.*|GRUB_CMDLINE_LINUX_DEFAULT=\"loglevel=3 quiet splash rd.udev.log_level=3 vt.global_cursor_default=0${RESUME_ARGS}\"|" /etc/default/grub
sed -i 's|^#\?GRUB_PRELOAD_MODULES=.*|GRUB_PRELOAD_MODULES="part_gpt part_msdos"|' /etc/default/grub
sed -i 's|^#\?GRUB_TIMEOUT=.*|GRUB_TIMEOUT=5|' /etc/default/grub
sed -i 's|^#\?GRUB_GFXMODE=.*|GRUB_GFXMODE=1920x1080,auto|' /etc/default/grub
grep '^GRUB_CMDLINE_LINUX=' /etc/default/grub

grub-install --target="$GRUB_TARGET" --efi-directory=/boot --bootloader-id=GRUB --recheck
# Belt and braces: also install to the removable-media fallback path.
# Some firmware forgets or mangles NVRAM entries; every firmware boots this path.
grub-install --target="$GRUB_TARGET" --efi-directory=/boot --removable
grub-mkconfig -o /boot/grub/grub.cfg

[[ -f "/boot/EFI/GRUB/${EFI_STUB}" ]] || { echo "FATAL: ${EFI_STUB} missing"; exit 1; }
[[ -f "/boot/EFI/BOOT/${EFI_FALLBACK}" ]] || echo "WARN: removable fallback ${EFI_FALLBACK} missing"
grep -q "rd.luks.key=${ROOT_UUID}" /boot/grub/grub.cfg \
  || { echo "FATAL: rd.luks.key missing from grub.cfg"; exit 1; }
grep -q "LABEL=${KEYLABEL}" /boot/grub/grub.cfg \
  || { echo "FATAL: key label missing from grub.cfg"; exit 1; }
grep -q 'subvolid' /boot/grub/grub.cfg && { echo "FATAL: subvolid in grub.cfg"; exit 1; }
grep -q 'rootflags=subvol=@' /boot/grub/grub.cfg || echo "WARN: rootflags=subvol=@ not found"
echo "   grub.cfg contains the full unlock line"

if pacman -Qq docker >/dev/null 2>&1; then
  # Deliberately NOT enabled: docker.sock is effectively root access, so that
  # is the user's call, not the installer's.
  usermod -aG docker "$USERNAME_" || true
  echo "   docker installed; enable it later with: systemctl enable --now docker"
fi

echo ":: services"
systemctl enable NetworkManager firewalld bluetooth fstrim.timer systemd-timesyncd >/dev/null
[[ $DESKTOP != min ]] && systemctl enable sddm >/dev/null

cat > /etc/systemd/zram-generator.conf <<'ZR'
[zram0]
zram-size = min(ram / 2, 8192)
compression-algorithm = zstd
ZR

# Keep 5 cached versions — the kernel-mismatch recovery after a rollback
# depends on the old kernel still being in the cache.
sed -i '/^#\?PACCACHE_ARGS=/d' /etc/conf.d/pacman-contrib 2>/dev/null || true
echo 'PACCACHE_ARGS="-k5"' >> /etc/conf.d/pacman-contrib
systemctl enable paccache.timer reflector.timer >/dev/null 2>&1 || true

echo ":: kernels present"
ls -1 /boot/vmlinuz-* /boot/initramfs-*.img
echo "CHROOT STAGE COMPLETE"
CHROOT

  chmod 700 /mnt/root/th-chroot.sh
  arch-chroot /mnt bash /root/th-chroot.sh || die "Configuration inside the chroot failed."

  # ── deliver the post-install script itself ────────────────────────────
  # The AUR queue is useless if the script that reads it never arrives, so
  # install it into the new system now: copy it if it is sitting next to this
  # installer, otherwise drop a launcher that fetches it on first run.
  PI_NOTE=""
  local pi_src="" d
  for d in "$(dirname "$(readlink -f "${BASH_SOURCE[0]}")")" "$PWD" /root; do
    [[ -f "$d/techheart-arch-postinstall.sh" ]] && { pi_src="$d/techheart-arch-postinstall.sh"; break; }
  done

  mkdir -p /mnt/usr/local/bin /mnt/root
  local PI_URL="${REPO_RAW}/techheart-arch-postinstall.sh"

  # If there is no local copy (e.g. `bash <(curl ...)`), fetch it NOW while the
  # network is definitely up, rather than hoping it works at first boot.
  if [[ -z $pi_src ]]; then
    info "No local post-install script; fetching it now…"
    if curl -fsSL --max-time 30 "$PI_URL" -o /tmp/th-postinstall.sh \
       && head -1 /tmp/th-postinstall.sh | grep -q '^#!' \
       && bash -n /tmp/th-postinstall.sh; then
      pi_src=/tmp/th-postinstall.sh
      ok "Post-install script downloaded and syntax-checked"
    else
      warn "Could not fetch it — a launcher will be installed instead."
    fi
  fi

  if [[ -n $pi_src ]]; then
    install -m 0755 "$pi_src" /mnt/usr/local/bin/techheart-postinstall
    install -m 0755 "$pi_src" /mnt/root/techheart-arch-postinstall.sh
    # Prove it actually landed and is runnable.
    [[ -x /mnt/usr/local/bin/techheart-postinstall ]] \
      || die "post-install script did not install correctly."
    arch-chroot /mnt bash -n /usr/local/bin/techheart-postinstall \
      || die "post-install script is corrupt inside the new system."
    ok "Post-install script installed and verified: techheart-postinstall"
    PI_NOTE="    ${DIM}(already installed — just type the command)${R}"
  else
    cat > /mnt/usr/local/bin/techheart-postinstall <<'LAUNCH'
#!/usr/bin/env bash
# Fetches and runs the TechHeart post-install script.
set -euo pipefail
URL="https://raw.githubusercontent.com/Paulie420/2027-arch_with_sauce/main/techheart-arch-postinstall.sh"
DEST="$HOME/techheart-arch-postinstall.sh"
echo ":: fetching $URL"
curl -fL "$URL" -o "$DEST" || { echo "Download failed. Check your network."; exit 1; }
head -1 "$DEST" | grep -q '^#!' || { echo "That did not look like a script."; exit 1; }
bash -n "$DEST" || { echo "Downloaded file is corrupt or truncated."; exit 1; }
chmod +x "$DEST"
exec "$DEST"
LAUNCH
    chmod 0755 /mnt/usr/local/bin/techheart-postinstall
    ok "Post-install launcher installed (will download on first run)"
    PI_NOTE="    ${DIM}(downloads itself on first run — needs network)${R}"
  fi

  # ── first-boot reminders ──────────────────────────────────────────────
  # The job: a user who just booted a fresh install must find out, without
  # hunting, that `techheart-postinstall` exists and needs running.
  #
  # The v3.0 attempt failed in the field and it is worth writing down why:
  # it put the banner in /etc/profile.d, which is sourced by LOGIN shells
  # only. Konsole opens a non-login shell, and this user's shell is zsh,
  # which never reads /etc/profile.d anyway. The banner could not have
  # appeared. The popup, meanwhile, depended on kdialog and failed silently.
  #
  # So: write to the files terminals ACTUALLY read, and make the desktop
  # reminder a real terminal window rather than a dialog that can be
  # dismissed into nothing.
  #
  #   1. /etc/motd                     console / TTY login
  #   2. /etc/zsh/zshrc                every interactive zsh  (the user shell)
  #   3. /etc/bash.bashrc              every interactive bash
  #   4. /etc/profile.d/               login shells, belt and braces
  #   5. /etc/xdg/autostart/           opens a terminal on the desktop
  #
  # All five read one marker file, so the post-install retires the lot.
  mkdir -p /mnt/etc/techheart

  cat > /mnt/etc/motd <<MOTD

  TechHeart Arch — FIRST STEPS (in order)
    1. Connect to the internet   (KDE tray icon, or: nmtui)
    2. techheart-postinstall     snapshots, rollback, themes, Hyprland
    3. cat /root/RECOVERY.txt    make a spare key stick — do this today

MOTD

  # One implementation, sourced from several places. Deliberately plain
  # POSIX printf so bash and zsh both run it identically — no arrays, no
  # `local`, no bashisms, and no function left defined in the user's shell.
  cat > /mnt/etc/techheart/firstrun-banner.sh <<'BANNER'
# TechHeart first-run banner. Prints, and does nothing else. Sourced by
# /etc/zsh/zshrc, /etc/bash.bashrc and /etc/profile.d/.
# Interactivity is tested with $- , not $PS1. $PS1 is not reliably present
# in a non-login bash even when it IS interactive, which made an earlier
# version of this banner print in zsh and stay silent in bash.
case $- in *i*)
if [ ! -f /etc/techheart/postinstall-done ] &&
   [ -x /usr/local/bin/techheart-postinstall ]; then
  printf '\n'
  printf '\033[38;2;251;146;60m  ╔════════════════════════════════════════════════════════════╗\033[0m\n'
  printf '\033[38;2;251;146;60m  ║\033[0m%-60s\033[38;2;251;146;60m║\033[0m\n' ""
  printf '\033[38;2;251;146;60m  ║\033[0m  \033[1m%-58s\033[0m\033[38;2;251;146;60m║\033[0m\n' "YOUR INSTALL IS NOT FINISHED YET"
  printf '\033[38;2;251;146;60m  ║\033[0m%-60s\033[38;2;251;146;60m║\033[0m\n' ""
  printf '\033[38;2;251;146;60m  ║\033[0m%-60s\033[38;2;251;146;60m║\033[0m\n' "  Connect to the internet, then run:"
  printf '\033[38;2;251;146;60m  ║\033[0m      \033[1;38;2;74;222;128m%-54s\033[0m\033[38;2;251;146;60m║\033[0m\n' "techheart-postinstall"
  printf '\033[38;2;251;146;60m  ║\033[0m%-60s\033[38;2;251;146;60m║\033[0m\n' ""
  printf '\033[38;2;251;146;60m  ║\033[0m%-60s\033[38;2;251;146;60m║\033[0m\n' "  Snapshots in the GRUB menu, rollback, themes, Hyprland."
  printf '\033[38;2;251;146;60m  ║\033[0m%-60s\033[38;2;251;146;60m║\033[0m\n' ""
  printf '\033[38;2;251;146;60m  ╚════════════════════════════════════════════════════════════╝\033[0m\n'
  printf '\n'
fi
;; esac
BANNER
  chmod 644 /mnt/etc/techheart/firstrun-banner.sh

  # zsh reads /etc/zsh/zshrc for every INTERACTIVE shell, login or not.
  # That is the one that makes Konsole show the banner.
  mkdir -p /mnt/etc/zsh
  printf '\n# TechHeart first-run reminder\n[ -r /etc/techheart/firstrun-banner.sh ] && . /etc/techheart/firstrun-banner.sh\n' \
    >> /mnt/etc/zsh/zshrc

  # Same for bash. Appending to a packaged file means a .pacnew on the next
  # bash upgrade; that is a one-line merge and worth it for a reminder that
  # actually appears.
  printf '\n# TechHeart first-run reminder\n[ -r /etc/techheart/firstrun-banner.sh ] && . /etc/techheart/firstrun-banner.sh\n' \
    >> /mnt/etc/bash.bashrc

  printf '[ -r /etc/techheart/firstrun-banner.sh ] && . /etc/techheart/firstrun-banner.sh\n' \
    > /mnt/etc/profile.d/techheart-firstrun.sh
  chmod 644 /mnt/etc/profile.d/techheart-firstrun.sh

  # ── the desktop-side reminder ─────────────────────────────────────────
  # A terminal window that opens by itself. No notification daemon, no
  # kdialog, nothing that can be dismissed into silence.
  cat > /mnt/usr/local/bin/techheart-firstrun <<'FIRSTRUN'
#!/usr/bin/env bash
# The welcome screen shown in a terminal on first desktop login.
# Explains what is left to do and offers to do it now.
set -uo pipefail

[[ -f /etc/techheart/postinstall-done ]] && exit 0
[[ -x /usr/local/bin/techheart-postinstall ]] || exit 0

C=$'\e[38;2;34;211;238m'; O=$'\e[38;2;251;146;60m'
G=$'\e[38;2;74;222;128m'; Y=$'\e[38;2;250;204;21m'
D=$'\e[2m'; B=$'\e[1m'; R=$'\e[0m'

clear 2>/dev/null || true
cat <<BANNER

${C}  ████████╗███████╗ ██████╗██╗  ██╗██╗  ██╗███████╗ █████╗ ██████╗ ████████╗
  ╚══██╔══╝██╔════╝██╔════╝██║  ██║██║  ██║██╔════╝██╔══██╗██╔══██╗╚══██╔══╝
     ██║   █████╗  ██║     ███████║███████║█████╗  ███████║██████╔╝   ██║
     ██║   ███████╗╚██████╗██║  ██║██║  ██║███████╗██║  ██║██║  ██║   ██║
     ╚═╝   ╚══════╝ ╚═════╝╚═╝  ╚═╝╚═╝  ╚═╝╚══════╝╚═╝  ╚═╝╚═╝  ╚═╝   ╚═╝${R}

  ${G}${B}Welcome to your new Arch install.${R}

  ${Y}${B}One step left.${R} The installer built the system. A second script
  finishes it off:

    · Btrfs snapshots, bootable from the GRUB menu
    · one-command rollback, plus a GUI for it
    · the boot splash, the GRUB theme, the login screen theme
    · desktop theming and wallpapers
    · Hyprland, if you asked for it
    · any browsers you picked that had to be built from the AUR

  ${D}Without it you have KDE and no safety net.${R}

BANNER

if ping -c1 -W3 archlinux.org >/dev/null 2>&1; then
  printf '  %s✔%s You are online.\n\n' "$G" "$R"
  ONLINE=1
else
  printf '  %s▲  You are not online yet.%s\n' "$Y" "$R"
  printf '  %sThe post-install downloads packages, so connect first:%s\n' "$D" "$R"
  printf '  %sclick the network icon in the system tray, or run: nmtui%s\n\n' "$D" "$R"
  ONLINE=0
fi

printf '  Run it now?  %s[Y/n]%s ' "$D" "$R"
read -r ans
ans=${ans:-Y}

if [[ $ans =~ ^[Yy] ]]; then
  if (( ! ONLINE )); then
    printf '\n  %sStill offline — it will stop and tell you so. Connect first.%s\n' "$Y" "$R"
  fi
  printf '\n'
  techheart-postinstall
else
  cat <<LATER

  ${D}No problem.${R} When you are ready, open a terminal and run:

      ${G}${B}techheart-postinstall${R}

  ${D}This reminder will keep appearing until you have run it once.${R}
  ${D}The full guide is on your desktop: TechHeart-Arch-Guide.pdf${R}

LATER
fi

printf '  %sPress Enter to close this window…%s ' "$D" "$R"
read -r _
FIRSTRUN
  chmod 0755 /mnt/usr/local/bin/techheart-firstrun

  cat > /mnt/usr/local/bin/techheart-firstrun-launch <<'LAUNCHER'
#!/usr/bin/env bash
# Opens techheart-firstrun in whatever terminal this machine has.
# Logs what it did, because a first-boot reminder that fails silently is
# worse than none at all — that is exactly how v3.0 went wrong.
set -uo pipefail

LOGF="${XDG_CACHE_HOME:-$HOME/.cache}/techheart-firstrun.log"
mkdir -p "$(dirname "$LOGF")" 2>/dev/null || true
log() { printf '%s  %s\n' "$(date -u +%FT%TZ)" "$*" >> "$LOGF" 2>/dev/null || true; }

[[ -f /etc/techheart/postinstall-done ]] && { log "marker present, nothing to do"; exit 0; }
[[ -x /usr/local/bin/techheart-firstrun ]] || { log "firstrun script missing"; exit 0; }

# Let the panel and the tray settle, or the window opens behind the splash.
sleep 10

for t in konsole kitty alacritty foot wezterm gnome-terminal xfce4-terminal xterm; do
  command -v "$t" >/dev/null 2>&1 || continue
  log "opening in $t"
  case $t in
    gnome-terminal) exec "$t" -- /usr/local/bin/techheart-firstrun ;;
    *)              exec "$t" -e /usr/local/bin/techheart-firstrun ;;
  esac
done

# No terminal at all. Fall back to a notification rather than giving up.
log "no terminal emulator found"
if command -v kdialog >/dev/null 2>&1; then
  kdialog --title "TechHeart Arch" \
          --msgbox "Your install is not finished.\n\nOpen a terminal and run:\n\n    techheart-postinstall"
elif command -v notify-send >/dev/null 2>&1; then
  notify-send -u critical -t 60000 "TechHeart Arch — one step left" \
    "Open a terminal and run:  techheart-postinstall"
fi
exit 0
LAUNCHER
  chmod 0755 /mnt/usr/local/bin/techheart-firstrun-launch

  mkdir -p /mnt/etc/xdg/autostart
  cat > /mnt/etc/xdg/autostart/techheart-firstrun.desktop <<'AUTO'
[Desktop Entry]
Type=Application
Name=TechHeart — finish setting up
Comment=Opens the TechHeart post-install welcome screen on first boot
Exec=/usr/local/bin/techheart-firstrun-launch
Icon=system-software-install
Terminal=false
X-GNOME-Autostart-enabled=true
NoDisplay=false
AUTO
  chmod 644 /mnt/etc/xdg/autostart/techheart-firstrun.desktop

  # Prove the pieces are actually there and runnable before claiming success.
  for f in /mnt/usr/local/bin/techheart-firstrun \
           /mnt/usr/local/bin/techheart-firstrun-launch; do
    [[ -x $f ]] || die "${f#/mnt} was not installed correctly."
    arch-chroot /mnt bash -n "${f#/mnt}" || die "${f#/mnt} is corrupt."
  done
  grep -q firstrun-banner /mnt/etc/zsh/zshrc   || warn "zsh banner hook missing."
  grep -q firstrun-banner /mnt/etc/bash.bashrc || warn "bash banner hook missing."
  ok "First-boot reminders installed (terminal window + banner in every shell)"

  # Persist install-time choices so the post-install script can act on them.
  mkdir -p /mnt/etc/techheart
  cat > /mnt/etc/techheart/config <<CFG
DESKTOP=${DESKTOP}
GPU_KIND=${GPU_KIND}
KEYLABEL=${KEYLABEL}
DATALABEL=${DATALABEL}
HIBERNATE=${HIBERNATE}
VERSION=${VERSION}
USERNAME_=${USERNAME_}
# Browsers chosen during installation. The repo ones are already installed;
# the AUR ones are in aur-queue and the post-install builds them without
# asking again — you already answered that question once.
BROWSER_REPO="${BROWSER_REPO[*]-}"
BROWSER_AUR="${BROWSER_AUR[*]-}"
CFG
  chmod 644 /mnt/etc/techheart/config

  # Hand the AUR queue to the post-install script.
  if (( ${#BROWSER_AUR[@]} )); then
    mkdir -p /mnt/etc/techheart
    printf '%s\n' "${BROWSER_AUR[@]}" > /mnt/etc/techheart/aur-queue
    chmod 644 /mnt/etc/techheart/aur-queue
    ok "Queued for post-install: ${BROWSER_AUR[*]}"
  fi

  # ── the guide, on the desktop, before the user needs it ────────────────
  # Fetched now, while the ISO's network is definitely up, rather than left
  # as a link the user has to go and find on a machine that may not have
  # Wi-Fi yet. A local copy next to the installer wins over the download.
  if (( TH_PDF )); then
    local udir="/mnt/home/${USERNAME_}/Desktop"
    mkdir -p "$udir"
    local got=0 gsrc="" gd
    for gd in "$(dirname "$(readlink -f "${BASH_SOURCE[0]}")")" "$PWD" /root; do
      [[ -f "$gd/TechHeart-Arch-Guide.pdf" ]] && { gsrc="$gd/TechHeart-Arch-Guide.pdf"; break; }
    done
    if [[ -n $gsrc ]]; then
      cp "$gsrc" "$udir/TechHeart-Arch-Guide.pdf" && got=1
    elif curl -fsSL --max-time 60 "${REPO_RAW}/docs/TechHeart-Arch-Guide.pdf" \
           -o "$udir/TechHeart-Arch-Guide.pdf" 2>/dev/null; then
      # A 404 page saved as .pdf is worse than no file: check the magic bytes.
      if [[ $(head -c4 "$udir/TechHeart-Arch-Guide.pdf") == "%PDF" ]]; then got=1
      else rm -f "$udir/TechHeart-Arch-Guide.pdf"; fi
    fi
    if (( got )); then
      ok "Guide saved to the desktop: TechHeart-Arch-Guide.pdf"
    else
      warn "Could not fetch the PDF guide — read it at ${REPO_URL}"
    fi
    # Whether or not the PDF arrived, leave a link that always works.
    cat > "$udir/TechHeart-Arch.desktop" <<DESK
[Desktop Entry]
Type=Link
Name=TechHeart Arch — docs & updates
URL=${REPO_URL}
Icon=text-html
DESK
    chmod 644 "$udir"/* 2>/dev/null || true
    # Files created here are owned by the ISO's root; the new user's UID is
    # what matters, so hand the whole directory over inside the chroot.
    arch-chroot /mnt chown -R "${USERNAME_}:${USERNAME_}" "/home/${USERNAME_}/Desktop" 2>/dev/null || true
  fi

  shred -u /mnt/root/th.env 2>/dev/null || rm -f /mnt/root/th.env
  rm -f /mnt/root/th-chroot.sh
  ok "Installed system configured"
}

# ────────────────────────────────────────────────────────────────── wi-fi carry ──
# The ISO connects with iwctl, which writes credentials to /var/lib/iwd. The
# installed system runs NetworkManager, which reads a different format from a
# different directory — so a fresh install normally boots with no Wi-Fi, and
# the post-install script (which needs the network) cannot run.
#
# This translates whatever iwd learned into NetworkManager keyfiles, so the
# machine rejoins the same network on first boot with nothing to configure.
#
# iwd file names encode the SSID: plain text when it is "clean", otherwise
# =<hex>=.psk. Both are handled.
do_wifi() {
  step "WI-FI CARRY-OVER"

  local -a profiles=()
  shopt -s nullglob
  profiles=(/var/lib/iwd/*.psk /var/lib/iwd/*.open)
  shopt -u nullglob

  if (( ! ${#profiles[@]} )); then
    info "No saved Wi-Fi on this ISO (ethernet, or you never used iwctl)."
    info "NetworkManager will be waiting on the desktop either way."
    return 0
  fi

  mkdir -p /mnt/etc/NetworkManager/system-connections
  local f base ssid ext psk pass secret uuid made=0

  for f in "${profiles[@]}"; do
    base=${f##*/}; ext=${base##*.}; base=${base%.*}

    # =<hex>= is iwd's escape for SSIDs that are not plain printable ASCII.
    if [[ $base =~ ^=([0-9a-fA-F]+)=$ ]]; then
      local esc; esc=$(sed 's/../\\x&/g' <<<"${BASH_REMATCH[1]}")
      # shellcheck disable=SC2059  # the format string IS the data here
      ssid=$(printf "$esc")
      [[ -n $ssid ]] || { warn "Could not decode an SSID from ${base} — skipping."; continue; }
    else
      ssid=$base
    fi

    uuid=$(cat /proc/sys/kernel/random/uuid)
    # The SSID goes into the file verbatim, but not into the file NAME: a
    # slash in an SSID is legal and would send this write somewhere else
    # entirely. NetworkManager does not care what the file is called.
    local safe=${ssid//[^A-Za-z0-9._-]/_}
    local dest="/mnt/etc/NetworkManager/system-connections/${safe:-wifi}.nmconnection"

    if [[ $ext == open ]]; then
      cat > "$dest" <<NMOPEN
[connection]
id=${ssid}
uuid=${uuid}
type=wifi
autoconnect=true

[wifi]
mode=infrastructure
ssid=${ssid}

[ipv4]
method=auto

[ipv6]
method=auto
addr-gen-mode=default
NMOPEN
    else
      # Prefer the plaintext passphrase when iwd kept one; otherwise hand
      # NetworkManager the 64-hex-digit pre-shared key, which it accepts
      # verbatim in the same field.
      pass=$(sed -n 's/^Passphrase=//p'    "$f" | head -1)
      psk=$( sed -n 's/^PreSharedKey=//p'  "$f" | head -1)
      secret=${pass:-$psk}
      if [[ -z $secret ]]; then
        warn "No usable key in ${base} (enterprise/802.1x?) — skipping."
        continue
      fi
      cat > "$dest" <<NMPSK
[connection]
id=${ssid}
uuid=${uuid}
type=wifi
autoconnect=true

[wifi]
mode=infrastructure
ssid=${ssid}

[wifi-security]
key-mgmt=wpa-psk
psk=${secret}

[ipv4]
method=auto

[ipv6]
method=auto
addr-gen-mode=default
NMPSK
    fi

    # NetworkManager refuses to load a connection file that anyone but root
    # can read, and refuses silently enough that people chase it for hours.
    chmod 600 "$dest"
    chown root:root "$dest" 2>/dev/null || true
    made=$((made+1))
    ok "Carried over: ${B}${ssid}${R}"
  done

  if (( made )); then
    ok "${made} Wi-Fi network(s) will reconnect automatically on first boot"
    info "The passphrase is stored root-only at /etc/NetworkManager/system-connections."
    info "Remove one later with:  sudo nmcli connection delete '<name>'"
  else
    warn "Nothing could be carried over — connect on the desktop after boot."
  fi
  return 0
}

# ──────────────────────────────────────────────────────────────────────── finish ──
do_finish() {
  step "FINAL VERIFICATION"

  local slots
  slots=$(cryptsetup luksDump "$LUKSPART" | grep -cE '^[[:space:]]+[0-9]+: luks2' || true)
  [[ $slots -eq 1 ]] && ok "Root keyslots: 1" || warn "Root keyslots: $slots (expected 1)"

  grep -q subvolid /mnt/etc/fstab && warn "subvolid present in fstab!" || ok "fstab clean"
  [[ -f "/mnt/boot/EFI/GRUB/${EFI_STUB}" ]] && ok "Bootloader installed" || warn "${EFI_STUB} missing"
  grep -q "LABEL=${KEYLABEL}" /mnt/boot/grub/grub.cfg && ok "Unlock line present in grub.cfg" \
                                                      || warn "Unlock line MISSING from grub.cfg"

  # The post-install handoff: if any of this is missing the user boots into a
  # system that cannot finish setting itself up.
  [[ -x /mnt/usr/local/bin/techheart-postinstall ]] \
    && ok "techheart-postinstall present in \$PATH" \
    || warn "techheart-postinstall MISSING — copy it manually after boot"
  [[ -f /mnt/etc/techheart/config ]] && ok "Install choices handed to post-install" \
                                     || warn "config handoff missing"
  if [[ -s /mnt/etc/techheart/aur-queue ]]; then
    ok "AUR queue: $(tr '\n' ' ' < /mnt/etc/techheart/aur-queue)"
  fi

  # Save a recovery card the user can photograph.
  cat > /mnt/root/RECOVERY.txt <<REC
TechHeart Arch — recovery card                 $(date -u +%F' '%T) UTC

  internal disk   ${DISK}      ${DISK_MODEL}
    by-id         ${DISK_BYID}
    ESP           ${ESP}
    root LUKS     ${LUKSPART}   UUID ${ROOT_UUID}

  key stick       ${USB}       ${USB_MODEL}
    by-id         ${USB_BYID}
    key partition ${KEYPART}   ext4, LABEL=${KEYLABEL}
    keyfile       /${KEYFILE_NAME}   (4096 bytes)
    data partition${DATAPART:+ ${DATAPART}   ext4, LABEL=${DATALABEL}  (logs, this file)}

  ── MAKE A SPARE STICK TODAY ────────────────────────────────────────────
  The initramfs finds the key by LABEL, so ANY stick labelled ${KEYLABEL}
  carrying this file will boot the machine. No config changes needed.

    sgdisk --zap-all /dev/sdX
    sgdisk -n 1:0:+128M -t 1:8300 /dev/sdX
    mkfs.ext4 -L ${KEYLABEL} /dev/sdX1
    mkdir -p /mnt/new /mnt/old
    mount /dev/sdX1 /mnt/new && mount ${KEYPART} /mnt/old
    cp /mnt/old/${KEYFILE_NAME} /mnt/new/ && chmod 600 /mnt/new/${KEYFILE_NAME}
    umount /mnt/new /mnt/old

  Never plug two ${KEYLABEL} sticks in at once (ambiguous label).

  ── ENCRYPTED OFFSITE COPY ──────────────────────────────────────────────
    gpg --symmetric --cipher-algo AES256 -o ~/key.gpg /path/to/${KEYFILE_NAME}

  ── LUKS HEADER BACKUP ──────────────────────────────────────────────────
    cryptsetup luksHeaderBackup ${LUKSPART} --header-backup-file ~/hdr.img
    gpg --symmetric --cipher-algo AES256 ~/hdr.img && shred -u ~/hdr.img

  ── EMERGENCY ACCESS FROM AN ARCH ISO ───────────────────────────────────
    mkdir -p /k && mount ${KEYPART} /k
    cryptsetup open --key-file /k/${KEYFILE_NAME} ${LUKSPART} cryptroot
    mount -o subvol=@ /dev/mapper/cryptroot /mnt
    mount ${ESP} /mnt/boot
    arch-chroot /mnt

  WARNING: lose every copy of the keyfile and the data is gone. Permanently.
           There is no passphrase. That is the design.
REC
  chmod 600 /mnt/root/RECOVERY.txt
  ok "Recovery card saved to /root/RECOVERY.txt"

  cp "$LOG" /mnt/root/techheart-install.log 2>/dev/null || true

  # ── stash a copy on the stick, where you can read it from any machine ──
  if (( HAVE_DATA )) && [[ -b $DATAPART ]]; then
    mkdir -p /run/thdata
    if mount "$DATAPART" /run/thdata 2>/dev/null; then
      mkdir -p /run/thdata/techheart
      cp "$LOG"                  "/run/thdata/techheart/install-$(date +%Y%m%d-%H%M%S).log" 2>/dev/null || true
      cp /mnt/root/RECOVERY.txt  /run/thdata/techheart/RECOVERY.txt 2>/dev/null || true
      cat > /run/thdata/README.txt <<'RDM'
TechHeart Arch — key stick

  Partition 1 (THKEY)   the unlock key. Do not modify or reformat.
  Partition 2 (THDATA)  this one. Logs and the recovery card.

  techheart/RECOVERY.txt   how to make a spare stick, back up the LUKS
                           header, and chroot in from a live ISO.
  techheart/install-*.log  full transcript of the installation.
  techheart/postinstall-*.log  written by the post-install script.

  Losing every copy of partition 1 means losing the data on the machine.
  Permanently. Make a spare today — RECOVERY.txt tells you how.
RDM
      sync
      umount /run/thdata || true
      ok "Logs + recovery card copied to the ${DATALABEL} partition"
    else
      warn "Could not mount ${DATAPART}; logs stayed on the installed system only."
    fi
  fi

  umount /run/keymnt 2>/dev/null || true

  step "DONE"
  TH_OPEN=0

  # ── page 1 of 6 ──
  cat <<FIN

  ${GN}${B}Installation complete.${R}

  ${B}Before you reboot${R}
    Leave the key stick plugged in. Boot is SILENT:
      GRUB  ->  splash  ->  login.  No typing at all.
FIN
  more

  # ── page 2 of 6 ──
  cat <<FIN
  ${B}What you just built, and how it works${R}

    ${B}The disk has exactly one keyslot.${R} luksFormat was handed only the
    keyfile, so no passphrase keyslot was ever created. There is no
    password that opens this disk — not a forgotten one, not a weak
    one. None exists.

    ${B}The key is 4096 random bytes${R} in /${KEYFILE_NAME} on the stick's
    ext4 partition, labelled ${KEYLABEL}.

    ${B}The initramfs fetches it by LABEL, not by device.${R} One line on the
    kernel command line does the whole job:
      ${DIM}rd.luks.key=<uuid>=/${KEYFILE_NAME}:LABEL=${KEYLABEL}${R}
    The ${B}:LABEL=${R} suffix tells systemd to mount that filesystem first,
    read the key off it, unlock, and carry on. Straight out of
    systemd-cryptsetup-generator(8).

    ${B}Because it matches on the LABEL, spares are trivial.${R} Any stick
    labelled ${KEYLABEL} carrying that file boots this machine. Nothing
    to reconfigure. Make one today — /root/RECOVERY.txt has the
    four commands.
FIN
  more

  # ── page 3 of 6 ──
  cat <<FIN
  ${B}And when the stick is not there${R}

    The initramfs waits 15 seconds for a filesystem labelled ${KEYLABEL}
    to appear, then gives up and offers a passphrase prompt. That
    prompt is a formality — there is no passphrase keyslot behind it,
    so nothing typed there can ever succeed. It fails closed.

    ${B}Btrfs snapshots, and where to find them.${R} Root is Btrfs with
    subvolumes @ @home @snapshots @log @cache. After the post-install
    runs, every pacman transaction takes an automatic before/after
    snapshot, and they show up in ${B}three${R} places:
      · the ${B}GRUB menu${R} — a submenu called "TechHeart Snapshots",
        near the bottom. Booting one is a read-only test drive.
      · the ${B}CLI${R} — snapper list, then sudo snapper-rollback <N>
      · a ${B}GUI${R} — Btrfs Assistant, in your application menu
FIN
  more

  # ── page 4 of 6 ──
  cat <<FIN
  ${B}${YL}What the key stick does NOT do${R}
    Once booted, the disk key lives in kernel memory. Removing the stick
    does ${B}nothing${R} to a running machine — it stays fully decrypted
    through screen locks, user switches and suspend-to-RAM.

    The stick is required to ${B}start${R} the system, not to keep it secure
    while it runs. To actually protect the data, ${B}power the machine off${R}
    (or hibernate — that writes the key out to encrypted swap and needs
    the stick again to resume).
FIN
  more

  # ── page 5 of 6 ──
  cat <<FIN
  ${RD}${B}╔══════════════════════════════════════════════════════════╗${R}
  ${RD}${B}║         THE INSTALL IS NOT FINISHED YET                  ║${R}
  ${RD}${B}╚══════════════════════════════════════════════════════════╝${R}

  After first boot, log in and do these two things ${B}in order${R}:

    ${B}1.${R} ${B}Connect to the internet.${R}
       ${DIM}Wi-Fi: click the network icon in KDE's system tray,${R}
       ${DIM}or in a terminal run:  nmtui${R}

    ${B}2.${R} Open a terminal (Konsole) and run:

          ${GN}${B}techheart-postinstall${R}

    ${DIM}Without it you get KDE and nothing else: no Hyprland, no themes,${R}
    ${DIM}no snapshots in the GRUB menu, no rollback tooling, no AUR apps.${R}
    ${DIM}Run it as YOUR user, not root.${R}
${PI_NOTE}
  ${DIM}You will be reminded: a popup a few seconds into the desktop, and a${R}
  ${DIM}banner in every terminal, until the post-install has been run once.${R}
FIN
  more

  # ── page 6 of 6 ──
  cat <<FIN
  ${B}Also${R}
    - Make a spare key stick — see /root/RECOVERY.txt
      ${DIM}(also on the stick's ${DATALABEL} partition, readable anywhere)${R}
    - The full guide is on your desktop: TechHeart-Arch-Guide.pdf
      ${DIM}${REPO_URL}${R}

  ${DIM}Log: /root/techheart-install.log${R}

FIN
  more

  say "${B}How would you like to finish?${R}"
  echo
  say "   ${B}1${R})  ${GN}Power off${R} ${DIM}(recommended)${R}"
  info "      Then physically remove the Arch installer stick, leave the KEY"
  info "      stick in, and press the power button. A cold start proves the"
  info "      machine boots from its own disk with nothing but the key."
  echo
  say "   ${B}2${R})  Reboot now"
  info "      You must pull the installer stick during POST or the firmware"
  info "      may boot the ISO again instead of your new system."
  echo
  say "   ${B}3${R})  Stay here ${DIM}(leave everything mounted)${R}"
  echo
  local r; ask r "Choose 1-3" "1"

  case $r in
    1|2)
      umount -R /mnt 2>/dev/null || warn "umount had trouble — check before powering down."
      umount /run/keymnt 2>/dev/null || true
      cryptsetup close cryptroot 2>/dev/null || true
      ok "Filesystems unmounted, mappings closed"
      echo
      if [[ $r == 1 ]]; then
        printf '%s\n' "  ${OR}${B}┌──────────────────────────────────────────────────┐${R}"
        printf '%s\n' "  ${OR}${B}│  REMOVE THE ARCH INSTALLER STICK                 │${R}"
        printf '%s\n' "  ${OR}${B}│  LEAVE THE ${KEYLABEL} KEY STICK PLUGGED IN            │${R}"
        printf '%s\n' "  ${OR}${B}└──────────────────────────────────────────────────┘${R}"
        echo
        say "Powering off in 5 seconds…"
        sleep 5
        # From here on nothing may abort: disarm the ERR trap and fall back
        # through every shutdown method. A bare `systemctl poweroff` returning
        # nonzero used to trip the trap and dump the user to a root prompt.
        trap - ERR
        sync
        systemctl poweroff 2>/dev/null \
          || poweroff -f 2>/dev/null \
          || { echo o > /proc/sysrq-trigger; } 2>/dev/null \
          || { warn "Automatic poweroff failed — type: poweroff -f"; exit 0; }
      else
        warn "Pull the INSTALLER stick as soon as the screen blanks."
        warn "Keep the ${KEYLABEL} key stick in."
        say "Rebooting in 8 seconds…"
        sleep 8
        trap - ERR
        sync
        systemctl reboot 2>/dev/null \
          || reboot -f 2>/dev/null \
          || { echo b > /proc/sysrq-trigger; } 2>/dev/null \
          || { warn "Automatic reboot failed — type: reboot -f"; exit 0; }
      fi
      ;;
    *)
      say "Left mounted at /mnt. When you are ready:"
      info "umount -R /mnt && cryptsetup close cryptroot && poweroff"
      info "Then remove the installer stick and power on with the key stick in."
      ;;
  esac
}

# ────────────────────────────────────────────────────────────────────────── main ──
main() {
  banner
  cat <<'INTRO'
  This installs Arch Linux with an encrypted root that can ONLY be unlocked
  by a keyfile on a USB stick.

    · Root gets exactly ONE keyslot, and it is that keyfile.
    · No passphrase will ever open the disk — no such keyslot exists.
    · Stick in  -> silent boot, no typing.
    · Stick out -> no key -> no boot.

  Also: Btrfs subvolumes with bootable snapshots, an LTS fallback kernel,
  zram, firewalld, and your choice of desktop.

  You will be asked everything up front, shown a summary, and nothing is
  written until you type ERASE.

INTRO
  if (( TH_YES )); then
    printf '%s\n' "  ${GN}${B}--defaults is on.${R} Every question that has a sensible default is"
    printf '%s\n' "  answered for you. You still pick the two disks, the username and the"
    printf '%s\n' "  passwords, and you still type ERASE before anything is written."
  else
    printf '%s\n' "  ${DIM}In a hurry? Re-run with ${R}${B}-y${R}${DIM} (or --defaults) to take the default"
    printf '%s\n' "  ${DIM}answer to every question. Full flag list: ${R}${B}--help${R}"
  fi
  echo
  pause
  preflight
  select_devices
  gather_config
  show_summary
  do_partition
  do_crypto
  do_btrfs
  do_pacstrap
  do_fstab
  do_chroot
  do_wifi
  do_finish
}

main "$@"
