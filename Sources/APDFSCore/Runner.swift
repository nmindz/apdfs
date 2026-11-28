// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Evandro Camargo

import Darwin

public struct RunResult: Equatable, Sendable {
    public var stdout: String
    public var stderr: String
    public var status: Int32
}

/// df's `main`, with every system call behind `SystemProbe`.
public struct Runner {
    public static let version = "0.1.0"

    let probe: SystemProbe
    let program: String
    let environment: [String: String]
    let decimalPoint: String
    let thousandsSeparator: String

    public init(
        probe: SystemProbe,
        program: String = "apdfs",
        environment: [String: String],
        decimalPoint: String = ".",
        thousandsSeparator: String = ""
    ) {
        self.probe = probe
        self.program = program
        self.environment = environment
        self.decimalPoint = decimalPoint
        self.thousandsSeparator = thousandsSeparator
    }

    /// `COMPAT_MODE("bin/df", "unix2003")`: on unless `COMMAND_MODE=legacy`.
    var unix2003: Bool { environment["COMMAND_MODE"]?.lowercased() != "legacy" }

    public func run(_ arguments: [String]) -> RunResult {
        var stderr = ""
        func warn(_ message: String) { stderr += "\(program): \(message)\n" }

        var options: Options
        switch OptionParser.parse(arguments, unix2003: unix2003) {
        case .run(let parsed):
            options = parsed
        case .help:
            return RunResult(stdout: OptionParser.usage(unix2003: unix2003) + "\n", stderr: "", status: 0)
        case .version:
            let notice = """
                \(program) \(Self.version)
                Copyright (C) 2026 Evandro Camargo
                License GPLv3+: GNU GPL version 3 or later <https://gnu.org/licenses/gpl.html>.
                This is free software: you are free to change and redistribute it.
                There is NO WARRANTY, to the extent permitted by law.

                """
            return RunResult(stdout: notice, stderr: "", status: 0)
        case .usage(let message):
            warn(message)
            return RunResult(stdout: "", stderr: stderr + OptionParser.usage(unix2003: unix2003) + "\n", status: 64)
        case .fatal(let message):
            warn(message)
            return RunResult(stdout: "", stderr: stderr, status: 1)
        }

        let blockSize = BlockSize(environment: options.blockSizeOverride ?? environment["BLOCKSIZE"])
        blockSize.warnings.forEach(warn)

        var networkTypes: [String]?
        if options.localOnly {
            let (types, warnings) = probe.networkTypes()
            warnings.forEach(warn)
            networkTypes = types
        }

        // Unix 2003 `-t` with no -T: a first operand that does not exist is a type list.
        if options.typeList == nil, options.bareT, let first = options.operands.first,
           probe.kind(of: first) == .missing(errno: ENOENT)
        {
            options.typeList = first
            options.operands.removeFirst()
        }
        let filter = TypeFilter(types: options.typeList, networkTypes: networkTypes)

        var status: Int32 = 0
        var selected: [FileSystem] = []
        if options.operands.isEmpty {
            let cached = probe.mounts(wait: false)
            if !filter.isActive {
                selected = options.noWait ? cached : probe.mounts(wait: true)
            } else {
                for fs in cached where filter.selects(fs.type) {
                    if options.noWait {
                        selected.append(fs)
                        continue
                    }
                    switch probe.statfs(fs.mountPoint) {
                    case .success(let fresh): selected.append(fresh)
                    case .failure:
                        warn("\(fs.mountPoint) stats possibly stale")
                        selected.append(fs)
                    }
                }
            }
        } else {
            for operand in options.operands {
                let mountPoint: String
                switch probe.kind(of: operand) {
                case .missing(let code):
                    guard let found = mountedOn(device: operand) else {
                        warn("\(operand): \(Errno(code))")
                        status = 1
                        continue
                    }
                    mountPoint = found
                case .device:
                    guard let found = mountedOn(device: operand) else {
                        warn("\(operand): not mounted")
                        status = 1
                        continue
                    }
                    mountPoint = found
                case .other:
                    mountPoint = operand
                }
                switch probe.statfs(mountPoint) {
                case .failure(let code):
                    warn("\(mountPoint): \(code)")
                    status = 1
                case .success(let fs):
                    guard filter.selects(fs.type) else {
                        status = 1
                        continue
                    }
                    selected.append(fs)
                }
            }
        }

        for index in selected.indices {
            if selected[index].blockSize == 0 {
                warn("File system \(selected[index].mountPoint) does not have a block size, assuming 512.")
                selected[index].blockSize = 512
            }
            guard selected[index].blocks > selected[index].freeBlocks else { continue }
            switch probe.spaceUsed(selected[index].mountPoint) {
            case .success(let bytes): selected[index].spaceUsedBytes = bytes
            case .failure(let code): warn("getattrlist failed for \(selected[index].mountPoint): \(code)")
            }
        }

        var shared: [String: UInt64] = [:]
        if !options.raw {
            shared = attachPurgeable(&selected)
        }

        let rows = selected.map { Accounting.row($0, containerPurgeable: shared, raw: options.raw) }
        let total = options.total ? Accounting.total(selected, rows: rows, raw: options.raw) : nil
        let context = RenderContext(
            options: options,
            unix2003: unix2003,
            blockSize: blockSize,
            decimalPoint: decimalPoint,
            thousandsSeparator: thousandsSeparator
        )
        let output: String
        switch options.style {
        case .text:
            output = rows.isEmpty && total == nil ? "" : TextRenderer.render(rows: rows, total: total, context: context)
        case .json, .xml:
            output = StructuredRenderer.render(rows: rows, total: total, context: context)
        }
        return RunResult(stdout: output, stderr: stderr, status: status)
    }

    /// Fill each APFS row's own estimate and return every touched container's estimate.
    /// Sibling volumes are asked too: `df /System/Volumes/VM` shares the Data volume's purgeable space.
    private func attachPurgeable(_ selected: inout [FileSystem]) -> [String: UInt64] {
        let containers = Set(selected.filter(\.isAPFS).compactMap { APFSLocation(device: $0.device)?.container })
        guard !containers.isEmpty else { return [:] }

        var asked: [String: UInt64?] = [:]
        func ask(_ mountPoint: String) -> UInt64? {
            if let known = asked[mountPoint] { return known }
            let answer = probe.purgeable(mountPoint)
            asked[mountPoint] = answer
            return answer
        }

        var everything = selected
        for fs in probe.mounts(wait: false) where fs.isAPFS {
            guard let location = APFSLocation(device: fs.device), containers.contains(location.container) else { continue }
            everything.append(fs)
        }
        for index in everything.indices where everything[index].isAPFS {
            everything[index].purgeableBytes = ask(everything[index].mountPoint)
        }
        for index in selected.indices where selected[index].isAPFS {
            selected[index].purgeableBytes = ask(selected[index].mountPoint)
        }
        return Accounting.containerPurgeable(everything)
    }

    /// `getmntpt`: mount point of the file system whose `f_mntfromname` is `device`.
    private func mountedOn(device: String) -> String? {
        probe.mounts(wait: false).first { $0.device == device }?.mountPoint
    }
}
