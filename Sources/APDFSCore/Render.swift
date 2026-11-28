// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Evandro Camargo

import Foundation

/// Inputs every renderer shares.
public struct RenderContext: Sendable {
    public var options: Options
    public var unix2003: Bool
    public var blockSize: BlockSize
    public var decimalPoint: String
    public var thousandsSeparator: String

    public init(options: Options, unix2003: Bool, blockSize: BlockSize, decimalPoint: String = ".", thousandsSeparator: String = "") {
        self.options = options
        self.unix2003 = unix2003
        self.blockSize = blockSize
        self.decimalPoint = decimalPoint
        self.thousandsSeparator = thousandsSeparator
    }

    var showPurgeable: Bool { !options.raw }

    func percent(used: UInt64, available: UInt64) -> Double {
        let base = Double(available) + Double(used)
        guard base != 0 else { return 100 }
        let value = Double(used) / base * 100
        guard unix2003 else { return value }
        // SUSv3: round up to the next integer.
        return value.rounded(.up)
    }

    func inodePercent(_ row: Row) -> Double? {
        guard row.files != 0 else { return nil }
        let used = Int64(bitPattern: row.files &- row.freeFiles)
        return Double(used) / Double(row.files) * 100
    }

    func blocks(_ count: UInt64, _ row: Row) -> UInt64 {
        Accounting.reportBlocks(count, blockSize: row.blockSize, unit: blockSize.bytes)
    }

    func human(_ bytes: UInt64) -> String {
        let si = options.human == .si
        var flags: Humanize.Flags = [.bytes, .noSpace, .decimal]
        if si { flags.insert(.divisor1000) }
        return Humanize.format(Int64(clamping: bytes), length: 6, suffix: si ? "" : "i", flags: flags, decimalPoint: decimalPoint) ?? ""
    }

    func humanInodes(_ count: Int64) -> String {
        Humanize.format(count, length: count < 0 ? 6 : 5, suffix: "", flags: [.noSpace, .decimal, .divisor1000], decimalPoint: decimalPoint) ?? ""
    }
}

public enum TextRenderer {
    struct Widths {
        var name = 0, type = 0, total = 0, used = 0, available = 0, purgeable = 0, usedFiles = 0, freeFiles = 0
    }

    public static func render(rows: [Row], total: Row?, context: RenderContext) -> String {
        let options = context.options
        let humanMode = options.human != .off
        var widths = Widths()
        for row in rows {
            widths.name = max(widths.name, row.name.utf8.count)
            widths.type = max(widths.type, row.type.utf8.count)
            widths.total = max(widths.total, digits(context.blocks(row.blocks, row)))
            widths.used = max(widths.used, digits(context.blocks(row.allocated, row)), digits(context.blocks(row.used, row)))
            widths.available = max(widths.available, digits(context.blocks(row.available, row)))
            widths.purgeable = max(widths.purgeable, digits(context.blocks(row.purgeable, row)))
            widths.usedFiles = max(widths.usedFiles, digits(Int64(bitPattern: row.files &- row.freeFiles)))
            widths.freeFiles = max(widths.freeFiles, digits(Int64(bitPattern: row.freeFiles)))
        }

        widths.name = max(widths.name, "Filesystem".count)
        widths.type = max(widths.type, "Type".count)
        if options.thousands {
            for path in [\Widths.total, \.used, \.available, \.purgeable, \.usedFiles, \.freeFiles] {
                widths[keyPath: path] += (widths[keyPath: path] - 1) / 3
            }
        }
        let sizeHeader: String
        if humanMode {
            sizeHeader = "   Size"
            widths.total = sizeHeader.count
            widths.used = sizeHeader.count
            widths.available = sizeHeader.count
        } else {
            sizeHeader = context.blockSize.header
            widths.total = max(widths.total, sizeHeader.count)
        }
        widths.used = max(widths.used, "Used".count)
        let availableHeader = context.unix2003 && !humanMode ? "Available" : "Avail"
        widths.available = max(widths.available, availableHeader.count)
        widths.purgeable = humanMode ? "Purgeable".count : max(widths.purgeable, "Purgeable".count)

        var out = pad("Filesystem", widths.name, left: true)
        if options.showType { out += "  " + pad("Type", widths.type, left: true) }
        out += " " + pad(sizeHeader, widths.total) + " " + pad("Used", widths.used) + " " + pad(availableHeader, widths.available)
        if options.purgeableColumn, context.showPurgeable { out += " " + pad("Purgeable", widths.purgeable) }
        out += " Capacity"
        if options.inodes {
            widths.usedFiles = max(humanMode ? 0 : widths.usedFiles, "  iused".count)
            widths.freeFiles = max(humanMode ? 0 : widths.freeFiles, "ifree".count)
            out += " " + pad("iused", widths.usedFiles - 2) + " " + pad("ifree", widths.freeFiles) + " %iused"
        }
        out += "  Mounted on\n"

        for row in rows + (total.map { [$0] } ?? []) {
            out += line(row, widths: widths, context: context)
        }
        return out
    }

