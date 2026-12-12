#!/usr/bin/env bash
# publish.sh <package.pkg.tar.zst>...: add/update packages in the repo and upload everything.
# Old versions of a package are dropped from the release automatically.
# Signed publishing: use tools/sign-and-publish.sh (it sets SIGN_KEY and signs the packages).
set -euo pipefail
args=(); for p in "$@"; do args+=("$(realpath "$p")"); done
mkdir -p "$(dirname "$0")/pkgs"; cd "$(dirname "$0")/pkgs"
for p in "${args[@]}"; do cp "$p" .; if [[ -f $p.sig ]]; then cp "$p.sig" .; fi; done
sign=(); [[ -n ${SIGN_KEY:-} ]] && sign=(--sign --verify --key "$SIGN_KEY")
repo-add -q -R "${sign[@]}" dork40.db.tar.gz ./*.pkg.tar.zst
rm -f dork40.db dork40.files dork40.db.sig dork40.files.sig
cp dork40.db.tar.gz dork40.db
cp dork40.files.tar.gz dork40.files
if [[ -n ${SIGN_KEY:-} ]]; then
    cp dork40.db.tar.gz.sig dork40.db.sig
    cp dork40.files.tar.gz.sig dork40.files.sig
fi
# keep only the files the database points to
keep=$(tar -xzOf dork40.db.tar.gz --wildcards '*/desc' | awk '/%FILENAME%/{getline; print}')
for f in ./*.pkg.tar.zst; do grep -qx "${f#./}" <<<"$keep" || rm -f "$f" "$f.sig"; done
for s in ./*.pkg.tar.zst.sig; do if [[ -e $s && ! -f ${s%.sig} ]]; then rm -f "$s"; fi; done
sha256sum ./*.pkg.tar.zst | sed 's# \./# #' > SHA256SUMS
gh release view packages -R dork40/arch-repo >/dev/null 2>&1 ||
    gh release create packages -R dork40/arch-repo --title "Packages" --notes "Pacman repo files. See the README to use it."
for old in $(gh release view packages -R dork40/arch-repo --json assets -q '.assets[].name'); do
    [[ -f $old ]] || gh release delete-asset packages "$old" -R dork40/arch-repo -y
done
shopt -s nullglob
gh release upload packages -R dork40/arch-repo --clobber dork40.db dork40.files dork40.db.tar.gz dork40.files.tar.gz \
    SHA256SUMS ./*.pkg.tar.zst ./*.sig
echo "published: $(ls ./*.pkg.tar.zst | xargs -n1 basename | tr '\n' ' ')${SIGN_KEY:+ (signed by $SIGN_KEY)}"
