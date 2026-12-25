#!/bin/sh
set -eu

ROOT=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
RPMDIR=$ROOT/rpm
OUT=${1:-$ROOT/rpm/packages}
mkdir -p "$OUT"

command -v rpmbuild >/dev/null 2>&1 || {
    echo "rpmbuild is required; install rpm-build on an ALT build host" >&2
    exit 127
}

"$ROOT/scripts/prepare-rpm-sources.sh"

for spec in \
    "$RPMDIR/kernel-image-qualcomm-sm7150.spec" \
    "$RPMDIR/alsa-ucm-conf-sm7150.spec" \
    "$RPMDIR/startup-config-xiaomi-davinci.spec"; do
    rpmbuild -ba --define "_topdir $RPMDIR/.rpmbuild" \
        --define "_rpmdir $OUT" --define "_srcrpmdir $OUT" "$spec"
done
