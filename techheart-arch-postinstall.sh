#!/usr/bin/env bash
#
#  TechHeart — Arch with extra sauce : POST-INSTALL
#
#  Run this from your new desktop, as your normal user, after first boot.
#  Sets up: snapper + snap-pac + grub-btrfs (bootable snapshots in the GRUB
#  menu), one-command rollback, a Plymouth boot splash, the DedSec GRUB
#  theme, an SDDM login theme, KDE theming + wallpapers, and a choice of
#  the ML4W Hyprland desktop alongside KDE.
#
#  Every stage is optional and re-runnable.
#
#  There are no command-line flags. Everything is asked on screen, which is
#  the only thing that works reliably when the script arrives through a pipe.
#
#  techheart.life   |   TechHeart OUT!
#
set -Eeuo pipefail

VERSION="3.0"
REPO_URL="https://github.com/Paulie420/2027-arch_with_sauce"
LOG="$HOME/techheart-postinstall.log"

# Colour goes to the screen; the log gets a clean, greppable copy.
# Capture TTY state BEFORE the redirect: tee makes stdout a pipe, so a later
# `[[ -t 1 ]]` is always false and colour would silently disable itself.
TH_TTY=0
[[ -t 1 ]] && TH_TTY=1

exec > >(tee >(sed -u 's/\x1b\[[0-9;]*[mK]//g' >> "$LOG")) 2>&1

# Prompts read from the real terminal so `curl ... | bash` still works.
# Tried in a subshell first: /dev/tty can pass -r and still fail to open when
# there is no controlling terminal, and a failed exec under `set -e` would
# kill the script before it could explain itself.
if [[ -r /dev/tty ]] && (exec 3</dev/tty) 2>/dev/null; then
  exec 3</dev/tty
elif [[ -t 0 ]]; then
  exec 3<&0
else
  # Piped with no controlling terminal: the first prompt would eat the rest
  # of this script. Stop here, where the message still makes sense.
  echo "This script needs a terminal to ask questions on, and there is none." >&2
  echo "Run it from a real terminal:  techheart-postinstall" >&2
  exit 1
fi

TH_COLOR=$TH_TTY
[[ -n ${NO_COLOR:-} ]] && TH_COLOR=0
case ${TERM:-} in dumb) TH_COLOR=0 ;; esac

if (( TH_COLOR )); then
  B=$'\e[1m'; DIM=$'\e[2m'; R=$'\e[0m'
  CY=$'\e[38;2;34;211;238m'; OR=$'\e[38;2;251;146;60m'
  RD=$'\e[38;2;244;63;94m';  GN=$'\e[38;2;74;222;128m'
  YL=$'\e[38;2;250;204;21m'; GY=$'\e[38;2;110;110;130m'
else
  B=""; DIM=""; R=""; CY=""; OR=""; RD=""; GN=""; YL=""; GY=""
fi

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
'   ██████╗  ██████╗ ███████╗████████╗    ██╗███╗   ██╗███████╗████████╗ █████╗ ██╗     ██╗     '
'   ██╔══██╗██╔═══██╗██╔════╝╚══██╔══╝    ██║████╗  ██║██╔════╝╚══██╔══╝██╔══██╗██║     ██║     '
'   ██████╔╝██║   ██║███████╗   ██║       ██║██╔██╗ ██║███████╗   ██║   ███████║██║     ██║     '
'   ██╔═══╝ ██║   ██║╚════██║   ██║       ██║██║╚██╗██║╚════██║   ██║   ██╔══██║██║     ██║     '
'   ██║     ╚██████╔╝███████║   ██║       ██║██║ ╚████║███████║   ██║   ██║  ██║███████╗███████╗'
'   ╚═╝      ╚═════╝ ╚══════╝   ╚═╝       ╚═╝╚═╝  ╚═══╝╚══════╝   ╚═╝   ╚═╝  ╚═╝╚══════╝╚══════╝'
)

# Choices made during installation, if the installer left them.
DESKTOP=""
# shellcheck disable=SC1091,SC2034  # optional file; sets DESKTOP/GPU_KIND/etc.
[[ -r /etc/techheart/config ]] && . /etc/techheart/config

banner() {
  clear 2>/dev/null || true
  local cols=${COLUMNS:-$(tput cols 2>/dev/null || echo 80)}
  echo
  if (( cols >= 98 )); then
    vblend TH_ART 251 146 60 192 132 252
  else
    blend "  ═══  T E C H H E A R T   ·   P O S T - I N S T A L L  ═══" 251 146 60 192 132 252
  fi
  echo
  blend "     snapshots · rollback · plymouth · grub · catppuccin · hyprland" 34 211 238 251 146 60
  echo
}

TH_STEP=0
TH_OPEN=0
step() {
  (( TH_OPEN )) && printf '%s\n' "${GY}  └──────${R}"
  TH_STEP=$((TH_STEP+1)); TH_OPEN=1
  echo
  blend "  ┌─  $1" 251 146 60 192 132 252
  printf '%s\n' "${GY}  │${R}"
}
say()  { printf '%s\n' "${GY}  │${R}  $*"; }
ok()   { printf '%s\n' "${GY}  │${R}  ${GN}✔${R} $*"; }
warn() { printf '%s\n' "${GY}  │${R}  ${YL}▲${R} $*"; }
info() { printf '%s\n' "${GY}  │${R}  ${DIM}$*${R}"; }
die()  { printf '\n%s\n' "  ${RD}${B}✗ ${R}$*" >&2; printf '%s\n\n' "  ${DIM}Log: ${LOG}${R}" >&2; exit 1; }

ask_v() { # ask_v VAR "prompt" [default]
  local __v=$1 __p=$2 __d=${3-} __in
  if [[ -n $__d ]]; then
    read -u 3 -rp "${GY}  │${R}  ${OR}?${R} $__p ${DIM}[$__d]${R}: " __in
    __in=${__in:-$__d}
  else
    read -u 3 -rp "${GY}  │${R}  ${OR}?${R} $__p: " __in
  fi
  printf -v "$__v" '%s' "$__in"
}

yn() { # yn "question" [default Y|N]
  local q=$1 d=${2:-Y} a p
  [[ $d == Y ]] && p="Y/n" || p="y/N"
  read -u 3 -rp "${GY}  │${R}  ${OR}?${R} $q ${DIM}[$p]${R} " a
  a=${a:-$d}
  [[ $a =~ ^[Yy] ]]
}

# Clone without the "Cloning into…" / progress spew. On failure the real
# error is shown — quiet is for the happy path, not for hiding problems.
gclone() { # gclone URL DEST [extra git args…]
  local url=$1 dest=$2; shift 2
  local errf; errf=$(mktemp)
  if git clone --quiet --depth 1 "$@" "$url" "$dest" 2>"$errf"; then
    rm -f "$errf"; return 0
  fi
  warn "Could not clone ${url##*/}"
  sed 's/^/      /' "$errf" | head -4
  rm -f "$errf"
  return 1
}

[[ $EUID -ne 0 ]] || die "Run as your normal user, not root. It will sudo when needed."

# ── keep the sudo ticket warm ───────────────────────────────────────────────
# Ask up front, then refresh the sudo timestamp in the background for as long
# as this script lives, so the ordinary `sudo` calls in each step do not stop
# to ask again.
#
# This does NOT make it a single prompt, and the script no longer claims it
# does. makepkg and paru drop privileges and re-acquire them on their own
# terms, and anything that goes through polkit (its own dialog, its own
# timeout) never looks at sudo's timestamp at all. Expect to type the password
# again during the AUR builds in particular.
#
# Nothing is stored either way: no password is captured, cached or written
# anywhere. This only refreshes the timer sudo already keeps for this terminal.
banner
printf '%s\n' "  ${DIM}Your password is asked here, and kept warm from then on.${R}"
printf '%s\n\n' "  ${DIM}Some steps — AUR builds especially — will ask again.${R}"
sudo -v || die "sudo access is required."
( while kill -0 "$$" 2>/dev/null; do sudo -n true 2>/dev/null; sleep 45; done ) &
TH_SUDO_PID=$!
# Also drop the ticket on the way out, so a walked-away-from terminal is not
# left with passwordless sudo for the next five minutes.
trap 'kill "$TH_SUDO_PID" 2>/dev/null || true; sudo -k 2>/dev/null || true' EXIT

# set -e used to kill this script silently: the terminal just returned to a
# prompt part-way through and everything downstream — including the completion
# marker — was skipped, so the machine still thought it was unconfigured. Say
# so loudly instead, and point at the marker, which is the thing that matters.
trap 'rc=$?; printf "\n  \033[38;2;244;63;94m\033[1m✗ Stopped unexpectedly\033[0m at line ${LINENO} (exit ${rc}).\n"; \
      printf "  The command was: %s\n" "${BASH_COMMAND}"; \
      printf "  Log: %s\n" "${LOG}"; \
      printf "  Re-running techheart-postinstall is safe — every stage is re-runnable.\n\n"' ERR

