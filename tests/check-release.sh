#!/usr/bin/env bash
# tests/check-release.sh [dir]: check the published repo the way pacman will see it.
#  - keys/dork40.asc has the fingerprint pinned in setup.sh
#  - every package in SHA256SUMS matches its checksum
#  - the database, every package and every listed .sig verify against that key
#  - the database lists exactly the packages that are published, with matching sha256
# Without [dir] it downloads the current release assets first.
set -euo pipefail
root=$(cd "$(dirname "$0")/.." && pwd)
fail() { echo "FAIL: $*" >&2; exit 1; }

FPR=$(sed -n 's/^FPR="\(.*\)"/\1/p' "$root/setup.sh")
[[ $FPR =~ ^[0-9A-F]{40}$ ]] || fail "setup.sh FPR is not 40 hex chars"

work=$(mktemp -d); trap 'rm -rf "$work"' EXIT
gnupg="$work/gnupg"; mkdir -m 700 "$gnupg"
got=$(gpg --homedir "$gnupg" --batch --with-colons --import-options show-only --import "$root/keys/dork40.asc" 2>/dev/null |
    awk -F: '$1=="fpr"{print $10; exit}')
[[ $got == "$FPR" ]] || fail "keys/dork40.asc is $got, setup.sh pins $FPR"
gpg --homedir "$gnupg" --batch --quiet --import "$root/keys/dork40.asc" 2>/dev/null
echo "ok key fingerprint $FPR"

dir=${1:-}
if [[ -z $dir ]]; then
    dir="$work/release"; mkdir "$dir"
    base=https://github.com/dork40/arch-repo/releases/download/packages
    for f in dork40.db dork40.db.sig SHA256SUMS; do curl -fsSL -o "$dir/$f" "$base/$f"; done
    while read -r _ name; do
        curl -fsSL -o "$dir/$name" "$base/$name"
        curl -fsSL -o "$dir/$name.sig" "$base/$name.sig"
    done <"$dir/SHA256SUMS"
fi
cd "$dir"

sha256sum --quiet -c SHA256SUMS || fail "SHA256SUMS mismatch"
echo "ok SHA256SUMS ($(wc -l <SHA256SUMS) packages)"

verify() { grep -q "^\[GNUPG:\] VALIDSIG $FPR " <<<"$(gpg --homedir "$gnupg" --batch --status-fd 1 \
    --verify "$1.sig" "$1" 2>/dev/null)" || fail "bad or missing signature: $1"; }
verify dork40.db
while read -r _ name; do verify "$name"; done <SHA256SUMS
echo "ok signatures"

# database entries -> "filename sha256", compare with SHA256SUMS
tar -xzOf dork40.db --wildcards '*/desc' |
    awk '/^%FILENAME%/{getline; f=$0} /^%SHA256SUM%/{getline; print $0, f}' | sort >"$work/db"
awk '{print $1, $2}' SHA256SUMS | sort >"$work/sums"
diff -u "$work/sums" "$work/db" >&2 || fail "database and SHA256SUMS disagree"
echo "ok database lists exactly the published packages"
