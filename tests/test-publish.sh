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

# gh stub: a directory stands in for the GitHub release. FAIL_UPLOAD=<name> makes that upload fail.
export GH_LOG="$work/gh.log" RELEASE="$work/release"
mkdir "$RELEASE"; touch "$RELEASE/stale-0.1-1-any.pkg.tar.zst"
cat >"$work/bin/gh" <<'EOF'
#!/usr/bin/env bash
echo "$*" >>"$GH_LOG"
what="$1 $2"; shift 3
files=() dir=. pattern=""
while (($#)); do
    case $1 in
        -R|--json|-q|--title|--notes) shift 2 ;;
        --dir) dir=$2; shift 2 ;;
        --pattern) pattern=$2; shift 2 ;;
        -*) shift ;;
        *) files+=("$1"); shift ;;
    esac
done
case $what in
    "release view") ls "$RELEASE" ;;
    "release download") cp "$RELEASE/$pattern" "$dir/" ;;
    "release delete-asset") rm "$RELEASE/${files[0]}" ;;
    "release upload")
        for f in "${files[@]}"; do
            [[ ${f##*/} != "${FAIL_UPLOAD:-}" ]] || { echo "upload failed: $f" >&2; exit 1; }
            cp "$f" "$RELEASE/"
        done ;;
esac
EOF
chmod +x "$work/bin/gh"
export PATH="$work/bin:$PATH"

# every package the published database lists must be in the release
release_ok() {
    local f
    for f in $(tar -xzOf "$RELEASE/dork40.db" --wildcards '*/desc' | awk '/^%FILENAME%/{getline; print}'); do
        [[ -f $RELEASE/$f ]] || fail "$1: published database lists $f, which is not in the release"
    done
}
released() { (cd "$RELEASE" && printf '%s ' *.pkg.tar.zst); }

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
[[ $(released) == "alpha-1.1-1-any.pkg.tar.zst beta-2.0-1-any.pkg.tar.zst " ]] || fail "released: $(released)"
release_ok "normal publish"
echo "ok release assets"

# an upload that breaks off halfway leaves a release that still works
mkpkg alpha 1.9
if FAIL_UPLOAD=dork40.db "$repo/publish.sh" "$work"/out/alpha-1.9-1-any.pkg.tar.zst >/dev/null 2>&1; then fail "failed upload went unnoticed"; fi
release_ok "failed upload"
"$repo/publish.sh" >/dev/null   # and running it again finishes the job
[[ $(released) == "alpha-1.9-1-any.pkg.tar.zst beta-2.0-1-any.pkg.tar.zst " ]] || fail "after retry: $(released)"
release_ok "retry"
echo "ok failed upload"

# 1.10 is newer than 1.9, although it sorts before it
mkpkg alpha 1.10
"$repo/publish.sh" "$work"/out/alpha-1.10-1-any.pkg.tar.zst >/dev/null
[[ $(released) == "alpha-1.10-1-any.pkg.tar.zst beta-2.0-1-any.pkg.tar.zst " ]] || fail "1.10 after 1.9: $(released)"
release_ok "1.10"
echo "ok 1.10 replaces 1.9"

# a fresh clone has no pkgs/: publishing one package must not remove the others
mkdir "$work/clone"; cp "$root/publish.sh" "$work/clone/"
mkpkg beta 2.1
"$work/clone/publish.sh" "$work"/out/beta-2.1-1-any.pkg.tar.zst >/dev/null
[[ $(released) == "alpha-1.10-1-any.pkg.tar.zst beta-2.1-1-any.pkg.tar.zst " ]] || fail "from a fresh clone: $(released)"
release_ok "fresh clone"
(cd "$RELEASE" && sha256sum --quiet -c SHA256SUMS) || fail "SHA256SUMS from a fresh clone"
echo "ok fresh clone keeps the other packages"

# signed publishing from another fresh clone, with a throwaway key
export GNUPGHOME="$work/gnupg"; mkdir -m 700 "$GNUPGHOME"
gpg --batch --quiet --passphrase '' --quick-generate-key "test repo key" ed25519 sign 0 2>/dev/null
mkdir -p "$work/signed/keys"; cp -R "$root/publish.sh" "$root/tools" "$work/signed/"
gpg --armor --export >"$work/signed/keys/dork40.asc"
mkpkg gamma 1.0; mkpkg gamma 1.1
"$work/signed/tools/sign-and-publish.sh" "$work"/out/gamma-1.0-1-any.pkg.tar.zst >/dev/null 2>&1 || fail "sign-and-publish"
rm -r "$work/signed/pkgs"
"$work/signed/tools/sign-and-publish.sh" "$work"/out/gamma-1.1-1-any.pkg.tar.zst >/dev/null 2>&1 || fail "sign-and-publish, second clone"
release_ok "signed"
[[ $(released) == "alpha-1.10-1-any.pkg.tar.zst beta-2.1-1-any.pkg.tar.zst gamma-1.1-1-any.pkg.tar.zst " ]] || fail "signed: $(released)"
for f in dork40.db dork40.files dork40.db.tar.gz gamma-1.1-1-any.pkg.tar.zst; do
    gpg --verify "$RELEASE/$f.sig" "$RELEASE/$f" 2>/dev/null || fail "signature of $f"
done
[[ ! -e $RELEASE/gamma-1.0-1-any.pkg.tar.zst.sig ]] || fail "old signature left behind"
echo "ok signed publish"
