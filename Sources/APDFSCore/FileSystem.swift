// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Evandro Camargo

/// The subset of `struct statfs` df reads, plus the per-volume figures macOS adds.
public struct FileSystem: Equatable, Sendable {
    public var device: String
    public var mountPoint: String
    public var type: String
    public var blockSize: UInt64
    public var blocks: UInt64
    public var freeBlocks: UInt64
    public var availableBlocks: UInt64
    public var files: UInt64
    public var freeFiles: UInt64
    public var readOnly: Bool
    /// `ATTR_VOL_SPACEUSED` in bytes; `nil` where the volume does not report it.
    public var spaceUsedBytes: UInt64?
    /// Bytes macOS would reclaim for this volume (important-usage minus available), `nil` if unknown.
    public var purgeableBytes: UInt64?

    public init(
        device: String,
        mountPoint: String,
        type: String,
        blockSize: UInt64,
        blocks: UInt64,
        freeBlocks: UInt64,
        availableBlocks: UInt64,
        files: UInt64,
        freeFiles: UInt64,
        readOnly: Bool = false,
        spaceUsedBytes: UInt64? = nil,
        purgeableBytes: UInt64? = nil
    ) {
        self.device = device
        self.mountPoint = mountPoint
        self.type = type
        self.blockSize = blockSize
        self.blocks = blocks
        self.freeBlocks = freeBlocks
        self.availableBlocks = availableBlocks
        self.files = files
        self.freeFiles = freeFiles
        self.readOnly = readOnly
        self.spaceUsedBytes = spaceUsedBytes
        self.purgeableBytes = purgeableBytes
    }

    public var isAPFS: Bool { type == "apfs" }
}

/// Where an APFS volume lives, from its BSD device name.
public struct APFSLocation: Equatable, Hashable, Sendable {
    /// Synthesized container disk, e.g. `disk3`.
    public let container: String
    /// Volume, snapshot suffix stripped, e.g. `disk3s1` for `disk3s1s1`.
    public let volume: String

    /// `/dev/diskN`, `/dev/diskNsM` or `/dev/diskNsMsK`; `nil` for anything else.
    public init?(device: String) {
        guard device.hasPrefix("/dev/disk") else { return nil }
        let parts = device.dropFirst("/dev/disk".count).split(separator: "s", omittingEmptySubsequences: false)
        guard (1...3).contains(parts.count),
              parts.allSatisfy({ !$0.isEmpty && $0.allSatisfy(\.isASCII) && $0.allSatisfy(\.isNumber) })
        else { return nil }
        container = "disk\(parts[0])"
        volume = parts.count >= 2 ? "\(container)s\(parts[1])" : container
    }
}

/// `-T` / `-l` file system type selection, as `makevfslist` and `checkvfsselected` do it.
public struct TypeFilter: Equatable, Sendable {
    public struct List: Equatable, Sendable {
        public let names: [String]
        public let exclude: Bool

        public init(_ spec: String) {
            var body = Substring(spec)
            exclude = body.hasPrefix("no")
            if exclude { body = body.dropFirst(2) }
            names = body.split(separator: ",", omittingEmptySubsequences: false).map(String.init)
        }

        /// `checkvfsname`: 1 means skip, 0 means keep.
        func check(_ type: String) -> Int {
            if names.contains(type) { return exclude ? 1 : 0 }
            return exclude ? 0 : 1
        }
    }

    public let types: List?
    public let local: List?

    /// `networkTypes` lists VFS types without `MNT_LOCAL`; `nil` when `-l` was not given.
    public init(types: String?, networkTypes: [String]?) {
        self.types = types.map(List.init)
        if let networkTypes, !networkTypes.isEmpty {
            local = List("no" + networkTypes.joined(separator: ","))
        } else {
            local = nil
        }
    }

    public var isActive: Bool { types != nil || local != nil }

    public func selects(_ type: String) -> Bool {
        guard let types else { return (local?.check(type) ?? 0) == 0 }
        var result = types.check(type)
        if let local, local.check(type) == (types.exclude ? 1 : 0) {
            result = types.exclude ? 1 : 0
        }
        return result == 0
    }
}
