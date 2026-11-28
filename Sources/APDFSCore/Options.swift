// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Evandro Camargo

/// Output encoding selected through `--libxo`.
public enum OutputStyle: Equatable, Sendable {
    case text
    case json(pretty: Bool)
    case xml(pretty: Bool)
}

public enum HumanUnits: Equatable, Sendable {
    case off
    case binary
    case si
}

/// Everything the command line asks for, after `getopt_long` semantics.
public struct Options: Equatable, Sendable {
    public var all = false
    public var total = false
    public var human = HumanUnits.off
    public var inodes: Bool
    public var localOnly = false
    public var noWait = false
    public var showType = false
    public var thousands = false
    public var typeList: String?
    /// `-t` with no argument in Unix 2003 mode; may turn the first operand into a type list.
    public var bareT = false
    /// Value `BLOCKSIZE` takes after `-b/-P/-k/-m/-g`, `nil` to keep the environment's.
    public var blockSizeOverride: String?
    public var style = OutputStyle.text
    /// apdfs: report statfs(2) figures untouched, like /bin/df.
    public var raw = false
    /// apdfs: add a Purgeable column to text output.
    public var purgeableColumn = false
    public var operands: [String] = []

    public init(unix2003: Bool) {
        inodes = unix2003
    }
}

public enum ParseOutcome: Equatable, Sendable {
    case run(Options)
    case help
    case version
    /// `getopt` diagnostic followed by usage, exit 64.
    case usage(String)
    /// `--libxo` diagnostic, exit 1.
    case fatal(String)
}

public enum OptionParser {
    public static func parse(_ arguments: [String], unix2003: Bool) -> ParseOutcome {
        var options = Options(unix2003: unix2003)
        var kFlag = false
        var remaining: [String] = []

        // xo_parse_args pulls --libxo out of argv before getopt sees it.
        var index = 0
        while index < arguments.count {
            let argument = arguments[index]
            index += 1
            if argument == "--" {
                remaining.append(contentsOf: arguments[(index - 1)...])
                break
            }
            guard argument.hasPrefix("--libxo") else {
                remaining.append(argument)
                continue
            }
            let tail = argument.dropFirst("--libxo".count)
            let spec: String
            if tail.isEmpty {
                guard index < arguments.count else { return .fatal("missing libxo option") }
                spec = arguments[index]
                index += 1
            } else if tail.first == "=" {
                spec = String(tail.dropFirst())
            } else if tail.first == ":" {
                guard let style = briefLibxo(tail.dropFirst()) else {
                    return .fatal("unknown libxo option value: '\(tail.dropFirst())'")
                }
                options.style = style
                continue
            } else {
                remaining.append(argument)
                continue
            }
            switch libxo(spec) {
            case .success(let style): options.style = style
            case .failure(let message): return .fatal(message.text)
            }
        }

        var position = 0
        scanning: while position < remaining.count {
            let argument = remaining[position]
            guard argument.hasPrefix("-"), argument != "-" else { break }
            position += 1
            if argument == "--" { break }
            if argument.hasPrefix("--") {
                switch argument {
                case "--si": options.human = .si
                case "--help": return .help
                case "--version": return .version
                case "--raw": options.raw = true
                case "--purgeable": options.purgeableColumn = true
                default: return .usage("unrecognized option `\(argument)'")
                }
                continue
            }

            var letters = argument.dropFirst()
            while let letter = letters.first {
                letters = letters.dropFirst()
                switch letter {
                case "a": options.all = true
                case "b", "P":
                    if unix2003 { options.inodes = false }
                    if kFlag { break }
                    options.blockSizeOverride = "512"
                    options.human = .off
                case "c": options.total = true
                case "g":
                    options.blockSizeOverride = "1g"
                    options.human = .off
                case "H": options.human = .si
                case "h": options.human = .binary
                case "I": options.inodes = false
                case "i": options.inodes = true
                case "k":
                    kFlag = true
                    options.blockSizeOverride = "1024"
                    options.human = .off
                case "l": options.localOnly = true
                case "m":
                    options.blockSizeOverride = "1m"
                    options.human = .off
                case "n": options.noWait = true
                case "p": options.purgeableColumn = true
                case "Y": options.showType = true
                case ",": options.thousands = true
                case "t" where unix2003:
                    options.bareT = true
                case "t", "T":
                    let value: String
                    if !letters.isEmpty {
                        value = String(letters)
                        letters = ""
                    } else if position < remaining.count {
                        value = remaining[position]
                        position += 1
                    } else {
                        return .usage("option requires an argument -- \(letter)")
                    }
                    guard options.typeList == nil else {
                        return .usage("only one -\(letter) option may be specified")
                    }
                    options.typeList = value
                default:
                    return .usage("invalid option -- \(letter)")
                }
            }
            continue scanning
        }
        options.operands = Array(remaining[position...])
        return .run(options)
    }

    private struct Message: Error { let text: String }

    /// Comma-separated libxo options. Only the encodings apdfs can produce are accepted.
    private static func libxo(_ spec: String) -> Result<OutputStyle, Message> {
        var encoding = "text"
        var pretty = false
        for word in spec.split(separator: ",", omittingEmptySubsequences: true) {
            switch word {
            case "text", "json", "xml": encoding = String(word)
            case "pretty": pretty = true
            case "html", "flat", "keys", "info", "warn", "warn-xml", "no-top", "underscores",
                 "dash", "units", "no-locale", "no-humanize", "color", "log-gettext",
                 "log-syslog", "no-retain", "columns", "underscore":
                return .failure(Message(text: "unsupported libxo option: '\(word)'"))
            default:
                return .failure(Message(text: "unknown libxo option value: '\(word)'"))
            }
        }
        return .success(style(encoding: encoding, pretty: pretty))
    }

    /// `--libxo:XJP` single-letter form.
    private static func briefLibxo(_ letters: Substring) -> OutputStyle? {
        var encoding = "text"
        var pretty = false
        for letter in letters {
            switch letter {
            case "T": encoding = "text"
            case "J": encoding = "json"
            case "X": encoding = "xml"
            case "P": pretty = true
            default: return nil
            }
        }
        return style(encoding: encoding, pretty: pretty)
    }

    private static func style(encoding: String, pretty: Bool) -> OutputStyle {
        switch encoding {
        case "json": .json(pretty: pretty)
        case "xml": .xml(pretty: pretty)
        default: .text
        }
    }

    public static func usage(unix2003: Bool) -> String {
        let tFlag = unix2003 ? "" : "t"
        let legacyT = unix2003 ? " [-t type]" : ""
        return """
            usage: apdfs [--libxo] [-b | -g | -H | -h | -k | -m | -P] [-acIil\(tFlag)npY] [-,] [-T type]\(legacyT)
                         [--raw] [--purgeable] [file | filesystem ...]
            """
    }
}
