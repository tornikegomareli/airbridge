/// An error that the user can act on. The message says what failed and what to do.
public struct Failure: Error, Equatable {
    public var message: String

    public init(_ message: String) {
        self.message = message
    }
}

/// The parsed command line: one command, then `--name value` options and `--name` flags.
struct Arguments: Equatable {
    var command: String
    var options: [String: String] = [:]
    var flags: Set<String> = []
    /// The words after `--`. `run` gives them to `xcodebuild` unchanged.
    var passthrough: [String] = []

    static let flagNames: Set<String> = ["json", "follow"]
    static let optionNames: Set<String> = [
        "scheme", "project", "workspace", "configuration", "device", "transport", "bundle", "lines", "note",
    ]

    init(_ raw: [String]) throws {
        var rest = raw[...]
        command = rest.popFirst() ?? "help"

        while let word = rest.popFirst() {
            if word == "--" {
                passthrough = Array(rest)
                break
            }
            guard word.hasPrefix("--") else {
                throw Failure("Unexpected argument '\(word)'. Run 'airbridge help'.")
            }
            let name = String(word.dropFirst(2))
            if Self.flagNames.contains(name) {
                flags.insert(name)
            } else if Self.optionNames.contains(name) {
                guard let value = rest.popFirst() else {
                    throw Failure("Option --\(name) needs a value.")
                }
                options[name] = value
            } else {
                throw Failure("Unknown option --\(name). Run 'airbridge help'.")
            }
        }
    }
}