    private static func line(_ row: Row, widths: Widths, context: RenderContext) -> String {
        let options = context.options
        var out = pad(row.name, widths.name, left: true)
        if options.showType { out += "  " + pad(row.type, widths.type, left: true) }
        let purgeable = options.purgeableColumn && context.showPurgeable
        if options.human != .off {
            for value in [row.blocks, row.used, row.available] {
                out += "  " + pad(context.human(value &* row.blockSize), 6)
            }
            if purgeable { out += " " + pad(context.human(row.purgeable &* row.blockSize), widths.purgeable) }
        } else {
            out += " " + pad(group(context.blocks(row.blocks, row), context), widths.total)
            out += " " + pad(group(context.blocks(row.used, row), context), widths.used)
            out += " " + pad(group(context.blocks(row.available, row), context), widths.available)
            if purgeable { out += " " + pad(group(context.blocks(row.purgeable, row), context), widths.purgeable) }
        }
        out += " " + String(format: "%5.0f", context.percent(used: row.used, available: row.available)) + "%"

        if options.inodes {
            let usedFiles = Int64(bitPattern: row.files &- row.freeFiles)
            let freeFiles = Int64(bitPattern: row.freeFiles)
            if options.human != .off {
                out += "  " + " " + pad(context.humanInodes(usedFiles), 5) + " " + pad(context.humanInodes(freeFiles), 5)
            } else {
                out += " " + pad(group(usedFiles, context), widths.usedFiles) + " " + pad(group(freeFiles, context), widths.freeFiles)
            }
            if let percent = context.inodePercent(row) {
                out += " " + String(format: "%4.0f", percent) + "% "
            } else {
                out += "     - "
            }
        } else {
            out += "  "
        }
        if let mountPoint = row.mountPoint { out += "  " + mountPoint }
        return out + "\n"
    }

    /// `int64width`: characters needed to print `value`, sign included.
    static func digits<T: BinaryInteger>(_ value: T) -> Int {
        String(value).count
    }

    static func pad(_ text: String, _ width: Int, left: Bool = false) -> String {
        let count = text.count
        guard count < width else { return text }
        let fill = String(repeating: " ", count: width - count)
        return left ? text + fill : fill + text
    }

    /// printf `'` flag: thousands grouped with the locale's separator.
    static func group<T: BinaryInteger>(_ value: T, _ context: RenderContext) -> String {
        let plain = String(value)
        guard context.options.thousands, !context.thousandsSeparator.isEmpty else { return plain }
        let negative = plain.hasPrefix("-")
        let digits = Array(negative ? plain.dropFirst() : plain[...])
        var grouped = ""
        for (index, digit) in digits.enumerated() {
            if index > 0, (digits.count - index) % 3 == 0 { grouped += context.thousandsSeparator }
            grouped.append(digit)
        }
        return (negative ? "-" : "") + grouped
    }
}

/// libxo-shaped structured output.
public enum StructuredRenderer {
    enum Value {
        case string(String)
        case number(String)
        /// Humanized text with the exact count as the XML `value` attribute.
        case scaled(String, Int64)
    }

    typealias Fields = [(String, Value)]

    public static func render(rows: [Row], total: Row?, context: RenderContext) -> String {
        let instances = rows.map { fields($0, context: context) }
        let totalFields = total.map { fields($0, context: context) }
        switch context.options.style {
        case .json(let pretty): return json(instances, total: totalFields, pretty: pretty)
        case .xml(let pretty): return xml(instances, total: totalFields, pretty: pretty)
        case .text: return TextRenderer.render(rows: rows, total: total, context: context)
        }
    }