# ─────────────────────────────────────────────────────── 1. sanity + AUR helper ──
step "1. CHECKS"
[[ $(findmnt -no FSTYPE / 2>/dev/null) == btrfs ]] || die "/ is not Btrfs. Wrong machine?"

# Everything below downloads packages and clones repos — no network, no point.
if ! ping -c1 -W3 archlinux.org >/dev/null 2>&1; then
  die "No internet connection. Connect first (KDE tray icon, or run: nmtui), then re-run."
fi
ok "Root is Btrfs"
[[ $(findmnt -no OPTIONS / 2>/dev/null) == *subvol=/@* ]] || warn "Root is not on subvol=@ — rollback may not work."
grep -q subvolid /etc/fstab && warn "subvolid found in /etc/fstab — rollback will silently fail. Remove it." || ok "fstab clean"

step "2. AUR HELPER"
# One variable drives every AUR call below, so switching helpers is a
# one-line change rather than a find-and-replace.
AUR=""
if   command -v paru >/dev/null; then AUR=paru; ok "paru already installed"
elif command -v yay  >/dev/null; then AUR=yay;  ok "yay already installed"
else
  say "An AUR helper builds packages that are not in the official repos —"
  say "the browsers you picked, the SDDM and Plymouth themes, the rollback"
  say "tooling. Two good ones, and honestly you cannot go wrong:"
  echo
  say "   ${B}1${R})  paru   ${DIM}Rust, reviews PKGBUILDs by default, actively developed${R}"
  say "                 ${DIM}the TechHeart default${R}"
  say "   ${B}2${R})  yay    ${DIM}Go, the one most guides and forum posts assume${R}"
  echo
  info "Both are built from source, never the -bin packages: those chase"
  info "libalpm.so.XX and break the next time pacman is upgraded."
  echo
  asel=""
  ask_v asel "Choose 1-2" "1"
  case $asel in 2) AUR=yay ;; *) AUR=paru ;; esac

  info "Building ${AUR} from source…"
  tmp=$(mktemp -d)
  gclone "https://aur.archlinux.org/${AUR}.git" "$tmp/$AUR" \
    || die "Could not fetch the ${AUR} PKGBUILD. Check your network."
  ( cd "$tmp/$AUR" && makepkg -si --noconfirm ) || die "${AUR} failed to build."
  rm -rf "$tmp"
  command -v "$AUR" >/dev/null || die "${AUR} built but is not on PATH."
  ok "${AUR} installed"
fi
# Remember it, so a re-run and the docs agree with reality.
sudo mkdir -p /etc/techheart
printf 'AUR_HELPER=%s\n' "$AUR" | sudo tee /etc/techheart/aur-helper >/dev/null

# ─────────────────────────────────────────────────────── 2b. the browsers you picked ──
# You already answered "which browsers" during the install. Asking again here
# was the script forgetting, not you changing your mind — so it just builds
# what you chose. Repo browsers were installed during pacstrap; these are the
# AUR ones, which could not be built before the system existed.
QUEUE=/etc/techheart/aur-queue
if [[ -s $QUEUE ]]; then
  step "2b. THE BROWSERS YOU PICKED DURING INSTALL"
  mapfile -t QPKGS < <(grep -v '^\s*$' "$QUEUE")
  say "Queued by the installer: ${B}${QPKGS[*]}${R}"
  info "AUR builds — these could not run during pacstrap, so they run now."
  info "Building from source takes a few minutes per browser."
  echo
  if "$AUR" -S --needed --noconfirm "${QPKGS[@]}"; then
    ok "Installed: ${QPKGS[*]}"
    sudo rm -f "$QUEUE"
  else
    warn "One or more AUR builds failed. The queue is kept at $QUEUE."
    warn "Retry a single one with:  ${AUR} -S <name>"
  fi
elif [[ -r /etc/techheart/config ]] && [[ -n ${BROWSER_REPO:-} ]]; then
  step "2b. BROWSERS"
  ok "Already installed during the base install: ${BROWSER_REPO}"
fi

# ────────────────────────────────────────────────────────────────── 3. snapshots ──
if yn "Set up Btrfs snapshots with a bootable GRUB menu?"; then
  step "3. SNAPPER + GRUB-BTRFS"

  if sudo snapper -c root list >/dev/null 2>&1; then
    ok "snapper config 'root' already exists"
  else
    # snapper insists on making its own .snapshots subvolume; we already have
    # @snapshots mounted there. This is the standard hand-over dance.
    info "Creating the snapper config…"
    sudo umount /.snapshots 2>/dev/null || true
    sudo rm -rf /.snapshots
    sudo snapper -c root create-config /
    sudo btrfs subvolume delete /.snapshots 2>/dev/null || true
    sudo mkdir -p /.snapshots
    sudo mount -a
    sudo chmod 750 /.snapshots
    sudo chown :wheel /.snapshots
    ok "snapper configured"
  fi

  [[ $(findmnt -no OPTIONS /.snapshots 2>/dev/null) == *@snapshots* ]] \
    || die "/.snapshots is not on subvol=@snapshots — grub-btrfs will find nothing. Check /etc/fstab."
  ok "/.snapshots correctly mounted"

  info "Tuning retention…"
  sudo sed -i \
    -e 's/^ALLOW_GROUPS=.*/ALLOW_GROUPS="wheel"/' \
    -e 's/^SYNC_ACL=.*/SYNC_ACL="yes"/' \
    -e 's/^TIMELINE_CREATE=.*/TIMELINE_CREATE="yes"/' \
    -e 's/^TIMELINE_MIN_AGE=.*/TIMELINE_MIN_AGE="1800"/' \
    -e 's/^TIMELINE_LIMIT_HOURLY=.*/TIMELINE_LIMIT_HOURLY="5"/' \
    -e 's/^TIMELINE_LIMIT_DAILY=.*/TIMELINE_LIMIT_DAILY="7"/' \
    -e 's/^TIMELINE_LIMIT_WEEKLY=.*/TIMELINE_LIMIT_WEEKLY="2"/' \
    -e 's/^TIMELINE_LIMIT_MONTHLY=.*/TIMELINE_LIMIT_MONTHLY="2"/' \
    -e 's/^TIMELINE_LIMIT_YEARLY=.*/TIMELINE_LIMIT_YEARLY="0"/' \
    -e 's/^NUMBER_LIMIT=.*/NUMBER_LIMIT="20"/' \
    /etc/snapper/configs/root
  sudo systemctl enable --now snapper-timeline.timer snapper-cleanup.timer >/dev/null
  ok "Timers enabled"

  # /boot is a separate FAT32 partition, so grub-btrfs' boot-partition
  # detection is unreliable. Without this it prints "No snapshots found.
  # Nothing to do. Abort." and generates an empty menu.
  [[ -f /etc/default/grub-btrfs/config ]] \
    || die "grub-btrfs config missing — is the grub-btrfs package installed?"
  info "Configuring grub-btrfs…"
  sudo sed -i \
    -e 's|^#\?GRUB_BTRFS_OVERRIDE_BOOT_PARTITION_DETECTION=.*|GRUB_BTRFS_OVERRIDE_BOOT_PARTITION_DETECTION="true"|' \
    -e 's|^#\?GRUB_BTRFS_SUBMENUNAME=.*|GRUB_BTRFS_SUBMENUNAME="TechHeart Snapshots"|' \
    -e 's|^#\?GRUB_BTRFS_LIMIT=.*|GRUB_BTRFS_LIMIT="25"|' \
    /etc/default/grub-btrfs/config
  grep -q '^GRUB_BTRFS_OVERRIDE_BOOT_PARTITION_DETECTION="true"' /etc/default/grub-btrfs/config \
    || die "Could not set the boot-partition override."
  ok "grub-btrfs configured"

  # A snapshot must exist BEFORE grub-mkconfig, or there is nothing to list.
  if [[ $(sudo snapper -c root list | wc -l) -le 3 ]]; then
    sudo snapper -c root create -d "TechHeart base install"
    ok "Baseline snapshot created"
  fi

  info "Regenerating the GRUB menu…"
  sudo grub-mkconfig -o /boot/grub/grub.cfg 2>&1 | grep -i -A4 'grub-btrfs' || true

  cnt=$(sudo grep -c menuentry /boot/grub/grub-btrfs.cfg 2>/dev/null || echo 0)
  [[ $cnt -gt 0 ]] && ok "Snapshot entries in GRUB: $cnt" \
                   || warn "No snapshot entries generated — check 'snapper list' and /.snapshots"

  # The Arch package ships the snapper path by default, but the Timeshift
  # variant exists and will never see snapper's snapshots.
  _gbd_unit=$(systemctl cat grub-btrfsd 2>/dev/null || true)
  if [[ $_gbd_unit == *timeshift-auto* ]]; then
    warn "grub-btrfsd is watching the Timeshift path; pointing it at /.snapshots"
    sudo mkdir -p /etc/systemd/system/grub-btrfsd.service.d
    printf '[Service]\nExecStart=\nExecStart=/usr/bin/grub-btrfsd --syslog /.snapshots\n' \
      | sudo tee /etc/systemd/system/grub-btrfsd.service.d/override.conf >/dev/null
    sudo systemctl daemon-reload
  fi
  sudo systemctl enable --now grub-btrfsd >/dev/null
  ok "grub-btrfsd running"

  info "Snapshots appear in a SUBMENU near the bottom of the GRUB screen"
  info "named 'TechHeart Snapshots'. Highlight it and press Enter."
