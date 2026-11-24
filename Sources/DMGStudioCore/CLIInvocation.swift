import Foundation

public enum CLIParseError: LocalizedError, Equatable {
    case usage(String)
    case unknownCommand(String)
    case unknownOption(String)
    case missingValue(String)

    public var errorDescription: String? {
        switch self {
        case .usage(let text): text
        case .unknownCommand(let command): "Unknown command: \(command)"
        case .unknownOption(let option): "Unknown option: \(option)"
        case .missingValue(let option): "Missing value for \(option)"
        }
    }
}

public enum CLIInvocation: Equatable, Sendable {
    case validate(project: String)
    case inspect(project: String)
    case build(project: String, output: String, app: String?)

    public static let usage = """
    Usage:
      dmgstudio validate <project.dmgstudio>
      dmgstudio inspect <project.dmgstudio>
      dmgstudio build <project.dmgstudio> --output <path.dmg> [--app <path.app>]
    """

    public static func parse(_ arguments: [String]) throws -> CLIInvocation {
        guard let command = arguments.first else { throw CLIParseError.usage(usage) }
        switch command {
        case "validate", "inspect":
            guard arguments.count == 2 else { throw CLIParseError.usage(usage) }
            return command == "validate" ? .validate(project: arguments[1]) : .inspect(project: arguments[1])
        case "build":
            guard arguments.count >= 2 else { throw CLIParseError.usage(usage) }
            let project = arguments[1]
            var output: String?
            var app: String?
            var index = 2
            while index < arguments.count {
                let option = arguments[index]
                guard option == "--output" || option == "--app" else { throw CLIParseError.unknownOption(option) }
                guard index + 1 < arguments.count else { throw CLIParseError.missingValue(option) }
                if option == "--output" { output = arguments[index + 1] }
                else { app = arguments[index + 1] }
                index += 2
            }
            guard let output else { throw CLIParseError.missingValue("--output") }
            return .build(project: project, output: output, app: app)
        default: throw CLIParseError.unknownCommand(command)
        }
    }
}
