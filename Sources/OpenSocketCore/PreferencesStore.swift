import Combine
import Foundation

/// Persists user preferences for pinned ports, hidden ports/processes, and display toggles.
public final class PreferencesStore: ObservableObject {
    private enum Keys {
        static let pinnedPorts = "pinnedPorts"
        static let hiddenPorts = "hiddenPorts"
        static let hiddenProcesses = "hiddenProcesses"
        static let showSystemPorts = "showSystemPorts"
        static let showPortCountInMenuBar = "showPortCountInMenuBar"
        static let appsSectionExpanded = "appsSectionExpanded"
    }

    private let defaults: UserDefaults

    @Published public var pinnedPorts: Set<Int> {
        didSet { savePortSet(pinnedPorts, forKey: Keys.pinnedPorts) }
    }

    @Published public var hiddenPorts: Set<Int> {
        didSet { savePortSet(hiddenPorts, forKey: Keys.hiddenPorts) }
    }

    @Published public var hiddenProcesses: Set<String> {
        didSet { defaults.set(hiddenProcesses.sorted(), forKey: Keys.hiddenProcesses) }
    }

    @Published public var showSystemPorts: Bool {
        didSet { defaults.set(showSystemPorts, forKey: Keys.showSystemPorts) }
    }

    @Published public var showPortCountInMenuBar: Bool {
        didSet { defaults.set(showPortCountInMenuBar, forKey: Keys.showPortCountInMenuBar) }
    }

    @Published public var appsSectionExpanded: Bool {
        didSet { defaults.set(appsSectionExpanded, forKey: Keys.appsSectionExpanded) }
    }

    public init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        self.pinnedPorts = Self.loadPortSet(from: defaults, key: Keys.pinnedPorts)
        self.hiddenPorts = Self.loadPortSet(from: defaults, key: Keys.hiddenPorts)
        self.hiddenProcesses = Set(defaults.array(forKey: Keys.hiddenProcesses) as? [String] ?? [])
        self.showSystemPorts = defaults.object(forKey: Keys.showSystemPorts) as? Bool ?? false
        self.showPortCountInMenuBar = defaults.object(forKey: Keys.showPortCountInMenuBar) as? Bool ?? true
        self.appsSectionExpanded = defaults.object(forKey: Keys.appsSectionExpanded) as? Bool ?? true
    }

    public func togglePin(port: Int) {
        if pinnedPorts.contains(port) {
            pinnedPorts.remove(port)
        } else {
            pinnedPorts.insert(port)
        }
    }

    public func hide(port: Int) {
        hiddenPorts.insert(port)
    }

    public func unhide(port: Int) {
        hiddenPorts.remove(port)
    }

    public func hideProcess(_ name: String) {
        guard !name.isEmpty else { return }
        hiddenProcesses.insert(name)
    }

    public func unhideProcess(_ name: String) {
        hiddenProcesses.remove(name)
    }

    private func savePortSet(_ ports: Set<Int>, forKey key: String) {
        defaults.set(ports.sorted(), forKey: key)
    }

    private static func loadPortSet(from defaults: UserDefaults, key: String) -> Set<Int> {
        let array = defaults.array(forKey: key) as? [Int] ?? []
        return Set(array)
    }
}
