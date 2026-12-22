#!/usr/bin/env bash
# tests/test-setup.sh: run setup.sh as a new user would. It changes /etc/pacman.conf and pacman's
# keyring, so it only runs as root inside a throwaway Arch container (CI does that).
# `curl` is wrapped: it serves the checkout's key, a test-signed repo database, and can break off.
set -euo pipefail
root=$(cd "$(dirname "$0")/.." && pwd)
fail() { echo "FAIL: $*" >&2; exit 1; }
[[ $EUID == 0 && ( -e /run/.containerenv || -e /.dockerenv ) ]] || fail "only run this as root in a container"
work=$(mktemp -d); trap 'rm -rf "$work"' EXIT
conf=/etc/pacman.conf sync=/var/lib/pacman/sync

# throwaway key, pinned in a copy of setup.sh
export GNUPGHOME="$work/gnupg"; mkdir -m 700 "$GNUPGHOME"
gpg --batch --quiet --passphrase '' --quick-generate-key "test repo key" ed25519 sign 0 2>/dev/null
fpr=$(gpg --with-colons --list-secret-keys | awk -F: '$1=="fpr"{print $10; exit}')
export SERVE="$work/serve"; mkdir "$SERVE" "$work/bin"
gpg --armor --export "$fpr" >"$SERVE/dork40.asc"
sed "s/^FPR=.*/FPR=\"$fpr\"/" "$root/setup.sh" >"$work/setup.sh"

mkdb() { # version
    local d="$work/db/alpha-$1-1"; rm -rf "$work/db"; mkdir -p "$d"
    printf '%%FILENAME%%\nalpha-%s-1-any.pkg.tar.zst\n\n%%NAME%%\nalpha\n\n%%VERSION%%\n%s-1\n\n%%ARCH%%\nany\n' "$1" "$1" >"$d/desc"
    tar -C "$work/db" -czf "$SERVE/dork40.db" "alpha-$1-1"
    gpg --batch --yes --quiet --detach-sign --output "$SERVE/dork40.db.sig" "$SERVE/dork40.db"
}
# CUT=<file>: that download breaks off after 60 bytes, like a lost connection
cat >"$work/bin/curl" <<'EOF'
#!/usr/bin/env bash
out="" url=""
while (($#)); do case $1 in -o) out=$2; shift 2 ;; -*) shift ;; *) url=$1; shift ;; esac; done
f=$SERVE/${url##*/}
[[ -f $f ]] || exit 22
if [[ ${CUT:-} == "${url##*/}" ]]; then head -c 60 "$f" >"$out"; exit 18; fi
cat "$f" >"$out"
EOF
# a stand-in sudo; the last check makes it fail, as in a container or chroot that has none
printf '#!/bin/sh\nexec "$@"\n' >"$work/bin/sudo"
chmod +x "$work"/bin/*
export PATH="$work/bin:$PATH"
setup() { bash "$work/setup.sh" >"$work/log" 2>&1; }
version() { pacman -Si dork40/alpha 2>/dev/null | awk '/^Version/{print $3}'; }
works() { pacman -Sl dork40 >/dev/null 2>"$work/err" || fail "$1: pacman says: $(cat "$work/err")"; }

pacman -Sy >/dev/null 2>&1 || fail "pacman -Sy in a clean container"
cp "$conf" "$work/conf.orig"

mkdb 1.0
if CUT=dork40.db setup; then fail "a broken download went unnoticed"; fi
cmp -s "$conf" "$work/conf.orig" || fail "broken download: pacman.conf was changed, but there is no usable database"
echo "ok broken download changes nothing"

setup || fail "first run: $(cat "$work/log")"
works "first run"; [[ $(version) == 1.0-1 ]] || fail "first run: version $(version)"
diff <(cat "$work/conf.orig"; printf '\n[dork40]\nSigLevel = Required DatabaseOptional\nServer = https://github.com/dork40/arch-repo/releases/download/packages\n') "$conf" ||
    fail "pacman.conf"
echo "ok first run"

# later: pacman has saved the database's signature, a new version is published, setup.sh is run again
cp "$SERVE/dork40.db.sig" "$sync/dork40.db.sig"; cp "$conf" "$work/conf.first"
mkdb 1.1
setup || fail "second run: $(cat "$work/log")"
works "second run"; [[ $(version) == 1.1-1 ]] || fail "second run: version $(version)"
cmp -s "$conf" "$work/conf.first" || fail "second run changed pacman.conf"
echo "ok running it again after an update"

mkdb 1.2
if CUT=dork40.db setup; then fail "a broken download went unnoticed on a later run"; fi
works "broken download on a later run"; [[ $(version) == 1.1-1 ]] || fail "broken later run: version $(version)"
echo "ok broken download on a later run keeps the old database"

# an entry without a SigLevel gets one; the sections around it stay as they were
{ cat "$work/conf.orig"; printf '\n[dork40]\nServer = https://example.invalid/mine\n\n[other]\nSigLevel = Never\nServer = https://example.invalid/other\n'; } >"$conf"
setup || fail "entry without SigLevel: $(cat "$work/log")"
[[ $(sed -n '/^\[dork40\]/,/^\[other\]/p' "$conf") == $'[dork40]\nSigLevel = Required DatabaseOptional\nServer = https://example.invalid/mine\n\n[other]' ]] ||
    fail "SigLevel was not added: $(sed -n '/^\[dork40\]/,$p' "$conf")"
grep -qx 'SigLevel = Never' <<<"$(grep -A1 '^\[other\]' "$conf")" || fail "changed another repo's SigLevel"
echo "ok SigLevel added to an old entry"

cp "$work/conf.orig" "$conf"; printf '#!/bin/sh\nexit 127\n' >"$work/bin/sudo"
setup || fail "as root without sudo: $(cat "$work/log")"
echo "ok root without sudo"