    static func fields(_ row: Row, context: RenderContext) -> Fields {
        let options = context.options
        var out: Fields = [("name", .string(row.name))]
        if options.showType, row.mountPoint != nil { out.append(("type", .string(row.type))) }
        if options.human != .off {
            for (key, value) in [("blocks", row.blocks), ("used", row.used), ("available", row.available)] {
                let bytes = value &* row.blockSize
                out.append((key, .scaled(context.human(bytes), Int64(clamping: bytes))))
            }
            if context.showPurgeable {
                let bytes = row.purgeable &* row.blockSize
                out.append(("purgeable", .scaled(context.human(bytes), Int64(clamping: bytes))))
            }
        } else {
            out.append(("total-blocks", .number(String(context.blocks(row.blocks, row)))))
            out.append(("used-blocks", .number(String(context.blocks(row.used, row)))))
            out.append(("available-blocks", .number(String(context.blocks(row.available, row)))))
            if context.showPurgeable {
                out.append(("purgeable-blocks", .number(String(context.blocks(row.purgeable, row)))))
            }
        }
        out.append(("used-percent", .number(String(format: "%.0f", context.percent(used: row.used, available: row.available)))))
        if options.inodes {
            let usedFiles = Int64(bitPattern: row.files &- row.freeFiles)
            let freeFiles = Int64(bitPattern: row.freeFiles)
            if options.human != .off {
                out.append(("inodes-used", .scaled(context.humanInodes(usedFiles), usedFiles)))
                out.append(("inodes-free", .scaled(context.humanInodes(freeFiles), freeFiles)))
            } else {
                out.append(("inodes-used", .number(String(usedFiles))))
                out.append(("inodes-free", .number(String(freeFiles))))
            }
            if let percent = context.inodePercent(row) {
                out.append(("inodes-used-percent", .number(String(format: "%.0f", percent))))
            } else {
                out.append(("inodes-used-percent", .string("-")))
            }
        }
        if let mountPoint = row.mountPoint { out.append(("mounted-on", .string(mountPoint))) }
        return out
    }

    static func json(_ instances: [Fields], total: Fields?, pretty: Bool) -> String {
        func object(_ fields: Fields, indent: Int) -> String {
            let members = fields.map { key, value -> String in
                let rendered: String
                switch value {
                case .string(let text), .scaled(let text, _): rendered = quote(text)
                case .number(let text): rendered = text
                }
                return pretty ? "\(spaces(indent + 2))\(quote(key)): \(rendered)" : "\(quote(key)):\(rendered)"
            }
            if pretty { return "{\n" + members.joined(separator: ",\n") + "\n\(spaces(indent))}" }
            return "{" + members.joined(separator: ",") + "}"
        }
        if pretty {
            var out = "{\n  \"storage-system-information\": {\n    \"filesystem\": ["
            out += instances.isEmpty ? "]" : "\n" + instances.map { spaces(6) + object($0, indent: 6) }.joined(separator: ",\n") + "\n    ]"
            if let total { out += ",\n    \"total\": " + object(total, indent: 4) }
            return out + "\n  }\n}\n"
        }
        var out = "{\"storage-system-information\": {\"filesystem\": [" + instances.map { object($0, indent: 0) }.joined(separator: ", ") + "]"
        if let total { out += ", \"total\": " + object(total, indent: 0) }
        return out + "}}\n"
    }

    static func xml(_ instances: [Fields], total: Fields?, pretty: Bool) -> String {
        let newline = pretty ? "\n" : ""
        func element(_ name: String, _ fields: Fields) -> String {
            let indent = pretty ? spaces(2) : ""
            let inner = pretty ? spaces(4) : ""
            var out = "\(indent)<\(name)>\(newline)"
            for (key, value) in fields {
                switch value {
                case .string(let text), .number(let text):
                    out += "\(inner)<\(key)>\(escape(text))</\(key)>\(newline)"
                case .scaled(let text, let exact):
                    out += "\(inner)<\(key) value=\"\(exact)\">\(escape(text))</\(key)>\(newline)"
                }
            }
            return out + "\(indent)</\(name)>\(newline)"
        }
        var out = "<storage-system-information>\(newline)"
        for fields in instances { out += element("filesystem", fields) }
        if let total { out += element("total", total) }
        return out + "</storage-system-information>\n"
    }

    static func spaces(_ count: Int) -> String { String(repeating: " ", count: count) }

    static func quote(_ text: String) -> String {
        var out = "\""
        for scalar in text.unicodeScalars {
            switch scalar {
            case "\"": out += "\\\""
            case "\\": out += "\\\\"
            case "\n": out += "\\n"
            case "\r": out += "\\r"
            case "\t": out += "\\t"
            case _ where scalar.value < 0x20: out += String(format: "\\u%04x", scalar.value)
            default: out.unicodeScalars.append(scalar)
            }
        }
        return out + "\""
    }

    static func escape(_ text: String) -> String {
        var out = ""
        for character in text {
            switch character {
            case "&": out += "&amp;"
            case "<": out += "&lt;"
            case ">": out += "&gt;"
            case "\"": out += "&quot;"
            case "'": out += "&apos;"
            default: out.append(character)
            }
        }
        return out
    }
}
