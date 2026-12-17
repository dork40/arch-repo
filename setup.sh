#!/usr/bin/env bash
# Adds dork40's pacman repo so you can:  sudo pacman -S mural lectern
#   curl -fsSL https://raw.githubusercontent.com/dork40/arch-repo/main/setup.sh | bash
# Running it again is safe: it upgrades the repo entry to signature checking once that's on.
set -euo pipefail

# ---- signing (dorki: flip SIGNED to 1 after tools/sign-setup.sh + tools/sign-and-publish.sh) ----
SIGNED=1
# Fingerprint of the key in keys/dork40.asc (tools/sign-setup.sh fills this in). Must be 40 hex chars.
FPR="FAE2481331E34E0DBE8882FD532F5710E4413E29"
# --------------------------------------------------------------------------------------------------

conf=/etc/pacman.conf
SERVER=https://github.com/dork40/arch-repo/releases/download/packages
KEY_URL=https://raw.githubusercontent.com/dork40/arch-repo/main/keys/dork40.asc

if ((SIGNED)); then
    [[ $FPR =~ ^[0-9A-F]{40}$ ]] || { echo "setup.sh: SIGNED=1 but no valid FPR pinned" >&2; exit 1; }
    tmp=$(mktemp -d); trap 'rm -rf "$tmp"' EXIT
    curl -fsSL -o "$tmp/dork40.asc" "$KEY_URL"
    got=$(gpg --homedir "$tmp" --batch --with-colons --import-options show-only --import "$tmp/dork40.asc" 2>/dev/null \
        | awk -F: '$1=="fpr"{print $10; exit}')
    [[ $got == "$FPR" ]] || { echo "The downloaded signing key ($got) isn't the pinned one ($FPR). Stopping." >&2; exit 1; }
    # A fresh system may not have a pacman keyring yet (lsign needs its local key).
    grep -q "^sec" <<<"$(sudo pacman-key --list-secret-keys 2>/dev/null)" || { sudo pacman-key --init >/dev/null; sudo pacman-key --populate >/dev/null 2>&1 || true; }
    sudo pacman-key --add "$tmp/dork40.asc" >/dev/null
    sudo pacman-key --lsign-key "$FPR" >/dev/null
    echo "Trusted dork40's package signing key $FPR."
    siglevel="Required DatabaseOptional"
else
    siglevel="Optional TrustAll"
fi

if grep -q '^\[dork40\]' "$conf"; then
    # keep the existing entry, but bring its SigLevel up to date
    sudo sed -i "/^\[dork40\]/,/^\[/{s/^SigLevel *=.*/SigLevel = $siglevel/}" "$conf"
    echo "The dork40 repo is already in $conf (SigLevel = $siglevel)."
else
    printf '\n[dork40]\nSigLevel = %s\nServer = %s\n' "$siglevel" "$SERVER" | sudo tee -a "$conf" >/dev/null
    echo "Added the dork40 repo to $conf."
fi

# Refresh only this repo's database (a bare `pacman -Sy` would refresh every repo and invite a
# partial upgrade). Other repos stay as they are; upgrade those with your usual `pacman -Syu`.
sync=$(pacman-conf DBPath 2>/dev/null || echo /var/lib/pacman/)sync
sudo curl -fsSL -o "$sync/dork40.db" "$SERVER/dork40.db"
echo
echo "Done. Now install an app, e.g.:  sudo pacman -S mural    or    sudo pacman -S lectern"
