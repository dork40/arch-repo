#!/usr/bin/env bash
# tests/test-publish.sh: run publish.sh against throwaway packages (needs makepkg + repo-add,
# so Arch only; CI runs it in an archlinux container). `gh` is stubbed, nothing is uploaded.
# Checks: database contents, old versions pruned, SHA256SUMS, uploaded file list.
set -euo pipefail
root=$(cd "$(dirname "$0")/.." && pwd)
fail() { echo "FAIL: $*" >&2; exit 1; }
work=$(mktemp -d); trap 'rm -rf "$work"' EXIT

# copy the repo so publish.sh's pkgs/ dir lands in the sandbox
cp "$root/publish.sh" "$work/"; repo="$work"

mkpkg() { # name version
    local d="$work/build/$1-$2"; mkdir -p "$d"
    cat >"$d/PKGBUILD" <<EOF
pkgname=$1
pkgver=$2
pkgrel=1
pkgdesc="test package"
arch=(any)
license=(MIT)
package() { install -Dm644 /dev/null "\$pkgdir/usr/share/$1/marker"; }
EOF
    (cd "$d" && PKGDEST="$work/out" makepkg -f --nodeps >/dev/null 2>&1) || fail "makepkg $1 $2"
}
mkdir -p "$work/out" "$work/bin"

# gh stub: release exists, remote has one stale asset; log what would change
cat >"$work/bin/gh" <<'EOF'
#!/usr/bin/env bash
echo "$*" >>"$GH_LOG"
case "$1 $2" in
  "release view") [[ " $* " == *" --json "* ]] && printf '%s\n' dork40.db stale-0.1-1-any.pkg.tar.zst; exit 0 ;;
esac
exit 0
EOF
chmod +x "$work/bin/gh"
export GH_LOG="$work/gh.log" PATH="$work/bin:$PATH"

mkpkg alpha 1.0; mkpkg beta 2.0
"$repo/publish.sh" "$work"/out/alpha-1.0-1-any.pkg.tar.zst "$work"/out/beta-2.0-1-any.pkg.tar.zst >/dev/null
mkpkg alpha 1.1
"$repo/publish.sh" "$work"/out/alpha-1.1-1-any.pkg.tar.zst >/dev/null

cd "$repo/pkgs"
pkgs=$(printf '%s ' *.pkg.tar.zst)
[[ $pkgs == "alpha-1.1-1-any.pkg.tar.zst beta-2.0-1-any.pkg.tar.zst " ]] || fail "packages left: $pkgs"
echo "ok old alpha 1.0 pruned"

db=$(tar -xzOf dork40.db --wildcards '*/desc' | awk '/^%FILENAME%/{getline; print}' | sort | tr '\n' ' ')
[[ $db == "alpha-1.1-1-any.pkg.tar.zst beta-2.0-1-any.pkg.tar.zst " ]] || fail "db lists: $db"
cmp -s dork40.db dork40.db.tar.gz || fail "dork40.db is not a copy of dork40.db.tar.gz"
echo "ok database"

sha256sum --quiet -c SHA256SUMS || fail "SHA256SUMS"
[[ $(wc -l <SHA256SUMS) == 2 ]] || fail "SHA256SUMS lines"
echo "ok SHA256SUMS"

grep -q "release delete-asset packages stale-0.1-1-any.pkg.tar.zst" "$GH_LOG" || fail "stale asset not removed"
! grep -q "delete-asset packages dork40.db " "$GH_LOG" || fail "deleted a current asset"
[[ $(grep "release upload" "$GH_LOG" | tail -1) == *alpha-1.1-1-any.pkg.tar.zst* ]] || fail "upload list"
echo "ok release assets"
