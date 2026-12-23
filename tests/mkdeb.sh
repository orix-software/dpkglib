#!/bin/bash
# Build an Orix package from a folder : tar, then zx02 (max offset 255, like bpm).
#   tests/mkdeb.sh <folder> <package.deb>
# The folder must contain etc/bpm/<name>/<version>/bpm.tml (bpm build does it).
# Needs zx02 in the PATH : https://github.com/dmsc/zx02
set -e
DIR=${1:?usage: $0 <folder> <package.deb>}
DEB=${2:?usage: $0 <folder> <package.deb>}
TMP=$(mktemp)
trap 'rm -f "$TMP"' EXIT
tar --format=ustar --owner=0 --group=0 -C "$DIR" -cf "$TMP" $(ls "$DIR")
rm -f "$DEB"
zx02 -m 255 "$TMP" "$DEB"
