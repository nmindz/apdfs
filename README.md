# apdfs

An APFS-aware `df` for macOS. Same flags, same output layout, same exit codes as `/bin/df` — but space macOS will purge on demand (local snapshots, caches, iCloud-evictable files) is reported as available instead of used.

```
$ /bin/df -h /System/Volumes/Data
Filesystem      Size    Used   Avail Capacity iused ifree %iused  Mounted on
/dev/disk3s5   460Gi   379Gi    43Gi    90%    3.8M  450M    1%   /System/Volumes/Data

$ apdfs -hp /System/Volumes/Data
Filesystem      Size    Used   Avail Purgeable Capacity iused ifree %iused  Mounted on
/dev/disk3s5   460Gi   351Gi    71Gi      29Gi    84%    3.8M  446M    1%   /System/Volumes/Data
```

`Avail` now matches what Finder calls "Available", so scripts and agents that check free space before a build stop concluding the disk is full when tens of gigabytes are one purge away.

## Install with Homebrew

Apple Silicon, macOS 13 or later:

```sh
brew install nmindz/tap/apdfs
```

This installs the released binary and `man apdfs`. `brew upgrade apdfs` follows new releases.

## Build and install from source

Requires macOS 13+ and Xcode (or the Swift toolchain). The only dependency is Apple's [swift-argument-parser](https://github.com/apple/swift-argument-parser) 1.8.2, used solely to generate the man page; parsing stays df-compatible.

```sh
make install        # builds as you, then sudo-copies apdfs and its man page under /usr/local
make uninstall
```

`/usr/local/bin` is the first entry in `/etc/paths`, so every login shell — and every agent spawned from one — finds `apdfs` the way it finds `df`. `/bin`, `/usr/bin` and `/usr/sbin` are not an option: they live on the sealed system volume, which macOS mounts read-only even for root and even with SIP disabled; `make install` refuses them. `PREFIX`, `BINDIR` and `DESTDIR` override the location (`make install PREFIX=$HOME/.local SUDO=` for a per-user install). `make help` lists every target.

## Manual page

`man apdfs` documents every option, the APFS accounting and each difference from `/bin/df`. The page is never edited by hand: `make build`, `make release` and `make install` regenerate it from `Sources/APDFSCore/Command.swift` with swift-argument-parser's `generate-manual` plugin. `scripts/man.sh` then turns the `UPPER CASE.` paragraphs into sections and fails the build on any `mandoc -T lint` warning. A test fails when `OptionParser` accepts a flag the command does not document, or the reverse, so the page cannot drift from what the binary does. `make man` regenerates it alone, into `.build/man/apdfs.1`.

## Usage

```
apdfs [--libxo] [-b | -g | -H | -h | -k | -m | -P] [-acIilnpY] [-,] [-T type] [-t type]
      [--raw] [--purgeable] [file | filesystem ...]
```

Every `/bin/df` option behaves as documented in `df(1)`, including `BLOCKSIZE`, `COMMAND_MODE=legacy`, `--si`, the Unix 2003 `-t` quirk and `--libxo json|xml[,pretty]`.

apdfs adds:

| Option | Effect |
| --- | --- |
| `-p`, `--purgeable` | Add a `Purgeable` column: the estimate already counted in `Avail`. |
| `--raw` | Report `statfs(2)` figures untouched, exactly like `/bin/df`. |
| `--help`, `--version` | Print usage or version. |

JSON and XML output always carry the estimate (`purgeable-blocks`, or `purgeable` with `-h`/`-H`) unless `--raw` is given.

## How the numbers are computed

macOS has no `statfs` field for purgeable space. Foundation exposes it indirectly through two per-volume capacities: `volumeAvailableCapacityForImportantUsage` (room an app would get after the system purges what it can) and `volumeAvailableCapacity` (room right now). Their difference is the purgeable estimate, clamped at zero. This is the same method Broza uses.

APFS volumes share their container's free space, so the estimate is a container property:

- **Avail**: `f_bavail` plus the largest estimate any volume of the same container reports. Every volume in the container gets it — `apdfs /System/Volumes/VM` asks the Data volume.
- **Used**: `ATTR_VOL_SPACEUSED`, as `/bin/df` reads it, minus the volume's own estimate on writable volumes. The sealed, read-only system snapshot keeps its usage.
- **Capacity**: `Used / (Used + Avail)`, rounded the way `/bin/df` rounds it.
- **Size**, inode columns and non-APFS file systems are untouched.
- **`-c` total**: each APFS container's size, free and purgeable space counts once, and each volume's usage counts once (a snapshot mount and its live volume are one volume). `/bin/df` instead sums the shared container once per mount, which on a stock Mac reports a 2.8 TiB total for a 500 GB disk. `--raw -c` keeps that behavior.

The estimate is macOS's own and can lag a purge that is already under way. Treat it as an upper bound on what the system will reclaim on demand, not as space you can fill instantly with a single write.

## Differences from `/bin/df` in structured output

- No libxo padding inside JSON values or XML text (`"type":"apfs"`, not `"apfs  "`; `"-"`, not `"    -"`).
- The `-c` line is a `total` object next to the `filesystem` list. `/bin/df` emits a second `filesystem` key in the same JSON object, which most JSON parsers resolve by discarding the real list.
- Only the `text`, `json`, `xml` and `pretty` libxo options are accepted; anything else is an error rather than being ignored.
- `/bin/df -c` prints a spurious `getattrlist failed for :` warning; apdfs does not.

## Verification

```sh
make test       # unit tests; warnings are errors (Package.swift)
make parity     # `apdfs --raw` vs /bin/df on this machine, 40 flag combinations
make check      # test and parity
```

## Releases

`.github/workflows/pipeline.yml` runs on every push and pull request to `master`. The test job runs the unit tests on a `macos-26` (Apple Silicon) runner while a second job asks semantic-release, in dry-run mode, which version the Conventional Commits since the last tag call for. Only when the tests pass does the build job compile, once: it stamps that version into `Sources/APDFSCore/Version.swift`, builds the release binary and man page, compares it with the runner's `/bin/df`, and uploads `apdfs-VERSION-darwin-arm64.tar.gz` plus its `.sha256` as a workflow artifact. When a release is due, semantic-release publishes that same artifact: `scripts/release-verify.sh` refuses to tag unless the artifact exists, verifies and carries the version; then it writes `CHANGELOG.md`, commits it with the version file, tags `vX.Y.Z` and creates the GitHub Release. The tap job finally rewrites `Formula/apdfs.rb` in [nmindz/homebrew-tap](https://github.com/nmindz/homebrew-tap) with the new URL and checksum, pushing through the `TAP_DEPLOY_KEY` deploy key. `feat` cuts a minor release, `fix`, `perf` and `refactor` a patch, a breaking change a major; `docs`, `build`, `ci`, `chore`, `style` and `test` cut none.

See [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md) for the BSD code apdfs reimplements.

## License

Copyright (C) 2026 Evandro Camargo

This program is free software: you can redistribute it and/or modify it under the terms of the GNU General Public License as published by the Free Software Foundation, either version 3 of the License, or (at your option) any later version.

This program is distributed in the hope that it will be useful, but WITHOUT ANY WARRANTY; without even the implied warranty of MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE. See the GNU General Public License for more details.

You should have received a copy of the GNU General Public License along with this program. If not, see <https://www.gnu.org/licenses/>. The full text is in [LICENSE](LICENSE); BSD notices for ported code are in [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md).
