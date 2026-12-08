import AppKit
import Combine
import OpenSocketCore
import SwiftUI

@main
@MainActor
enum OpenSocketMain {
    static func main() {
        let args = CommandLine.arguments
        if args.contains("--version") || args.contains("-v") {
            let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1.0.0"
            print(version)
            Darwin.exit(0)
        }

        if let bundleID = Bundle.main.bundleIdentifier {
            let currentPID = ProcessInfo.processInfo.processIdentifier
            let others = NSRunningApplication.runningApplications(withBundleIdentifier: bundleID)
                .filter { $0.processIdentifier != currentPID }
            if !others.isEmpty {
                Darwin.exit(0)
            }
        }

        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)
        let delegate = AppDelegate()
        app.delegate = delegate
        withExtendedLifetime(delegate) {
            app.run()
        }
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSPopoverDelegate {
    private var statusItem: NSStatusItem?
    private var popover: NSPopover?
    private let viewModel = OpenSocketViewModel()
    private let launchAtLogin = LaunchAtLoginManager()
    private var cancellables: Set<AnyCancellable> = []

    func applicationDidFinishLaunching(_ notification: Notification) {
        let statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        if let button = statusItem.button {
            button.image = NSImage(systemSymbolName: "network", accessibilityDescription: "Open Socket")
            button.imagePosition = .imageLeading
            button.font = .monospacedDigitSystemFont(ofSize: NSFont.systemFontSize, weight: .regular)
            button.target = self
            button.action = #selector(togglePopover(_:))
        }
        self.statusItem = statusItem

        let popover = NSPopover()
        popover.behavior = .transient
        popover.delegate = self

        let hostingController = NSHostingController(
            rootView: PortListView(viewModel: viewModel, launchAtLogin: launchAtLogin)
        )
        hostingController.sizingOptions = [.preferredContentSize]
        popover.contentViewController = hostingController
        self.popover = popover

        viewModel.objectWillChange
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in
                self?.updateStatusItemTitle()
            }
            .store(in: &cancellables)

        updateStatusItemTitle()
    }

    @objc private func togglePopover(_ sender: AnyObject?) {
        guard let popover, let button = statusItem?.button else { return }
        if popover.isShown {
            popover.performClose(sender)
            return
        }

        viewModel.refresh()
        launchAtLogin.refresh()
        popover.animates = !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        NSApp.activate(ignoringOtherApps: true)
        popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
        popover.contentViewController?.view.window?.makeKey()
    }

    func popoverWillShow(_ notification: Notification) {
        viewModel.refresh()
        launchAtLogin.refresh()
    }

    func popoverDidClose(_ notification: Notification) {
        viewModel.showingSettings = false
    }

    private func updateStatusItemTitle() {
        guard let button = statusItem?.button else { return }
        let count = viewModel.activeDevPortCount
        if viewModel.preferences.showPortCountInMenuBar && count > 0 {
            button.title = " \(count)"
        } else {
            button.title = ""
        }
    }
}
