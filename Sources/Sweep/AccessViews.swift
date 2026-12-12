import SwiftUI

// MARK: Settings window (⌘,)

struct SettingsView: View {
    @EnvironmentObject var store: Store

    var body: some View {
        ZStack {
            AppBackground()
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    HStack(spacing: 14) {
                        IconBadge(symbol: "checkmark.shield.fill", colors: [Color(hex: 0x34D399), Color(hex: 0x0D9488)], size: 48)
                        VStack(alignment: .leading, spacing: 3) {
                            Text("Access & Status").font(.system(size: 24, weight: .bold))
                            Text("What Sweep can see right now. Fix anything orange; Sweep checks again automatically.")
                                .foregroundStyle(.secondary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        Spacer(minLength: 8)
                        summaryPill
                    }
                    ForEach(AccessKind.allCases) { kind in
                        AccessRow(kind: kind)
                    }
                    GlassCard(padding: 14) {
                        VStack(alignment: .leading, spacing: 8) {
                            Label("Sweep only measures folder sizes. Nothing leaves your Mac, and nothing is deleted without your confirmation.",
                                  systemImage: "hand.raised.fill")
                            Label("Rebuilt Sweep? macOS forgets Full Disk Access for unsigned builds. Remove the old Sweep entry in Privacy Settings and add it again.",
                                  systemImage: "hammer.fill")
                        }
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .padding(26)
            }
        }
        .frame(width: 660, height: 640)
        .preferredColorScheme(.dark)
        // Recheck every few seconds while the window is open, so a change in System Settings shows up on its own.
        .task {
            while !Task.isCancelled {
                await store.refreshAccess()
                try? await Task.sleep(for: .seconds(4))
            }
        }
    }

    @ViewBuilder private var summaryPill: some View {
        if store.access.isEmpty {
            ProgressView().controlSize(.small)
        } else {
            let issues = store.accessIssues
            let color = issues == 0 ? Color(hex: 0x34D399) : Color(hex: 0xFBBF24)
            Label(issues == 0 ? "All set" : "\(issues) need\(issues == 1 ? "s" : "") attention",
                  systemImage: issues == 0 ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(color)
                .padding(.horizontal, 10).padding(.vertical, 5)
                .background(Capsule().fill(color.opacity(0.15)))
        }
    }
}

private struct AccessRow: View {
    let kind: AccessKind
    @EnvironmentObject var store: Store

    var body: some View {
        let status = store.access[kind]
        GlassCard(padding: 16) {
            HStack(alignment: .top, spacing: 14) {
                IconBadge(symbol: kind.symbol, colors: kind.colors, size: 40)
                VStack(alignment: .leading, spacing: 5) {
                    HStack(spacing: 8) {
                        Text(kind.title).font(.headline)
                        Text(kind.importance)
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(.secondary)
                            .padding(.horizontal, 6).padding(.vertical, 2)
                            .background(Capsule().fill(Color.white.opacity(0.08)))
                    }
                    Text(kind.purpose).font(.callout).foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                    if let status {
                        Text(status.detail).font(.caption).foregroundStyle(status.color)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    actions(status).padding(.top, 4)
                }
                Spacer(minLength: 8)
                if let status {
                    Label(status.label, systemImage: status.symbol)
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(status.color)
                        .padding(.horizontal, 9).padding(.vertical, 4)
                        .background(Capsule().fill(status.color.opacity(0.14)))
                        .fixedSize()
                } else {
                    ProgressView().controlSize(.small)
                }
            }
        }
    }

    @ViewBuilder private func actions(_ status: AccessStatus?) -> some View {
        if let status, status.level == .warning {
            HStack(spacing: 10) {
                switch kind {
                case .fullDiskAccess:
                    Button("Open Privacy Settings") { Actions.openFullDiskAccess() }
                        .buttonStyle(GradientButtonStyle(colors: kind.colors))
                    Button("Show in Finder") { Actions.revealSweep() }
                        .buttonStyle(.bordered)
                        .fixedSize()
                        .help("Shows Sweep.app so you can drag it into the Full Disk Access list")
                    Button("Relaunch") { Actions.relaunch() }
                        .buttonStyle(.borderless)
                        .fixedSize()
                        .help("Turned it on already? Some changes only apply after Sweep reopens.")
                case .finderAutomation:
                    Button("Open Automation Settings") { Actions.openAutomationSettings() }
                        .buttonStyle(GradientButtonStyle(colors: kind.colors))
                case .docker:
                    Button("Open Docker") { Actions.openApp("com.docker.docker") }
                        .buttonStyle(GradientButtonStyle(colors: kind.colors))
                case .ollama:
                    Button("Open Ollama") { Actions.openApp("com.electron.ollama") }
                        .buttonStyle(GradientButtonStyle(colors: kind.colors))
                }
            }
        } else if kind == .finderAutomation, status?.label == "Not asked yet" {
            Button("Allow Now") { Task { await store.requestFinderControl() } }
                .buttonStyle(.bordered)
        }
    }
}

// MARK: First-launch welcome

struct WelcomeSheet: View {
    @EnvironmentObject var store: Store
    @Binding var isPresented: Bool
    @AppStorage("welcomeSeen") private var welcomeSeen = false

    private var granted: Bool { store.hasFullDiskAccess }
    private let colors = [Color(hex: 0x34D399), Color(hex: 0x0D9488)]

    var body: some View {
        VStack(spacing: 18) {
            IconBadge(symbol: granted ? "checkmark.shield.fill" : "lock.shield.fill", colors: colors, size: 72)
                .padding(.top, 6)
            VStack(spacing: 6) {
                Text(granted ? "You're all set" : "Give Sweep a full view of your disk")
                    .font(.system(size: 24, weight: .bold))
                Text(granted ? "Sweep can see everything now. Run a scan to get complete results."
                             : "macOS keeps some folders private until you allow it. With Full Disk Access, Sweep can also:")
                    .multilineTextAlignment(.center)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            if !granted {
                GlassCard(padding: 16) {
                    VStack(alignment: .leading, spacing: 9) {
                        bullet("trash.fill", "Measure and empty the Trash")
                        bullet("shippingbox.fill", "See other apps' data, like Docker's disk and chat caches")
                        bullet("doc.richtext.fill", "Look for large files in Desktop, Documents and Downloads without extra prompts")
                    }
                }
                GlassCard(padding: 16) {
                    VStack(alignment: .leading, spacing: 9) {
                        step(1, "Click **Open Privacy Settings**.")
                        step(2, "Click **+** and choose Sweep, or drag it in from **Show Sweep in Finder**.")
                        step(3, "Turn Sweep on, then come back. This window updates by itself.")
                    }
                }
                Label("Sweep only measures sizes. Nothing leaves your Mac, and nothing is deleted without asking.",
                      systemImage: "hand.raised.fill")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            HStack(spacing: 10) {
                if granted {
                    Spacer()
                    Button("Scan Now") {
                        close()
                        Task { await store.scanAll() }
                    }
                    .buttonStyle(GradientButtonStyle(colors: colors))
                    .keyboardShortcut(.defaultAction)
                } else {
                    Button("Not Now") { close() }
                        .buttonStyle(.borderless)
                        .keyboardShortcut(.cancelAction)
                    Button("Relaunch") { Actions.relaunch() }
                        .buttonStyle(.borderless)
                        .fixedSize()
                        .help("Turned it on already? Some changes only apply after Sweep reopens.")
                    Spacer()
                    Button("Show Sweep in Finder") { Actions.revealSweep() }
                        .buttonStyle(.bordered)
                        .fixedSize()
                    Button("Open Privacy Settings") { Actions.openFullDiskAccess() }
                        .buttonStyle(GradientButtonStyle(colors: colors))
                        .keyboardShortcut(.defaultAction)
                }
            }
            .padding(.top, 4)
        }
        .padding(30)
        .frame(width: 560)
        .background(AppBackground())
        .preferredColorScheme(.dark)
        .animation(.spring(duration: 0.4), value: granted)
        .task {
            while !Task.isCancelled {
                await store.refreshAccess()
                try? await Task.sleep(for: .seconds(3))
            }
        }
    }

    private func close() {
        welcomeSeen = true
        isPresented = false
    }

    private func bullet(_ symbol: String, _ text: String) -> some View {
        Label { Text(text).fixedSize(horizontal: false, vertical: true) } icon: {
            Image(systemName: symbol).foregroundStyle(colors[0]).frame(width: 18)
        }
        .font(.callout)
    }

    private func step(_ n: Int, _ text: LocalizedStringKey) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Text("\(n)")
                .font(.system(size: 12, weight: .bold, design: .rounded))
                .frame(width: 22, height: 22)
                .background(Circle().fill(colors[0].opacity(0.2)))
                .foregroundStyle(colors[0])
            Text(text).font(.callout).fixedSize(horizontal: false, vertical: true)
        }
    }
}
