import Darwin
import Foundation

/// Process metadata gathered from `ps` and `lsof -d cwd`.
public struct ProcessDetails: Equatable, Sendable {
    public let pid: Int32
    public let ppid: Int32?
    public let pgid: Int32?
    public let uid: UInt32?
    public let user: String
    public let commandLine: String
    public let workingDirectory: String?

    public init(
        pid: Int32,
        ppid: Int32? = nil,
        pgid: Int32? = nil,
        uid: UInt32? = nil,
        user: String = "",
        commandLine: String = "",
        workingDirectory: String? = nil
    ) {
        self.pid = pid
        self.ppid = ppid
        self.pgid = pgid
        self.uid = uid
        self.user = user
        self.commandLine = commandLine
        self.workingDirectory = workingDirectory
    }
}

/// Git repository metadata resolved from a working directory.
public struct GitRepoInfo: Equatable, Sendable {
    public let rootPath: String
    public let projectName: String
    public let branch: String?

    public init(rootPath: String, projectName: String, branch: String?) {
        self.rootPath = rootPath
        self.projectName = projectName
        self.branch = branch
    }
}

/// Enriches raw listening socket entries with `ps`, `lsof` working directory, app origin, and git repo info.
public struct ProcessEnricher: Sendable {
    private static let knownAppleDaemons: Set<String> = [
        "ControlCenter",
        "rapportd",
        "AirPlayXPCHelper",
        "sharingd",
        "mDNSResponder",
        "remoted",
        "identityservicesd",
        "bluetoothd",
        "WiFiAgent",
    ]

    private static let terminalApps: Set<String> = [
        "Terminal",
        "iTerm",
        "iTerm2",
        "Ghostty",
        "Warp",
        "WezTerm",
        "Alacritty",
        "kitty",
    ]

    private static let interpreterNames: Set<String> = [
        "node",
        "nodejs",
        "bun",
        "deno",
        "ruby",
        "php",
        "perl",
        "sh",
        "bash",
        "zsh",
    ]

    private let runner: any CommandRunner
    private let currentUID: UInt32

    public init(runner: any CommandRunner = ProcessCommandRunner(), currentUID: UInt32 = getuid()) {
        self.runner = runner
        self.currentUID = currentUID
    }