fi

# ─────────────────────────────────────────────────────────────────── 4. rollback ──
if yn "Install rollback tooling (snapper-rollback + Btrfs Assistant GUI)?"; then
  step "4. ROLLBACK"
  # Plain 'snapper rollback' fails on a subvol=@ layout: its ambit detection
  # relies on the Btrfs default subvolume, which this layout never sets.
  "$AUR" -S --needed --noconfirm snapper-rollback btrfs-assistant || warn "AUR build had trouble."
  sudo mkdir -p /btrfsroot
  sudo tee /etc/snapper-rollback.conf >/dev/null <<'CONF'
[root]
subvol_main      = @
subvol_snapshots = @snapshots
mountpoint       = /btrfsroot
dev              = /dev/mapper/cryptroot
CONF
  ok "snapper-rollback configured"
  info "Usage:  snapper list  ->  sudo snapper-rollback <N>  ->  reboot"
  info "Booting a snapshot from GRUB is a read-only test drive; nothing persists."
fi

# ─────────────────────────────────────────────────────────────────── 5. plymouth ──
if yn "Install a Plymouth boot splash?"; then
  step "5. PLYMOUTH BOOT SPLASH"
  info "The three-dot spinner you saw at boot is Plymouth's DEFAULT theme —"
  info "the installer enables Plymouth but cannot install themes. Because the"
  info "stick unlocks the disk with no typing, this splash is what covers the"
  info "ENTIRE boot: firmware handoff to login screen, uninterrupted."
  echo
  say "   ${B}1${R})  Optimus       ${DIM}sweeping arc · the TechHeart pick${R}"
  say "   ${B}2${R})  Hexagon       ${DIM}honeycomb pulse, dark and geometric${R}"
  say "   ${B}3${R})  Cuts          ${DIM}sharp diagonal wipes, very fast${R}"
  say "   ${B}4${R})  Deus Ex       ${DIM}amber cyberpunk, heavy on the sci-fi${R}"
  say "   ${B}5${R})  Sphere        ${DIM}rotating wireframe globe${R}"
  say "   ${B}6${R})  Spinner       ${DIM}ships with Plymouth · nothing to download${R}"
  say "   ${B}7${R})  Keep current"
  echo
  info "1-5 come from github.com/adi1090x/plymouth-themes (200+ themes)."
  echo
  psel=""
  ask_v psel "Choose 1-7" "1"

  pname=""
  case $psel in
    2) pname="hexagon" ;;
    3) pname="cuts"    ;;
    4) pname="deus_ex" ;;
    5) pname="sphere"  ;;
    6) pname="spinner" ;;
    7) pname=""; info "Leaving the current theme alone." ;;
    *) pname="optimus" ;;
  esac

  # "spinner" and "bgrt" ship inside the plymouth package itself.
  if [[ -n $pname && ! -d /usr/share/plymouth/themes/$pname ]]; then
    tmp=$(mktemp -d)
    # Clone the index only — no blobs, no checkout. The pack a theme lives in
    # (pack_1 … pack_4) has moved between releases, so the path is looked up
    # at runtime instead of hardcoded.
    if gclone https://github.com/adi1090x/plymouth-themes.git "$tmp/pt" \
         --filter=blob:none --no-checkout; then
      tpath=$(git -C "$tmp/pt" ls-tree -r --name-only HEAD \
              | grep -m1 -E "/${pname}/${pname}\.plymouth$" || true)
      if [[ -n $tpath ]]; then
        tdir=$(dirname "$tpath")
        git -C "$tmp/pt" sparse-checkout init --cone >/dev/null 2>&1
        git -C "$tmp/pt" sparse-checkout set "$tdir" >/dev/null 2>&1
        git -C "$tmp/pt" checkout --quiet 2>/dev/null || true
        if [[ -f "$tmp/pt/$tdir/${pname}.plymouth" ]]; then
          # The .plymouth descriptor hardcodes
          # ImageDir=/usr/share/plymouth/themes/<name>, so the destination
          # directory has to be exactly that name.
          sudo cp -r "$tmp/pt/$tdir" /usr/share/plymouth/themes/
          ok "Downloaded ${pname} (from ${tdir%%/*})"
        else
          warn "Checked out ${tdir} but the theme files are not there."
        fi
      else
        warn "'${pname}' is not in the theme repo any more."
        info "Available there right now (first 20):"
        git -C "$tmp/pt" ls-tree -r --name-only HEAD 2>/dev/null \
          | sed -n 's|.*/\([^/]*\)/\1\.plymouth$|      \1|p' | sort -u | head -20
      fi
    fi
    rm -rf "$tmp"
  fi

  if [[ -n $pname ]]; then
    if [[ -d /usr/share/plymouth/themes/$pname ]]; then
      sudo plymouth-set-default-theme -R "$pname"
      # -R rebuilds the initramfs; if that failed the old theme is still live.
      if [[ $(plymouth-set-default-theme 2>/dev/null) == "$pname" ]]; then
        ok "${pname} is active — it covers the whole silent boot"
        info "Change it any time:  sudo plymouth-set-default-theme -R <name>"
        info "See what is installed: plymouth-set-default-theme --list"
      else
        warn "Theme did not apply — the initramfs rebuild may have failed."
      fi
    else
      warn "Theme not installed; the boot splash is unchanged."
      warn "Everything else continues normally."
    fi
  fi
fi

# ──────────────────────────────────────────────────────────────────── 6. dedsec ──
if yn "Install the DedSec GRUB theme?"; then
  step "6. DEDSEC GRUB THEME"
  tmp=$(mktemp -d)
  gclone https://gitlab.com/VandalByte/dedsec-grub-theme.git "$tmp/ded" \
    || { warn "Could not reach GitLab; skipping the GRUB theme."; tmp=""; }
  if [[ -n $tmp ]]; then
    say "Styles: brainwash compact comments firewall fuckery hackerden legion"
    say "        lovetrap mashup reaper redskull stalker spam spyware strike"
    say "        sitedown trolls tremor unite wannacry wrench"
    info "'hackerden' is closest to the TechHeart palette."
    ( cd "$tmp/ded" && sudo python3 dedsec-theme.py --install )
    rm -rf "$tmp"
    # Verify the theme all the way through rather than just checking that a
    # GRUB_THEME line exists. A line pointing at a directory that is not there,
    # or a grub.cfg that was never regenerated, both leave you booting the
    # default GRUB while the script claims success.
    gtheme=$(grep -m1 '^GRUB_THEME=' /etc/default/grub 2>/dev/null | cut -d= -f2- | tr -d '"'"'"'')
    if [[ -z $gtheme ]]; then
      warn "GRUB_THEME not set in /etc/default/grub — the installer left the default theme."
    elif [[ ! -f $gtheme ]]; then
      warn "GRUB_THEME points at ${gtheme}, which does not exist."
      warn "Re-run the DedSec installer, or comment the line out in /etc/default/grub."
    else
      ok "GRUB theme installed: ${gtheme}"
      # grub-mkconfig is what copies the theme path into grub.cfg. DedSec's
      # installer usually runs it, but not on every code path.
      if ! sudo grep -q "$gtheme" /boot/grub/grub.cfg 2>/dev/null; then
        info "grub.cfg does not reference it yet — regenerating."
        sudo grub-mkconfig -o /boot/grub/grub.cfg >/dev/null 2>&1 || true
      fi
      sudo grep -q "$gtheme" /boot/grub/grub.cfg 2>/dev/null \
        && ok "GRUB theme active in grub.cfg" \
        || warn "grub.cfg still does not reference the theme."
    fi
    cnt=$(sudo grep -c menuentry /boot/grub/grub-btrfs.cfg 2>/dev/null || echo 0)
    [[ $cnt -gt 0 ]] && ok "Snapshot entries survived: $cnt"
  fi
