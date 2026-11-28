// SPDX-License-Identifier: GPL-3.0-or-later AND BSD-3-Clause
// Copyright (C) 2026 Evandro Camargo
// Option wording derived from df(1). See THIRD_PARTY_NOTICES.md.

import ArgumentParser

/// Source of the man page (`make man`). Never parses real input: `OptionParser` does,
/// with df's getopt semantics; `CommandDocsTests` keeps the two in agreement.
public struct APDFSCommand: ParsableCommand {
    public static let configuration = CommandConfiguration(
        commandName: "apdfs",
        abstract: "display free disk space, counting APFS purgeable space as available",
        discussion: discussion,
        version: Runner.version,
        helpNames: [.long]
    )

    @Option(name: .customLong("libxo"), help: ArgumentHelp(
        "Generate structured output.",
        discussion: "Comma separated values: text, json, xml, pretty. Also accepted as --libxo=VALUE or the brief form --libxo:TJXP. Any other libxo option is an error.",
        valueName: "options"
    ))
    var libxo: String?

    @Flag(name: .customShort("a"), help: "Show all mount points, including those mounted with the MNT_IGNORE flag. Implied for file systems named on the command line.")
    var all = false

    @Flag(name: .customShort("b"), help: "Use 512 byte blocks, overriding BLOCKSIZE. Same as -P. The -k option overrides this option.")
    var b512 = false

    @Flag(name: .customShort("c"), help: "Display a grand total. Each APFS container and volume counts once; see APFS ACCOUNTING.")
    var total = false

    @Flag(name: .customShort("g"), help: "Use 1073741824 byte (1 Gibibyte) blocks, overriding BLOCKSIZE.")
    var gib = false

    @Flag(name: .customShort("h"), help: "Human-readable output with unit suffixes based on powers of 1024 (Bi, Ki, Mi, Gi, Ti, Pi), at most four digits. Applies to Size, Used, Avail and Purgeable; iused and ifree are scaled by powers of 1000.")
    var human = false

    @Flag(name: [.customShort("H"), .customLong("si")], help: "Same as -h but based on powers of 1000.")
    var si = false

    @Flag(name: .customShort("I"), help: "Suppress inode counts.")
    var noInodes = false

    @Flag(name: .customShort("i"), help: "Include used and free inode counts. The default, to conform to SUSv3. A file system without inodes shows - instead of the percentage.")
    var inodes = false

    @Flag(name: .customShort("k"), help: "Use 1024 byte (1 Kibibyte) blocks, overriding -P and BLOCKSIZE.")
    var kib = false

    @Flag(name: .customShort("l"), help: "Select locally-mounted file systems. Combined with -T, types are added or excluded according to that option.")
    var local = false

    @Flag(name: .customShort("m"), help: "Use 1048576 byte (1 Mebibyte) blocks, overriding BLOCKSIZE.")
    var mib = false

    @Flag(name: .customShort("n"), help: "Print previously obtained, possibly stale, statistics instead of requesting new ones. Ignored for operands named on the command line.")
    var noWait = false

    @Flag(name: .customShort("P"), help: "Use 512 byte blocks, overriding BLOCKSIZE. Same as -b. The -g and -k options override this option. Also suppresses inode counts.")
    var posix = false

    @Flag(name: [.customShort("p"), .customLong("purgeable")], help: "(apdfs only) Add a Purgeable column: the container-wide purgeable estimate already counted in Avail.")
    var purgeable = false

    @Flag(name: .customLong("raw"), help: "(apdfs only) Report statfs(2) figures untouched, exactly as df(1) does, without querying purgeable space.")
    var raw = false

    @Option(name: .customShort("T"), help: ArgumentHelp(
        "Select file systems by type.",
        discussion: "A comma separated list; a \"no\" prefix excludes the listed types instead. apdfs -T nonfs,mfs lists all file systems except NFS and MFS.",
        valueName: "type"
    ))
    var types: String?

