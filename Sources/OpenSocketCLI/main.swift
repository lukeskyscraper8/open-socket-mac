import Foundation
import OpenSocketCore

enum CLIError: Error, LocalizedError {
    case invalidArguments(String)

    var errorDescription: String? {
        switch self {
        case .invalidArguments(let message):
            return message
        }
    }
}

private func printUsage() {
    let text = """
    Usage:
      open-socket list [--json] [--all]
      open-socket stop <port> [--pid <pid>] [--force] [--group]
    """
    print(text)
}

private func runList(arguments: [String]) throws {
    var jsonOutput = false
    var includeSystem = false

    for arg in arguments {
        switch arg {
        case "--json":
            jsonOutput = true
        case "--all":
            includeSystem = true
        case "--help", "-h":
            printUsage()
            return
        default:
            throw CLIError.invalidArguments("Unknown option for list: \(arg)")
        }
    }

    let scanner = PortScanner()
    let ports = try scanner.scan(includeSystem: includeSystem)

    if jsonOutput {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        let data = try encoder.encode(ports)
        if let string = String(data: data, encoding: .utf8) {
            print(string)
        }
        return
    }

    if ports.isEmpty {
        print("No listening TCP ports found.")
        return
    }

    for item in ports {
        let branchSuffix = item.gitBranch.map { " [\($0)]" } ?? ""
        print(":\(item.port)\t\(item.displayTitle)\(branchSuffix)\t(\(item.displaySubtitle))")
    }
}

private func runStop(arguments: [String]) throws -> Int32 {
    var port: Int?
    var pid: Int32?
    var force = false
    var killGroup = false

    var index = 0
    while index < arguments.count {
        let arg = arguments[index]
        switch arg {
        case "--force":
            force = true
        case "--group":
            killGroup = true
        case "--pid":
            index += 1
            guard index < arguments.count, let parsedPID = Int32(arguments[index]) else {
                throw CLIError.invalidArguments("--pid requires a valid integer PID")
            }
            pid = parsedPID
        case "--help", "-h":
            printUsage()
            return 0
        default:
            if arg.hasPrefix("-") {
                throw CLIError.invalidArguments("Unknown option for stop: \(arg)")
            }
            guard port == nil, let parsedPort = Int(arg), (1...65535).contains(parsedPort) else {
                throw CLIError.invalidArguments("Invalid port: \(arg)")
            }
            port = parsedPort
        }
        index += 1
    }

    guard let targetPort = port else {
        throw CLIError.invalidArguments("stop requires a <port> argument")
    }

    let terminator = ProcessTerminator()
    let result = terminator.stop(port: targetPort, pid: pid, force: force, killProcessGroup: killGroup)

    switch result {
    case .stopped(let signal):
        print("Stopped port \(targetPort) with \(signal).")
        return 0
    case .alreadyGone:
        print("Port \(targetPort) is no longer listening.")
        return 0
    case .stillAlive(let alivePID, let alivePort):
        fputs("Process \(alivePID) on port \(alivePort) ignored SIGTERM and is still alive. Re-run with --force to send SIGKILL.\n", stderr)
        return 2
    case .refused(let reason):
        fputs("Refused: \(reason)\n", stderr)
        return 1
    case .failed(let reason):
        fputs("Failed: \(reason)\n", stderr)
        return 1
    }
}

do {
    let args = Array(CommandLine.arguments.dropFirst())
    guard let subcommand = args.first else {
        printUsage()
        exit(0)
    }

    switch subcommand {
    case "list":
        try runList(arguments: Array(args.dropFirst()))
    case "stop":
        let code = try runStop(arguments: Array(args.dropFirst()))
        exit(code)
    case "--help", "-h", "help":
        printUsage()
    default:
        throw CLIError.invalidArguments("Unknown subcommand: \(subcommand)")
    }
} catch {
    fputs("Error: \(error.localizedDescription)\n", stderr)
    exit(1)
}
