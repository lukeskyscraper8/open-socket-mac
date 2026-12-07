import AppKit
import OpenSocketCore
import SwiftUI

@main
struct OpenSocketApp: App {
    @StateObject private var viewModel = OpenSocketViewModel()
    @StateObject private var launchAtLogin = LaunchAtLoginManager()

    init() {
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
    }

    var body: some Scene {
        MenuBarExtra {
            PortListView(viewModel: viewModel, launchAtLogin: launchAtLogin)
        } label: {
            HStack(spacing: 4) {
                Image(systemName: "network")
                if viewModel.preferences.showPortCountInMenuBar && viewModel.activeDevPortCount > 0 {
                    Text("\(viewModel.activeDevPortCount)")
                        .monospacedDigit()
                }
            }
        }
        .menuBarExtraStyle(.window)
    }
}
