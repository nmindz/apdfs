// SPDX-License-Identifier: GPL-3.0-or-later AND BSD-2-Clause
// Copyright (C) 2026 Evandro Camargo
// Port of humanize_number(3) from Apple libutil (NetBSD/FreeBSD, BSD-2-Clause).
// See THIRD_PARTY_NOTICES.md.

/// Unit scaling exactly as `humanize_number(3)` renders it for `df -h` / `df -H`.
public enum Humanize {
    public struct Flags: OptionSet, Sendable {
        public let rawValue: Int
        public init(rawValue: Int) { self.rawValue = rawValue }

        public static let decimal = Flags(rawValue: 0x01)
        public static let noSpace = Flags(rawValue: 0x02)
        public static let bytes = Flags(rawValue: 0x04)
        public static let divisor1000 = Flags(rawValue: 0x08)
    }

    private static let maxScale = 6

    /// Autoscaled `value`. `length` is the C buffer size, NUL included.
    /// `nil` where `humanize_number` refuses because the buffer is too small.
    public static func format(
        _ value: Int64,
        length: Int,
        suffix: String,
        flags: Flags,
        decimalPoint: String = "."
    ) -> String? {
        let si = flags.contains(.divisor1000)
        let divisor: UInt64 = si ? 1000 : 1024
        let decimalCut: UInt64 = si ? 950 : 973
        let prefixes = si ? ["", "k", "M", "G", "T", "P", "E"] : ["", "K", "M", "G", "T", "P", "E"]

        let negative = value < 0
        let separator = flags.contains(.noSpace) ? "" : " "
        let baseLength = (negative ? 3 : 2) + separator.utf8.count + suffix.utf8.count
        guard length >= baseLength + 1 else { return nil }

        var limit: UInt64 = 1
        var room = length - baseLength
        while room > 0 {
            room -= 1
            guard limit <= UInt64(Int64.max / 10) else { break }
            limit *= 10
        }

        var quotient = value.magnitude
        var remainder: UInt64 = 0
        var scale = 0
        while scale < maxScale,
              quotient >= limit
                || (quotient == limit - 1 && (remainder >= decimalCut || remainder >= divisor / 2))
        {
            remainder = quotient % divisor
            quotient /= divisor
            scale += 1
        }

        let prefix = scale == 0 ? (flags.contains(.bytes) ? "B" : "") : prefixes[scale]
        let text: String
        if flags.contains(.decimal), scale > 0,
           (quotient == 9 && remainder < decimalCut) || quotient < 9
        {
            let rounded = (remainder * 10 + divisor / 2) / divisor
            let whole = quotient + rounded / 10
            let sign = negative && whole != 0 ? "-" : ""
            text = "\(sign)\(whole)\(decimalPoint)\(rounded % 10)\(separator)\(prefix)\(suffix)"
        } else {
            let whole = quotient + (remainder + divisor / 2) / divisor
            let sign = negative && whole != 0 ? "-" : ""
            text = "\(sign)\(whole)\(separator)\(prefix)\(suffix)"
        }
        // snprintf never writes past the buffer.
        let fits = length - 1
        guard text.utf8.count > fits else { return text }
        return String(decoding: text.utf8.prefix(fits), as: UTF8.self)
    }
}
