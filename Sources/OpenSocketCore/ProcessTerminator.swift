import Darwin
import Foundation

/// Outcome of attempting to stop a listening process.
public enum StopResult: Codable, Equatable, Sendable {
    case stopped(signal: String)
    case stillAlive(pid: Int32, port: Int)
    case alreadyGone
    case refused(reason: String)
    case failed(reason: String)
}

/// Abstraction over POSIX process signalling for deterministic unit testing.
public protocol ProcessSignaller: Sendable {
    var currentUID: UInt32 { get }
    var currentPID: Int32 { get }
    var currentPGID: Int32 { get }
    func sendSignal(_ signal: Int32, toTarget target: Int32) -> Int32
    func isProcessAlive(pid: Int32) -> Bool
}

public struct POSIXProcessSignaller: ProcessSignaller {
    public init() {}

    public var currentUID: UInt32 { getuid() }
    public var currentPID: Int32 { getpid() }
    public var currentPGID: Int32 { getpgrp() }

    public func sendSignal(_ signal: Int32, toTarget target: Int32) -> Int32 {
        if Darwin.kill(target, signal) == 0 {
            return 0
        }
        return errno
    }

    public func isProcessAlive(pid: Int32) -> Bool {
        if Darwin.kill(pid, 0) != 0 {
            // EPERM means the process exists even though we cannot signal it.
            return errno == EPERM
        }
        // A zombie process still responds to kill(pid, 0) until its parent reaps it.
        let runner = ProcessCommandRunner()
        if let result = try? runner.run(executable: "/bin/ps", arguments: ["-o", "state=", "-p", "\(pid)"]) {
            let state = result.stdout.trimmingCharacters(in: .whitespacesAndNewlines)
            if state.isEmpty || state.hasPrefix("Z") {
                return false
            }
        }
        return true
    }
}

/// Safely terminates user-owned listening processes with SIGTERM and optional SIGKILL fallback.
public struct ProcessTerminator: Sendable {
    private let scanner: PortScanner
    private let signaller: any ProcessSignaller

    public init(
        scanner: PortScanner = PortScanner(),
        signaller: any ProcessSignaller = POSIXProcessSignaller()
    ) {
        self.scanner = scanner
        self.signaller = signaller
    }

    public func stop(
        port: Int,
        pid: Int32? = nil,
        force: Bool = false,
        killProcessGroup: Bool = false,
        gracePeriod: TimeInterval = 2.0
    ) -> StopResult {
        let activePorts: [ListeningPort]
        do {
            activePorts = try scanner.scan(includeSystem: true)
        } catch {
            return .failed(reason: error.localizedDescription)
        }

        let matching = activePorts.filter { entry in
            entry.port == port && (pid == nil || entry.pid == pid)
        }

        guard let target = matching.first else {
            return .alreadyGone
        }

        if pid == nil && matching.count > 1 {
            let pids = matching.map { String($0.pid) }.joined(separator: ", ")
            return .refused(reason: "Multiple PIDs (\(pids)) are listening on port \(port); pass --pid to select one.")
        }

        if target.pid <= 1 {
            return .refused(reason: "Refusing to signal system PID \(target.pid).")
        }

        if target.pid == signaller.currentPID {
            return .refused(reason: "Refusing to terminate Open Socket itself (PID \(target.pid)).")
        }

        if let uid = target.uid, uid != signaller.currentUID {
            return .refused(reason: "Process \(target.pid) is owned by \(target.user) (UID \(uid)), not the current user.")
        }

        if target.uid == nil && !target.isOwnedByCurrentUser {
            return .refused(reason: "Process \(target.pid) is not owned by the current user.")
        }

        if killProcessGroup, let leaderApp = target.processGroupLeaderApp {
            return .refused(
                reason: "Process \(target.pid) shares its process group with \(leaderApp); stopping the group would quit \(leaderApp). Use Stop instead."
            )
        }

        let signalTarget: Int32
        if killProcessGroup,
           let pgid = target.pgid,
           pgid > 1,
           pgid != signaller.currentPGID
        {
            signalTarget = -pgid
        } else {
            signalTarget = target.pid
        }

        let termErr = signaller.sendSignal(SIGTERM, toTarget: signalTarget)
        if termErr == ESRCH {
            return .alreadyGone
        }
        if termErr != 0 {
            return .failed(reason: "SIGTERM failed for PID \(target.pid): \(String(cString: strerror(termErr)))")
        }

        if waitForExit(pid: target.pid, timeout: gracePeriod) {
            return .stopped(signal: "SIGTERM")
        }

        guard force else {
            return .stillAlive(pid: target.pid, port: target.port)
        }

        let killErr = signaller.sendSignal(SIGKILL, toTarget: signalTarget)
        if killErr == ESRCH {
            return .stopped(signal: "SIGTERM")
        }
        if killErr != 0 {
            return .failed(reason: "SIGKILL failed for PID \(target.pid): \(String(cString: strerror(killErr)))")
        }

        if waitForExit(pid: target.pid, timeout: 1.0) {
            return .stopped(signal: "SIGKILL")
        }

        return .stillAlive(pid: target.pid, port: target.port)
    }

    private func waitForExit(pid: Int32, timeout: TimeInterval) -> Bool {
        let deadline = Date().addingTimeInterval(max(0, timeout))
        while true {
            if !signaller.isProcessAlive(pid: pid) {
                return true
            }
            if Date() >= deadline {
                return false
            }
            Thread.sleep(forTimeInterval: 0.1)
        }
    }
}
