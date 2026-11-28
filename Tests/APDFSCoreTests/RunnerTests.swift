// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Evandro Camargo

@testable import APDFSCore
import Foundation
import Testing

@Test func rawTextIsByteIdenticalToSystemDf() {
    // Captured from `/bin/df -c -k /System/Volumes/Hardware /System/Volumes/Data/home`.
    let expected = """
        Filesystem    1024-blocks  Used Available Capacity iused   ifree %iused  Mounted on
        /dev/disk1s3       512000  2188    492860     1%     103 4928600    0%   /System/Volumes/Hardware
        map auto_home           0     0         0   100%       0       0     -   /System/Volumes/Data/home
        total              512000 19140    492860     4%     103 4928600    0% \n
        """
    let system = FakeSystem([Recorded.hardware, Recorded.autoHome])
    let result = Runner(system).run(["--raw", "-c", "-k", "/System/Volumes/Hardware", "/System/Volumes/Data/home"])
    #expect(result.stdout == expected)
    #expect(result.status == 0)
}

@Test func humanTextWithTypeMatchesSystemDf() {
    let expected = """
        Filesystem    Type    Size    Used   Avail Capacity  Mounted on
        /dev/disk1s3  apfs   500Mi   2.1Mi   481Mi     1%    /System/Volumes/Hardware\n
        """
    let result = Runner(FakeSystem([Recorded.hardware])).run(["-IY", "-h", "/System/Volumes/Hardware"])
    #expect(result.stdout == expected)
}

@Test func purgeableSpaceIsAvailableOnEveryVolumeOfTheContainer() throws {
    let (system, _) = Recorded.container()
    let result = Runner(system).run(["-g", "-I"])
    let lines = result.stdout.split(separator: "\n").map { $0.split(separator: " ") }
    // Filesystem, 1G-blocks, Used, Available, Capacity, Mounted on
    let byMount = Dictionary(uniqueKeysWithValues: lines.dropFirst().map { (String($0[5]), $0) })
    for mount in ["/", "/System/Volumes/VM", "/System/Volumes/Data", "/System/Volumes/Update/mnt1"] {
        #expect(byMount[mount]?[3] == "70", "40 GiB free + 30 GiB purgeable on \(mount)")
    }
    #expect(byMount["/System/Volumes/Data"]?[2] == "370", "purgeable bytes are no longer counted as used")
    #expect(byMount["/"]?[2] == "15", "the sealed system snapshot keeps its own usage")
    #expect(byMount["/System/Volumes/Data"]?[4] == "85%")
}

@Test func rawModeReportsStatfsUntouchedAndAsksNothingOfFoundation() {
    let (system, _) = Recorded.container()
    let result = Runner(system).run(["--raw", "-g", "-I", "/System/Volumes/Data"])
    #expect(result.stdout.contains("     460  400        40    91%    /System/Volumes/Data"))
    #expect(system.purgeableQueries.isEmpty)
}

@Test func aVolumeWithoutItsOwnEstimateBorrowsItsSiblings() {
    let (system, _) = Recorded.container()
    let result = Runner(system).run(["-g", "-I", "-p", "/System/Volumes/VM"])
    #expect(result.stdout.contains("     460    4        70        30     6%    /System/Volumes/VM"), "\(result.stdout)")
    #expect(system.purgeableQueries.contains("/System/Volumes/Data"))
}

@Test func totalCountsEachContainerAndVolumeOnce() throws {
    let (system, table) = Recorded.container()
    let shared = Accounting.containerPurgeable(table.map { fs in
        var fs = fs
        fs.purgeableBytes = system.purgeableByMount[fs.mountPoint]
        return fs
    })
    let rows = table.map { fs -> Row in
        var fs = fs
        fs.purgeableBytes = system.purgeableByMount[fs.mountPoint]
        return Accounting.row(fs, containerPurgeable: shared, raw: false)
    }
    let total = Accounting.total(table, rows: rows, raw: false)
    let gib = Recorded.gib / 512
    #expect(total.blocks == 460 * gib)
    #expect(total.available == 70 * gib)
    #expect(total.purgeable == 30 * gib)
    // disk3s1 and its snapshot disk3s1s1 are one volume: 15 + 4 + 370.
    #expect(total.used == 389 * gib)

    let raw = Accounting.total(table, rows: rows, raw: true)
    #expect(raw.blocks == 4 * 460 * gib, "df's addstat sums the shared container once per mount")
}

