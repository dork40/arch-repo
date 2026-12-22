#!/usr/bin/env bash
# publish.sh <package.pkg.tar.zst>...: add/update packages in the repo and upload everything.
# Old versions of a package are dropped from the release automatically. Packages that are published
# but not in the local pkgs/ (a fresh clone, another computer) are downloaded first, so they stay.
# Signed publishing: use tools/sign-and-publish.sh (it sets SIGN_KEY and signs the packages).
set -euo pipefail
R=(-R dork40/arch-repo)
args=(); for p in "$@"; do args+=("$(realpath "$p")"); done
mkdir -p "$(dirname "$0")/pkgs"; cd "$(dirname "$0")/pkgs"
for p in "${args[@]}"; do cp "$p" .; if [[ -f $p.sig ]]; then cp "$p.sig" .; fi; done
db_files() { tar -xzOf "$1" --wildcards '*/desc' | awk '/%FILENAME%/{getline; print}'; }

gh release view packages "${R[@]}" >/dev/null 2>&1 ||
    gh release create packages "${R[@]}" --title "Packages" --notes "Pacman repo files. See the README to use it."
assets=$(gh release view packages "${R[@]}" --json assets -q '.assets[].name')
if grep -qx dork40.db <<<"$assets"; then
    tmp=$(mktemp -d); trap 'rm -rf "$tmp"' EXIT
    gh release download packages "${R[@]}" --pattern dork40.db --dir "$tmp"
    published=$(db_files "$tmp/dork40.db")
    for f in $published; do
        [[ -f $f ]] && continue
        echo "fetching $f (published, not in pkgs/)"
        if grep -qxF "$f.sig" <<<"$assets"; then gh release download packages "${R[@]}" --pattern "$f.sig" --dir . --clobber; fi
        gh release download packages "${R[@]}" --pattern "$f" --dir "$tmp"
        mv "$tmp/$f" "$f"   # only complete downloads end up in pkgs/
    done
fi

sign=(); [[ -n ${SIGN_KEY:-} ]] && sign=(--sign --verify --key "$SIGN_KEY")
# -p: the files are added in name order, where 0.3.10 comes before 0.3.9; never go back to the older one
# (no -R: it would delete 0.3.9 from under that same list; older files are removed below)
repo-add -q -p "${sign[@]}" dork40.db.tar.gz ./*.pkg.tar.zst
rm -f dork40.db dork40.files dork40.db.sig dork40.files.sig
cp dork40.db.tar.gz dork40.db
cp dork40.files.tar.gz dork40.files
if [[ -n ${SIGN_KEY:-} ]]; then
    cp dork40.db.tar.gz.sig dork40.db.sig
    cp dork40.files.tar.gz.sig dork40.files.sig
fi
# keep only the files the database points to
keep=$(db_files dork40.db.tar.gz)
for f in ./*.pkg.tar.zst; do grep -qxF "${f#./}" <<<"$keep" || rm -f "$f" "$f.sig"; done
for s in ./*.pkg.tar.zst.sig; do if [[ -e $s && ! -f ${s%.sig} ]]; then rm -f "$s"; fi; done
sha256sum ./*.pkg.tar.zst | sed 's# \./# #' > SHA256SUMS
# Packages first, then the database that lists them, and only then drop what is no longer listed:
# if an upload fails halfway, the published database still points at packages that exist.
shopt -s nullglob
gh release upload packages "${R[@]}" --clobber ./*.pkg.tar.zst ./*.pkg.tar.zst.sig
gh release upload packages "${R[@]}" --clobber SHA256SUMS dork40.db.tar.gz dork40.files.tar.gz dork40.files dork40.db \
    ./dork40.*.sig
for old in $assets; do
    [[ -f $old ]] || gh release delete-asset packages "$old" "${R[@]}" -y
done
pkgs=(*.pkg.tar.zst)
echo "published: ${pkgs[*]}${SIGN_KEY:+ (signed by $SIGN_KEY)}"
