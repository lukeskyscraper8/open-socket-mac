import OpenSocketCore
import SwiftUI

@main
struct OpenSocketApp: App {
    @StateObject private var viewModel = OpenSocketViewModel()
    @StateObject private var launchAtLogin = LaunchAtLoginManager()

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