    @Flag(name: .customShort("t"), help: "A no-op, except that a first operand naming no existing file is taken as a type list, as with -T. In legacy mode it takes an argument and acts like -T.")
    var bareT = false

    @Flag(name: .customShort("Y"), help: "Include file system type.")
    var showType = false

    @Flag(name: .customShort(","), help: "Group sizes by thousands with the locale's non-monetary separator. No effect without one.")
    var thousands = false

    @Argument(help: ArgumentHelp("A file on the file system to report, or its device. All mounted file systems when omitted.", valueName: "file | filesystem"))
    var operands: [String] = []

    public init() {}

    static let discussion = """
        A drop-in replacement for df(1) on macOS. It accepts the same options, prints the same columns in the same layout and exits with the same status codes, but corrects APFS volumes: space macOS will purge on demand (local Time Machine snapshots, caches, evictable iCloud files) is reported as available instead of used. Block counts default to 512-byte units; with no operand every mounted file system is shown.

        APFS ACCOUNTING. No statfs(2) field holds purgeable space. apdfs asks Foundation, per volume, for NSURLVolumeAvailableCapacityForImportantUsageKey minus NSURLVolumeAvailableCapacityKey, clamped at zero. APFS volumes share their container's free space, so the container's estimate is the largest any of its volumes reports; the container comes from the device name (/dev/disk3s1s1 and /dev/disk3s5 are both container disk3). Unless --raw is given, each APFS row changes as follows. Avail is f_bavail plus the container's estimate, on every volume of the container, including volumes such as /System/Volumes/VM that report none. Used is ATTR_VOL_SPACEUSED, as df(1) reads it, minus the volume's own estimate on writable volumes; the sealed, read-only system snapshot keeps its usage. Capacity is Used over Used plus Avail, rounded as df(1) rounds it. Size, inode counts and non-APFS file systems are unchanged. The estimate is macOS's own and can lag a purge already under way: an upper bound on what the system reclaims on demand, not space a single write can fill at once.

        DIFFERENCES FROM DF. APFS Avail, Used and Capacity include purgeable space as above. -p, --purgeable, --raw, --help and --version exist only in apdfs. The -c total counts each APFS container's size, free and purgeable space once and each volume's usage once, where df(1) sums the shared container once per mount and reports several times the disk's size; --raw -c keeps df's sum. JSON and XML output carry purgeable-blocks (purgeable with -h or -H) unless --raw is given. The -c total is a "total" object beside the "filesystem" list, where df(1) repeats the "filesystem" key and most JSON parsers drop the real list. Structured values carry no libxo padding. Only the text, json, xml and pretty libxo options are accepted. df(1) -c prints a spurious getattrlist warning; apdfs does not.

        ENVIRONMENT. BLOCKSIZE sets the report unit as getbsize(3) does: bytes, or a number scaled by k, m or g, from 512 bytes to 1G, clamped with a warning. COMMAND_MODE=legacy selects legacy mode (see compat(5)): the capacity percentage is rounded down instead of up, inodes are not shown by default, the available column is headed Avail, and -t takes a type list like -T.

        EXIT STATUS. 0 on success. 1 when an operand cannot be found, is not mounted or does not match the -T or -l selection; the other operands are still reported. 64 on a usage error.

        EXAMPLES. "apdfs -h /" shows the root file system with purgeable space counted as available. "apdfs -hp /System/Volumes/Data" adds the Purgeable column. "apdfs --raw -I -k" prints exactly what "df -I -k" would. "apdfs --libxo json -k /" emits JSON with available-blocks and purgeable-blocks.

        SEE ALSO. df(1), lsvfs(1), statfs(2), getattrlist(2), getbsize(3), getmntinfo(3), localeconv(3), compat(5), diskutil(8), tmutil(8).

        LICENSE. Copyright (C) 2026 Evandro Camargo. GNU General Public License, version 3 or later. Option behavior derived from BSD df(1), getbsize(3) and humanize_number(3); see THIRD_PARTY_NOTICES.md.
        """
}
