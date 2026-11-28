// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Evandro Camargo

import APDFSCore
import ArgumentParser
import Darwin
import Foundation

// `make man` asks for the option model; real invocations never reach ArgumentParser.
if CommandLine.arguments.dropFirst().first == "--experimental-dump-help" {
    APDFSCommand.main()
}

setlocale(LC_ALL, "")
let locale = localeconv().pointee
let decimalPoint = locale.decimal_point.map { String(cString: $0) } ?? "."
let thousandsSeparator = locale.thousands_sep.map { String(cString: $0) } ?? ""

let arguments = CommandLine.arguments
let program = arguments.first.map { URL(fileURLWithPath: $0).lastPathComponent } ?? "apdfs"
let runner = Runner(
    probe: DarwinSystem(),
    program: program,
    environment: ProcessInfo.processInfo.environment,
    decimalPoint: decimalPoint.isEmpty ? "." : decimalPoint,
    thousandsSeparator: thousandsSeparator
)
let result = runner.run(Array(arguments.dropFirst()))
FileHandle.standardError.write(Data(result.stderr.utf8))
FileHandle.standardOutput.write(Data(result.stdout.utf8))
exit(result.status)