@Test func structuredOutputCarriesPurgeableAndIsValidJSON() throws {
    let (system, _) = Recorded.container()
    let result = Runner(system).run(["--libxo", "json", "-c", "-k", "/System/Volumes/Data"])
    let object = try #require(try JSONSerialization.jsonObject(with: Data(result.stdout.utf8)) as? [String: Any])
    let info = try #require(object["storage-system-information"] as? [String: Any])
    let filesystems = try #require(info["filesystem"] as? [[String: Any]])
    let data = try #require(filesystems.first)
    #expect(data["purgeable-blocks"] as? Int == 30 * 1_048_576)
    #expect(data["available-blocks"] as? Int == 70 * 1_048_576)
    #expect(data["mounted-on"] as? String == "/System/Volumes/Data")
    let total = try #require(info["total"] as? [String: Any])
    #expect(total["mounted-on"] == nil)
}

@Test func humanXMLKeepsExactValuesAsAttributes() {
    let result = Runner(FakeSystem([Recorded.autoHome])).run(["--libxo", "xml,pretty", "-h", "/System/Volumes/Data/home"])
    #expect(result.stdout == """
        <storage-system-information>
          <filesystem>
            <name>map auto_home</name>
            <blocks value="0">0Bi</blocks>
            <used value="0">0Bi</used>
            <available value="0">0Bi</available>
            <purgeable value="0">0Bi</purgeable>
            <used-percent>100</used-percent>
            <inodes-used value="0">0</inodes-used>
            <inodes-free value="0">0</inodes-free>
            <inodes-used-percent>-</inodes-used-percent>
            <mounted-on>/System/Volumes/Data/home</mounted-on>
          </filesystem>
        </storage-system-information>\n
        """)
}

@Test func operandErrorsMatchDfAndSetExitStatus() {
    let system = FakeSystem([Recorded.hardware])
    system.devices = ["/dev/null"]
    let result = Runner(system).run(["-k", "/nonexistent", "/dev/null", "/System/Volumes/Hardware"])
    #expect(result.stderr == "apdfs: /nonexistent: No such file or directory\napdfs: /dev/null: not mounted\n")
    #expect(result.status == 1)
    #expect(result.stdout.contains("/System/Volumes/Hardware"))
}

@Test func deviceOperandResolvesThroughTheMountTable() {
    let system = FakeSystem([Recorded.hardware])
    system.devices = ["/dev/disk1s3"]
    let result = Runner(system).run(["-k", "/dev/disk1s3"])
    #expect(result.status == 0)
    #expect(result.stdout.contains("/System/Volumes/Hardware"))
}

@Test func typeMismatchOnOperandPrintsNothingAndFails() {
    let result = Runner(FakeSystem([Recorded.hardware])).run(["-T", "nfs", "/System/Volumes/Hardware"])
    #expect(result.stdout.isEmpty)
    #expect(result.status == 1)
}

@Test func bareTTurnsMissingFirstOperandIntoTypeList() {
    let result = Runner(FakeSystem([Recorded.hardware, Recorded.autoHome])).run(["-t", "autofs"])
    #expect(result.stdout.contains("map auto_home"))
    #expect(!result.stdout.contains("disk1s3"))
}

@Test func legacyModeUsesAvailHeaderAndNoInodes() {
    let result = Runner(FakeSystem([Recorded.hardware]), environment: ["COMMAND_MODE": "legacy"]).run(["-k", "/System/Volumes/Hardware"])
    #expect(result.stdout.hasPrefix("Filesystem   1024-blocks  Used  Avail Capacity  Mounted on\n"), "\(result.stdout)")
}

@Test func usageErrorsExitWith64() {
    let result = Runner(FakeSystem([])).run(["-z"])
    #expect(result.status == 64)
    #expect(result.stderr.hasPrefix("apdfs: invalid option -- z\nusage: apdfs"))
}
