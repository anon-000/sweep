import SwiftUI

struct ContentView: View {
    @EnvironmentObject var store: Store
    @AppStorage("welcomeSeen") private var welcomeSeen = false
    @State private var showWelcome = false

    var body: some View {
        NavigationSplitView {
            Sidebar()
                .navigationSplitViewColumnWidth(min: 230, ideal: 250, max: 300)
        } detail: {
            ZStack(alignment: .bottom) {
                AppBackground()
                detail
                if let t = store.toast {
                    ToastView(text: t)
                        .padding(.bottom, 84)
                        .padding(.horizontal, 40)
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                        .onTapGesture { store.toast = nil }
                }
            }
        }
        .preferredColorScheme(.dark)
        .task {
            await store.refreshAccess()
            if store.fullDiskAccessMissing && !welcomeSeen { showWelcome = true }
        }
        // Coming back from System Settings (or anywhere else): check access again.
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            Task { await store.refreshAccess() }
        }
        .sheet(isPresented: $showWelcome) {
            WelcomeSheet(isPresented: $showWelcome).environmentObject(store)
        }
    }

    @ViewBuilder private var detail: some View {
        switch store.route ?? .dashboard {
        case .dashboard: DashboardView()
        case .category(let k): CategoryView(kind: k).id(k)
        case .spaceMap: SpaceMapView()
        case .apps: AppsView()
        }
    }
}

struct Sidebar: View {
    @EnvironmentObject var store: Store
    @Environment(\.openSettings) private var openSettings

    var body: some View {
        List(selection: $store.route) {
            Section {
                row("Overview", "gauge.with.dots.needle.67percent", Theme.accent, nil)
                    .tag(Route.dashboard)
            }
            Section("Cleanup") {
                ForEach(CategoryKind.allCases) { k in
                    row(k.title, k.symbol, k.colors, store.results[k].map { formatBytes($0.total) })
                        .tag(Route.category(k))
                }
            }
            Section("Explore") {
                row("Space Map", "square.grid.3x3.fill", [Color(hex: 0x2DD4BF), Color(hex: 0x0EA5E9)], nil)
                    .tag(Route.spaceMap)
                row("Applications", "square.grid.2x2.fill", [Color(hex: 0x818CF8), Color(hex: 0x4F46E5)],
                    store.apps.map { formatBytes($0.reduce(0) { $0 + $1.size }) })
                    .tag(Route.apps)
            }
        }
        .listStyle(.sidebar)
        .safeAreaInset(edge: .bottom) { footer }
    }

    private func row(_ title: String, _ symbol: String, _ colors: [Color], _ badge: String?) -> some View {
        HStack(spacing: 10) {
            IconBadge(symbol: symbol, colors: colors, size: 22)
            Text(title)
            Spacer()
            if let badge {
                Text(badge).font(.caption.monospacedDigit()).foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, 2)
    }

    private var footer: some View {
        VStack(alignment: .leading, spacing: 7) {
            if store.accessIssues > 0 {
                Button { openSettings() } label: {
                    Label(store.fullDiskAccessMissing ? "Full Disk Access is off" : "\(store.accessIssues) access item\(store.accessIssues == 1 ? "" : "s") need attention",
                          systemImage: "exclamationmark.triangle.fill")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(Color(hex: 0xFBBF24))
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, 10).padding(.vertical, 7)
                        .background(RoundedRectangle(cornerRadius: 8).fill(Color(hex: 0xFBBF24).opacity(0.12)))
                }
                .buttonStyle(.plain)
                .help("Open Access & Status (⌘,)")
                .padding(.bottom, 4)
            }
            HStack(spacing: 6) {
                Image(systemName: "internaldrive.fill").foregroundStyle(.secondary)
                Text("Macintosh HD").font(.caption.weight(.semibold))
                Spacer()
                Text("\(Int(store.disk.fraction * 100))%").font(.caption.monospacedDigit()).foregroundStyle(.secondary)
            }
            SizeBar(fraction: store.disk.fraction, colors: Theme.accent)
            Text("\(formatBytes(store.disk.available)) available of \(formatBytes(store.disk.total))")
                .font(.caption2).foregroundStyle(.secondary)
        }
        .padding(14)
    }
}
