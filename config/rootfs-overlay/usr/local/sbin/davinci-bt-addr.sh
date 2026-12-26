#!/bin/sh
set -eu

if ! btmgmt --index 0 info >/dev/null 2>&1; then
    MAC=$(sha256sum /etc/machine-id | sed 's/\(..\)\(..\)\(..\)\(..\)\(..\).*/02:\1:\2:\3:\4:\5/')
    btmgmt --index 0 public-addr "$MAC"
fi
