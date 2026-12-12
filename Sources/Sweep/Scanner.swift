import Foundation
import AppKit
import CoreServices

/// Finds where space is going. Every function is synchronous and safe to call off the main thread.
enum Scanner {

    // MARK: Known locations

    static let devPaths: [(String, String)] = [
        ("Library/Caches/Yarn", "Yarn cache"),
        (".npm/_cacache", "npm cache"),
        (".npm/_npx", "npx cache"),
        ("Library/pnpm/store", "pnpm store"),
        ("Library/Caches/pnpm", "pnpm cache"),
        (".bun/install/cache", "Bun cache"),
        ("Library/Caches/go-build", "Go build cache"),
        ("go/pkg/mod/cache", "Go module download cache"),
        ("Library/Caches/Homebrew", "Homebrew downloads"),
        ("Library/Caches/pip", "pip cache"),
        ("Library/Caches/pypoetry", "Poetry cache"),
        ("Library/Caches/ms-playwright", "Playwright browsers"),
        ("Library/Caches/ms-playwright-go", "Playwright (Go) browsers"),
        ("Library/Caches/CocoaPods", "CocoaPods cache"),
        (".gradle/caches", "Gradle cache"),
        (".m2/repository", "Maven repository"),
        (".cargo/registry/cache", "Cargo registry cache"),
        // Xcode
        ("Library/Developer/Xcode/DerivedData", "Xcode DerivedData"),
        ("Library/Caches/com.apple.dt.Xcode", "Xcode cache"),
        ("Library/Developer/Xcode/iOS DeviceSupport", "iOS DeviceSupport"),
        ("Library/Developer/Xcode/watchOS DeviceSupport", "watchOS DeviceSupport"),
        ("Library/Developer/Xcode/tvOS DeviceSupport", "tvOS DeviceSupport"),
        ("Library/Developer/Xcode/macOS DeviceSupport", "macOS DeviceSupport"),
        ("Library/Developer/Xcode/visionOS DeviceSupport", "visionOS DeviceSupport"),
        ("Library/Developer/Xcode/UserData/Previews", "SwiftUI preview simulators"),
        ("Library/Developer/Xcode/DocumentationCache", "Xcode documentation cache"),
        ("Library/Developer/Xcode/iOS Device Logs", "iOS device logs"),
        ("Library/Developer/CoreSimulator/Caches", "Simulator caches"),
        ("Library/Caches/org.swift.swiftpm", "Swift package cache"),
    ]

    static let browserCaches: [(String, String)] = [
        ("BraveSoftware", "Brave"), ("com.brave.Browser", "Brave"),
        ("Google", "Google Chrome"), ("com.google.Chrome", "Google Chrome"),
        ("Firefox", "Firefox"), ("org.mozilla.firefox", "Firefox"),
        ("Microsoft Edge", "Microsoft Edge"), ("com.microsoft.edgemac", "Microsoft Edge"),
        ("com.operasoftware.Opera", "Opera"), ("company.thebrowser.Browser", "Arc"), ("Arc", "Arc"),
        ("com.vivaldi.Vivaldi", "Vivaldi"),
    ]

    static let aiCacheNames: Set<String> = ["huggingface", "lm-studio"]

    static func isUpdaterLeftover(_ name: String) -> Bool {
        name.hasSuffix(".ShipIt") || name.lowercased().hasSuffix("-updater")
    }

    // MARK: Entry point

    static func scan(_ kind: CategoryKind) -> CategoryResult {
        switch kind {
        case .devCaches: devCaches()
        case .browserCaches: browser()
        case .appCaches: appCaches()
        case .logs: logs()
        case .docker: docker()
        case .messaging: messaging()
        case .aiModels: aiModels()
        case .downloads: downloads()
        case .largeFiles: largeFiles()
        case .trash: trash()
        }
    }