    public func enrich(_ rawEntries: [RawSocketEntry]) -> [ListeningPort] {
        guard !rawEntries.isEmpty else { return [] }

        let uniquePIDs = Array(Set(rawEntries.map(\.pid))).sorted()
        let psMap = fetchAllProcessInfo()
        let cwdMap = fetchWorkingDirectories(pids: uniquePIDs)

        return rawEntries.map { raw in
            let psInfo = psMap[raw.pid]
            let workingDirectory = cwdMap[raw.pid]
            let uid = psInfo?.uid ?? raw.uid
            let user = !(psInfo?.user ?? "").isEmpty ? psInfo!.user : raw.user
            let commandLine = !(psInfo?.commandLine ?? "").isEmpty ? psInfo!.commandLine : raw.command
            let processName = Self.resolveProcessName(rawCommand: raw.command, commandLine: commandLine)
            let gitInfo = workingDirectory.flatMap { Self.detectGitRepo(startingAt: $0) }
            let isOwnedByCurrentUser = (uid == currentUID)
            let isSystem = Self.classifySystemProcess(
                processName: processName,
                commandLine: commandLine,
                isOwnedByCurrentUser: isOwnedByCurrentUser
            )

            let origin = Self.resolveAppOrigin(pid: raw.pid, commandLine: commandLine, psMap: psMap)
            // Only another process leading the group matters: if this process leads its own
            // group, a group stop cannot reach an unrelated app.
            let groupLeaderApp = psInfo?.pgid
                .flatMap { $0 == raw.pid ? nil : psMap[$0] }
                .flatMap { Self.appMainExecutableName(from: $0.commandLine) }
            let scriptName = Self.extractScriptName(processName: processName, commandLine: commandLine)
            let runtimeHint = Self.detectRuntimeHint(processName: processName, commandLine: commandLine)
            let category = Self.classifyCategory(
                isSystemProcess: isSystem,
                projectName: gitInfo?.projectName,
                appName: origin.appName,
                launchedViaApp: origin.launchedViaApp
            )

            let displayTitle = Self.makeDisplayTitle(
                projectName: gitInfo?.projectName,
                scriptName: scriptName,
                appName: origin.appName,
                launchedViaApp: origin.launchedViaApp,
                workingDirectory: workingDirectory,
                runtimeHint: runtimeHint,
                processName: processName
            )
            let displaySubtitle = Self.makeDisplaySubtitle(
                displayTitle: displayTitle,
                processName: processName,
                launchedViaApp: origin.launchedViaApp,
                runtimeHint: runtimeHint,
                pid: raw.pid,
                addresses: raw.addresses
            )

            return ListeningPort(
                port: raw.port,
                pid: raw.pid,
                ppid: psInfo?.ppid,
                pgid: psInfo?.pgid,
                user: user,
                uid: uid,
                processName: processName,
                commandLine: commandLine,
                workingDirectory: workingDirectory,
                projectName: gitInfo?.projectName,
                gitBranch: gitInfo?.branch,
                appName: origin.appName,
                appBundlePath: origin.bundlePath,
                launchedViaApp: origin.launchedViaApp,
                processGroupLeaderApp: groupLeaderApp,
                scriptName: scriptName,
                category: category,
                addresses: raw.addresses,
                isSystemProcess: isSystem,
                isOwnedByCurrentUser: isOwnedByCurrentUser,
                displayTitle: displayTitle,
                displaySubtitle: displaySubtitle
            )
        }
    }

    private func fetchAllProcessInfo() -> [Int32: ProcessDetails] {
        guard let result = try? runner.run(
            executable: "/bin/ps",
            arguments: ["-axo", "pid=,ppid=,pgid=,uid=,user=,args="]
        ) else {
            return [:]
        }
        return Self.parsePsOutput(result.stdout)
    }

    private func fetchWorkingDirectories(pids: [Int32]) -> [Int32: String] {
        let pidList = pids.map(String.init).joined(separator: ",")
        guard let result = try? runner.run(
            executable: "/usr/sbin/lsof",
            arguments: ["-a", "-d", "cwd", "-Fn", "-p", pidList]
        ) else {
            return [:]
        }
        return Self.parseCwdOutput(result.stdout)
    }

    /// Parses `/bin/ps -axo pid=,ppid=,pgid=,uid=,user=,args=` output.
    public static func parsePsOutput(_ output: String) -> [Int32: ProcessDetails] {
        var result: [Int32: ProcessDetails] = [:]

        for rawLine in output.split(whereSeparator: \.isNewline) {
            let trimmed = rawLine.trimmingCharacters(in: .whitespaces)
            guard !trimmed.isEmpty else { continue }

            // Split first 5 whitespace-separated columns: pid, ppid, pgid, uid, user, leaving full args intact.
            var remainder = trimmed[...]
            var fields: [Substring] = []
            for _ in 0..<5 {
                remainder = remainder.drop(while: \.isWhitespace)
                guard !remainder.isEmpty else { break }
                let token = remainder.prefix(while: { !$0.isWhitespace })
                fields.append(token)
                remainder = remainder.dropFirst(token.count)
            }

            guard fields.count == 5,
                  let pid = Int32(fields[0])
            else {
                continue
            }

            let ppid = Int32(fields[1])
            let pgid = Int32(fields[2])
            let uid = UInt32(fields[3])
            let user = String(fields[4])
            let args = remainder.drop(while: \.isWhitespace)

            result[pid] = ProcessDetails(
                pid: pid,
                ppid: ppid,
                pgid: pgid,
                uid: uid,
                user: user,
                commandLine: String(args)
            )
        }

        return result
    }

