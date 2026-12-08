import AppKit
import Combine
import Foundation
import OpenSocketCore

@MainActor
final class OpenSocketViewModel: ObservableObject {
    @Published var ports: [ListeningPort] = []
    @Published var isScanning = false
    @Published var searchText = ""
    @Published var lastError: String?
    @Published var statusMessage: String?
    @Published var forceKillPendingIDs: Set<String> = []
    @Published var stoppingIDs: Set<String> = []
    @Published var showingSettings = false

    var preferences: PreferencesStore
    private let scanner: PortScanner
    private let terminator: ProcessTerminator
    private var cancellables: Set<AnyCancellable> = []

    init(
        preferences: PreferencesStore = PreferencesStore(),
        scanner: PortScanner = PortScanner(),
        terminator: ProcessTerminator = ProcessTerminator()
    ) {
        self.preferences = preferences
        self.scanner = scanner
        self.terminator = terminator

        preferences.objectWillChange
            .sink { [weak self] _ in
                self?.objectWillChange.send()
            }
            .store(in: &cancellables)
    }

    var systemPortCount: Int {
        ports.filter { $0.category == .system && !isHidden($0) }.count
    }

    var activeDevPortCount: Int {
        ports.filter { $0.category == .dev && !isHidden($0) }.count
    }

    var devPorts: [ListeningPort] {
        filteredPorts(for: .dev)
    }

    var appPorts: [ListeningPort] {
        filteredPorts(for: .app)
    }

    var systemPorts: [ListeningPort] {
        guard preferences.showSystemPorts else { return [] }
        return filteredPorts(for: .system)
    }

    var hasAnyVisiblePorts: Bool {
        !devPorts.isEmpty || !appPorts.isEmpty || !systemPorts.isEmpty
    }

    private func isHidden(_ entry: ListeningPort) -> Bool {
        if preferences.hiddenPorts.contains(entry.port) {
            return true
        }
        if preferences.hiddenProcesses.contains(entry.displayTitle) {
            return true
        }
        if let appName = entry.appName, preferences.hiddenProcesses.contains(appName) {
            return true
        }
        if preferences.hiddenProcesses.contains(entry.processName) {
            return true
        }
        return false
    }

    private func filteredPorts(for category: PortCategory) -> [ListeningPort] {
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()

        return ports
            .filter { entry in
                guard entry.category == category, !isHidden(entry) else {
                    return false
                }
                if query.isEmpty {
                    return true
                }
                return String(entry.port).contains(query)
                    || entry.displayTitle.lowercased().contains(query)
                    || entry.processName.lowercased().contains(query)
                    || (entry.appName?.lowercased().contains(query) ?? false)
                    || (entry.launchedViaApp?.lowercased().contains(query) ?? false)
                    || (entry.gitBranch?.lowercased().contains(query) ?? false)
                    || entry.commandLine.lowercased().contains(query)
                    || (entry.workingDirectory?.lowercased().contains(query) ?? false)
            }
            .sorted { lhs, rhs in
                let lhsPinned = preferences.pinnedPorts.contains(lhs.port)
                let rhsPinned = preferences.pinnedPorts.contains(rhs.port)
                if lhsPinned != rhsPinned { return lhsPinned }
                if lhs.port != rhs.port { return lhs.port < rhs.port }
                return lhs.pid < rhs.pid
            }
    }

    func refresh() {
        guard !isScanning else { return }
        isScanning = true
        lastError = nil

        let scanner = self.scanner
        Task.detached(priority: .userInitiated) {
            do {
                let scanned = try scanner.scan(includeSystem: true)
                await MainActor.run {
                    self.ports = scanned
                    self.isScanning = false
                    let activeIDs = Set(scanned.map(\.id))
                    self.forceKillPendingIDs = self.forceKillPendingIDs.intersection(activeIDs)
                }
            } catch {
                await MainActor.run {
                    self.lastError = error.localizedDescription
                    self.isScanning = false
                }
            }
        }
    }

    func openInBrowser(_ entry: ListeningPort) {
        NSWorkspace.shared.open(entry.localURL)
    }

    func copyURL(_ entry: ListeningPort) {
        copyToPasteboard(entry.localURL.absoluteString, notice: "Copied \(entry.localURL.absoluteString)")
    }

    func copyPID(_ entry: ListeningPort) {
        copyToPasteboard(String(entry.pid), notice: "Copied PID \(entry.pid)")
    }

    func copyCommand(_ entry: ListeningPort) {
        copyToPasteboard(entry.commandLine, notice: "Copied command")
    }

    func revealInFinder(_ entry: ListeningPort) {
        if let dir = entry.workingDirectory, dir != "/" {
            NSWorkspace.shared.selectFile(nil, inFileViewerRootedAtPath: dir)
        } else if let bundlePath = entry.appBundlePath {
            NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: bundlePath)])
        }
    }

    func stopPort(_ entry: ListeningPort, force: Bool = false, killGroup: Bool = false) {
        guard !stoppingIDs.contains(entry.id) else { return }
        stoppingIDs.insert(entry.id)
        lastError = nil
        statusMessage = nil

        let terminator = self.terminator
        Task.detached(priority: .userInitiated) {
            let result = terminator.stop(
                port: entry.port,
                pid: entry.pid,
                force: force,
                killProcessGroup: killGroup
            )
            await MainActor.run {
                self.stoppingIDs.remove(entry.id)
                switch result {
                case .stopped(let signal):
                    self.forceKillPendingIDs.remove(entry.id)
                    self.statusMessage = "Stopped :\(entry.port) (\(signal))"
                    self.refresh()
                case .alreadyGone:
                    self.forceKillPendingIDs.remove(entry.id)
                    self.statusMessage = "Port :\(entry.port) is no longer listening"
                    self.refresh()
                case .stillAlive:
                    // The row explains this and offers Force Kill inline.
                    self.forceKillPendingIDs.insert(entry.id)
                case .refused(let reason), .failed(let reason):
                    self.lastError = reason
                }
            }
        }
    }

    func cancelForceKill(_ entry: ListeningPort) {
        forceKillPendingIDs.remove(entry.id)
    }

    func togglePin(_ entry: ListeningPort) {
        preferences.togglePin(port: entry.port)
    }

    func hidePort(_ entry: ListeningPort) {
        preferences.hide(port: entry.port)
    }

    func unhidePort(_ port: Int) {
        preferences.unhide(port: port)
    }

    func hideProcess(_ entry: ListeningPort) {
        preferences.hideProcess(entry.displayTitle)
    }

    func unhideProcess(_ name: String) {
        preferences.unhideProcess(name)
    }

    private func copyToPasteboard(_ value: String, notice: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(value, forType: .string)
        statusMessage = notice
    }
}
