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

{   # read to the closing brace before running anything, so a cut-off `curl | bash` does nothing
command -v pacman >/dev/null || { echo "This needs pacman (Arch Linux or an Arch-based distro). Nothing was changed." >&2; exit 1; }
if ((EUID == 0)); then root=(); else root=(sudo); fi

# Download and check everything first: pacman refuses to install anything at all while a repo in
# pacman.conf has a missing, cut-off or wrongly signed database.
tmp=$(mktemp -d); trap 'rm -rf "$tmp"' EXIT
curl -fsSL -o "$tmp/dork40.db" "$SERVER/dork40.db"
if ((SIGNED)); then
    [[ $FPR =~ ^[0-9A-F]{40}$ ]] || { echo "setup.sh: SIGNED=1 but no valid FPR pinned" >&2; exit 1; }
    curl -fsSL -o "$tmp/dork40.db.sig" "$SERVER/dork40.db.sig"
    curl -fsSL -o "$tmp/dork40.asc" "$KEY_URL"
    got=$(gpg --homedir "$tmp" --batch --with-colons --import-options show-only --import "$tmp/dork40.asc" 2>/dev/null \
        | awk -F: '$1=="fpr"{print $10; exit}')
    [[ $got == "$FPR" ]] || { echo "The downloaded signing key ($got) isn't the pinned one ($FPR). Stopping." >&2; exit 1; }
    gpg --homedir "$tmp" --batch --quiet --import "$tmp/dork40.asc" 2>/dev/null
    grep -q "^\[GNUPG:\] VALIDSIG $FPR " <<<"$(gpg --homedir "$tmp" --batch --status-fd 1 --verify "$tmp/dork40.db.sig" "$tmp/dork40.db" 2>/dev/null)" ||
        { echo "The downloaded package list doesn't match its signature. Nothing was changed; try again in a minute." >&2; exit 1; }
    # A fresh system may not have a pacman keyring yet (lsign needs its local key).
    grep -q "^sec" <<<"$("${root[@]}" pacman-key --list-secret-keys 2>/dev/null)" || { "${root[@]}" pacman-key --init >/dev/null; "${root[@]}" pacman-key --populate >/dev/null 2>&1 || true; }
    "${root[@]}" pacman-key --add "$tmp/dork40.asc" >/dev/null
    "${root[@]}" pacman-key --lsign-key "$FPR" >/dev/null
    echo "Trusted dork40's package signing key $FPR."
    siglevel="Required DatabaseOptional"
else
    siglevel="Optional TrustAll"
fi

# Refresh only this repo's database (a bare `pacman -Sy` would refresh every repo and invite a
# partial upgrade). Other repos stay as they are; upgrade those with your usual `pacman -Syu`.
# The signature has to change together with the database, an old one makes pacman reject the new list.
sync=$(pacman-conf DBPath 2>/dev/null || echo /var/lib/pacman/)sync
"${root[@]}" mkdir -p "$sync"
"${root[@]}" rm -f "$sync/dork40.db.sig"
"${root[@]}" install -m 644 "$tmp/dork40.db" "$sync/dork40.db"
if ((SIGNED)); then "${root[@]}" install -m 644 "$tmp/dork40.db.sig" "$sync/dork40.db.sig"; fi

if grep -q '^\[dork40\]' "$conf"; then
    # keep the existing entry, but bring its SigLevel up to date (or add the line if it has none)
    "${root[@]}" sed -i -e "/^\[dork40\]/,/^\[/{/^[[:space:]]*SigLevel[[:space:]]*=/d}" \
        -e "/^\[dork40\]/a SigLevel = $siglevel" "$conf"
    echo "The dork40 repo is already in $conf (SigLevel = $siglevel)."
else
    printf '\n[dork40]\nSigLevel = %s\nServer = %s\n' "$siglevel" "$SERVER" | "${root[@]}" tee -a "$conf" >/dev/null
    echo "Added the dork40 repo to $conf."
fi
echo
echo "Done. Now install an app, e.g.:  sudo pacman -S mural    or    sudo pacman -S lectern"
exit
}