    /// Parses `/usr/sbin/lsof -a -d cwd -Fn` output.
    public static func parseCwdOutput(_ output: String) -> [Int32: String] {
        var result: [Int32: String] = [:]
        var currentPID: Int32?

        for rawLine in output.split(whereSeparator: \.isNewline) {
            guard let tag = rawLine.first else { continue }
            let value = String(rawLine.dropFirst())
            switch tag {
            case "p":
                currentPID = Int32(value)
            case "n":
                if let pid = currentPID, !value.isEmpty {
                    result[pid] = value
                }
            default:
                continue
            }
        }

        return result
    }

    /// Extracts the outermost `.app` bundle path and display name from a command line.
    public static func extractAppBundle(from commandLine: String) -> (name: String, bundlePath: String)? {
        guard commandLine.hasPrefix("/") else { return nil }

        // Find the first `.app/` (or trailing `.app`) in the executable path so nested helpers
        // such as `/Applications/Editor.app/Contents/Frameworks/Editor Helper.app/...`
        // collapse to `/Applications/Editor.app`.
        if let range = commandLine.range(of: ".app/") {
            let bundlePath = String(commandLine[..<range.lowerBound]) + ".app"
            let name = URL(fileURLWithPath: bundlePath).deletingPathExtension().lastPathComponent
            if !name.isEmpty {
                return (name, bundlePath)
            }
        } else if commandLine.hasSuffix(".app") {
            let name = URL(fileURLWithPath: commandLine).deletingPathExtension().lastPathComponent
            if !name.isEmpty {
                return (name, commandLine)
            }
        }

        return nil
    }

    /// Returns the app name when the command runs an app's main executable
    /// (`Foo.app/Contents/MacOS/...` in the outermost bundle), meaning the process is the app itself.
    /// Tools that merely live inside a bundle, such as Xcode's bundled `python3` under
    /// `Xcode.app/Contents/Developer/`, or nested helper apps, do not count.
    public static func appMainExecutableName(from commandLine: String) -> String? {
        guard let bundle = extractAppBundle(from: commandLine),
              commandLine.hasPrefix(bundle.bundlePath + "/Contents/MacOS/")
        else {
            return nil
        }
        return bundle.name
    }

    /// Resolves whether the process itself is inside an `.app` bundle, or was launched by an ancestor `.app`.
    public static func resolveAppOrigin(
        pid: Int32,
        commandLine: String,
        psMap: [Int32: ProcessDetails]
    ) -> (appName: String?, bundlePath: String?, launchedViaApp: String?) {
        if let ownApp = extractAppBundle(from: commandLine) {
            return (ownApp.name, ownApp.bundlePath, nil)
        }

        var visited: Set<Int32> = [pid]
        var nextPID = psMap[pid]?.ppid

        for _ in 0..<16 {
            guard let ancestorPID = nextPID,
                  ancestorPID > 1,
                  !visited.contains(ancestorPID),
                  let ancestor = psMap[ancestorPID]
            else {
                break
            }
            visited.insert(ancestorPID)

            if let ancestorApp = extractAppBundle(from: ancestor.commandLine) {
                return (ancestorApp.name, ancestorApp.bundlePath, ancestorApp.name)
            }
            nextPID = ancestor.ppid
        }

        return (nil, nil, nil)
    }

