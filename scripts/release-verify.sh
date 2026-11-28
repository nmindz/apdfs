#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (C) 2026 Evandro Camargo
# semantic-release prepareCmd: the artifact the build job produced must exist, verify and
# carry this exact version, or no tag and no GitHub Release are created.
# Usage: scripts/release-verify.sh VERSION
set -eu

version=${1:?usage: scripts/release-verify.sh VERSION}
name=apdfs-$version-darwin-arm64.tar.gz
cd dist

for file in "$name" "$name.sha256"; do
	[ -s "$file" ] || { echo "missing artifact: dist/$file (built for another version?)" >&2; ls -l >&2; exit 1; }
done
sha256sum -c "$name.sha256"

extra=$(ls | grep -vxF -e "$name" -e "$name.sha256" || true)
[ -z "$extra" ] || { echo "unexpected artifacts: $extra" >&2; exit 1; }

tar -tzf "$name" | grep -qx "apdfs-$version-darwin-arm64/apdfs" || { echo "$name lacks the binary" >&2; exit 1; }
tar -tzf "$name" | grep -qx "apdfs-$version-darwin-arm64/apdfs.1" || { echo "$name lacks the man page" >&2; exit 1; }
