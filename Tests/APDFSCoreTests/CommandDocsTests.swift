// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Evandro Camargo

@testable import APDFSCore
import Foundation
import Testing

/// Option spellings the generated man page documents, read from APDFSCommand's help.
private let documented: Set<String> = {
    let help = APDFSCommand.helpMessage(columns: 10_000)
    let pattern = try? NSRegularExpression(pattern: #"(?<![\w-])(--[a-z][a-z-]*|-[A-Za-z,])(?![\w-])"#)
    let range = NSRange(help.startIndex..., in: help)
    return Set((pattern?.matches(in: help, range: range) ?? []).compactMap { match in
        Range(match.range(at: 1), in: help).map { String(help[$0]) }
    })
}()

private func accepted(_ flag: String) -> Bool {
    let arguments = flag == "-T" || flag == "--libxo" ? [flag, "json"] : [flag]
    switch OptionParser.parse(arguments, unix2003: true) {
    case .usage, .fatal: return false
    case .run, .help, .version: return true
    }
}

@Test func everyFlagTheParserAcceptsIsDocumented() {
    let printable = (0x21...0x7E).compactMap(UnicodeScalar.init).map { "-" + String(Character($0)) }
    let undocumented = printable.filter { $0 != "--" && accepted($0) && !documented.contains($0) }
    #expect(undocumented.isEmpty, "add these to APDFSCommand: \(undocumented)")
}

@Test func everyDocumentedFlagIsAccepted() {
    let unknown = documented.filter { !accepted($0) }
    #expect(unknown.isEmpty, "documented but rejected by OptionParser: \(unknown.sorted())")
}
