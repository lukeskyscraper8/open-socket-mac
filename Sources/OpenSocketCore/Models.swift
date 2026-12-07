import Foundation

/// High-level grouping for a listening port in the menu bar UI.
public enum PortCategory: String, Codable, Hashable, Sendable {
    case dev
    case app
    case system
}

/// Represents a deduplicated listening TCP port and its owning process metadata.
public struct ListeningPort: Codable, Identifiable, Hashable, Sendable {
    public let id: String
    public let port: Int
    public let pid: Int32
    public let ppid: Int32?
    public let pgid: Int32?
    public let user: String
    public let uid: UInt32?
    public let processName: String
    public let commandLine: String
    public let workingDirectory: String?
    public let projectName: String?
    public let gitBranch: String?
    public let appName: String?
    public let appBundlePath: String?
    public let launchedViaApp: String?
    /// Name of the `.app` bundle whose process leads this process's group, when that leader is
    /// a different process. Signalling such a group would quit that app, so group stops are refused.
    public let processGroupLeaderApp: String?
    public let scriptName: String?
    public let category: PortCategory
    public let addresses: [String]
    public let isSystemProcess: Bool
    public let isOwnedByCurrentUser: Bool
    public let displayTitle: String
    public let displaySubtitle: String

    /// Whether "Stop process group" is safe to offer: the group exists, is not PID 1's,
    /// and is not led by a different app process (helpers often share their parent app's group).
    public var canStopProcessGroup: Bool {
        guard isOwnedByCurrentUser, let pgid, pgid > 1 else { return false }
        return processGroupLeaderApp == nil
    }

    public var localURL: URL {
        URL(string: "http://localhost:\(port)")!
    }

    public init(
        port: Int,
        pid: Int32,
        ppid: Int32? = nil,
        pgid: Int32? = nil,
        user: String,
        uid: UInt32? = nil,
        processName: String,
        commandLine: String,
        workingDirectory: String? = nil,
        projectName: String? = nil,
        gitBranch: String? = nil,
        appName: String? = nil,
        appBundlePath: String? = nil,
        launchedViaApp: String? = nil,
        processGroupLeaderApp: String? = nil,
        scriptName: String? = nil,
        category: PortCategory = .dev,
        addresses: [String],
        isSystemProcess: Bool,
        isOwnedByCurrentUser: Bool,
        displayTitle: String,
        displaySubtitle: String
    ) {
        self.id = "\(pid):\(port)"
        self.port = port
        self.pid = pid
        self.ppid = ppid
        self.pgid = pgid
        self.user = user
        self.uid = uid
        self.processName = processName
        self.commandLine = commandLine
        self.workingDirectory = workingDirectory
        self.projectName = projectName
        self.gitBranch = gitBranch
        self.appName = appName
        self.appBundlePath = appBundlePath
        self.launchedViaApp = launchedViaApp
        self.processGroupLeaderApp = processGroupLeaderApp
        self.scriptName = scriptName
        self.category = category
        self.addresses = addresses
        self.isSystemProcess = isSystemProcess
        self.isOwnedByCurrentUser = isOwnedByCurrentUser
        self.displayTitle = displayTitle
        self.displaySubtitle = displaySubtitle
    }
}

/// Raw socket record parsed from `lsof -nP -iTCP -sTCP:LISTEN -F pcuLn`.
public struct RawSocketEntry: Equatable, Hashable, Sendable {
    public let pid: Int32
    public let command: String
    public let uid: UInt32?
    public let user: String
    public let addresses: [String]
    public let port: Int

    public init(
        pid: Int32,
        command: String,
        uid: UInt32?,
        user: String,
        addresses: [String],
        port: Int
    ) {
        self.pid = pid
        self.command = command
        self.uid = uid
        self.user = user
        self.addresses = addresses
        self.port = port
    }
}
