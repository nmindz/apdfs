// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Evandro Camargo

import Darwin
import Foundation

public enum PathKind: Equatable, Sendable {
    case missing(errno: Int32)
    case device
    case other
}

/// Everything apdfs asks the operating system. Faked in tests.
public protocol SystemProbe {
    /// `getmntinfo(3)`; `wait` refreshes instead of returning cached statistics.
    func mounts(wait: Bool) -> [FileSystem]
    /// `statfs(2)` of the file system holding `path`.
    func statfs(_ path: String) -> Result<FileSystem, Errno>
    func kind(of path: String) -> PathKind
    /// `ATTR_VOL_SPACEUSED` in bytes. `.success(nil)` where the volume does not support it.
    func spaceUsed(_ mountPoint: String) -> Result<UInt64?, Errno>
    /// Bytes macOS would purge on demand for the volume at `mountPoint`, `nil` if it will not say.
    func purgeable(_ mountPoint: String) -> UInt64?
    /// VFS types without `MNT_LOCAL`, plus diagnostics; `nil` when none could be read.
    func networkTypes() -> (types: [String]?, warnings: [String])
}

public struct DarwinSystem: SystemProbe {
    public init() {}

    public func mounts(wait: Bool) -> [FileSystem] {
        var buffer: UnsafeMutablePointer<statfs>?
        let count = getmntinfo(&buffer, wait ? MNT_WAIT : MNT_NOWAIT)
        guard count > 0, let buffer else { return [] }
        return (0..<Int(count)).map { Self.fileSystem(buffer[$0]) }
    }

    public func statfs(_ path: String) -> Result<FileSystem, Errno> {
        var info = Darwin.statfs()
        guard statfsCall(path, &info) == 0 else { return .failure(Self.lastError()) }
        return .success(Self.fileSystem(info))
    }

    public func kind(of path: String) -> PathKind {
        var info = Darwin.stat()
        guard statCall(path, &info) == 0 else { return .missing(errno: errno) }
        let type = info.st_mode & S_IFMT
        return type == S_IFCHR || type == S_IFBLK ? .device : .other
    }

    public func spaceUsed(_ mountPoint: String) -> Result<UInt64?, Errno> {
        var request = attrlist()
        request.bitmapcount = u_short(ATTR_BIT_MAP_COUNT)
        request.volattr = attrgroup_t(ATTR_VOL_INFO) | attrgroup_t(ATTR_VOL_SPACEUSED)
        // { u_int32_t length; off_t spaceused; } packed to 4-byte alignment.
        var reply = [UInt8](repeating: 0, count: 12)
        let status = reply.withUnsafeMutableBytes { bytes in
            getattrlist(mountPoint, &request, bytes.baseAddress, bytes.count, 0)
        }
        guard status == 0 else {
            let code = Self.lastError()
            return code.code == EINVAL ? .success(nil) : .failure(code)
        }
        return .success(reply.withUnsafeBytes { $0.loadUnaligned(fromByteOffset: 4, as: UInt64.self) })
    }

    public func purgeable(_ mountPoint: String) -> UInt64? {
        let url = URL(fileURLWithPath: mountPoint, isDirectory: true)
        let keys: Set<URLResourceKey> = [.volumeAvailableCapacityForImportantUsageKey, .volumeAvailableCapacityKey]
        guard let values = try? url.resourceValues(forKeys: keys),
              let important = values.volumeAvailableCapacityForImportantUsage,
              let available = values.volumeAvailableCapacity
        else { return nil }
        return Purgeable.estimate(importantUsage: important, available: Int64(available))
    }

    public func networkTypes() -> (types: [String]?, warnings: [String]) {
        var warnings: [String] = []
        var maxType: Int32 = 0
        var size = MemoryLayout<Int32>.size
        var mib: [Int32] = [CTL_VFS, VFS_GENERIC, VFS_MAXTYPENUM]
        guard sysctl(&mib, 3, &maxType, &size, nil, 0) == 0 else {
            return (nil, ["sysctl failed: \(Self.lastError())"])
        }
        var names: [String] = []
        for index in 0..<maxType {
            var conf = vfsconf()
            size = MemoryLayout<vfsconf>.size
            mib = [CTL_VFS, VFS_GENERIC, VFS_CONF, index]
            guard sysctl(&mib, 4, &conf, &size, nil, 0) == 0 else {
                let code = Self.lastError()
                if code.code != ENOTSUP { warnings.append("sysctl failed: \(code)") }
                continue
            }
            if conf.vfc_flags & Int32(MNT_LOCAL) == 0 {
                names.append(Self.string(conf.vfc_name))
            }
        }
        return (names.isEmpty ? nil : names, warnings)
    }

    static func fileSystem(_ info: Darwin.statfs) -> FileSystem {
        FileSystem(
            device: string(info.f_mntfromname),
            mountPoint: string(info.f_mntonname),
            type: string(info.f_fstypename),
            blockSize: UInt64(info.f_bsize),
            blocks: info.f_blocks,
            freeBlocks: info.f_bfree,
            availableBlocks: info.f_bavail,
            files: info.f_files,
            freeFiles: info.f_ffree,
            readOnly: info.f_flags & UInt32(MNT_RDONLY) != 0
        )
    }

    /// A fixed-size C `char[]` field as a Swift string.
    static func string<T>(_ field: T) -> String {
        withUnsafeBytes(of: field) { bytes in
            String(decoding: bytes.prefix(while: { $0 != 0 }), as: UTF8.self)
        }
    }

    static func lastError() -> Errno {
        Errno(errno)
    }
}

/// A C `errno` value; prints as `strerror(3)`.
public struct Errno: Error, Equatable, Sendable, CustomStringConvertible {
    public let code: Int32

    public init(_ code: Int32) {
        self.code = code
    }

    public var description: String { String(cString: strerror(code)) }
}

public enum Purgeable {
    /// Foundation reports both figures independently; a negative difference means nothing to purge.
    public static func estimate(importantUsage: Int64, available: Int64) -> UInt64 {
        let (difference, overflow) = importantUsage.subtractingReportingOverflow(available)
        guard !overflow, difference > 0 else { return 0 }
        return UInt64(difference)
    }
}

// File scope, where the libc functions are not shadowed by DarwinSystem's methods.
private func statfsCall(_ path: String, _ info: inout Darwin.statfs) -> Int32 { statfs(path, &info) }
private func statCall(_ path: String, _ info: inout Darwin.stat) -> Int32 { stat(path, &info) }
