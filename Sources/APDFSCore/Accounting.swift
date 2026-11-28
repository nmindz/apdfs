// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Evandro Camargo

/// One printed line, in units of `blockSize` bytes, ready for any renderer.
public struct Row: Equatable, Sendable {
    public var name: String
    public var type: String
    /// `nil` for the `-c` total line.
    public var mountPoint: String?
    public var blockSize: UInt64
    public var blocks: UInt64
    public var used: UInt64
    public var available: UInt64
    /// Container-wide purgeable estimate already counted in `available`.
    public var purgeable: UInt64
    /// `blocks - free`: df sizes the Used column from this, not from `used`.
    public var allocated: UInt64
    public var files: UInt64
    public var freeFiles: UInt64
}

public enum Accounting {
    /// statfs block size df divides the total line into (`DEV_BSIZE`).
    static let totalBlockSize: UInt64 = 512

    /// Container key to the largest purgeable estimate any of its volumes reported.
    public static func containerPurgeable(_ filesystems: [FileSystem]) -> [String: UInt64] {
        var result: [String: UInt64] = [:]
        for fs in filesystems where fs.isAPFS {
            guard let location = APFSLocation(device: fs.device), let bytes = fs.purgeableBytes else { continue }
            result[location.container] = max(result[location.container] ?? 0, bytes)
        }
        return result
    }

    /// df's figures; unless `raw`, corrected so purgeable space counts as available, not used.
    public static func row(_ fs: FileSystem, containerPurgeable: [String: UInt64], raw: Bool) -> Row {
        let bsize = fs.blockSize
        var used: UInt64 = 0
        if fs.blocks > fs.freeBlocks {
            used = fs.spaceUsedBytes.map { $0 / bsize } ?? fs.blocks - fs.freeBlocks
        }
        var row = Row(
            name: fs.device,
            type: fs.type,
            mountPoint: fs.mountPoint,
            blockSize: bsize,
            blocks: fs.blocks,
            used: used,
            available: fs.availableBlocks,
            purgeable: 0,
            allocated: fs.blocks &- fs.freeBlocks,
            files: fs.files,
            freeFiles: fs.freeFiles
        )
        guard !raw, fs.isAPFS, let location = APFSLocation(device: fs.device) else { return row }

        let shared = (containerPurgeable[location.container] ?? 0) / bsize
        row.purgeable = shared
        row.available = fs.availableBlocks.addingSaturating(shared)
        // Purgeable files and snapshots live on the writable volume that reports them.
        if !fs.readOnly, let own = fs.purgeableBytes {
            row.used -= min(row.used, own / bsize)
        }
        return row
    }

    /// The `-c` line. Raw mode sums like df's `addstat`; otherwise each APFS
    /// container's size, free space and purgeable estimate count once.
    public static func total(_ filesystems: [FileSystem], rows: [Row], raw: Bool) -> Row {
        var total = Row(
            name: "total", type: "", mountPoint: nil, blockSize: totalBlockSize,
            blocks: 0, used: 0, available: 0, purgeable: 0, allocated: 0, files: 0, freeFiles: 0
        )
        if raw {
            var free: UInt64 = 0
            for fs in filesystems {
                let factor = fs.blockSize / totalBlockSize
                total.blocks &+= fs.blocks &* factor
                free &+= fs.freeBlocks &* factor
                total.available &+= fs.availableBlocks &* factor
                total.files &+= fs.files
                total.freeFiles &+= fs.freeFiles
            }
            total.used = total.blocks > free ? total.blocks - free : 0
            total.allocated = total.used
            return total
        }

        struct Container { var blocks: UInt64 = 0; var available: UInt64 = 0; var purgeable: UInt64 = 0; var freeFiles: UInt64 = 0 }
        struct Volume { var used: UInt64 = 0; var usedFiles: UInt64 = 0 }
        var containers: [String: Container] = [:]
        var volumes: [String: Volume] = [:]
        var usedFiles: UInt64 = 0

        for (fs, row) in zip(filesystems, rows) {
            let factor = row.blockSize / totalBlockSize
            let rowUsedFiles = row.files > row.freeFiles ? row.files - row.freeFiles : 0
            guard fs.isAPFS, let location = APFSLocation(device: fs.device) else {
                total.blocks &+= row.blocks &* factor
                total.used &+= row.used &* factor
                total.available &+= row.available &* factor
                total.freeFiles &+= row.freeFiles
                usedFiles &+= rowUsedFiles
                continue
            }
            var container = containers[location.container, default: Container()]
            container.blocks = max(container.blocks, row.blocks &* factor)
            container.available = max(container.available, row.available &* factor)
            container.purgeable = max(container.purgeable, row.purgeable &* factor)
            container.freeFiles = max(container.freeFiles, row.freeFiles)
            containers[location.container] = container

            var volume = volumes[location.volume, default: Volume()]
            volume.used = max(volume.used, row.used &* factor)
            volume.usedFiles = max(volume.usedFiles, rowUsedFiles)
            volumes[location.volume] = volume
        }
        for container in containers.values {
            total.blocks &+= container.blocks
            total.available &+= container.available
            total.purgeable &+= container.purgeable
            total.freeFiles &+= container.freeFiles
        }
        for volume in volumes.values {
            total.used &+= volume.used
            usedFiles &+= volume.usedFiles
        }
        total.allocated = total.used
        total.files = usedFiles &+ total.freeFiles
        return total
    }

    /// `fsbtoblk`: statfs blocks in report units, integer quirks included.
    public static func reportBlocks(_ count: UInt64, blockSize: UInt64, unit: UInt64) -> UInt64 {
        if blockSize != 0, blockSize < unit { return count / (unit / blockSize) }
        return count &* (blockSize / unit)
    }
}

extension UInt64 {
    func addingSaturating(_ other: UInt64) -> UInt64 {
        let (sum, overflow) = addingReportingOverflow(other)
        return overflow ? .max : sum
    }
}
