import SwiftUI
import AppKit

// MARK: Space Map

struct SpaceMapView: View {
    @EnvironmentObject var store: Store
    @State private var entries: [FolderEntry] = []
    @State private var loading = false
    @State private var target: FolderEntry?

    private var crumbs: [URL] {
        var out = [FS.home]
        var cur = FS.home
        for c in store.mapPath.path.dropFirst(FS.home.path.count).split(separator: "/") {
            cur.appendPathComponent(String(c))
            out.append(cur)
        }
        return out
    }

    /// Breadcrumbs to show; `nil` is an ellipsis standing in for the middle of a deep path.
    private var visibleCrumbs: [URL?] {
        let all = crumbs
        guard all.count > 5 else { return all }
        return [all[0], nil] + all.suffix(3)
    }

    // Same structure as the other pages: everything lives inside one vertical ScrollView,
    // so the page never asks for more height than the window has.
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                PageHeader(symbol: "square.grid.3x3.fill", colors: [Color(hex: 0x2DD4BF), Color(hex: 0x0EA5E9)],
                           title: "Space Map", subtitle: "Click a folder to dig in. Sizes are the real space used on disk.") {
                    Text(loading ? "—" : formatBytes(entries.reduce(0) { $0 + $1.size }))
                        .font(.system(size: 30, weight: .bold, design: .rounded))
                        .foregroundStyle(LinearGradient(colors: [Color(hex: 0x2DD4BF), Color(hex: 0x0EA5E9)], startPoint: .leading, endPoint: .trailing))
                }
                breadcrumb
                if loading {
                    GlassCard {
                        VStack(spacing: 12) {
                            ProgressView()
                            Text("Measuring \(store.mapPath.lastPathComponent)…").foregroundStyle(.secondary)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 40)
                    }
                } else if entries.isEmpty {
                    GlassCard {
                        Text("This folder is empty, or macOS didn't let Sweep look inside.")
                            .foregroundStyle(.secondary)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 40)
                    }
                } else {
                    GlassCard(padding: 8) {
                        LazyVStack(spacing: 2) {
                            ForEach(Array(entries.prefix(300).enumerated()), id: \.element.id) { i, e in
                                FolderRow(entry: e, maxSize: entries.first?.size ?? 1,
                                          color: Theme.palette[i % Theme.palette.count]) {
                                    if e.isDirectory { store.mapPath = e.url } else { Actions.reveal(e.url) }
                                } onTrash: { target = e }
                            }
                        }
                    }
                }
            }
            .padding(28)
        }
        .task(id: store.mapPath) { await load() }
        .confirmationDialog("Move \(target?.name ?? "") to the Trash?", isPresented: Binding(get: { target != nil }, set: { if !$0 { target = nil } }),
                            titleVisibility: .visible) {
            Button("Move to Trash", role: .destructive) {
                guard let t = target else { return }
                Task {
                    if await store.trash(t.url, size: t.size) {
                        entries.removeAll { $0.id == t.id }
                    }
                }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("\(formatBytes(target?.size ?? 0)) · you can restore it from the Trash until you empty it.")
        }
    }

    private var breadcrumb: some View {
        HStack(spacing: 6) {
            Button {
                store.mapPath = store.mapPath.deletingLastPathComponent()
            } label: { Image(systemName: "chevron.left") }
                .buttonStyle(.borderless)
                .disabled(store.mapPath.path == FS.home.path)
            // Plain row (no horizontal ScrollView); deep paths collapse to Home › … › last three.
            HStack(spacing: 4) {
                ForEach(Array(visibleCrumbs.enumerated()), id: \.offset) { i, u in
                    if i > 0 {
                        Image(systemName: "chevron.right").font(.caption2).foregroundStyle(.tertiary)
                    }
                    if let u {
                        Button(u.path == FS.home.path ? "Home" : u.lastPathComponent) { store.mapPath = u }
                            .buttonStyle(.plain)
                            .lineLimit(1)
                            .truncationMode(.middle)
                            .foregroundStyle(u.path == store.mapPath.path ? .primary : .secondary)
                            .fontWeight(u.path == store.mapPath.path ? .semibold : .regular)
                    } else {
                        Text("…").foregroundStyle(.tertiary)
                    }
                }
            }
            .layoutPriority(-1)
            Spacer(minLength: 8)
            Button {
                store.mapCache[store.mapPath.path] = nil
                Task { await load() }
            } label: { Label("Refresh", systemImage: "arrow.clockwise") }
                .buttonStyle(.borderless)
            Button { Actions.reveal(store.mapPath) } label: { Label("Finder", systemImage: "folder") }
                .buttonStyle(.borderless)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 9)
        .background(Capsule().fill(Color.white.opacity(0.05)))
    }

    private func load() async {
        let url = store.mapPath
        if let cached = store.mapCache[url.path] {
            entries = cached
            return
        }
        loading = true
        let r = await offMain { Scanner.folder(url) }
        store.mapCache[url.path] = r
        if store.mapPath == url {
            entries = r
            loading = false
        }
    }
}

private struct FolderRow: View {
    let entry: FolderEntry
    let maxSize: Int64
    let color: Color
    let onOpen: () -> Void
    let onTrash: () -> Void
    @State private var hover = false

