// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Evandro Camargo

@testable import APDFSCore
import Testing

private func parsed(_ arguments: [String], unix2003: Bool = true) -> Options? {
    guard case .run(let options) = OptionParser.parse(arguments, unix2003: unix2003) else { return nil }
    return options
}

@Test func clusteredFlagsAndOperandsParseLikeGetopt() throws {
    let options = try #require(parsed(["-hY", "-c", "/", "-k"]))
    #expect(options.human == .binary)
    #expect(options.showType)
    #expect(options.total)
    // "+" in the optstring: option scanning stops at the first operand.
    #expect(options.operands == ["/", "-k"])
}

@Test func lastUnitFlagWinsExceptThatKBeatsLaterP() throws {
    #expect(try #require(parsed(["-k", "-h"])).human == .binary)
    #expect(try #require(parsed(["-h", "-k"])).human == .off)
    let posix = try #require(parsed(["-k", "-P"]))
    #expect(posix.blockSizeOverride == "1024")
    #expect(!posix.inodes, "-P drops inode columns in Unix 2003 mode")
    #expect(try #require(parsed(["-P", "-k"])).blockSizeOverride == "1024")
}

@Test func inodesDefaultOnlyInUnix2003Mode() throws {
    #expect(try #require(parsed([])).inodes)
    #expect(try !#require(parsed([], unix2003: false)).inodes)
}

@Test func typeListTakesAttachedOrSeparateArgument() throws {
    #expect(try #require(parsed(["-Tnonfs"])).typeList == "nonfs")
    #expect(try #require(parsed(["-T", "apfs", "/"])).typeList == "apfs")
    #expect(OptionParser.parse(["-T"], unix2003: true) == .usage("option requires an argument -- T"))
    #expect(OptionParser.parse(["-T", "a", "-T", "b"], unix2003: true) == .usage("only one -T option may be specified"))
}

@Test func lowercaseTDependsOnCompatMode() throws {
    let unix = try #require(parsed(["-t", "apfs"]))
    #expect(unix.bareT && unix.typeList == nil && unix.operands == ["apfs"])
    #expect(try #require(parsed(["-t", "apfs"], unix2003: false)).typeList == "apfs")
}

@Test func unknownOptionsAreUsageErrors() {
    #expect(OptionParser.parse(["-z"], unix2003: true) == .usage("invalid option -- z"))
    #expect(OptionParser.parse(["--foo"], unix2003: true) == .usage("unrecognized option `--foo'"))
}

@Test func libxoIsAcceptedAnywhereBeforeDoubleDash() throws {
    #expect(try #require(parsed(["-k", "/", "--libxo", "json,pretty"])).style == .json(pretty: true))
    #expect(try #require(parsed(["--libxo=xml", "-h"])).style == .xml(pretty: false))
    #expect(try #require(parsed(["--libxo:JP"])).style == .json(pretty: true))
    #expect(try #require(parsed(["--", "--libxo=json"])).operands == ["--libxo=json"])
    #expect(OptionParser.parse(["--libxo"], unix2003: true) == .fatal("missing libxo option"))
    #expect(OptionParser.parse(["--libxo", "bogus"], unix2003: true) == .fatal("unknown libxo option value: 'bogus'"))
    #expect(OptionParser.parse(["--libxo", "html"], unix2003: true) == .fatal("unsupported libxo option: 'html'"))
}

@Test func apdfsExtensions() throws {
    let options = try #require(parsed(["-hp", "--raw"]))
    #expect(options.purgeableColumn && options.raw)
    #expect(try #require(parsed(["--purgeable"])).purgeableColumn)
}

@Test(arguments: [
    // types, network, fs type, selected
    ("apfs", nil, "apfs", true),
    ("apfs", nil, "nfs", false),
    ("nonfs,smbfs", nil, "nfs", false),
    ("nonfs,smbfs", nil, "apfs", true),
    (nil, ["nfs", "smbfs"], "nfs", false),
    (nil, ["nfs", "smbfs"], "apfs", true),
    ("nfs", ["nfs"], "nfs", true), // -T adds types back to the -l selection
    ("noapfs", ["nfs"], "nfs", false),
    ("noapfs", ["nfs"], "apfs", false),
    ("noapfs", ["nfs"], "hfs", true),
] as [(String?, [String]?, String, Bool)])
func typeSelectionMatchesCheckvfsselected(types: String?, network: [String]?, type: String, selected: Bool) {
    #expect(TypeFilter(types: types, networkTypes: network).selects(type) == selected)
}

@Test func apfsLocationFromDeviceNames() {
    #expect(APFSLocation(device: "/dev/disk3s1s1") == APFSLocation(device: "/dev/disk3s1"))
    #expect(APFSLocation(device: "/dev/disk3s5")?.container == "disk3")
    #expect(APFSLocation(device: "/dev/disk3s5")?.volume == "disk3s5")
    #expect(APFSLocation(device: "/dev/disk12s3s2")?.volume == "disk12s3")
    #expect(APFSLocation(device: "map auto_home") == nil)
    #expect(APFSLocation(device: "/dev/disk3s") == nil)
    #expect(APFSLocation(device: "/dev/diskXs1") == nil)
}
