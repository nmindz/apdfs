#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (C) 2026 Evandro Camargo
# Stamp VERSION into Sources/APDFSCore/Version.swift before a build.
# Usage: scripts/set-version.sh 1.2.3
set -eu

version=${1:?usage: scripts/set-version.sh VERSION}
case $version in
*[!0-9A-Za-z.+-]* | '') echo "invalid version: $version" >&2; exit 1 ;;
esac

file=Sources/APDFSCore/Version.swift
sed -E "s/(static let version = )\"[^\"]*\"/\1\"$version\"/" "$file" >"$file.tmp"
mv "$file.tmp" "$file"
grep -q "\"$version\"" "$file" || { echo "version not stamped into $file" >&2; exit 1; }