    /// Extracts the script or module name for interpreter processes such as `python3.15` or `node`.
    public static func extractScriptName(processName: String, commandLine: String) -> String? {
        let tokens = commandLine.split(whereSeparator: \.isWhitespace).map(String.init)
        guard tokens.count >= 2 else { return nil }

        let exeName = URL(fileURLWithPath: tokens[0]).lastPathComponent.lowercased()
        let lowerProcess = processName.lowercased()
        let isInterpreter = interpreterNames.contains(exeName)
            || interpreterNames.contains(lowerProcess)
            || exeName.hasPrefix("python")
            || lowerProcess.hasPrefix("python")

        guard isInterpreter else { return nil }

        var index = 1
        while index < tokens.count {
            let token = tokens[index]
            if token == "-m" {
                let nextIndex = index + 1
                if nextIndex < tokens.count {
                    return tokens[nextIndex]
                }
                return nil
            }
            if token == "-c" || token == "-e" {
                return nil
            }
            if token == "--" {
                index += 1
                break
            }
            if token.hasPrefix("-") {
                index += 1
                continue
            }
            let fileName = URL(fileURLWithPath: token).lastPathComponent
            return fileName.isEmpty ? nil : fileName
        }

        if index < tokens.count {
            let fileName = URL(fileURLWithPath: tokens[index]).lastPathComponent
            return fileName.isEmpty ? nil : fileName
        }
        return nil
    }

    /// Returns `true` for generic root, home, or sandbox container folders that should not become row titles.
    public static func isIgnoredWorkingDirectory(_ path: String) -> Bool {
        if path == "/" || path == "/tmp" || path == "/private/tmp" {
            return true
        }
        if path.contains("/Library/Containers/")
            || path.contains("/Library/Group Containers/")
            || path.contains("/Library/Application Support/")
        {
            return true
        }
        let components = URL(fileURLWithPath: path).standardizedFileURL.pathComponents
        // `/Users/<name>` has 3 components: ["/", "Users", "<name>"]
        if components.count == 3 && components[1] == "Users" {
            return true
        }
        // `/Users/<name>/(Developer|Desktop|Documents|Downloads)` has 4 components
        if components.count == 4 && components[1] == "Users" {
            let genericTopFolders: Set<String> = ["Developer", "Desktop", "Documents", "Downloads"]
            if genericTopFolders.contains(components[3]) {
                return true
            }
        }
        return false
    }

    /// Walks parent directories from `startingAt` to find a `.git` directory or worktree `.git` file.
    public static func detectGitRepo(startingAt path: String) -> GitRepoInfo? {
        let fileManager = FileManager.default
        var currentURL = URL(fileURLWithPath: path).standardizedFileURL

        while currentURL.path != "/" && currentURL.path != "/Users" {
            let gitURL = currentURL.appendingPathComponent(".git")
            var isDirectory: ObjCBool = false
            if fileManager.fileExists(atPath: gitURL.path, isDirectory: &isDirectory) {
                let projectName = currentURL.lastPathComponent
                let branch: String?
                if isDirectory.boolValue {
                    branch = readGitBranch(fromGitDir: gitURL)
                } else {
                    branch = readWorktreeGitDir(fromGitFile: gitURL).flatMap { readGitBranch(fromGitDir: $0) }
                }
                return GitRepoInfo(rootPath: currentURL.path, projectName: projectName, branch: branch)
            }

            let parent = currentURL.deletingLastPathComponent()
            if parent.path == currentURL.path { break }
            currentURL = parent
        }

        return nil
    }

    private static func readWorktreeGitDir(fromGitFile gitFileURL: URL) -> URL? {
        guard let content = try? String(contentsOf: gitFileURL, encoding: .utf8) else {
            return nil
        }
        for line in content.split(whereSeparator: \.isNewline) {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed.lowercased().hasPrefix("gitdir:") {
                let rawPath = trimmed.dropFirst("gitdir:".count).trimmingCharacters(in: .whitespaces)
                if rawPath.hasPrefix("/") {
                    return URL(fileURLWithPath: rawPath).standardizedFileURL
                } else {
                    return gitFileURL.deletingLastPathComponent()
                        .appendingPathComponent(rawPath)
                        .standardizedFileURL
                }
            }
        }
        return nil
    }

    private static func readGitBranch(fromGitDir gitDirURL: URL) -> String? {
        let headURL = gitDirURL.appendingPathComponent("HEAD")
        guard let content = try? String(contentsOf: headURL, encoding: .utf8) else {
            return nil
        }
        let trimmed = content.trimmingCharacters(in: .whitespacesAndNewlines)
        let refPrefix = "ref: refs/heads/"
        if trimmed.hasPrefix(refPrefix) {
            return String(trimmed.dropFirst(refPrefix.count))
        }
        if trimmed.count >= 7 {
            return String(trimmed.prefix(7))
        }
        return nil
    }