    /// Measures a list of folders and turns the non-trivial ones into items.
    static func build(_ kind: CategoryKind, _ entries: [(URL, String)], minSize: Int64,
                      preselect: Bool, note: String? = nil) -> CategoryResult {
        var seen = Set<String>()
        let unique = entries.filter { FS.exists($0.0) && seen.insert($0.0.path).inserted }
        let sizes = FS.sizes(unique.map(\.0))
        let items = unique.compactMap { url, name -> ScanItem? in
            let s = sizes[url.path] ?? 0
            guard s >= minSize else { return nil }
            return ScanItem(name: name, url: url, size: s, detail: FS.tilde(url), preselected: preselect)
        }
        return CategoryResult(kind: kind, items: items.sorted { $0.size > $1.size }, note: note)
    }

    static func appName(forBundleID id: String) -> String? {
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id) else { return nil }
        return url.deletingPathExtension().lastPathComponent
    }

    // MARK: Categories

    static func devCaches() -> CategoryResult {
        var entries = devPaths.map { (FS.h($0.0), $0.1) }
        for c in FS.children(FS.h("Library/Caches")) where isUpdaterLeftover(c.lastPathComponent) {
            let n = c.lastPathComponent
            let base = n.replacingOccurrences(of: ".ShipIt", with: "").replacingOccurrences(of: "-updater", with: "")
            entries.append((c, "Updater leftovers · " + (appName(forBundleID: base) ?? base)))
        }
        for c in FS.children(FS.h(".cache")) where !aiCacheNames.contains(c.lastPathComponent) {
            entries.append((c, "~/.cache/" + c.lastPathComponent))
        }
        var result = build(.devCaches, entries, minSize: 1_000_000, preselect: true)

        // Opt-in Xcode items. They aren't caches, so they start unticked and stay out of the total.
        let archives = FS.h("Library/Developer/Xcode/Archives")
        if FS.exists(archives) {
            let size = FS.size(archives)
            if size >= 1_000_000 {
                result.items.append(ScanItem(name: "Xcode archives", url: archives, size: size,
                                             detail: "Your app builds, kept for App Store uploads and crash reports · not a cache",
                                             preselected: false, excludedFromTotal: true))
            }
        }
        if let sims = unavailableSimulators() { result.items.append(sims) }
        result.items.sort { $0.size > $1.size }
        return result
    }

    /// Simulators whose iOS/watchOS/tvOS runtime is no longer installed. Needs Xcode (`xcrun simctl`).
    static func unavailableSimulators() -> ScanItem? {
        let devices = FS.h("Library/Developer/CoreSimulator/Devices")
        guard FS.exists(devices), FS.fm.isExecutableFile(atPath: "/usr/bin/xcrun") else { return nil }
        let r = Shell.run("/usr/bin/xcrun", ["simctl", "list", "devices", "unavailable", "-j"], timeout: 30)
        guard r.status == 0,
              let obj = try? JSONSerialization.jsonObject(with: Data(r.out.utf8)) as? [String: Any],
              let byRuntime = obj["devices"] as? [String: [[String: Any]]] else { return nil }
        let udids = byRuntime.values.flatMap { $0 }
            .filter { ($0["isAvailable"] as? Bool) != true }
            .compactMap { $0["udid"] as? String }
        guard !udids.isEmpty else { return nil }
        let size = FS.sizes(udids.map { devices.appendingPathComponent($0) }).values.reduce(0, +)
        guard size > 0 else { return nil }
        return ScanItem(name: "Unavailable simulators", url: devices, size: size,
                        detail: "\(udids.count) simulator\(udids.count == 1 ? "" : "s") for OS versions no longer installed · removed with Xcode's simctl",
                        removal: .unavailableSimulators, preselected: false,
                        id: "simctl:unavailable", excludedFromTotal: true)
    }

    static func browser() -> CategoryResult {
        let entries = browserCaches.map { (FS.h("Library/Caches/" + $0.0), "\($0.1) cache") }
        return build(.browserCaches, entries, minSize: 1_000_000, preselect: true)
    }

    static func appCaches() -> CategoryResult {
        let prefix = "Library/Caches/"
        var claimed = Set(devPaths.map(\.0).filter { $0.hasPrefix(prefix) }.map { String($0.dropFirst(prefix.count)) })
        claimed.formUnion(browserCaches.map(\.0))
        var entries: [(URL, String)] = []
        for c in FS.children(FS.h("Library/Caches")) {
            let n = c.lastPathComponent
            if claimed.contains(n) || AppleOwned.contains(n) || n.hasPrefix(".") || isUpdaterLeftover(n) || !FS.isDirectory(c) { continue }
            entries.append((c, appName(forBundleID: n) ?? n))
        }
        return build(.appCaches, entries, minSize: 20_000_000, preselect: true)
    }

    static func logs() -> CategoryResult {
        var entries = FS.children(FS.h("Library/Logs"))
            .filter { !AppleOwned.contains($0.lastPathComponent) }
            .map { ($0, $0.lastPathComponent) }
        entries.append((FS.h(".npm/_logs"), "npm logs"))
        return build(.logs, entries, minSize: 1_000_000, preselect: true)
    }

    static func docker() -> CategoryResult {
        let dir = FS.h("Library/Containers/com.docker.docker")
        guard FS.exists(dir) else {
            return CategoryResult(kind: .docker, items: [], note: "Docker Desktop isn't installed.")
        }
        let diskSize = FS.size(dir)
        if let docker = Shell.which("docker") {
            let r = Shell.run(docker, ["system", "df", "--format", "{{json .}}"], timeout: 20)
            let parts = r.status == 0 ? parseDockerDF(r.out) : []
            if !parts.isEmpty {
                return CategoryResult(kind: .docker, items: parts, note:
                    "Docker's virtual disk is using \(formatBytes(diskSize)) on your Mac. Each size below is what that clean-up frees.")
            }
        }
        // Docker isn't running (or the CLI is missing), so it can't say what's inside.
        let item = ScanItem(name: "Docker Desktop virtual disk", url: dir, size: diskSize,
                            detail: "Start Docker Desktop, then scan again to choose what to clean",
                            removal: .manual(bundleID: "com.docker.docker", appName: "Docker"), id: "docker")
        return CategoryResult(kind: .docker, items: diskSize > 0 ? [item] : [],
                              note: "Docker isn't running. Start Docker Desktop and scan again to pick what to clean.")
    }

    /// Turns `docker system df --format '{{json .}}'` into one item per cleanable part.
    static func parseDockerDF(_ out: String) -> [ScanItem] {
        var rows: [DockerPart: [String: String]] = [:]
        for line in out.split(separator: "\n") {
            guard let obj = try? JSONSerialization.jsonObject(with: Data(line.utf8)) as? [String: Any],
                  let type = obj["Type"] as? String else { continue }
            let part: DockerPart
            switch type {
            case "Images": part = .images
            case "Containers": part = .containers
            case "Local Volumes": part = .volumes
            case "Build Cache": part = .buildCache
            default: continue
            }
            rows[part] = obj.mapValues { "\($0)" }
        }
        let runningContainers = Int(rows[.containers]?["Active"] ?? "") ?? 0
        return DockerPart.allCases.compactMap { part -> ScanItem? in
            guard let row = rows[part] else { return nil }
            let total = dockerBytes(row["Size"] ?? "")
            let freed = dockerBytes(row["Reclaimable"] ?? "")
            let count = Int(row["TotalCount"] ?? "") ?? 0
            let active = Int(row["Active"] ?? "") ?? 0
            var facts: [String] = []
            switch part {
            case .containers:
                facts.append("\(count) container\(count == 1 ? "" : "s"), \(active) running")
            case .images:
                facts.append("\(count) images, \(formatBytes(total)) in all")
                if active > 0 && runningContainers == 0 {
                    facts.append("\(active) used by stopped containers are removed too if you clean those")
                } else if active > 0 {
                    facts.append("\(active) in use are kept")
                }
            case .buildCache:
                facts.append("\(formatBytes(total)) in all")
            case .volumes:
                facts.append("\(count) volumes, \(active) attached to containers")
                if count > 0 && active == 0 { facts.append("all of them would be deleted") }
                facts.append("not counted in the total")
            }
            facts.append(part.hint)
            return ScanItem(name: part.title, url: nil, size: freed, detail: facts.joined(separator: " · "),
                            removal: .docker(part), preselected: part != .volumes && freed > 0,
                            id: "docker:" + part.rawValue, symbol: part.symbol,
                            excludedFromTotal: part == .volumes)
        }
    }

    /// Parses Docker's size strings like "27.5GB (64%)", "24.58kB" or "512B".
    static func dockerBytes(_ s: String) -> Int64 {
        let token = s.split(separator: " ").first.map(String.init) ?? ""
        let units: [(String, Double)] = [("TB", 1e12), ("GB", 1e9), ("MB", 1e6), ("kB", 1e3), ("KB", 1e3), ("B", 1)]
        for (unit, mult) in units where token.hasSuffix(unit) {
            return Int64((Double(token.dropLast(unit.count)) ?? 0) * mult)
        }
        return 0
    }

    static func messaging() -> CategoryResult {
        let groups = FS.children(FS.h("Library/Group Containers"))
        func group(_ needle: String) -> [URL] { groups.filter { $0.lastPathComponent.lowercased().contains(needle) } }

        let apps: [(name: String, bundle: String, hint: String, paths: [URL])] = [
            ("Telegram", "ru.keepcoder.Telegram", "Settings → Data and Storage → Storage Usage → Clear Cache",
             group("keepcoder.telegram") + [FS.h("Library/Containers/ru.keepcoder.Telegram")]),
            ("WhatsApp", "net.whatsapp.WhatsApp", "Settings → Storage → Manage storage",
             group("whatsapp") + [FS.h("Library/Containers/net.whatsapp.WhatsApp")]),
            ("Slack", "com.tinyspeck.slackmacgap", "Help → Troubleshooting → Clear Cache and Restart",
             [FS.h("Library/Application Support/Slack"), FS.h("Library/Containers/com.tinyspeck.slackmacgap")]),
            ("Discord", "com.hnc.Discord", "Quit Discord, then clear its cache from Settings → Advanced",
             [FS.h("Library/Application Support/discord")]),
            ("Microsoft Teams", "com.microsoft.teams2", "Settings → clear cache, or sign out and back in",
             group("com.microsoft.teams") + [FS.h("Library/Containers/com.microsoft.teams2")]),
            ("Zoom", "us.zoom.xos", "Settings → Recording → open the recordings folder",
             [FS.h("Library/Application Support/zoom.us"), FS.h("Documents/Zoom")]),
        ]
        var items: [ScanItem] = []
        for app in apps {
            let existing = app.paths.filter(FS.exists)
            guard !existing.isEmpty else { continue }
            let total = FS.sizes(existing).values.reduce(0, +)
            guard total >= 50_000_000 else { continue }
            items.append(ScanItem(name: app.name, url: existing.first, size: total, detail: app.hint,
                                  removal: .manual(bundleID: app.bundle, appName: app.name),
                                  id: "chat:" + app.name))
        }
        return CategoryResult(kind: .messaging, items: items.sorted { $0.size > $1.size })
    }

    static func aiModels() -> CategoryResult {
        var items: [ScanItem] = []
        var note: String?
        let ollamaDir = FS.h(".ollama/models")
        if FS.exists(ollamaDir) {
            var listed = false
            if let ollama = Shell.which("ollama") {
                let r = Shell.run(ollama, ["list"], timeout: 15)
                if r.status == 0 {
                    listed = true
                    items += parseOllama(r.out, dir: ollamaDir)
                }
            }
            if !listed {
                items.append(ScanItem(name: "Ollama models", url: ollamaDir, size: FS.size(ollamaDir),
                                      detail: "Start Ollama to manage individual models",
                                      removal: .manual(bundleID: "com.electron.ollama", appName: "Ollama")))
                note = "Ollama isn't running. Start it to list and remove individual models."
            }
        }
        var entries: [(URL, String)] = []
        for m in FS.children(FS.h(".cache/huggingface/hub")) where m.lastPathComponent.contains("--") {
            let parts = m.lastPathComponent.components(separatedBy: "--")
            entries.append((m, "Hugging Face · " + parts.dropFirst().joined(separator: "/")))
        }
        for base in [".lmstudio/models", ".cache/lm-studio/models"] {
            for publisher in FS.children(FS.h(base)) {
                for model in FS.children(publisher) {
                    entries.append((model, "LM Studio · \(publisher.lastPathComponent)/\(model.lastPathComponent)"))
                }
            }
        }
        items += build(.aiModels, entries, minSize: 10_000_000, preselect: false).items
        return CategoryResult(kind: .aiModels, items: items.sorted { $0.size > $1.size }, note: note)
    }

    static func parseOllama(_ out: String, dir: URL) -> [ScanItem] {
        let units: [String: Double] = ["B": 1, "KB": 1e3, "MB": 1e6, "GB": 1e9, "TB": 1e12]
        return out.split(separator: "\n").dropFirst().compactMap { line in
            let cols = line.split(separator: " ", omittingEmptySubsequences: true).map(String.init)
            guard cols.count >= 4, let n = Double(cols[2]), let mult = units[cols[3]] else { return nil }
            let modified = cols.count > 4 ? "Updated " + cols[4...].joined(separator: " ") : nil
            return ScanItem(name: "Ollama · " + cols[0], url: dir, size: Int64(n * mult), detail: modified,
                            removal: .ollama(model: cols[0]), id: "ollama:" + cols[0])
        }
    }

    static let installerExtensions: Set<String> = ["dmg", "pkg", "mpkg", "iso", "xip"]

    static func downloads() -> CategoryResult {
        let kids = FS.children(FS.h("Downloads")).filter { !$0.lastPathComponent.hasPrefix(".") }
        let sizes = FS.sizes(kids)
        let items = kids.compactMap { u -> ScanItem? in
            let s = sizes[u.path] ?? 0
            guard s >= 1_000_000 else { return nil }
            let installer = installerExtensions.contains(u.pathExtension.lowercased())
            var parts: [String] = []
            if installer { parts.append("Installer") } else if FS.isDirectory(u) { parts.append("Folder") }
            if let d = FS.modified(u) { parts.append(FS.ago(d)) }
            return ScanItem(name: u.lastPathComponent, url: u, size: s,
                            detail: parts.joined(separator: " · "), preselected: installer)
        }
        return CategoryResult(kind: .downloads, items: items.sorted { $0.size > $1.size })
    }

    static func largeFiles() -> CategoryResult {
        let home = FS.home.path
        let pruned = ["Library", ".Trash", ".ollama", "Downloads", ".lmstudio", ".cache", ".docker", "Applications",
                      ".ssh", ".gnupg", ".config", ".aws", ".kube", ".orbstack", ".colima", ".lima"]
        var args = [home, "-xdev", "("]
        for (i, p) in pruned.enumerated() {
            if i > 0 { args.append("-o") }
            args += ["-path", home + "/" + p]
        }
        for pkg in ["*.photoslibrary", "*.app", ".git", "*.pvm", "*.utm", "*.vmwarevm"] { args += ["-o", "-name", pkg] }
        args += [")", "-prune", "-o", "-type", "f", "-size", "+500M", "-print"]
        let r = Shell.run("/usr/bin/find", args, timeout: 600)
        if r.err.contains("Operation not permitted") { PermissionFlag.shared.set() }
        let items = r.out.split(separator: "\n").map { line -> ScanItem in
            let u = URL(fileURLWithPath: String(line))
            var detail = FS.tilde(u.deletingLastPathComponent())
            if let d = FS.modified(u) { detail += " · " + FS.ago(d) }
            return ScanItem(name: u.lastPathComponent, url: u, size: FS.allocatedSize(u), detail: detail)
        }
        return CategoryResult(kind: .largeFiles, items: items.sorted { $0.size > $1.size })
    }

    static func trash() -> CategoryResult {
        let t = FS.h(".Trash")
        guard (try? FS.fm.contentsOfDirectory(atPath: t.path)) != nil else {
            PermissionFlag.shared.set()
            return CategoryResult(kind: .trash, items: [],
                                  note: "macOS hides the Trash from apps without Full Disk Access. Grant it to measure and empty the Trash here.")
        }
        let size = FS.size(t)
        let item = ScanItem(name: "Trash", url: t, size: size, detail: "Everything you've deleted",
                            removal: .emptyTrash, id: "trash")
        return CategoryResult(kind: .trash, items: size >= 1_000_000 ? [item] : [])
    }

    // MARK: Overview

    static func diskInfo() -> DiskInfo {
        let keys: Set<URLResourceKey> = [.volumeTotalCapacityKey, .volumeAvailableCapacityForImportantUsageKey,
                                         .volumeAvailableCapacityKey]
        let v = try? URL(fileURLWithPath: "/").resourceValues(forKeys: keys)
        let strict = Int64(v?.volumeAvailableCapacity ?? 0)
        return DiskInfo(total: Int64(v?.volumeTotalCapacity ?? 0),
                        available: v?.volumeAvailableCapacityForImportantUsage ?? strict,
                        strictFree: strict)
    }

    static func homeBreakdown() -> [FolderEntry] { folder(FS.home) }

    static func folder(_ dir: URL) -> [FolderEntry] {
        let kids = FS.children(dir)
        let sizes = FS.sizes(kids)
        return kids.map {
            FolderEntry(url: $0, name: $0.lastPathComponent, size: sizes[$0.path] ?? 0, isDirectory: FS.isDirectory($0))
        }.sorted { $0.size > $1.size }
    }

    static func updateNote() -> String? {
        let r = Shell.run("/usr/bin/tmutil", ["listlocalsnapshots", "/"], timeout: 20)
        let lines = r.out.split(separator: "\n")
        var parts: [String] = []
        if lines.contains(where: { $0.contains("MSUPrepareUpdate") }) {
            parts.append("A macOS update is downloaded and waiting. Installing it (System Settings → General → Software Update) releases the space it has reserved.")
        }
        let tm = lines.filter { $0.contains("com.apple.TimeMachine") }.count
        if tm > 0 {
            parts.append("\(tm) local Time Machine snapshot\(tm == 1 ? " is" : "s are") holding space. macOS removes them automatically when space runs low.")
        }
        return parts.isEmpty ? nil : parts.joined(separator: " ")
    }

    static func apps() -> [AppEntry] {
        let dirs = [URL(fileURLWithPath: "/Applications"), FS.h("Applications")]
        let bundles = dirs.flatMap { FS.children($0) }.filter { $0.pathExtension == "app" }
        let sizes = FS.sizes(bundles)
        return bundles.map { u in
            AppEntry(url: u, name: u.deletingPathExtension().lastPathComponent, size: sizes[u.path] ?? 0,
                     bundleID: Bundle(url: u)?.bundleIdentifier, lastUsed: lastUsed(u),
                     isSystem: !Cleaner.isSafeTarget(u))
        }.sorted { $0.size > $1.size }
    }

    static func lastUsed(_ u: URL) -> Date? {
        guard let item = MDItemCreateWithURL(nil, u as CFURL) else { return nil }
        return MDItemCopyAttribute(item, kMDItemLastUsedDate) as? Date
    }
}