fi

# ──────────────────────────────────────────────────────────── 7. kde themes ──
# The v3.0 version of this step installed packages and then told the user to
# go and apply them by hand — so nothing visibly changed and it looked broken.
# Worse, almost every package it installed was a GTK theme, which does not
# touch Plasma at all. There was, genuinely, nothing to apply.
#
# This version does two things differently:
#
#   1. The Plasma COLOUR SCHEME is generated here rather than installed. A
#      .colors file is just an INI file of RGB triples, so writing one costs
#      nothing, cannot 404, matches the generated wallpapers exactly, and
#      does not depend on an AUR package surviving the next Plasma release.
#   2. Everything is then APPLIED, with plasma-apply-* and kwriteconfig6.
#
# AUR extras (Kvantum skins, cursors, icons) are still installed when they
# exist, but nothing depends on them succeeding.
THEME_ACCENT_HEX="#89b4fa"; THEME_BG_HEX="#1e1e2e"; THEME_NAME="catppuccin"

# Find the first directory matching a glob under the icon/theme search paths.
# Detection over hardcoding: upstream renames these constantly, and a guessed
# name is what made the SDDM step fail silently for a whole release.
find_theme_dir() { # find_theme_dir <parent> <glob> [<glob>…]
  local parent=$1; shift
  local base g d
  for base in "$HOME/.local/share/$parent" "/usr/share/$parent"; do
    [[ -d $base ]] || continue
    for g in "$@"; do
      for d in "$base"/$g; do
        [[ -d $d ]] && { basename "$d"; return 0; }
      done
    done
  done
  return 1
}

hex2rgb() { printf '%d,%d,%d' "0x${1:1:2}" "0x${1:3:2}" "0x${1:5:2}"; }

if pacman -Qq plasma-desktop >/dev/null 2>&1 && yn "Theme KDE Plasma?"; then
  step "7. KDE THEME"
  say "   ${B}1${R})  Catppuccin Mocha   ${DIM}soft pastel dark · the TechHeart default${R}"
  say "   ${B}2${R})  Nord               ${DIM}cool blue-grey, very popular${R}"
  say "   ${B}3${R})  Dracula            ${DIM}high-contrast purple/green${R}"
  say "   ${B}4${R})  Tokyo Night        ${DIM}deep navy, neon accents${R}"
  say "   ${B}5${R})  Gruvbox Dark       ${DIM}warm retro amber${R}"
  echo
  info "The colour scheme is generated and applied here — you should see the"
  info "desktop change while this runs. Icons, cursors, the Qt widget style"
  info "and GTK apps are set to match."
  echo
  tsel=""
  ask_v tsel "Choose 1-5" "1"

  # bg | surface | surface2 | text | dim text | accent | good | bad | warn
  case $tsel in
    2) THEME_NAME="nord";       THEME_PRETTY="Nord"
       T_BG="#2e3440"; T_S1="#3b4252"; T_S2="#434c5e"; T_FG="#eceff4"; T_DIM="#d8dee9"
       T_AC="#88c0d0"; T_OK="#a3be8c"; T_NO="#bf616a"; T_WARN="#ebcb8b" ;;
    3) THEME_NAME="dracula";    THEME_PRETTY="Dracula"
       T_BG="#282a36"; T_S1="#343746"; T_S2="#44475a"; T_FG="#f8f8f2"; T_DIM="#bdc0cf"
       T_AC="#bd93f9"; T_OK="#50fa7b"; T_NO="#ff5555"; T_WARN="#f1fa8c" ;;
    4) THEME_NAME="tokyonight"; THEME_PRETTY="Tokyo Night"
       T_BG="#1a1b26"; T_S1="#24283b"; T_S2="#292e42"; T_FG="#c0caf5"; T_DIM="#a9b1d6"
       T_AC="#7aa2f7"; T_OK="#9ece6a"; T_NO="#f7768e"; T_WARN="#e0af68" ;;
    5) THEME_NAME="gruvbox";    THEME_PRETTY="Gruvbox Dark"
       T_BG="#282828"; T_S1="#3c3836"; T_S2="#504945"; T_FG="#ebdbb2"; T_DIM="#bdae93"
       T_AC="#fabd2f"; T_OK="#b8bb26"; T_NO="#fb4934"; T_WARN="#fe8019" ;;
    *) THEME_NAME="catppuccin"; THEME_PRETTY="Catppuccin Mocha"
       T_BG="#1e1e2e"; T_S1="#313244"; T_S2="#45475a"; T_FG="#cdd6f4"; T_DIM="#a6adc8"
       T_AC="#89b4fa"; T_OK="#a6e3a1"; T_NO="#f38ba8"; T_WARN="#f9e2af" ;;
  esac
  # The wallpaper step reads these two.
  THEME_ACCENT_HEX="$T_AC"; THEME_BG_HEX="$T_BG"

  # ── the colour scheme ────────────────────────────────────────────────
  SCHEME="TechHeart-${THEME_PRETTY// /}"
  mkdir -p "$HOME/.local/share/color-schemes"
  {
    printf '[General]\nColorScheme=%s\nName=%s\nshadeSortColumn=true\n\n' "$SCHEME" "TechHeart ${THEME_PRETTY}"
    for grp in Window View Button Selection Tooltip Complementary Header; do
      case $grp in
        View)        bg=$T_BG; fg=$T_FG ;;
        Button)      bg=$T_S1; fg=$T_FG ;;
        Selection)   bg=$T_AC; fg=$T_BG ;;
        Tooltip)     bg=$T_S1; fg=$T_FG ;;
        Complementary) bg=$T_BG; fg=$T_FG ;;
        Header)      bg=$T_S1; fg=$T_FG ;;
        *)           bg=$T_S1; fg=$T_FG ;;
      esac
      printf '[Colors:%s]\n' "$grp"
      printf 'BackgroundNormal=%s\n'     "$(hex2rgb "$bg")"
      printf 'BackgroundAlternate=%s\n'  "$(hex2rgb "$T_S2")"
      printf 'ForegroundNormal=%s\n'     "$(hex2rgb "$fg")"
      printf 'ForegroundInactive=%s\n'   "$(hex2rgb "$T_DIM")"
      printf 'ForegroundActive=%s\n'     "$(hex2rgb "$T_AC")"
      printf 'ForegroundLink=%s\n'       "$(hex2rgb "$T_AC")"
      printf 'ForegroundVisited=%s\n'    "$(hex2rgb "$T_S2")"
      printf 'ForegroundNegative=%s\n'   "$(hex2rgb "$T_NO")"
      printf 'ForegroundNeutral=%s\n'    "$(hex2rgb "$T_WARN")"
      printf 'ForegroundPositive=%s\n'   "$(hex2rgb "$T_OK")"
      printf 'DecorationFocus=%s\n'      "$(hex2rgb "$T_AC")"
      printf 'DecorationHover=%s\n\n'    "$(hex2rgb "$T_AC")"
    done
    printf '[WM]\n'
    printf 'activeBackground=%s\n'   "$(hex2rgb "$T_S1")"
    printf 'activeForeground=%s\n'   "$(hex2rgb "$T_FG")"
    printf 'inactiveBackground=%s\n' "$(hex2rgb "$T_BG")"
    printf 'inactiveForeground=%s\n' "$(hex2rgb "$T_DIM")"
    printf 'frame=%s\n'              "$(hex2rgb "$T_AC")"
    printf 'inactiveFrame=%s\n'      "$(hex2rgb "$T_S2")"
  } > "$HOME/.local/share/color-schemes/${SCHEME}.colors"
  ok "Colour scheme generated: ${SCHEME}"

  # ── supporting packages (best effort, nothing depends on these) ──────
  sudo pacman -S --needed --noconfirm papirus-icon-theme kvantum || true
  case $THEME_NAME in
    nord)       "$AUR" -S --needed --noconfirm nordic-theme nordzy-cursors            || warn "Some Nord extras failed — the colour scheme still applies." ;;
    dracula)    "$AUR" -S --needed --noconfirm dracula-gtk-theme dracula-icons-git    || warn "Some Dracula extras failed — the colour scheme still applies." ;;
    tokyonight) "$AUR" -S --needed --noconfirm tokyonight-gtk-theme-git               || warn "Some Tokyo Night extras failed — the colour scheme still applies." ;;
    # gtk-theme-gruvbox does not exist in the AUR; it was in v3.0 and always
    # failed. gruvbox-material-gtk-theme-git is the real package.
    gruvbox)    "$AUR" -S --needed --noconfirm gruvbox-plus-icon-theme \
                                               kvantum-theme-gruvbox-git \
                                               gruvbox-material-gtk-theme-git        || warn "Some Gruvbox extras failed — the colour scheme still applies." ;;
    *)          "$AUR" -S --needed --noconfirm catppuccin-gtk-theme-mocha \
                                               catppuccin-cursors-mocha \
                                               kvantum-theme-catppuccin-git          || warn "Some Catppuccin extras failed — the colour scheme still applies." ;;
  esac
  "$AUR" -S --needed --noconfirm ttf-jetbrains-mono-nerd >/dev/null 2>&1 || true

  # ── apply it ─────────────────────────────────────────────────────────
  step "7a. APPLYING THE THEME"
  IN_PLASMA=0
  pgrep -x plasmashell >/dev/null 2>&1 && IN_PLASMA=1
  (( IN_PLASMA )) || info "Plasma is not running — settings are written now and take effect at next login."

  if command -v plasma-apply-colorscheme >/dev/null 2>&1; then
    plasma-apply-colorscheme "$SCHEME" >/dev/null 2>&1 \
      && ok "Colour scheme applied" \
      || warn "plasma-apply-colorscheme refused ${SCHEME} — pick it in System Settings > Colors."
  else
    warn "plasma-apply-colorscheme not found (plasma-workspace missing?)."
  fi

  # Icons. Per-theme where a matching set got installed, Papirus otherwise.
  ICONS=""
  case $THEME_NAME in
    gruvbox) ICONS=$(find_theme_dir icons 'Gruvbox-Plus-Dark' 'Gruvbox*' || true) ;;
    dracula) ICONS=$(find_theme_dir icons 'Dracula' 'dracula*'           || true) ;;
  esac
  [[ -z $ICONS ]] && ICONS=$(find_theme_dir icons 'Papirus-Dark' 'Papirus' || true)
  if [[ -n $ICONS ]]; then
    kwriteconfig6 --file kdeglobals --group Icons --key Theme "$ICONS" 2>/dev/null || true
    # plasma-changeicons is what actually makes running apps pick it up.
    for pc in /usr/lib/plasma-changeicons /usr/lib/plasma/plasma-changeicons; do
      [[ -x $pc ]] && { "$pc" "$ICONS" >/dev/null 2>&1 || true; break; }
    done
    ok "Icon theme: ${ICONS}"
  else
    warn "No icon theme found to apply."
  fi

  # Cursors.
  CURS=$(find_theme_dir icons 'catppuccin-mocha*cursors' 'Nordzy-cursors' 'Dracula-cursors' \
                              'Gruvbox*cursor*' 'breeze_cursors' || true)
  if [[ -n $CURS ]] && command -v plasma-apply-cursortheme >/dev/null 2>&1; then
    plasma-apply-cursortheme "$CURS" >/dev/null 2>&1 \
      && ok "Cursor theme: ${CURS}" \
      || info "Cursor theme ${CURS} could not be applied live; set at next login."
    kwriteconfig6 --file kcminputrc --group Mouse --key cursorTheme "$CURS" 2>/dev/null || true
  fi

  # Qt widget style: Kvantum, with a matching skin if one was installed.
  if command -v kvantummanager >/dev/null 2>&1; then
    KV=""
    case $THEME_NAME in
      gruvbox)    KV=$(find_theme_dir Kvantum 'Gruvbox*' || true) ;;
      catppuccin) KV=$(find_theme_dir Kvantum 'Catppuccin*' || true) ;;
    esac
    if [[ -n $KV ]]; then
      kvantummanager --set "$KV" >/dev/null 2>&1 || true
      kwriteconfig6 --file kdeglobals --group KDE --key widgetStyle kvantum 2>/dev/null || true
      ok "Application style: Kvantum (${KV})"
    else
      # No matching skin: leave Breeze rather than switch to a Kvantum with
      # no theme behind it, which looks worse than doing nothing.
      info "No matching Kvantum skin — keeping the Breeze widget style."
    fi
  fi

  # GTK apps, so Firefox and friends are not a white rectangle on a dark desktop.
  GTKT=$(find_theme_dir themes 'Catppuccin-Mocha*' 'Nordic*' 'Dracula*' 'Tokyonight*' \
                               'Gruvbox*' 'Breeze-Dark' || true)
  if [[ -n $GTKT ]]; then
    for gv in 3.0 4.0; do
      mkdir -p "$HOME/.config/gtk-$gv"
      cat > "$HOME/.config/gtk-$gv/settings.ini" <<GTKINI