    public static func classifySystemProcess(
        processName: String,
        commandLine: String,
        isOwnedByCurrentUser: Bool
    ) -> Bool {
        if !isOwnedByCurrentUser {
            return true
        }
        if knownAppleDaemons.contains(processName) {
            return true
        }
        let firstToken = commandLine.split(whereSeparator: \.isWhitespace).first.map(String.init) ?? ""
        if firstToken.hasPrefix("/System/")
            || firstToken.hasPrefix("/usr/libexec/")
            || firstToken.hasPrefix("/usr/sbin/")
        {
            return true
        }
        return false
    }

    public static func classifyCategory(
        isSystemProcess: Bool,
        projectName: String?,
        appName: String?,
        launchedViaApp: String?
    ) -> PortCategory {
        if isSystemProcess {
            return .system
        }
        if projectName != nil {
            return .dev
        }
        if let appName {
            if launchedViaApp == nil {
                return .app
            }
            if !terminalApps.contains(appName) {
                return .app
            }
        }
        return .dev
    }

    private static func resolveProcessName(rawCommand: String, commandLine: String) -> String {
        if !rawCommand.isEmpty {
            return rawCommand
        }
        let firstToken = commandLine.split(whereSeparator: \.isWhitespace).first.map(String.init) ?? "unknown"
        return URL(fileURLWithPath: firstToken).lastPathComponent
    }

    private static func detectRuntimeHint(processName: String, commandLine: String) -> String? {
        let lower = commandLine.lowercased()
        if lower.contains("next-server") || lower.contains("next dev") || lower.contains("/.bin/next") {
            return "Next.js"
        }
        if lower.contains("storybook") {
            return "Storybook"
        }
        if lower.contains("vite") {
            return "Vite"
        }
        if lower.contains("turbo") {
            return "Turborepo"
        }
        if lower.contains("uvicorn") {
            return "Uvicorn"
        }
        if lower.contains("gunicorn") {
            return "Gunicorn"
        }
        if lower.contains("http.server") {
            return "Python HTTP"
        }
        if lower.contains("bun ") || processName == "bun" {
            return "Bun"
        }
        if lower.contains("deno ") || processName == "deno" {
            return "Deno"
        }
        return nil
    }

    private static func makeDisplayTitle(
        projectName: String?,
        scriptName: String?,
        appName: String?,
        launchedViaApp: String?,
        workingDirectory: String?,
        runtimeHint: String?,
        processName: String
    ) -> String {
        if let projectName, !projectName.isEmpty {
            return projectName
        }
        if let scriptName, !scriptName.isEmpty {
            return scriptName
        }
        if let appName, launchedViaApp == nil {
            return appName
        }
        if let workingDirectory, !isIgnoredWorkingDirectory(workingDirectory) {
            let folder = URL(fileURLWithPath: workingDirectory).lastPathComponent
            if !folder.isEmpty {
                return folder
            }
        }
        if let runtimeHint {
            return "\(runtimeHint) (\(processName))"
        }
        return processName
    }

    private static func makeDisplaySubtitle(
        displayTitle: String,
        processName: String,
        launchedViaApp: String?,
        runtimeHint: String?,
        pid: Int32,
        addresses: [String]
    ) -> String {
        var parts: [String] = []
        if let launchedViaApp {
            parts.append("via \(launchedViaApp)")
        }
        if let runtimeHint {
            parts.append("\(runtimeHint) · \(processName)")
        } else if processName != displayTitle {
            parts.append(processName)
        }
        parts.append("PID \(pid)")
        if !addresses.isEmpty {
            parts.append(addresses.joined(separator: ", "))
        }
        return parts.joined(separator: " · ")
    }
}
