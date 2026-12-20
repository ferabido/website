#!/bin/sh
# SPDX-License-Identifier: MIT
# Ferabido installer for Linux and macOS.
#
#   curl -fsSL https://ferabido.org/install.sh | sh
#
# Downloads the latest release for this system from GitHub, checks it
# against SHA256SUMS, installs `ferabido` and the short name `fer` into
# ~/.local/bin (FERABIDO_INSTALL_DIR to change it), then asks whether
# Ferabido should be the `git` in PATH (`ferabido setup --as-git --ask`).
#
# Options (after `sh -s --`):
#   --as-git      use Ferabido as git without asking
#   --no-as-git   do not ask, leave git as it is
#   --dir DIR     install directory
set -eu

REPO="https://github.com/ferabido/ferabido"
DIR="${FERABIDO_INSTALL_DIR:-$HOME/.local/bin}"
AS_GIT=ask

while [ $# -gt 0 ]; do
    case "$1" in
        --as-git) AS_GIT=yes ;;
        --no-as-git) AS_GIT=no ;;
        --dir) shift; DIR="$1" ;;
        --dir=*) DIR="${1#--dir=}" ;;
        *) echo "install.sh: unknown option $1" >&2; exit 2 ;;
    esac
    shift
done

say() { printf '%s\n' "$*"; }
die() { printf 'install.sh: %s\n' "$*" >&2; exit 1; }

case "$(uname -s)" in
    Linux) os=unknown-linux-gnu ;;
    Darwin) os=apple-darwin ;;
    *) die "no prebuilt Ferabido for $(uname -s); see $REPO#building" ;;
esac
case "$(uname -m)" in
    x86_64 | amd64) arch=x86_64 ;;
    aarch64 | arm64) arch=aarch64 ;;
    *) die "no prebuilt Ferabido for $(uname -m); see $REPO#building" ;;
esac
# A shell under Rosetta reports x86_64 on Apple silicon.
if [ "$os" = apple-darwin ] && [ "$arch" = x86_64 ] &&
    [ "$(sysctl -n sysctl.proc_translated 2>/dev/null || echo 0)" = 1 ]; then
    arch=aarch64
fi
target="$arch-$os"

if command -v curl >/dev/null 2>&1; then
    fetch() { curl -fsSL "$1" -o "$2"; }
elif command -v wget >/dev/null 2>&1; then
    fetch() { wget -qO "$2" "$1"; }
else
    die "needs curl or wget"
fi
if command -v sha256sum >/dev/null 2>&1; then
    sha() { sha256sum "$1" | cut -d' ' -f1; }
else
    sha() { shasum -a 256 "$1" | cut -d' ' -f1; }
fi

tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT INT TERM

archive="ferabido-$target.tar.gz"
url="$REPO/releases/latest/download"
say "Downloading $archive"
fetch "$url/$archive" "$tmp/$archive" || die "download failed: $url/$archive"
fetch "$url/SHA256SUMS" "$tmp/SHA256SUMS" || die "download failed: $url/SHA256SUMS"
want="$(grep " $archive\$" "$tmp/SHA256SUMS" | cut -d' ' -f1)"
[ -n "$want" ] || die "$archive is not in SHA256SUMS"
[ "$(sha "$tmp/$archive")" = "$want" ] || die "checksum mismatch for $archive"

tar -xzf "$tmp/$archive" -C "$tmp"
mkdir -p "$DIR"
# Replace, do not overwrite in place: a running ferabido keeps its file.
cp "$tmp/ferabido-$target/ferabido" "$DIR/.ferabido.new"
chmod 755 "$DIR/.ferabido.new"
mv -f "$DIR/.ferabido.new" "$DIR/ferabido"
ln -sf ferabido "$DIR/fer"
if [ "$os" = apple-darwin ]; then
    xattr -d com.apple.quarantine "$DIR/ferabido" 2>/dev/null || true
fi
say "Installed $("$DIR/ferabido" --version | head -n 1) to $DIR/ferabido (also as fer)"

case ":$PATH:" in
    *":$DIR:"*) ;;
    *) say ""
       say "$DIR is not in your PATH. Add this line to your shell profile:"
       say "    export PATH=\"$DIR:\$PATH\"" ;;
esac

say ""
if ! "$DIR/ferabido" setup -h >/dev/null 2>&1; then
    # Releases before `ferabido setup`.
    say "To use Ferabido as git: ln -s ferabido $DIR/git  (undo: rm $DIR/git)"
    exit 0
fi
case "$AS_GIT" in
    yes) "$DIR/ferabido" setup --as-git ;;
    no) say "To use Ferabido as git later: ferabido setup --as-git" ;;
    ask)
        # Piped into sh, stdin is this script: ask on the terminal.
        if [ -r /dev/tty ] && { : </dev/tty; } 2>/dev/null; then
            "$DIR/ferabido" setup --as-git --ask </dev/tty
        else
            say "To use Ferabido as git: ferabido setup --as-git"
            say "(undo at any time: ferabido setup --as-git --undo)"
        fi ;;
esac
