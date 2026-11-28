// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Evandro Camargo

@testable import APDFSCore
import Darwin

/// In-memory machine. Paths resolve to the mount whose mount point is their longest prefix.
final class FakeSystem: SystemProbe {
    var table: [FileSystem]
    var purgeableByMount: [String: UInt64] = [:]
    var devices: Set<String> = []
    var existing: Set<String> = []
    var network: [String]?
    private(set) var purgeableQueries: [String] = []

    init(_ table: [FileSystem]) {
        self.table = table
    }

    func mounts(wait: Bool) -> [FileSystem] { table }

    func statfs(_ path: String) -> Result<FileSystem, Errno> {
        let match = table
            .filter { path == $0.mountPoint || path.hasPrefix($0.mountPoint == "/" ? "/" : $0.mountPoint + "/") }
            .max { $0.mountPoint.count < $1.mountPoint.count }
        return match.map { .success($0) } ?? .failure(Errno(ENOENT))
    }

    func kind(of path: String) -> PathKind {
        if devices.contains(path) { return .device }
        if existing.contains(path) || table.contains(where: { $0.mountPoint == path }) { return .other }
        return .missing(errno: ENOENT)
    }

    func spaceUsed(_ mountPoint: String) -> Result<UInt64?, Errno> {
        .success(table.first { $0.mountPoint == mountPoint }?.spaceUsedBytes)
    }

    func purgeable(_ mountPoint: String) -> UInt64? {
        purgeableQueries.append(mountPoint)
        return purgeableByMount[mountPoint]
    }

    func networkTypes() -> (types: [String]?, warnings: [String]) { (network, []) }
}

enum Recorded {
    static let gib: UInt64 = 1 << 30

    /// `/System/Volumes/Hardware` as statfs(2) reported it on macOS 26.6.
    static let hardware = FileSystem(
        device: "/dev/disk1s3", mountPoint: "/System/Volumes/Hardware", type: "apfs",
        blockSize: 4096, blocks: 128_000, freeBlocks: 123_215, availableBlocks: 123_215,
        files: 4_928_703, freeFiles: 4_928_600, spaceUsedBytes: 2_240_512
    )

    static let autoHome = FileSystem(
        device: "map auto_home", mountPoint: "/System/Volumes/Data/home", type: "autofs",
        blockSize: 512, blocks: 0, freeBlocks: 0, availableBlocks: 0, files: 0, freeFiles: 0
    )

    /// A 460 GiB container with 40 GiB free and 30 GiB purgeable on the Data volume.
    static func container(purgeable: UInt64 = 30 * gib) -> (FakeSystem, [FileSystem]) {
        let blocks = 460 * gib / 4096
        let free = 40 * gib / 4096
        func volume(_ device: String, _ mount: String, usedGiB: UInt64, readOnly: Bool = false) -> FileSystem {
            FileSystem(
                device: device, mountPoint: mount, type: "apfs", blockSize: 4096,
                blocks: blocks, freeBlocks: free, availableBlocks: free,
                files: 1_000_000, freeFiles: 900_000, readOnly: readOnly,
                spaceUsedBytes: usedGiB * gib
            )
        }
        let table = [
            volume("/dev/disk3s1s1", "/", usedGiB: 15, readOnly: true),
            volume("/dev/disk3s6", "/System/Volumes/VM", usedGiB: 4),
            volume("/dev/disk3s5", "/System/Volumes/Data", usedGiB: 400),
            volume("/dev/disk3s1", "/System/Volumes/Update/mnt1", usedGiB: 15),
        ]
        let system = FakeSystem(table)
        system.purgeableByMount = ["/": purgeable, "/System/Volumes/Data": purgeable]
        return (system, table)
    }
}

extension Runner {
    init(_ probe: SystemProbe, environment: [String: String] = [:]) {
        self.init(probe: probe, program: "apdfs", environment: environment)
    }
}