    var body: some View {
        HStack(spacing: 12) {
            FileIcon(url: entry.url)
            Text(entry.name).font(.system(size: 13, weight: .medium)).lineLimit(1).truncationMode(.middle)
            Spacer(minLength: 12)
            SizeBar(fraction: Double(entry.size) / Double(max(maxSize, 1)), colors: [color.opacity(0.7), color]).frame(width: 180)
            Text(formatBytes(entry.size))
                .font(.system(size: 13, weight: .semibold, design: .rounded))
                .monospacedDigit()
                .frame(width: 80, alignment: .trailing)
            Image(systemName: entry.isDirectory ? "chevron.right" : "magnifyingglass")
                .font(.caption)
                .foregroundStyle(.tertiary)
                .frame(width: 14)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Color.white.opacity(hover ? 0.05 : 0)))
        .contentShape(Rectangle())
        .onTapGesture(perform: onOpen)
        .onHover { hover = $0 }
        .contextMenu {
            Button("Show in Finder") { Actions.reveal(entry.url) }
            if Cleaner.isSafeTarget(entry.url) {
                Divider()
                Button("Move to Trash…", role: .destructive, action: onTrash)
            }
        }
    }
}

// MARK: Applications

struct AppsView: View {
    @EnvironmentObject var store: Store
    @State private var target: AppEntry?

    private let colors = [Color(hex: 0x818CF8), Color(hex: 0x4F46E5)]

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                PageHeader(symbol: "square.grid.2x2.fill", colors: colors, title: "Applications",
                           subtitle: "Installed apps by size. Apps you haven't opened in months are good candidates to remove.") {
                    VStack(alignment: .trailing, spacing: 8) {
                        Text(store.apps.map { formatBytes($0.reduce(0) { $0 + $1.size }) } ?? "—")
                            .font(.system(size: 30, weight: .bold, design: .rounded))
                            .foregroundStyle(LinearGradient(colors: colors, startPoint: .leading, endPoint: .trailing))
                        Button { Task { await store.loadApps(force: true) } } label: { Image(systemName: "arrow.clockwise") }
                            .buttonStyle(.borderless)
                    }
                }
                if let apps = store.apps {
                    GlassCard(padding: 8) {
                        LazyVStack(spacing: 2) {
                            ForEach(apps) { app in
                                AppRow(app: app, maxSize: apps.first?.size ?? 1, colors: colors) { target = app }
                            }
                        }
                    }
                } else {
                    VStack(spacing: 12) {
                        ProgressView()
                        Text("Measuring apps…").foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(60)
                }
            }
            .padding(28)
        }
        .task { await store.loadApps() }
        .confirmationDialog("Move \(target?.name ?? "") to the Trash?", isPresented: Binding(get: { target != nil }, set: { if !$0 { target = nil } }),
                            titleVisibility: .visible) {
            Button("Move to Trash", role: .destructive) {
                guard let t = target else { return }
                if let id = t.bundleID, !NSRunningApplication.runningApplications(withBundleIdentifier: id).isEmpty {
                    store.showToast("Quit \(t.name) first, then try again")
                    return
                }
                Task {
                    if await store.trash(t.url, size: t.size) {
                        store.apps?.removeAll { $0.id == t.id }
                    }
                }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Frees about \(formatBytes(target?.size ?? 0)) once the Trash is emptied. Some App Store apps need your password, so Finder may ask for it.")
        }
    }
}

private struct AppRow: View {
    let app: AppEntry
    let maxSize: Int64
    let colors: [Color]
    let onTrash: () -> Void
    @State private var hover = false

    private var stale: Bool {
        guard let d = app.lastUsed else { return true }
        return d < Date().addingTimeInterval(-90 * 86_400)
    }

    var body: some View {
        HStack(spacing: 12) {
            FileIcon(url: app.url, size: 32)
            VStack(alignment: .leading, spacing: 2) {
                Text(app.name).font(.system(size: 13, weight: .medium))
                Text(app.lastUsed.map { "Last opened \(FS.ago($0))" } ?? "No record of being opened")
                    .font(.caption).foregroundStyle(.secondary)
            }
            if app.isSystem {
                Label("Part of macOS", systemImage: "lock.fill")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 7).padding(.vertical, 3)
                    .background(Capsule().fill(Color.white.opacity(0.08)))
            } else if stale {
                Text("Unused 90+ days")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(Color(hex: 0xFBBF24))
                    .padding(.horizontal, 7).padding(.vertical, 3)
                    .background(Capsule().fill(Color(hex: 0xFBBF24).opacity(0.14)))
            }
            Spacer(minLength: 12)
            SizeBar(fraction: Double(app.size) / Double(max(maxSize, 1)), colors: colors).frame(width: 150)
            Text(formatBytes(app.size))
                .font(.system(size: 13, weight: .semibold, design: .rounded))
                .monospacedDigit()
                .frame(width: 80, alignment: .trailing)
            Button { Actions.reveal(app.url) } label: { Image(systemName: "magnifyingglass") }
                .buttonStyle(.borderless).help("Show in Finder")
            if app.isSystem {
                Image(systemName: "trash").foregroundStyle(.quaternary).help("Part of macOS, can't be removed")
            } else {
                Button(action: onTrash) { Image(systemName: "trash") }
                    .buttonStyle(.borderless).help("Move to Trash")
                    .foregroundStyle(Color(hex: 0xF87171))
            }
        }
        .opacity(1)
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Color.white.opacity(hover ? 0.05 : 0)))
        .onHover { hover = $0 }
    }
}