[Settings]
gtk-theme-name=${GTKT}
gtk-icon-theme-name=${ICONS:-Papirus-Dark}
gtk-application-prefer-dark-theme=1
GTKINI
    done
    ok "GTK theme: ${GTKT}"
  fi

  echo
  info "Nothing here is permanent — System Settings > Colors & Themes"
  info "overrides all of it, and 'Get New Global Themes' has hundreds more."
fi

# ────────────────────────────────────────────────────────────── 7b. sddm theme ──
if pacman -Qq sddm >/dev/null 2>&1 && yn "Theme the SDDM login screen?"; then
  step "7b. SDDM THEME"
  say "   ${B}1${R})  Catppuccin         ${DIM}matches the Catppuccin desktop${R}"
  say "   ${B}2${R})  Sugar Candy        ${DIM}blurred wallpaper, very popular${R}"
  say "   ${B}3${R})  Astronaut          ${DIM}many built-in variants${R}"
  say "   ${B}4${R})  Corners            ${DIM}minimal, Catppuccin palette${R}"
  say "   ${B}5${R})  Leave Breeze       ${DIM}KDE default, always works${R}"
  echo
  warn "A broken SDDM theme means a black login screen. Preview before"
  warn "you log out — the command is printed after installation."
  echo
  ssel=""
  ask_v ssel "Choose 1-5" "1"

  # Plasma 6's greeter is Qt6. qt6-multimedia and qt6-virtualkeyboard are not
  # optional extras — the Astronaut theme (and several others) load them at
  # greeter start, and a missing one is exactly how you get a black screen
  # with a working password field you cannot see.
  sudo pacman -S --needed --noconfirm \
    qt6-svg qt6-declarative qt6-5compat qt6-multimedia qt6-virtualkeyboard || true

  # Ask pacman which directory the package actually created, instead of
  # hardcoding a name. Upstream renames these constantly — "Sugar-Candy" vs
  # "sugar-candy", "catppuccin-mocha" vs "catppuccin" — and every rename used
  # to end as "Theme directory not found, keeping Breeze".
  theme_dir_of_pkg() { # theme_dir_of_pkg PKGNAME -> theme directory name
    pacman -Qlq "$1" 2>/dev/null \
      | sed -n 's|^/usr/share/sddm/themes/\([^/]\+\)/.*|\1|p' \
      | sort -u | head -1
  }

  sddm_pkg=""; sddm_theme=""; sddm_failed=0
  case $ssel in
    2) sddm_pkg="sddm-sugar-candy-git" ;;
    3) sddm_pkg="sddm-astronaut-theme" ;;
    4) sddm_pkg="sddm-theme-corners-git" ;;
    5) info "Keeping Breeze — it is the one theme that cannot break." ;;
    *) sddm_pkg="catppuccin-sddm-theme-mocha" ;;
  esac

  if [[ -n $sddm_pkg ]]; then
    info "Building ${sddm_pkg}…"
    if "$AUR" -S --needed --noconfirm "$sddm_pkg"; then
      sddm_theme=$(theme_dir_of_pkg "$sddm_pkg")
      # Some PKGBUILDs install under a differently-named package (a -git split,
      # say). Fall back to the newest directory under themes/, which is the one
      # that was just created.
      if [[ -z $sddm_theme ]]; then
        sddm_theme=$(find /usr/share/sddm/themes -maxdepth 1 -mindepth 1 -type d \
                       -printf '%T@ %f\n' 2>/dev/null | sort -rn | head -1 | cut -d' ' -f2- || true)
        [[ -n $sddm_theme ]] && info "Package file list was empty; using newest theme dir: ${sddm_theme}"
      fi
    else
      sddm_failed=1
      warn "${sddm_pkg} failed to BUILD — this is an AUR problem, not a"
      warn "missing directory. Check it at https://aur.archlinux.org/packages/${sddm_pkg}"
    fi
  fi

  # A theme with no Main.qml is a black login screen. Refuse to point SDDM at
  # one, however successful the build claimed to be.
  if [[ -n $sddm_theme ]] && [[ ! -f /usr/share/sddm/themes/$sddm_theme/Main.qml ]]; then
    warn "${sddm_theme} has no Main.qml — that would be a black login screen."
    sddm_theme=""
  fi

  if [[ -n $sddm_theme ]]; then
    sudo mkdir -p /etc/sddm.conf.d
    printf '[Theme]\nCurrent=%s\n' "$sddm_theme" \
      | sudo tee /etc/sddm.conf.d/10-theme.conf >/dev/null
    # Read it back: a tee into a full or read-only /etc fails quietly enough.
    if grep -q "^Current=${sddm_theme}$" /etc/sddm.conf.d/10-theme.conf 2>/dev/null; then
      ok "SDDM theme set: ${B}${sddm_theme}${R}"
    else
      warn "Could not write /etc/sddm.conf.d/10-theme.conf — theme NOT applied."
    fi
    info "Preview it WITHOUT logging out:"
    info "  sddm-greeter-qt6 --test-mode --theme /usr/share/sddm/themes/${sddm_theme}"
    info "If it looks wrong:  sudo rm /etc/sddm.conf.d/10-theme.conf"
  elif [[ $ssel != 5 ]]; then
    (( sddm_failed )) \
      && warn "Keeping Breeze because the build failed (see above)." \
      || warn "Keeping Breeze — the package installed nothing under /usr/share/sddm/themes."
    info "Themes already available here:"
    ls -1 /usr/share/sddm/themes 2>/dev/null | sed 's/^/      /' || true
  fi
