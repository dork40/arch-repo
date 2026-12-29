# dork40's Arch repo

A small pacman repository for my Linux apps, so they install and update like any other package.

## What's in it

- **[mural](https://github.com/dork40/mural)**: live wallpapers (shaders, videos, pictures)
- **[lectern](https://github.com/dork40/lectern)**: audiobook player
- **[wire-messenger](https://github.com/dork40/wire)**: encrypted terminal chat with voice calls and screen sharing (the command is `wire`)

## Install

One command adds the repo (safe to run again):

```sh
curl -fsSL https://raw.githubusercontent.com/dork40/arch-repo/main/setup.sh | bash
```

Like to read it first? See [below](#prefer-to-read-the-script-first). Then install what you want:

```sh
sudo pacman -S mural
sudo pacman -S lectern
sudo pacman -S wire-messenger
```

Updates arrive with your normal `sudo pacman -Syu`.

### Prefer to read the script first?

[`setup.sh`](setup.sh) is short. It downloads the signing key, checks its fingerprint, adds the
key to pacman's keyring, adds the `[dork40]` section to `/etc/pacman.conf`, and refreshes only
this repo's database. You can also do it by hand:

```sh
curl -fsSLO https://raw.githubusercontent.com/dork40/arch-repo/main/keys/dork40.asc
gpg --show-keys dork40.asc        # fingerprint should be FAE2481331E34E0DBE8882FD532F5710E4413E29
sudo pacman-key --add dork40.asc
sudo pacman-key --lsign-key FAE2481331E34E0DBE8882FD532F5710E4413E29
```

Add this to `/etc/pacman.conf`, then run `sudo pacman -Syu`:

```ini
[dork40]
SigLevel = Required DatabaseOptional
Server = https://github.com/dork40/arch-repo/releases/download/packages
```

## Privacy & security

- **Signed packages.** Every package is signed with the key in [`keys/dork40.asc`](keys/dork40.asc)
  (fingerprint `FAE2 4813 31E3 4E0D BE88 82FD 532F 5710 E441 3E29`), and pacman refuses
  packages that don't match.
- **Built from tagged source.** Each package is built from a tagged release of its app; the
  PKGBUILDs live in those repos. For wire, GitHub builds the program from the tag and the
  package holds exactly the file from its release page.
- **Checksums.** Every release also carries a `SHA256SUMS` file.
- The packages are served from this repo's GitHub releases; nothing else is contacted.

To check a package by hand:

```sh
gpg --import dork40.asc
gpg --verify lectern-0.8.1-1-any.pkg.tar.zst.sig lectern-0.8.1-1-any.pkg.tar.zst
sha256sum -c SHA256SUMS --ignore-missing
```

## Requirements

Arch Linux or an Arch-based distro (EndeavourOS, CachyOS, Manjaro and so on).

## Removing it

Delete the `[dork40]` section from `/etc/pacman.conf`. Installed apps stay until you remove
them with `sudo pacman -R`.

## For the maintainer

Run `tools/sign-setup.sh` once, then `tools/sign-and-publish.sh <pkgs...>` to publish.

## License

[MIT](LICENSE). In short: free to use, change and fork, without any warranty, and at your own risk.
See the [disclaimer](DISCLAIMER.md).
