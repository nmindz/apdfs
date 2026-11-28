#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (C) 2026 Evandro Camargo
# Package an already-built release binary and man page; never builds.
# Usage: scripts/dist.sh VERSION BINARY MANPAGE [OUTDIR]
# Writes OUTDIR/apdfs-VERSION-darwin-arm64.tar.gz and its .sha256.
set -eu

version=${1:?usage: scripts/dist.sh VERSION BINARY MANPAGE [OUTDIR]}
binary=${2:?binary}
manpage=${3:?man page}
out=${4:-dist}
name=apdfs-$version-darwin-arm64

# The shipped binary must be arm64 and report the version it is released as.
lipo -archs "$binary" | grep -qx arm64 || { echo "$binary is not arm64-only: $(lipo -archs "$binary")" >&2; exit 1; }
"$binary" --version | head -1 | grep -qx "apdfs $version" || {
	echo "$binary reports '$("$binary" --version | head -1)', expected 'apdfs $version'" >&2
	exit 1
}

stage=$(mktemp -d)
trap 'rm -rf "$stage"' EXIT
mkdir "$stage/$name"
install -m 0755 "$binary" "$stage/$name/apdfs"
install -m 0644 "$manpage" "$stage/$name/apdfs.1"
install -m 0644 LICENSE README.md THIRD_PARTY_NOTICES.md "$stage/$name/"

mkdir -p "$out"
tar -C "$stage" --uid 0 --gid 0 --uname root --gname wheel -czf "$out/$name.tar.gz" "$name"
(cd "$out" && shasum -a 256 "$name.tar.gz" >"$name.tar.gz.sha256")
cat "$out/$name.tar.gz.sha256"