fi

# ─────────────────────────────────────────────────────────────── 7c. wallpapers ──
if yn "Generate wallpapers matching your theme?"; then
  step "7c. WALLPAPERS"
  if ! command -v magick >/dev/null 2>&1 && ! command -v convert >/dev/null 2>&1; then
    sudo pacman -S --needed --noconfirm imagemagick || warn "ImageMagick install failed."
  fi
  IM=$(command -v magick || command -v convert || true)
  if [[ -z $IM ]]; then
    warn "No ImageMagick — skipping wallpapers."
  else
    # Generated locally rather than downloaded: no licences to worry about, no
    # dead links a year from now, and the colours match the theme exactly.
    WPDIR="$HOME/Pictures/Wallpapers/TechHeart"
    mkdir -p "$WPDIR"
    res="2560x1440"
    "$IM" -size "$res" "gradient:${THEME_BG_HEX}-${THEME_ACCENT_HEX}" \
          -swirl 40 "$WPDIR/${THEME_NAME}-swirl.png" 2>/dev/null || true
    "$IM" -size "$res" "radial-gradient:${THEME_ACCENT_HEX}-${THEME_BG_HEX}" \
          "$WPDIR/${THEME_NAME}-radial.png" 2>/dev/null || true
    "$IM" -size "$res" "xc:${THEME_BG_HEX}" \
          -fill "${THEME_ACCENT_HEX}" -draw "circle 1280,720 1280,240" \
          -blur 0x120 "$WPDIR/${THEME_NAME}-glow.png" 2>/dev/null || true
    "$IM" -size "$res" "gradient:${THEME_BG_HEX}-${THEME_ACCENT_HEX}" \
          -function sinusoid 6,-90 "$WPDIR/${THEME_NAME}-waves.png" 2>/dev/null || true

    # Count only files that are actually valid images, not zero-byte stubs.
    made=0
    for f in "$WPDIR/${THEME_NAME}"-*.png; do
      [[ -s $f ]] || continue
      if command -v identify >/dev/null 2>&1; then
        identify "$f" >/dev/null 2>&1 || { rm -f "$f"; continue; }
      fi
      made=$((made+1))
    done
    if (( made > 0 )); then
      ok "Generated ${made} wallpaper(s) in ${WPDIR}"

      # ── make them show up in KDE's wallpaper picker ──────────────────────
      # Loose .png files dropped into /usr/share/wallpapers do NOT appear in
      # the picker — Plasma lists wallpaper *packages*, and a package is a
      # directory with metadata.json and contents/images/<WxH>.png inside it.
      # That is why the old version's files were invisible.
      #
      # Built under ~/.local/share/wallpapers, which Plasma scans exactly like
      # the system directory: no sudo, and they follow the user's home.
      KDEWP="$HOME/.local/share/wallpapers"
      pkgd=0
      for f in "$WPDIR/${THEME_NAME}"-*.png; do
        [[ -s $f ]] || continue
        bn=$(basename "$f" .png)                    # e.g. catppuccin-swirl
        pretty="TechHeart ${bn//-/ }"
        d="$KDEWP/TechHeart-${bn}"
        mkdir -p "$d/contents/images"
        cp -f "$f" "$d/contents/images/${res}.png"
        cat > "$d/metadata.json" <<META
{
    "KPlugin": {
        "Id": "TechHeart-${bn}",
        "Name": "${pretty}",
        "License": "CC0",
        "Authors": [ { "Name": "TechHeart" } ]
    },
    "X-KDE-PluginInfo-Name": "TechHeart-${bn}"
}
META
        pkgd=$((pkgd+1))
      done

      if (( pkgd )); then
        ok "${pkgd} wallpaper(s) added to KDE's picker"

        # …and actually SET one. Adding them to the picker and then leaving the
        # stock Breeze wallpaper on screen is exactly the "it installed but
        # nothing changed" problem this whole pass is about. The swirl is the
        # nicest of the four; fall back to whichever package exists.
        WPSET="$KDEWP/TechHeart-${THEME_NAME}-swirl"
        [[ -d $WPSET ]] || WPSET=$(find "$KDEWP" -maxdepth 1 -name 'TechHeart-*' -type d 2>/dev/null | head -1 || true)
        if [[ -n $WPSET && -d $WPSET ]] && command -v plasma-apply-wallpaperimage >/dev/null 2>&1; then
          if plasma-apply-wallpaperimage "$WPSET" >/dev/null 2>&1; then
            ok "Wallpaper set: $(basename "$WPSET")"
          else
            # Non-fatal, and expected when the post-install is run from a TTY
            # rather than inside the Plasma session — there is no live desktop
            # to talk to. The package is in the picker either way.
            info "Could not set it live (no running Plasma session?) —"
            info "pick it from the wallpaper list instead."
          fi
        fi

        info "Right-click the desktop > Configure Desktop and Wallpaper —"
        info "they are in the list under the name 'TechHeart …'."
        info "Plain PNGs are also in ${WPDIR} for anything else that wants a file."
      else
        info "Plain PNGs are in ${WPDIR}"
      fi
      info "Sugar Candy SDDM can use one too: set Background= in its theme.conf"
    else
      warn "ImageMagick produced nothing — check that it is installed correctly."
    fi
  fi
fi

