import SwiftUI
import AppKit

private enum ScanOutput: Sendable {
    case category(CategoryResult)
    case breakdown([FolderEntry])
    case update(String?)
}

@MainActor
final class Store: ObservableObject {
    @Published var route: Route? = .dashboard
    @Published var disk = Scanner.diskInfo()
    @Published var results: [CategoryKind: CategoryResult] = [:]
    @Published var selection: [CategoryKind: Set<String>] = [:]
    @Published var scanning = false
    @Published var scanProgress = 0.0
    @Published var scanStatus = ""
    @Published var lastScan: Date?
    @Published var breakdown: [FolderEntry] = []
    @Published var updateNote: String?
    @Published var permissionDenied = false
    @Published var toast: String?
    @Published var busy: Set<CategoryKind> = []
    @Published var mapPath: URL = FS.home
    @Published var apps: [AppEntry]?
    var mapCache: [String: [FolderEntry]] = [:]
    @Published var access: [AccessKind: AccessStatus] = [:]
    private var checkingAccess = false

    var safeTotal: Int64 { results.values.filter { $0.kind.safety == .safe }.reduce(0) { $0 + $1.total } }
    var reviewTotal: Int64 { results.values.filter { $0.kind.safety != .safe }.reduce(0) { $0 + $1.total } }

    // MARK: Access

    var hasFullDiskAccess: Bool { access[.fullDiskAccess]?.level == .good }
    var fullDiskAccessMissing: Bool { access[.fullDiskAccess]?.level == .warning }
    var accessIssues: Int { access.values.filter { $0.level == .warning }.count }

    /// Show the dashboard banner while Full Disk Access is off, or when a scan hit blocked folders.
    var showAccessBanner: Bool { fullDiskAccessMissing || (permissionDenied && !hasFullDiskAccess) }

    func refreshAccess() async {
        guard !checkingAccess else { return }
        checkingAccess = true
        let wasMissing = fullDiskAccessMissing
        let result = await offMain { AccessChecks.all() }
        if result != access { access = result }
        checkingAccess = false
        if wasMissing && hasFullDiskAccess {
            permissionDenied = false
            showToast("Full Disk Access is on. Scan again to include everything")
        }
    }

    func requestFinderControl() async {
        _ = await offMain { AccessChecks.finderPermission(ask: true) }
        await refreshAccess()
    }

    // MARK: Scanning

    func scanAll() async {
        guard !scanning else { return }
        scanning = true
        scanProgress = 0
        results = [:]
        PermissionFlag.shared.reset()

        let kinds = CategoryKind.allCases
        let steps = Double(kinds.count + 2)
        var done = 0.0
        var pending = Set(kinds.map(\.title)).union(["Home folder"])
        func updateStatus() {
            let names = CategoryKind.allCases.map(\.title).filter(pending.contains)
                + (pending.contains("Home folder") ? ["Home folder"] : [])
            scanStatus = names.isEmpty ? "Finishing up…" : "Checking " + names.prefix(3).joined(separator: ", ")
                + (names.count > 3 ? " +\(names.count - 3) more" : "")
        }
        updateStatus()
        // Each child task only *awaits* a GCD thread, so the shared async pool never gets blocked.
        await withTaskGroup(of: ScanOutput.self) { group in
            for k in kinds { group.addTask { .category(await offMain { Scanner.scan(k) }) } }
            group.addTask { .breakdown(await offMain { Scanner.homeBreakdown() }) }
            group.addTask { .update(await offMain { Scanner.updateNote() }) }
            for await out in group {
                done += 1
                switch out {
                case .category(let r):
                    apply(r)
                    pending.remove(r.kind.title)
                case .breakdown(let b):
                    breakdown = b
                    pending.remove("Home folder")
                case .update(let n):
                    updateNote = n
                }
                updateStatus()
                withAnimation(.easeOut(duration: 0.3)) { scanProgress = done / steps }
            }
        }
        disk = Scanner.diskInfo()
        permissionDenied = PermissionFlag.shared.hit
        mapCache = [:]
        lastScan = Date()
        scanning = false
        scanStatus = ""
    }

