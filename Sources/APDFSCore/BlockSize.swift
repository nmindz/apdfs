// SPDX-License-Identifier: GPL-3.0-or-later AND BSD-3-Clause
// Copyright (C) 2026 Evandro Camargo
// Port of getbsize(3) from Apple Libc (FreeBSD, BSD-3-Clause). See THIRD_PARTY_NOTICES.md.

/// Report block unit resolved from a `BLOCKSIZE` value exactly like `getbsize(3)`.
public struct BlockSize: Equatable, Sendable {
    /// Column title, e.g. `512-blocks`, `1024-blocks`, `1K-blocks`.
    public let header: String
    public let bytes: UInt64
    public let warnings: [String]

    public init(header: String, bytes: UInt64, warnings: [String] = []) {
        self.header = header
        self.bytes = bytes
        self.warnings = warnings
    }

    public init(environment value: String?) {
        guard let value, !value.isEmpty else {
            self.init(header: "512-blocks", bytes: 512)
            return
        }
        let kib: Int64 = 1024
        let gib = kib * kib * kib
        let (parsed, rest) = Self.leadingInteger(value)
        guard parsed >= 0 else {
            self.init(header: "512-blocks", bytes: 512, warnings: ["minimum blocksize is 512"])
            return
        }

        var warnings: [String] = []
        var count = Swift.max(parsed, 1)
        var form = ""
        var multiplier: Int64 = 1
        switch rest.count > 1 ? "?" : rest {
        case "":
            break
        case "G", "g":
            (form, multiplier) = ("G", gib)
        case "K", "k":
            (form, multiplier) = ("K", kib)
        case "M", "m":
            (form, multiplier) = ("M", kib * kib)
        default:
            warnings.append("\(value): unknown blocksize")
            count = 512
        }
        let maxCount = gib / multiplier
        if count > maxCount {
            warnings.append("maximum blocksize is 1G")
            count = maxCount
        }
        guard count * multiplier >= 512 else {
            warnings.append("minimum blocksize is 512")
            self.init(header: "512-blocks", bytes: 512, warnings: warnings)
            return
        }
        self.init(
            header: "\(count)\(form)-blocks",
            bytes: UInt64(count * multiplier),
            warnings: warnings
        )
    }

    /// `strtol(value, &end, 10)`: the number and whatever follows it.
    static func leadingInteger(_ value: String) -> (Int64, Substring) {
        let whitespace: Set<Character> = [" ", "\t", "\n", "\u{0B}", "\u{0C}", "\r"]
        var cursor = value.drop(while: { whitespace.contains($0) })
        var negative = false
        if let sign = cursor.first, sign == "+" || sign == "-" {
            negative = sign == "-"
            cursor = cursor.dropFirst()
        }
        let digits = cursor.prefix(while: { $0.isASCII && $0.isNumber })
        guard !digits.isEmpty else { return (0, value[...]) }

        var magnitude: Int64 = 0
        var overflow = false
        for digit in digits.utf8 {
            let (times, o1) = magnitude.multipliedReportingOverflow(by: 10)
            let (sum, o2) = times.addingReportingOverflow(Int64(digit - UInt8(ascii: "0")))
            if o1 || o2 {
                overflow = true
                break
            }
            magnitude = sum
        }
        let number: Int64 = overflow ? (negative ? .min : .max) : (negative ? -magnitude : magnitude)
        return (number, cursor[digits.endIndex...])
    }
}
