#!/bin/sh
set -eu

ROOT=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
SRC=${1:-/home/germanio/sm7150-linux}
VERSION=7.1.0
RELEASE=rc3
NAME="linux-${VERSION}-${RELEASE}-sm7150"
DEST=${2:-"$ROOT/rpm/${NAME}.tar.xz"}

test -d "$SRC/.git" || { echo "kernel source is not a Git tree: $SRC" >&2; exit 1; }
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
git -C "$SRC" archive --format=tar --prefix="$NAME/" HEAD > "$tmp/$NAME.tar"
tar -rf "$tmp/$NAME.tar" --transform="s,^,$NAME/," \
    -C "$ROOT/rpm" config-sm7150-7.1.0-rc3
mkdir -p "$(dirname -- "$DEST")"
xz -T1 -c "$tmp/$NAME.tar" > "$DEST"
echo "created $DEST"
