#!/usr/bin/env bash
# sign-and-publish.sh [package.pkg.tar.zst...]: sign the given packages (and any unsigned ones
# already in pkgs/), then publish with a signed repo database, .sig files and SHA256SUMS.
set -euo pipefail
root=$(cd "$(dirname "$0")/.." && pwd)
[[ -f $root/keys/dork40.asc ]] || { echo "No keys/dork40.asc: run tools/sign-setup.sh first." >&2; exit 1; }
KEY=$(gpg --with-colons --import-options show-only --import "$root/keys/dork40.asc" | awk -F: '$1=="fpr"{print $10; exit}')
gpg --list-secret-keys "$KEY" >/dev/null || { echo "The secret key $KEY isn't in your keyring." >&2; exit 1; }
mkdir -p "$root/pkgs"
for p in "$@"; do cp "$p" "$root/pkgs/"; done
for f in "$root"/pkgs/*.pkg.tar.zst; do
    if [[ ! -f $f.sig ]] || ! gpg --verify "$f.sig" "$f" >/dev/null 2>&1; then
        gpg --batch --yes --use-agent --local-user "$KEY" --detach-sign --no-armor --output "$f.sig" "$f"
    fi
done
SIGN_KEY=$KEY "$root/publish.sh"