# ─────────────────────────────────────────────────────────────── 7d. clock format ──
# Plasma's digital clock ships as use24hFormat=2, which means "ask the
# locale". Plenty of ordinary locales answer 24-hour, so someone who picked
# en_GB or de_DE at install time gets a 24-hour clock they never chose, and
# the setting is buried behind a right-click on the clock itself. Setting it
# explicitly takes the locale out of it.
#
# This deliberately does NOT live in the installer. The setting is per-applet
# and stored in ~/.config/plasma-org.kde.plasma.desktop-appletsrc, a file
# that does not exist until the user has logged into Plasma once — long after
# the chroot the installer runs in is gone.
if pacman -Qq plasma-desktop >/dev/null 2>&1; then
  step "7d. CLOCK"
  info "Plasma takes this from your locale, which reads 24-hour in many of them."
  if yn "Use a 12-hour clock (1:30 PM) rather than 24-hour (13:30)?"; then
    TH_H24=0; TH_CLOCKNAME="12-hour"
  else
    TH_H24=1; TH_CLOCKNAME="24-hour"
  fi

  # plasmashell keeps the panel layout in memory and writes appletsrc out
  # when it exits, so editing that file under a live session is discarded at
  # the next logout — the change appears to work and then quietly undoes
  # itself. Talking to the running shell is the only route that sticks. The
  # file is edited directly only when there is nothing running to clobber it.
  TH_QDBUS=""
  for t in qdbus6 qdbus-qt6 qdbus; do
    command -v "$t" >/dev/null 2>&1 && { TH_QDBUS=$t; break; }
  done
  if [[ -z $TH_QDBUS ]] && pgrep -x plasmashell >/dev/null 2>&1; then
    # Only worth pulling in when there is a live session to talk to.
    info "Fetching qt6-tools so this can apply without a re-login…"
    sudo pacman -S --needed --noconfirm qt6-tools >/dev/null 2>&1 || true
    for t in qdbus6 qdbus-qt6 qdbus; do
      command -v "$t" >/dev/null 2>&1 && { TH_QDBUS=$t; break; }
    done
  fi

  TH_CLOCK_SET=0
  if [[ -n $TH_QDBUS ]] && pgrep -x plasmashell >/dev/null 2>&1; then
    # Indexed loops rather than forEach: these are array-likes handed over
    # from C++, and plain indexing is the form that has never surprised us.
    TH_OUT=$("$TH_QDBUS" org.kde.plasmashell /PlasmaShell org.kde.PlasmaShell.evaluateScript "
        var n = 0;
        var groups = [panels(), desktops()];
        for (var g = 0; g < groups.length; g++) {
          for (var i = 0; i < groups[g].length; i++) {
            var ws = groups[g][i].widgets('org.kde.plasma.digitalclock');
            for (var j = 0; j < ws.length; j++) {
              ws[j].currentConfigGroup = ['Appearance'];
              ws[j].writeConfig('use24hFormat', ${TH_H24});
              ws[j].reloadConfig();
              n++;
            }
          }
        }
        print('TH_CLOCKS=' + n);
      " 2>/dev/null) || TH_OUT=""
    # Parse a sentinel, not the whole reply: evaluateScript returns script
    # errors on the same channel as print(), and an error string with a
    # number in it would otherwise read as success.
    TH_N=$(printf '%s' "$TH_OUT" | sed -n 's/.*TH_CLOCKS=\([0-9][0-9]*\).*/\1/p' | head -1)
    if [[ -n ${TH_N:-} ]] && (( TH_N > 0 )); then
      ok "Clock set to ${TH_CLOCKNAME} — ${TH_N} clock(s) updated, live"
      TH_CLOCK_SET=1
    fi
  fi

  if (( ! TH_CLOCK_SET )); then
    # No live session, or no way to reach it. Editing the stored layout is
    # safe precisely because nothing is running to overwrite it.
    TH_APPLETSRC="${XDG_CONFIG_HOME:-$HOME/.config}/plasma-org.kde.plasma.desktop-appletsrc"
    if [[ -f $TH_APPLETSRC ]] && command -v kwriteconfig6 >/dev/null 2>&1; then
      TH_N=0
      while read -r c a; do
        [[ -n $c && -n $a ]] || continue
        if kwriteconfig6 --file "$TH_APPLETSRC" \
             --group Containments --group "$c" --group Applets --group "$a" \
             --group Configuration --group Appearance \
             --key use24hFormat "$TH_H24" 2>/dev/null; then
          TH_N=$((TH_N + 1))
        fi
      done < <(awk -F'[][]' '
          /^\[Containments\]\[[0-9]+\]\[Applets\]\[[0-9]+\]$/ { c=$4; a=$8; next }
          /^\[/                                              { c=""; a="" }
          c != "" && /^plugin=org\.kde\.plasma\.digitalclock[[:space:]]*$/ {
            print c, a; c=""; a=""
          }
        ' "$TH_APPLETSRC")
      if (( TH_N > 0 )); then
        if pgrep -x plasmashell >/dev/null 2>&1; then
          # Reached only when the live route was unavailable but a session is
          # up anyway. Say plainly that this write is the fragile kind rather
          # than promising a result we cannot guarantee.
          warn "Clock written as ${TH_CLOCKNAME}, but Plasma is running and may"
          warn "overwrite it at logout. Check after your next login; if it did"
          warn "not take, set it from the clock's right-click menu."
        else
          ok "Clock set to ${TH_CLOCKNAME} — ${TH_N} clock(s), visible at next login"
        fi
      else
        warn "No digital clock found in the saved panel layout — nothing changed."
      fi
    else
      warn "Could not reach Plasma or its panel layout — the clock is unchanged."
      info "By hand: right-click the clock > Configure Digital Clock > Appearance."
    fi
  fi
fi

# ──────────────────────────────────────────────────────────────────── 8. hygiene ──
step "8. HYGIENE"
sudo systemctl enable --now reflector.timer paccache.timer firewalld >/dev/null 2>&1 || true
ok "Mirror refresh, cache trim and firewall enabled"

# ────────────────────────────────────────────────────────── 9b. archive the log ──
archive_log() {
  local dev="/dev/disk/by-label/THDATA"
  [[ -b $dev ]] || { info "No THDATA partition found — log stays at ${LOG}"; return 0; }
  local mp; mp=$(lsblk -no MOUNTPOINT "$(readlink -f "$dev")" 2>/dev/null | head -1)
  local temp=0
  if [[ -z $mp ]]; then
    mp=/run/thdata; sudo mkdir -p "$mp"
    sudo mount "$dev" "$mp" 2>/dev/null || { warn "Could not mount THDATA."; return 0; }
    temp=1
  fi
  sudo mkdir -p "$mp/techheart"
  sudo cp "$LOG" "$mp/techheart/postinstall-$(date +%Y%m%d-%H%M%S).log" 2>/dev/null \
    && ok "Log archived to the key stick (THDATA)" \
    || warn "Could not copy the log to the stick."
  sync
  (( temp )) && sudo umount "$mp" 2>/dev/null || true
  return 0
}

# ────────────────────────────────────────────────────────────────────── 9. verify ──
step "9. VERIFICATION"
printf '\n'
sudo snapper -c root list 2>/dev/null | tail -5 || warn "snapper not configured"
printf '\n'
cnt=$(sudo grep -c menuentry /boot/grub/grub-btrfs.cfg 2>/dev/null || echo 0)
[[ $cnt -gt 0 ]] && ok "GRUB snapshot entries: $cnt" || warn "GRUB snapshot entries: 0"
if [[ -f /swap/swapfile ]]; then
  if [[ $(swapon --show 2>/dev/null) == */swap/swapfile* ]]; then
    ok "Hibernation swapfile active"
  else
    warn "Swapfile exists but is not active — check /etc/fstab"
  fi
  grep -q 'resume=' /proc/cmdline && ok "resume= present on kernel cmdline" \
    || warn "resume= missing from cmdline — hibernation will cold-boot"
fi
for u in grub-btrfsd snapper-timeline.timer firewalld; do
  systemctl is-enabled "$u" >/dev/null 2>&1 && ok "$u enabled" || warn "$u not enabled"
done

# ── theming ────────────────────────────────────────────────────────────────
# Every one of these is something that used to install fine and then quietly
# not apply, which looked identical to "the script did nothing". Checking the
# APPLIED state — not the installed package — is the whole point.
#
# Wrapped in a function invoked with `|| true`: this readout is purely
# informational, and an informational check must never be able to abort the
# run. A stray non-zero in here used to take the completion marker below down
# with it, which turned a finished install back into an unfinished one at the
# next boot.
th_report_theming() {
  printf '\n'
  cs=$(kreadconfig6 --file kdeglobals --group General --key ColorScheme 2>/dev/null || true)
  [[ -n $cs ]] && ok "Plasma colour scheme: ${cs}" || info "Plasma colour scheme: default (Breeze)"

  ic=$(kreadconfig6 --file kdeglobals --group Icons --key Theme 2>/dev/null || true)
  [[ -n $ic ]] && ok "Icon theme: ${ic}" || info "Icon theme: default"

  if [[ -f /etc/sddm.conf.d/10-theme.conf ]]; then
    st=$(sed -n 's/^Current=//p' /etc/sddm.conf.d/10-theme.conf | head -1)
    if [[ -n $st && -f /usr/share/sddm/themes/$st/Main.qml ]]; then
      ok "SDDM theme: ${st}"
    else
      warn "SDDM theme '${st:-?}' is configured but incomplete — login screen may be blank."
      warn "Undo with:  sudo rm /etc/sddm.conf.d/10-theme.conf"
    fi
  else
    info "SDDM theme: Breeze (default)"
  fi

  pl=$(plymouth-set-default-theme 2>/dev/null || true)
  [[ -n $pl ]] && ok "Plymouth theme: ${pl}" || info "Plymouth theme: none set"

  # `|| true` is load-bearing: find exits 1 when the directory does not exist,
  # pipefail propagates that, and set -e would kill the whole run HERE — before
  # the completion marker below is ever written. That is exactly how a finished
  # post-install came back as an unfinished one on the next boot.
  wpc=$(find "$HOME/.local/share/wallpapers" -maxdepth 1 -name 'TechHeart-*' -type d 2>/dev/null | wc -l | tr -d ' ' || true)
  [[ ${wpc:-0} -gt 0 ]] && ok "Wallpapers in KDE's picker: ${wpc}" || info "No TechHeart wallpapers generated"
  printf '\n'
}
th_report_theming || true

ls /usr/share/wayland-sessions/ 2>/dev/null || true

# Informational, like the theming report above, and held to the same rule:
# it must not be able to take the completion marker down with it. `sudo
# mkdir` and `sudo mount` in there can both fail on a stick that has been
# yanked, and under `set -e` that used to end the run two lines short of the
# marker — leaving a finished machine looking unfinished.
archive_log || true

# ── switch off the first-boot nagging ───────────────────────────────────────
# The installer left reminders in five places (motd, /etc/zsh/zshrc,
# /etc/bash.bashrc, /etc/profile.d, and an autostart entry). Four of them
# test for this marker, so writing it retires the lot; motd is a static file
# and gets rewritten below.
sudo mkdir -p /etc/techheart
printf 'completed=%s\nversion=%s\nuser=%s\n' \
  "$(date -u +%FT%TZ)" "$VERSION" "$(id -un)" | sudo tee /etc/techheart/postinstall-done >/dev/null

# Belt and braces on the welcome terminal specifically. That window latches
# itself the first time it opens, using a stamp under the user's own $HOME —
# no root, so it cannot fail the way the marker above can. Setting it here
# too covers the user who ran this script by hand before ever being greeted:
# they have plainly finished, so there is nothing left to welcome them to.
TH_STAMP="${XDG_STATE_HOME:-$HOME/.local/state}/techheart/firstrun-shown"
mkdir -p "$(dirname "$TH_STAMP")" 2>/dev/null || true
date -u +%FT%TZ > "$TH_STAMP" 2>/dev/null || true

if [[ -f /etc/techheart/postinstall-done ]]; then
  # Marker alone is enough, but leaving a dead autostart entry to fire and
  # exit at every single login for the life of the machine is untidy.
  sudo rm -f /etc/xdg/autostart/techheart-firstrun.desktop

  # motd cannot test a marker — it is a flat file cat'd at TTY login — so the
  # only way to retire it is to replace it. Left alone it goes on telling
  # every console login to run a script that already ran.
  printf '\n  TechHeart Arch  —  setup complete.\n  Guide: TechHeart-Arch-Guide.pdf on your desktop\n\n' \
    | sudo tee /etc/motd >/dev/null 2>&1 || warn "Could not rewrite /etc/motd."

  ok "First-boot reminders switched off"
  # Verify rather than assume: this is the last thing standing between the
  # user and being nagged forever by a system that is actually finished.
  # The banner gates on `case $- in *i*)`, so it must be sourced from a REAL
  # interactive shell to be tested at all. `bash -c` is non-interactive and
  # would silently pass no matter how broken the banner was.
  if [[ -r /etc/techheart/firstrun-banner.sh ]] &&
     bash -ic '. /etc/techheart/firstrun-banner.sh' 2>/dev/null | grep -q 'NOT FINISHED'; then
    warn "The shell banner still prints — check /etc/techheart/postinstall-done."
  else
    ok "Shell banner confirmed silent"
  fi
else
  warn "Could not write the completion marker — the reminders will keep showing."
  warn "Fix it with:  sudo touch /etc/techheart/postinstall-done"
fi

cat <<FIN

  ${GN}${B}System setup complete.${R}

  ${B}Where your snapshots live${R} — you have three ways in, all the same data:

    ${B}GRUB menu${R}   reboot, look near the bottom for the submenu
                "TechHeart Snapshots". Highlight it, press Enter.
                Booting one is a read-only TEST DRIVE — nothing you do
                in there survives a reboot. That is deliberate: check
                the snapshot is good before you commit to it.

    ${B}Terminal${R}    snapper list              ${DIM}# see them all${R}
                sudo snapper-rollback <N>  ${DIM}# commit to one${R}
                reboot

    ${B}GUI${R}         Btrfs Assistant, in your application menu. Same
                snapshots, with a browse-and-restore interface.

  ${DIM}Snapshots are taken automatically before and after every pacman${R}
  ${DIM}transaction, plus hourly. /boot is outside Btrfs, so a rollback${R}
  ${DIM}across a kernel update needs one extra step — it is in the guide.${R}

  ${B}Still to do${R}
    · Make a spare key stick — see RECOVERY.txt on the stick's
      THDATA partition (or /root/RECOVERY.txt)
    · Back up the LUKS header

  ${DIM}Full guide: TechHeart-Arch-Guide.pdf on your desktop${R}
  ${DIM}${REPO_URL}${R}
  ${DIM}Log: ${LOG}${R}
FIN

# Give the reader a beat before the last step scrolls this away.
printf '%s' "  ${DIM}Press any key…${R}"; read -u 3 -rsn1 _ 2>/dev/null || true; printf '\r\033[K'


# ══════════════════════════════════════════════════════════════════════════
#  10. HYPRLAND — deliberately LAST
#
#  These installers offer to reboot when they finish. Anything after them here
#  would be skipped if the user accepts, so services, verification, log
#  archiving and the summary have all already run. Accepting is now safe.
# ══════════════════════════════════════════════════════════════════════════
HYPR_DEFAULT=Y
if [[ ${DESKTOP:-} == both ]]; then
  say "${B}You selected KDE + Hyprland during installation.${R}"
  info "Hyprland could not be installed then — these installers must run as"
  info "your own user, after first boot. That is this step."
fi

if [[ $HYPR_DEFAULT != SKIP ]] && yn "Install a Hyprland desktop alongside KDE?" "$HYPR_DEFAULT"; then
  step "10. HYPRLAND  (final step)"
  say "${B}Everything else is already saved${R} — this is the last step, so it is"
  say "safe to accept the reboot these installers offer at the end."
  echo
  say "   ${B}1${R})  ML4W            ${DIM}DE-like, GUI settings apps, very stable${R}"
  say "   ${B}2${R})  Plain Hyprland  ${DIM}no rice — just the compositor + basics${R}"
  say "   ${B}3${R})  Skip"
  echo
  # HyDE and end-4 used to be offered here and are deliberately gone: on real
  # hardware ML4W was the only one that installed cleanly end to end. Offering
  # three rices where two half-work is not more choice, it is three ways to
  # finish with a broken desktop. Both are still one `git clone` away for
  # anyone who wants them.
  info "ML4W is the one that installs cleanly end to end — it is the default."
  echo
  hsel=""
  ask_v hsel "Choose 1-3" "1"

  case $hsel in
    1)
      say "${B}ML4W${R} — installs from ml4w.com, the upstream-documented route."
      if yn "Hand over to ML4W's installer?"; then
        # Never pipe an unvalidated download into bash: a 403 or captive-portal
        # page would otherwise be executed as a shell script.
        if curl -fsSL --max-time 30 https://ml4w.com/os/stable -o /tmp/ml4w-install.sh \
           && head -1 /tmp/ml4w-install.sh | grep -q '^#!' \
           && bash -n /tmp/ml4w-install.sh; then
          bash /tmp/ml4w-install.sh || warn "ML4W's installer reported an error."
        else
          warn "Could not fetch a valid installer from ml4w.com."
          warn "Check https://ml4w.com/os/ and install manually."
        fi
        rm -f /tmp/ml4w-install.sh
      fi ;;
    2)
      say "${B}Plain Hyprland${R} — the compositor, a terminal, a launcher, portals."
      sudo pacman -S --needed --noconfirm hyprland kitty wofi \
        xdg-desktop-portal-hyprland hyprpaper \
        || warn "Some packages failed to install."
      ok "Plain Hyprland installed — configure at ~/.config/hypr/hyprland.conf" ;;
    *) info "Skipped." ;;
  esac

  # ── Guarantee the session actually exists ────────────────────────────────
  # The whole point is Hyprland in the SDDM session menu. Dotfile installers
  # can fail halfway and leave no session file, so verify and repair here.
  if [[ $hsel != 3 ]]; then
    echo
    if [[ -f /usr/share/wayland-sessions/hyprland.desktop ]]; then
      ok "Hyprland session registered with SDDM"
    else
      warn "No Hyprland session file found — the installer above did not finish."
      if yn "Install the hyprland package so the session at least exists?"; then
        sudo pacman -S --needed --noconfirm hyprland xdg-desktop-portal-hyprland kitty \
          || warn "Install failed — check pacman output above."
      fi
    fi
    echo
    say "${B}Sessions available at the login screen:${R}"
    ls /usr/share/wayland-sessions/ 2>/dev/null | sed 's/^/    /' || true
    echo
    if [[ -f /usr/share/wayland-sessions/hyprland.desktop ]]; then
      ok "Log out, click the session menu (bottom-left on most SDDM themes),"
      ok "pick Hyprland, then log in. KDE stays available in the same menu."
    fi
  fi
else
  info "Hyprland skipped. Re-run this script later if you change your mind."
fi

printf '\n%s\n\n' "  ${CY}techheart.life${R}   ${B}TechHeart OUT!${R}"
