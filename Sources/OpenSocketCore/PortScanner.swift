import Foundation

/// Errors raised while scanning local listening TCP ports.
public enum PortScannerError: Error, LocalizedError, Equatable {
    case lsofFailed(exitCode: Int32, stderr: String)

    public var errorDescription: String? {
        switch self {
        case .lsofFailed(let exitCode, let stderr):
            let detail = stderr.trimmingCharacters(in: .whitespacesAndNewlines)
            return detail.isEmpty
                ? "lsof exited with status \(exitCode)"
                : "lsof exited with status \(exitCode): \(detail)"
        }
    }
}

/// Scans listening TCP ports via `lsof` and enriches them with process and git repository context.
public struct PortScanner: Sendable {
    private let runner: any CommandRunner
    private let enricher: ProcessEnricher

    public init(
        runner: any CommandRunner = ProcessCommandRunner(),
        enricher: ProcessEnricher? = nil
    ) {
        self.runner = runner
        self.enricher = enricher ?? ProcessEnricher(runner: runner)
    }

    public func scan(includeSystem: Bool = true) throws -> [ListeningPort] {
        let result = try runner.run(
            executable: "/usr/sbin/lsof",
            arguments: ["-nP", "-iTCP", "-sTCP:LISTEN", "-F", "pcuLn"]
        )

        // lsof returns exit code 1 with empty stdout when no sockets match.
        if result.exitCode != 0 && result.stdout.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            if result.exitCode == 1 && result.stderr.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                return []
            }
            throw PortScannerError.lsofFailed(exitCode: result.exitCode, stderr: result.stderr)
        }

        let rawEntries = LsofParser.parse(result.stdout)
        let enriched = enricher.enrich(rawEntries)
        if includeSystem {
            return enriched
        }
        return enriched.filter { !$0.isSystemProcess }
    }
}