    func rescan(_ kind: CategoryKind) async {
        let r = await offMain { Scanner.scan(kind) }
        apply(r)
        disk = Scanner.diskInfo()
    }

    private func apply(_ r: CategoryResult) {
        results[r.kind] = r
        selection[r.kind] = Set(r.items.filter { $0.preselected && $0.canClean }.map(\.id))
    }

    // MARK: Selection

    func isSelected(_ kind: CategoryKind, _ id: String) -> Bool { selection[kind, default: []].contains(id) }

    func toggle(_ kind: CategoryKind, _ id: String) {
        if selection[kind, default: []].contains(id) { selection[kind]?.remove(id) } else { selection[kind, default: []].insert(id) }
    }

    func cleanableItems(_ kind: CategoryKind) -> [ScanItem] {
        results[kind]?.items.filter { $0.canClean } ?? []
    }

    func selectedItems(_ kind: CategoryKind) -> [ScanItem] {
        let ids = selection[kind, default: []]
        return cleanableItems(kind).filter { ids.contains($0.id) }
    }

    func allSelected(_ kind: CategoryKind) -> Bool {
        let items = cleanableItems(kind)
        return !items.isEmpty && selectedItems(kind).count == items.count
    }

    func setAll(_ kind: CategoryKind, _ on: Bool) {
        selection[kind] = on ? Set(cleanableItems(kind).map(\.id)) : []
    }

    // MARK: Cleaning

    func clean(_ kind: CategoryKind, permanently: Bool) async {
        let items = selectedItems(kind)
        guard !items.isEmpty else { return }
        busy.insert(kind)
        let outcome = await offMain { Cleaner.clean(items, permanently: permanently) }
        busy.remove(kind)
        showToast(outcome.summary)
        mapCache = [:]
        await rescan(kind)
        if outcome.trashed > 0 && kind != .trash { await rescan(.trash) }
    }

    func trash(_ url: URL, size: Int64) async -> Bool {
        let ok = await offMain { () -> Bool in
            (try? Cleaner.remove(url, permanently: false)) != nil
        }
        if ok {
            showToast("Moved \(url.lastPathComponent) (\(formatBytes(size))) to the Trash")
            mapCache = [:]
            disk = Scanner.diskInfo()
        } else {
            showToast("Couldn't move \(url.lastPathComponent) to the Trash. Try dragging it there in Finder")
        }
        return ok
    }

    func showToast(_ text: String) {
        withAnimation(.spring(duration: 0.35)) { toast = text }
        Task {
            try? await Task.sleep(for: .seconds(6))
            if toast == text { withAnimation { toast = nil } }
        }
    }

    // MARK: Explore

    func openMap(_ url: URL) {
        mapPath = url
        route = .spaceMap
    }

    func loadApps(force: Bool = false) async {
        if apps != nil && !force { return }
        apps = await offMain { Scanner.apps() }
    }
}

enum Actions {
    static func reveal(_ url: URL) { NSWorkspace.shared.activateFileViewerSelecting([url]) }

    static func openApp(_ bundleID: String) {
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) else { return }
        NSWorkspace.shared.openApplication(at: url, configuration: .init())
    }

    static func openFullDiskAccess() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_AllFiles") {
            NSWorkspace.shared.open(url)
        }
    }

    static func openAutomationSettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Automation") {
            NSWorkspace.shared.open(url)
        }
    }

    /// Shows Sweep.app itself in Finder, so it can be dragged into the Full Disk Access list.
    static func revealSweep() { reveal(Bundle.main.bundleURL) }

    /// Some permission changes only apply to a fresh process: reopen Sweep.
    static func relaunch() {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/bin/sh")
        p.arguments = ["-c", "sleep 1; /usr/bin/open \"$0\"", Bundle.main.bundlePath]
        try? p.run()
        NSApp.terminate(nil)
    }
}
