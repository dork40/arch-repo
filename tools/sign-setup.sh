#!/usr/bin/env bash
# One-time: create the dedicated package signing key, export its public half to keys/dork40.asc
# and pin its fingerprint in setup.sh. You choose the passphrase (gpg asks).
# Afterwards: export GPGKEY=<fingerprint> (makepkg/repo-add use it), commit keys/ + setup.sh,
# run tools/sign-and-publish.sh, then set SIGNED=1 in setup.sh.
set -euo pipefail
cd "$(dirname "$0")/.."
UID_STR="dork40 package signing <dork40@users.noreply.github.com>"
if gpg --list-secret-keys "$UID_STR" >/dev/null 2>&1; then
    echo "A signing key for '$UID_STR' already exists; reusing it."
else
    gpg --quick-generate-key "$UID_STR" ed25519 sign 0   # prompts for the passphrase
fi
fpr=$(gpg --with-colons --list-secret-keys "$UID_STR" | awk -F: '$1=="fpr"{print $10; exit}')
mkdir -p keys
gpg --armor --export "$fpr" > keys/dork40.asc
sed -i "s/^FPR=.*/FPR=\"$fpr\"/" setup.sh
echo
echo "Fingerprint: $fpr"
echo "Public key:  keys/dork40.asc   (pinned in setup.sh as FPR)"
echo "Back up the secret key somewhere offline:  gpg --export-secret-keys --armor $fpr > dork40-signing-SECRET.asc"
echo "Next: git add keys/dork40.asc setup.sh && git commit -m 'Add package signing key' && git push"
echo "      tools/sign-and-publish.sh <packages...>   then flip SIGNED=1 in setup.sh"
