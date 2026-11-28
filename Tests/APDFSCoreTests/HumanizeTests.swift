// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Evandro Camargo

@testable import APDFSCore
import Testing

/// Vectors produced by the system `humanize_number(3)` with df's exact arguments.
private let vectors: [(Int64, String, String, String)] = [
    (0, "0Bi", "0B", "0"), (1, "1Bi", "1B", "1"), (9, "9Bi", "9B", "9"), (10, "10Bi", "10B", "10"),
    (99, "99Bi", "99B", "99"), (100, "100Bi", "100B", "100"), (512, "512Bi", "512B", "512"),
    (999, "999Bi", "999B", "999"), (1000, "1.0Ki", "1000B", "1.0k"), (1023, "1.0Ki", "1023B", "1.0k"),
    (1024, "1.0Ki", "1024B", "1.0k"), (1025, "1.0Ki", "1025B", "1.0k"), (1500, "1.5Ki", "1500B", "1.5k"),
    (9727, "9.5Ki", "9727B", "9.7k"), (9728, "9.5Ki", "9728B", "9.7k"), (10239, "10Ki", "10k", "10k"),
    (10240, "10Ki", "10k", "10k"), (10751, "10Ki", "11k", "11k"), (10752, "11Ki", "11k", "11k"),
    (99999, "98Ki", "100k", "100k"), (102_399, "100Ki", "102k", "102k"), (102_400, "100Ki", "102k", "102k"),
    (972_800, "950Ki", "973k", "973k"), (996_147, "973Ki", "996k", "996k"),
    (1_023_999, "1.0Mi", "1024k", "1.0M"), (1_024_000, "1.0Mi", "1024k", "1.0M"),
    (1_048_575, "1.0Mi", "1049k", "1.0M"), (1_048_576, "1.0Mi", "1049k", "1.0M"),
    (9_961_472, "9.5Mi", "9961k", "10M"), (10_485_760, "10Mi", "10M", "10M"),
    (224_256, "219Ki", "224k", "224k"), (2_240_512, "2.1Mi", "2241k", "2.2M"),
    (524_288_000, "500Mi", "524M", "524M"), (504_688_640, "481Mi", "505M", "505M"),
    (16_616_509_440, "15Gi", "17G", "17G"), (494_384_795_648, "460Gi", "494G", "494G"),
    (46_165_516_288, "43Gi", "46G", "46G"), (30_866_575_387, "29Gi", "31G", "31G"),
    (1_000_000_000, "954Mi", "1000M", "1.0G"), (999_999_999, "954Mi", "1000M", "1.0G"),
    (950_000_000, "906Mi", "950M", "950M"), (949_999_999, "906Mi", "950M", "950M"),
    (1_099_511_627_776, "1.0Ti", "1100G", "1.1T"), (1_125_899_906_842_624, "1.0Pi", "1126T", "1.1P"),
    (1_152_921_504_606_846_976, "1.0Ei", "1153P", "1.2E"), (Int64.max, "8.0Ei", "9223P", "9.2E"),
    (458_732, "448Ki", "459k", "459k"), (450_254_480, "429Mi", "450M", "450M"),
    (4_928_600, "4.7Mi", "4929k", "4.9M"), (103, "103Bi", "103B", "103"),
    (3_800_194, "3.6Mi", "3800k", "3.8M"), (1_100_000, "1.0Mi", "1100k", "1.1M"),
]

@Test(arguments: vectors.indices)
func humanizeMatchesLibutil(_ index: Int) {
    let (value, binary, si, inodes) = vectors[index]
    #expect(Humanize.format(value, length: 6, suffix: "i", flags: [.bytes, .noSpace, .decimal]) == binary)
    #expect(Humanize.format(value, length: 6, suffix: "", flags: [.bytes, .noSpace, .decimal, .divisor1000]) == si)
    #expect(Humanize.format(value, length: 5, suffix: "", flags: [.noSpace, .decimal, .divisor1000]) == inodes)
}

@Test func humanizeUsesTheLocaleDecimalPoint() {
    #expect(Humanize.format(1500, length: 6, suffix: "i", flags: [.bytes, .noSpace, .decimal], decimalPoint: ",") == "1,5Ki")
}

@Test func humanizeRefusesBuffersTooSmallForOneDigit() {
    #expect(Humanize.format(5, length: 3, suffix: "i", flags: [.bytes, .noSpace]) == nil)
}

@Test(arguments: [
    (nil, "512-blocks", UInt64(512), [String]()),
    ("1024", "1024-blocks", 1024, []),
    ("1k", "1K-blocks", 1024, []),
    ("2K", "2K-blocks", 2048, []),
    ("1m", "1M-blocks", 1_048_576, []),
    ("1g", "1G-blocks", 1_073_741_824, []),
    ("1000", "1000-blocks", 1000, []),
    ("100", "512-blocks", 512, ["minimum blocksize is 512"]),
    ("5g", "1G-blocks", 1_073_741_824, ["maximum blocksize is 1G"]),
    ("xyz", "512-blocks", 512, ["xyz: unknown blocksize"]),
    ("1kb", "512-blocks", 512, ["1kb: unknown blocksize"]),
    ("k", "1K-blocks", 1024, []),
    ("-1", "512-blocks", 512, ["minimum blocksize is 512"]),
] as [(String?, String, UInt64, [String])])
func blockSizeFollowsGetbsize(value: String?, header: String, bytes: UInt64, warnings: [String]) {
    let size = BlockSize(environment: value)
    #expect(size == BlockSize(header: header, bytes: bytes, warnings: warnings))
}

@Test func blockConversionKeepsFsbtoblkIntegerQuirks() {
    // df prints 4096-byte blocks times 4 for BLOCKSIZE=1000.
    #expect(Accounting.reportBlocks(120_699_413, blockSize: 4096, unit: 1000) == 482_797_652)
    #expect(Accounting.reportBlocks(1000, blockSize: 512, unit: 1024) == 500)
}
