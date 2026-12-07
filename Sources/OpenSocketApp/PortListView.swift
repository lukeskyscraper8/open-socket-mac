import AppKit
import OpenSocketCore
import SwiftUI

struct PortListView: View {
    @ObservedObject var viewModel: OpenSocketViewModel
    @ObservedObject var launchAtLogin: LaunchAtLoginManager
    @State private var showingSettings = false
    @State private var expandedIDs: Set<String> = []
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(spacing: 0) {
            headerBar
            Divider()

            if showingSettings {
                settingsView
            } else {
                mainListView
            }

            Divider()
            footerBar
        }
        .frame(width: 420)
        .onAppear {
            viewModel.refresh()
            launchAtLogin.refresh()
        }
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.didBecomeKeyNotification)) { _ in
            viewModel.refresh()
            launchAtLogin.refresh()
        }
    }

    private var headerBar: some View {
        VStack(spacing: 8) {
            HStack {
                Text(showingSettings ? "Settings" : "Open Socket")
                    .font(.headline)

                Spacer()

                if showingSettings {
                    Button("Done") {
                        showingSettings = false
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                } else {
                    Button {
                        viewModel.refresh()
                    } label: {
                        if viewModel.isScanning {
                            ProgressView()
                                .controlSize(.small)
                        } else {
                            Image(systemName: "arrow.clockwise")
                        }
                    }
                    .buttonStyle(.borderless)
                    .help("Refresh ports (⌘R)")
                    .accessibilityLabel("Refresh ports")
                    .keyboardShortcut("r", modifiers: .command)
                }
            }

            if !showingSettings {
                HStack(spacing: 6) {
                    Image(systemName: "magnifyingglass")
                        .foregroundStyle(.secondary)
                    TextField("Filter by port, app, project, or command…", text: $viewModel.searchText)
                        .textFieldStyle(.plain)
                    if !viewModel.searchText.isEmpty {
                        Button {
                            viewModel.searchText = ""
                        } label: {
                            Image(systemName: "xmark.circle.fill")
                                .foregroundStyle(.secondary)
                        }
                        .buttonStyle(.borderless)
                        .help("Clear filter")
                        .accessibilityLabel("Clear filter")
                    }
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 5)
                .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 6))
            }
        }
        .padding(12)
    }

    @ViewBuilder
    private var mainListView: some View {
        if let error = viewModel.lastError {
            HStack(spacing: 6) {
                Image(systemName: "exclamationmark.triangle.fill")
                    .foregroundStyle(.orange)
                Text(error)
                    .font(.caption)
                    .lineLimit(2)
                Spacer()
                Button("Dismiss") {
                    viewModel.lastError = nil
                }
                .font(.caption2)
                .buttonStyle(.borderless)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
            .background(Color.orange.opacity(0.1))
            Divider()
        } else if let status = viewModel.statusMessage {
            HStack {
                Text(status)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Spacer()
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 4)
            Divider()
        }

        if !viewModel.hasAnyVisiblePorts {
            VStack(spacing: 8) {
                Image(systemName: "network.slash")
                    .font(.system(size: 28))
                    .foregroundStyle(.tertiary)
                Text(viewModel.searchText.isEmpty ? "No active listening ports" : "No matching ports")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                if !viewModel.preferences.showSystemPorts && viewModel.systemPortCount > 0 {
                    Text("\(systemPortsLabel(viewModel.systemPortCount)) hidden")
                        .font(.caption)
                        .foregroundStyle(.tertiary)
                }
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 36)
        } else {
            FittingScrollView(maxHeight: Self.maxScrollHeight) {
                LazyVStack(alignment: .leading, spacing: 4) {
                    if !viewModel.devPorts.isEmpty {
                        sectionHeader("Dev Servers (\(viewModel.devPorts.count))")
                        ForEach(viewModel.devPorts) { entry in
                            portRow(for: entry)
                        }
                    }

                    if !viewModel.appPorts.isEmpty {
                        if !viewModel.devPorts.isEmpty {
                            Divider()
                                .padding(.horizontal, 8)
                                .padding(.vertical, 4)
                        }
                        Button {
                            viewModel.preferences.appsSectionExpanded.toggle()
                        } label: {
                            HStack(spacing: 4) {
                                Image(systemName: viewModel.preferences.appsSectionExpanded ? "chevron.down" : "chevron.right")
                                    .font(.caption2.weight(.semibold))
                                Text("Apps & Helpers (\(viewModel.appPorts.count))")
                                    .font(.caption.weight(.semibold))
                                Spacer()
                            }
                            .foregroundStyle(.secondary)
                            .padding(.horizontal, 8)
                            .padding(.top, viewModel.devPorts.isEmpty ? 2 : 8)
                            .padding(.bottom, 2)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)

                        if viewModel.preferences.appsSectionExpanded || !viewModel.searchText.isEmpty {
                            ForEach(viewModel.appPorts) { entry in
                                portRow(for: entry)
                            }
                        }
                    }

                    if !viewModel.systemPorts.isEmpty {
                        if !viewModel.devPorts.isEmpty || !viewModel.appPorts.isEmpty {
                            Divider()
                                .padding(.horizontal, 8)
                                .padding(.vertical, 4)
                        }
                        sectionHeader("System Ports (\(viewModel.systemPorts.count))")
                        ForEach(viewModel.systemPorts) { entry in
                            portRow(for: entry)
                        }
                    }
                }
                .padding(8)
            }
        }
    }

    private static let maxScrollHeight: CGFloat = 440

    private func systemPortsLabel(_ count: Int) -> String {
        count == 1 ? "1 system port" : "\(count) system ports"
    }

    private func sectionHeader(_ title: String) -> some View {
        Text(title)
            .font(.caption.weight(.semibold))
            .foregroundStyle(.secondary)
            .padding(.horizontal, 8)
            .padding(.vertical, 2)
    }

    private func portRow(for entry: ListeningPort) -> some View {
        PortRowView(
            entry: entry,
            viewModel: viewModel,
            isExpanded: expandedIDs.contains(entry.id),
            onToggleExpand: {
                withAnimation(reduceMotion ? nil : .easeOut(duration: 0.16)) {
                    if expandedIDs.contains(entry.id) {
                        expandedIDs.remove(entry.id)
                    } else {
                        expandedIDs.insert(entry.id)
                    }
                }
            }
        )
    }

    private var settingsView: some View {
        FittingScrollView(maxHeight: Self.maxScrollHeight) {
            VStack(alignment: .leading, spacing: 14) {
                Toggle("Show active dev port count in menu bar", isOn: $viewModel.preferences.showPortCountInMenuBar)

                Divider()

                VStack(alignment: .leading, spacing: 4) {
                    Toggle(
                        "Launch at Login",
                        isOn: Binding(
                            get: { launchAtLogin.isEnabled },
                            set: { launchAtLogin.setEnabled($0) }
                        )
                    )
                    if let note = launchAtLogin.statusNote {
                        Text(note)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    if let error = launchAtLogin.lastError {
                        Text(error)
                            .font(.caption)
                            .foregroundStyle(.red)
                    }
                }

                Divider()

                VStack(alignment: .leading, spacing: 6) {
                    Text("Hidden Apps & Processes")
                        .font(.subheadline.weight(.medium))

                    if viewModel.preferences.hiddenProcesses.isEmpty {
                        Text("No hidden apps or processes.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    } else {
                        ForEach(viewModel.preferences.hiddenProcesses.sorted(), id: \.self) { name in
                            HStack {
                                Text(name)
                                    .font(.body)
                                Spacer()
                                Button("Restore") {
                                    viewModel.unhideProcess(name)
                                }
                                .buttonStyle(.bordered)
                                .controlSize(.small)
                            }
                        }
                    }
                }

                Divider()

                VStack(alignment: .leading, spacing: 6) {
                    Text("Hidden Ports")
                        .font(.subheadline.weight(.medium))

                    if viewModel.preferences.hiddenPorts.isEmpty {
                        Text("No hidden ports.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    } else {
                        ForEach(viewModel.preferences.hiddenPorts.sorted(), id: \.self) { port in
                            HStack {
                                Text(":\(port)")
                                    .font(.system(.body, design: .monospaced))
                                Spacer()
                                Button("Restore") {
                                    viewModel.unhidePort(port)
                                }
                                .buttonStyle(.bordered)
                                .controlSize(.small)
                            }
                        }
                    }
                }
            }
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private var footerBar: some View {
        HStack(spacing: 10) {
            if !showingSettings {
                Toggle(isOn: $viewModel.preferences.showSystemPorts) {
                    Text("System (\(viewModel.systemPortCount))")
                        .font(.caption)
                }
                .toggleStyle(.checkbox)
            }

            Spacer()

            Button {
                showingSettings.toggle()
            } label: {
                Image(systemName: "gearshape")
            }
            .buttonStyle(.borderless)
            .help("Settings")
            .accessibilityLabel("Settings")

            Button {
                NSApplication.shared.terminate(nil)
            } label: {
                Image(systemName: "power")
            }
            .buttonStyle(.borderless)
            .help("Quit Open Socket (⌘Q)")
            .accessibilityLabel("Quit Open Socket")
            .keyboardShortcut("q", modifiers: .command)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
    }
}

private struct PortRowView: View {
    let entry: ListeningPort
    @ObservedObject var viewModel: OpenSocketViewModel
    let isExpanded: Bool
    let onToggleExpand: () -> Void
    @State private var isHovered = false
    @State private var pendingAction: PendingAction?
    @FocusState private var isTitleFocused: Bool

    private enum PendingAction {
        case forceKill
        case stopGroup
    }

    /// Open and Copy appear on hover, and also when the row is expanded or has keyboard focus.
    private var showsQuickActions: Bool {
        isHovered || isExpanded || isTitleFocused
    }

    private var isPinned: Bool {
        viewModel.preferences.pinnedPorts.contains(entry.port)
    }

    private var isForceKillPending: Bool {
        viewModel.forceKillPendingIDs.contains(entry.id)
    }

    private var isStopping: Bool {
        viewModel.stoppingIDs.contains(entry.id)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 8) {
                Text(String(entry.port))
                    .font(.system(size: 15, weight: .semibold, design: .monospaced))
                    .foregroundStyle(entry.isSystemProcess ? .secondary : .primary)
                    .lineLimit(1)
                    .frame(width: 52, alignment: .trailing)
                    .accessibilityHidden(true)

                appIconView

                Button(action: onToggleExpand) {
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 5) {
                        if isPinned {
                            Image(systemName: "pin.fill")
                                .font(.caption2)
                                .foregroundStyle(.orange)
                        }
                        Text(entry.displayTitle)
                            .font(.subheadline.weight(.medium))
                            .lineLimit(1)
                            .layoutPriority(1)
                        if let branch = entry.gitBranch {
                            HStack(spacing: 2) {
                                Image(systemName: "arrow.triangle.branch")
                                    .font(.system(size: 9))
                                Text(branch)
                                    .font(.caption2)
                            }
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                        }
                    }

                    Text(entry.displaySubtitle)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .focused($isTitleFocused)
                .accessibilityLabel("\(entry.displayTitle), port \(entry.port)")
                .accessibilityHint(isExpanded ? "Hides details" : "Shows details")

                Spacer(minLength: 4)

                HStack(spacing: 4) {
                        if showsQuickActions {
                            Button {
                                viewModel.openInBrowser(entry)
                            } label: {
                                Image(systemName: "safari")
                            }
                            .buttonStyle(.borderless)
                            .help("Open http://localhost:\(entry.port)")
                            .accessibilityLabel("Open in browser")

                            Button {
                                viewModel.copyURL(entry)
                            } label: {
                                Image(systemName: "doc.on.doc")
                            }
                            .buttonStyle(.borderless)
                            .help("Copy URL")
                            .accessibilityLabel("Copy URL")
                        }

                        if entry.isOwnedByCurrentUser {
                            Button {
                                viewModel.stopPort(entry)
                            } label: {
                                if isStopping {
                                    ProgressView()
                                        .controlSize(.mini)
                                } else {
                                    Image(systemName: "stop.circle")
                                        .foregroundStyle(.red)
                                }
                            }
                            .buttonStyle(.borderless)
                            .disabled(isStopping)
                            .help("Stop process (SIGTERM)")
                            .accessibilityLabel("Stop process")
                        }

                        Menu {
                            Button(isExpanded ? "Hide Details" : "Show Details") {
                                onToggleExpand()
                            }
                            Button("Open in Browser") {
                                viewModel.openInBrowser(entry)
                            }
                            Button("Copy URL") {
                                viewModel.copyURL(entry)
                            }
                            Button("Copy PID") {
                                viewModel.copyPID(entry)
                            }
                            Button("Copy Command") {
                                viewModel.copyCommand(entry)
                            }
                            if (entry.workingDirectory != nil && entry.workingDirectory != "/") || entry.appBundlePath != nil {
                                Button("Reveal in Finder") {
                                    viewModel.revealInFinder(entry)
                                }
                            }
                            Divider()
                            Button(isPinned ? "Unpin Port" : "Pin Port") {
                                viewModel.togglePin(entry)
                            }
                            Button("Hide \(entry.displayTitle)") {
                                viewModel.hideProcess(entry)
                            }
                            Button("Hide Port :\(entry.port)") {
                                viewModel.hidePort(entry)
                            }
                            if entry.isOwnedByCurrentUser {
                                Divider()
                                if entry.canStopProcessGroup {
                                    Button("Stop Process Group…", role: .destructive) {
                                        pendingAction = .stopGroup
                                    }
                                }
                                Button("Force Kill (SIGKILL)…", role: .destructive) {
                                    pendingAction = .forceKill
                                }
                            }
                        } label: {
                            Image(systemName: "ellipsis.circle")
                        }
                        .menuStyle(.borderlessButton)
                        .menuIndicator(.hidden)
                        .fixedSize()
                        .help("More actions")
                        .accessibilityLabel("More actions")
                }
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 6)

            confirmationBar

            if isExpanded {
                inspectorView
                    .padding(.horizontal, 10)
                    .padding(.bottom, 8)
            }
        }
        .background(
            (isHovered || isExpanded) ? Color(nsColor: .selectedContentBackgroundColor).opacity(0.12) : Color.clear,
            in: RoundedRectangle(cornerRadius: 7)
        )
        .onHover { hovering in
            isHovered = hovering
        }
    }

    /// Inline confirmation for destructive actions. Alerts are avoided because they can
    /// dismiss a menu bar popover.
    @ViewBuilder
    private var confirmationBar: some View {
        if isForceKillPending {
            confirmationRow(
                message: "Still running after 2 seconds. Force kill it?",
                actionTitle: "Force Kill",
                onCancel: { viewModel.cancelForceKill(entry) },
                onConfirm: { viewModel.stopPort(entry, force: true) }
            )
        } else if let pendingAction {
            confirmationRow(
                message: pendingAction == .forceKill
                    ? "Force kill \(entry.displayTitle)? It gets no chance to save or clean up."
                    : "Stop \(entry.displayTitle) and every process in its group?",
                actionTitle: pendingAction == .forceKill ? "Force Kill" : "Stop Group",
                onCancel: { self.pendingAction = nil },
                onConfirm: {
                    self.pendingAction = nil
                    if pendingAction == .forceKill {
                        viewModel.stopPort(entry, force: true)
                    } else {
                        viewModel.stopPort(entry, killGroup: true)
                    }
                }
            )
        }
    }

    private func confirmationRow(
        message: String,
        actionTitle: String,
        onCancel: @escaping () -> Void,
        onConfirm: @escaping () -> Void
    ) -> some View {
        HStack(spacing: 8) {
            Image(systemName: "exclamationmark.triangle.fill")
                .foregroundStyle(.orange)
                .accessibilityHidden(true)
            Text(message)
                .font(.caption)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 4)
            Button("Cancel", action: onCancel)
                .controlSize(.small)
                .keyboardShortcut(.cancelAction)
            Button(actionTitle, role: .destructive, action: onConfirm)
                .buttonStyle(.borderedProminent)
                .tint(.red)
                .controlSize(.small)
        }
        .padding(.horizontal, 10)
        .padding(.bottom, 8)
    }

    @ViewBuilder
    private var appIconView: some View {
        if let bundlePath = entry.appBundlePath,
           FileManager.default.fileExists(atPath: bundlePath)
        {
            Image(nsImage: NSWorkspace.shared.icon(forFile: bundlePath))
                .resizable()
                .interpolation(.high)
                .frame(width: 18, height: 18)
        } else {
            Image(systemName: entry.isSystemProcess ? "gearshape.2" : "terminal")
                .font(.system(size: 13))
                .foregroundStyle(.secondary)
                .frame(width: 18, height: 18)
        }
    }

    private var inspectorView: some View {
        Grid(alignment: .topLeading, horizontalSpacing: 10, verticalSpacing: 4) {
            if let appName = entry.appName {
                inspectorRow(
                    label: entry.launchedViaApp != nil ? "Launched via" : "Application",
                    value: appName
                )
            }
            if let cwd = entry.workingDirectory, !cwd.isEmpty {
                inspectorRow(label: "Directory", value: cwd)
            }
            inspectorRow(
                label: "Endpoint",
                value: "\(entry.addresses.joined(separator: ", ")) · \(entry.port) (PID \(entry.pid), \(entry.user))"
            )
            inspectorRow(label: "Command", value: entry.commandLine)
        }
        .padding(8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(nsColor: .controlBackgroundColor).opacity(0.75), in: RoundedRectangle(cornerRadius: 6))
    }

    private func inspectorRow(label: String, value: String) -> some View {
        GridRow {
            Text(label)
                .font(.caption2.weight(.medium))
                .foregroundStyle(.secondary)
                .gridColumnAlignment(.trailing)
            Text(value)
                .font(.system(.caption2, design: .monospaced))
                .textSelection(.enabled)
                .lineLimit(3)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

/// A scroll view that is only as tall as its content, up to `maxHeight`, so the
/// popover fits short lists instead of leaving empty space.
private struct FittingScrollView<Content: View>: View {
    let maxHeight: CGFloat
    @ViewBuilder let content: Content
    @State private var contentHeight: CGFloat = 0

    var body: some View {
        ScrollView {
            content
                .onGeometryChange(for: CGFloat.self) { proxy in
                    proxy.size.height
                } action: { height in
                    contentHeight = height
                }
        }
        .frame(height: min(max(contentHeight, 1), maxHeight))
    }
}
