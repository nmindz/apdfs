#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (C) 2026 Evandro Camargo
# Compare `apdfs --raw` with /bin/df on this machine across flag combinations:
# text byte for byte, JSON after parsing (libxo pads some strings with spaces).
# Live counters move between the two runs, so each case is retried before it fails.
# Usage: scripts/parity.sh [path/to/apdfs]
set -u

bin=${1:-.build/release/apdfs}
failures=0
trim='walk(if type == "string" then gsub("^ +| +$"; "") else . end)'

# compare ENV-ASSIGNMENT|- DF-ARGS...
compare() {
	assignment=$1
	shift
	[ "$assignment" = - ] && assignment=APDFS_PARITY=1
	attempt=0
	while [ $attempt -lt 5 ]; do
		expected=$(env "$assignment" /bin/df "$@" 2>/dev/null; echo "status=$?")
		actual=$(env "$assignment" "$bin" --raw "$@" 2>/dev/null; echo "status=$?")
		[ "$expected" = "$actual" ] && { echo "ok    $assignment df $*"; return; }
		attempt=$((attempt + 1))
	done
	echo "FAIL  $assignment df $*"
	printf '%s\n' "$expected" >/tmp/apdfs-parity-expected
	printf '%s\n' "$actual" >/tmp/apdfs-parity-actual
	diff /tmp/apdfs-parity-expected /tmp/apdfs-parity-actual | sed -n '1,12p'
	failures=$((failures + 1))
}

compare_json() {
	attempt=0
	while [ $attempt -lt 5 ]; do
		expected=$(/bin/df --libxo json "$@" 2>/dev/null | jq -S "$trim")
		actual=$("$bin" --raw --libxo json "$@" 2>/dev/null | jq -S "$trim")
		[ "$expected" = "$actual" ] && { echo "ok    df --libxo json $*"; return; }
		attempt=$((attempt + 1))
	done
	echo "FAIL  df --libxo json $*"
	failures=$((failures + 1))
}

for flags in "" -h -H -k -m -g -P -b -I -i -Y -a -l -n "-," -hY -kIY -Pk -kP -c -ch -ck -cI; do
	# shellcheck disable=SC2086
	compare - $flags
done
compare - -h /
compare - -k / /System/Volumes/Data /nonexistent
compare - -T apfs -h
compare - -T noapfs -k
compare - -l -T nfs -k
compare - -t apfs -k
compare - -h "map auto_home"
compare - -k /dev/null
compare BLOCKSIZE=1000 -I
compare BLOCKSIZE=2k -I
compare BLOCKSIZE=1m -Y
compare BLOCKSIZE=xyz -I
compare COMMAND_MODE=legacy -k
compare COMMAND_MODE=legacy -t apfs -k
compare_json -k
compare_json -h -Y
compare_json -H -I /

if [ $failures -eq 0 ]; then
	echo "all cases match /bin/df"
else
	echo "$failures case(s) differ"
	exit 1
fi
