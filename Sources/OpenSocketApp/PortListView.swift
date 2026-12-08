import AppKit
import OpenSocketCore
import SwiftUI

struct PortListView: View {
    @ObservedObject var viewModel: OpenSocketViewModel
    @ObservedObject var launchAtLogin: LaunchAtLoginManager
    @State private var expandedIDs: Set<String> = []
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(spacing: 0) {
            headerBar
            subtleDivider

            if viewModel.showingSettings {
                settingsView
            } else {
                mainListView
            }

            subtleDivider
            footerBar
        }
        .frame(width: 320)
        .onAppear {
            viewModel.refresh()
            launchAtLogin.refresh()
        }
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.didBecomeKeyNotification)) { _ in
            viewModel.refresh()
            launchAtLogin.refresh()
        }
    }

    @ViewBuilder
    private var subtleDivider: some View {
        if #unavailable(macOS 26.0) {
            Divider().opacity(0.4)
        }
    }

    private var headerBar: some View {
        VStack(spacing: 8) {
            HStack {
                Text(viewModel.showingSettings ? "Settings" : "Open Socket")
                    .font(.headline)

                Spacer()

                if viewModel.showingSettings {
                    Button("Done") {
                        viewModel.showingSettings = false
                    }
                    .applyGlassButtonStyle(fallbackBordered: true)
                    .controlSize(.small)
                    .keyboardShortcut(.cancelAction)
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
                    .applyGlassButtonStyle()
                    .controlSize(.small)
                    .help("Refresh ports (⌘R)")
                    .accessibilityLabel("Refresh ports")
                    .keyboardShortcut("r", modifiers: .command)
                }
            }

            if !viewModel.showingSettings {
                HStack(spacing: 6) {
                    Image(systemName: "magnifyingglass")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    TextField("Filter ports, apps, projects…", text: $viewModel.searchText)
                        .textFieldStyle(.plain)
                        .font(.subheadline)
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
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .applyGlassCapsule()
            }
        }
        .padding(.horizontal, 12)
        .padding(.top, 10)
        .padding(.bottom, 8)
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
        } else if let status = viewModel.statusMessage {
            HStack {
                Text(status)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Spacer()
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 4)
        }

        if !viewModel.hasAnyVisiblePorts {
            VStack(spacing: 8) {
                Image(systemName: "network.slash")
                    .font(.system(size: 26))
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
            .padding(.vertical, 32)
        } else {
            FittingScrollView(maxHeight: Self.maxScrollHeight) {
                VStack(alignment: .leading, spacing: 2) {
                    if !viewModel.devPorts.isEmpty {
                        sectionHeader("Dev Servers (\(viewModel.devPorts.count))")
                        ForEach(viewModel.devPorts) { entry in
                            portRow(for: entry)
                        }
                    }

                    if !viewModel.appPorts.isEmpty {
                        if !viewModel.devPorts.isEmpty {
                            Divider()
                                .opacity(0.35)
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
                            .padding(.top, viewModel.devPorts.isEmpty ? 2 : 6)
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
                                .opacity(0.35)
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

    private static let maxScrollHeight: CGFloat = 420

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
                Toggle("Show dev port count in menu bar", isOn: $viewModel.preferences.showPortCountInMenuBar)

                Divider().opacity(0.4)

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

                Divider().opacity(0.4)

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
                                    .lineLimit(1)
                                Spacer()
                                Button("Restore") {
                                    viewModel.unhideProcess(name)
                                }
                                .applyGlassButtonStyle(fallbackBordered: true)
                                .controlSize(.small)
                            }
                        }
                    }
                }

                Divider().opacity(0.4)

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
                                .applyGlassButtonStyle(fallbackBordered: true)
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
            if !viewModel.showingSettings {
                Toggle(isOn: $viewModel.preferences.showSystemPorts) {
                    Text("System (\(viewModel.systemPortCount))")
                        .font(.caption)
                }
                .toggleStyle(.checkbox)
            }

            Spacer()

            GlassControlGroup {
                Button {
                    viewModel.showingSettings.toggle()
                } label: {
                    Image(systemName: "gearshape")
                }
                .applyGlassButtonStyle()
                .controlSize(.small)
                .help("Settings")
                .accessibilityLabel("Settings")

                Button {
                    NSApplication.shared.terminate(nil)
                } label: {
                    Image(systemName: "power")
                }
                .applyGlassButtonStyle()
                .controlSize(.small)
                .help("Quit Open Socket (⌘Q)")
                .accessibilityLabel("Quit Open Socket")
                .keyboardShortcut("q", modifiers: .command)
            }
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

    /// Stop appears on hover, and also when the row is expanded or has keyboard focus.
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
            HStack(spacing: 7) {
                Text(String(entry.port))
                    .font(.system(size: 13.5, weight: .semibold, design: .monospaced))
                    .foregroundStyle(entry.isSystemProcess ? .secondary : .primary)
                    .lineLimit(1)
                    .frame(width: 44, alignment: .trailing)
                    .accessibilityHidden(true)

                appIconView

                Button(action: onToggleExpand) {
                    HStack(spacing: 4) {
                        if isPinned {
                            Image(systemName: "pin.fill")
                                .font(.caption2)
                                .foregroundStyle(.orange)
                        }
                        Text(entry.displayTitle)
                            .font(.subheadline.weight(.medium))
                            .lineLimit(1)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .focused($isTitleFocused)
                .accessibilityLabel("\(entry.displayTitle), port \(entry.port)")
                .accessibilityHint(isExpanded ? "Hides details" : "Shows details")

                HStack(spacing: 4) {
                    if showsQuickActions && entry.isOwnedByCurrentUser {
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
                    .padding(.horizontal, 8)
                    .padding(.bottom, 8)
            }
        }
        .background(
            isExpanded
                ? Color.primary.opacity(0.08)
                : (isHovered ? Color.primary.opacity(0.05) : Color.clear),
            in: RoundedRectangle(cornerRadius: 9, style: .continuous)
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
        VStack(alignment: .trailing, spacing: 6) {
            HStack(alignment: .top, spacing: 6) {
                Image(systemName: "exclamationmark.triangle.fill")
                    .foregroundStyle(.orange)
                    .accessibilityHidden(true)
                Text(message)
                    .font(.caption)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }

            HStack(spacing: 6) {
                Button("Cancel", action: onCancel)
                    .applyGlassButtonStyle(fallbackBordered: true)
                    .controlSize(.small)
                    .keyboardShortcut(.cancelAction)
                Button(actionTitle, role: .destructive, action: onConfirm)
                    .applyGlassProminentButtonStyle()
                    .tint(.red)
                    .controlSize(.small)
            }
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
                .frame(width: 16, height: 16)
        } else {
            Image(systemName: entry.isSystemProcess ? "gearshape.2" : "terminal")
                .font(.system(size: 12))
                .foregroundStyle(.secondary)
                .frame(width: 16, height: 16)
        }
    }

    private var inspectorView: some View {
        VStack(alignment: .leading, spacing: 8) {
            Grid(alignment: .topLeading, horizontalSpacing: 8, verticalSpacing: 4) {
                if !entry.displaySubtitle.isEmpty && entry.displaySubtitle != entry.displayTitle {
                    inspectorRow(label: "Details", value: entry.displaySubtitle)
                }
                if let branch = entry.gitBranch {
                    GridRow {
                        Text("Branch")
                            .font(.caption2.weight(.medium))
                            .foregroundStyle(.secondary)
                            .gridColumnAlignment(.trailing)
                        HStack(spacing: 3) {
                            Image(systemName: "arrow.triangle.branch")
                                .font(.system(size: 9))
                            Text(branch)
                                .font(.system(.caption2, design: .monospaced))
                                .textSelection(.enabled)
                                .lineLimit(1)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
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
                    value: "\(entry.addresses.joined(separator: ", ")) · :\(entry.port) · PID \(entry.pid) (\(entry.user))"
                )
                inspectorRow(label: "Command", value: entry.commandLine)
            }

            GlassControlGroup {
                Button {
                    viewModel.openInBrowser(entry)
                } label: {
                    Label("Open", systemImage: "safari")
                }
                .applyGlassButtonStyle(fallbackBordered: true)
                .controlSize(.small)

                Button {
                    viewModel.copyURL(entry)
                } label: {
                    Label("Copy", systemImage: "doc.on.doc")
                }
                .applyGlassButtonStyle(fallbackBordered: true)
                .controlSize(.small)

                if (entry.workingDirectory != nil && entry.workingDirectory != "/") || entry.appBundlePath != nil {
                    Button {
                        viewModel.revealInFinder(entry)
                    } label: {
                        Label("Finder", systemImage: "folder")
                    }
                    .applyGlassButtonStyle(fallbackBordered: true)
                    .controlSize(.small)
                }

                if entry.isOwnedByCurrentUser {
                    Button {
                        viewModel.stopPort(entry)
                    } label: {
                        Label("Stop", systemImage: "stop.circle")
                    }
                    .applyGlassButtonStyle(fallbackBordered: true)
                    .tint(.red)
                    .controlSize(.small)
                    .disabled(isStopping)
                }
            }
        }
        .padding(8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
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

/// A scroll view that sizes itself to its content up to `maxHeight`, so the popover
/// fits short lists and collapses cleanly without leaving empty space.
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
        .applySoftScrollEdgeEffect()
        .frame(height: min(max(contentHeight, 1), maxHeight))
    }
}

private struct GlassControlGroup<Content: View>: View {
    @ViewBuilder let content: Content

    var body: some View {
#if compiler(>=6.2)
        if #available(macOS 26.0, *) {
            GlassEffectContainer(spacing: 6) {
                HStack(spacing: 6) {
                    content
                }
            }
        } else {
            HStack(spacing: 6) {
                content
            }
        }
#else
        HStack(spacing: 6) {
            content
        }
#endif
    }
}

private extension View {
    @ViewBuilder
    func applyGlassCapsule() -> some View {
#if compiler(>=6.2)
        if #available(macOS 26.0, *) {
            glassEffect(.regular.interactive(), in: .capsule)
        } else {
            background(.quaternary, in: Capsule())
        }
#else
        background(.quaternary, in: Capsule())
#endif
    }

    @ViewBuilder
    func applyGlassButtonStyle(fallbackBordered: Bool = false) -> some View {
#if compiler(>=6.2)
        if #available(macOS 26.0, *) {
            buttonStyle(.glass)
        } else if fallbackBordered {
            buttonStyle(.bordered)
        } else {
            buttonStyle(.borderless)
        }
#else
        if fallbackBordered {
            buttonStyle(.bordered)
        } else {
            buttonStyle(.borderless)
        }
#endif
    }

    @ViewBuilder
    func applyGlassProminentButtonStyle() -> some View {
#if compiler(>=6.2)
        if #available(macOS 26.0, *) {
            buttonStyle(.glassProminent)
        } else {
            buttonStyle(.borderedProminent)
        }
#else
        buttonStyle(.borderedProminent)
#endif
    }

    @ViewBuilder
    func applySoftScrollEdgeEffect() -> some View {
#if compiler(>=6.2)
        if #available(macOS 26.0, *) {
            scrollEdgeEffectStyle(.soft, for: .vertical)
        } else {
            self
        }
#else
        self
#endif
    }
}
