import Foundation

struct CleanOutcome: Sendable {
    var freed: Int64 = 0
    var trashed: Int64 = 0
    var messages: [String] = []
    var errors: [String] = []

    var summary: String {
        var parts: [String] = []
        if freed > 0 { parts.append("Freed \(formatBytes(freed))") }
        if trashed > 0 { parts.append("Moved \(formatBytes(trashed)) to the Trash. Empty it to get the space back") }
        parts += messages
        if let first = errors.first {
            parts.append(errors.count == 1 ? "Couldn't clean \(first)" : "\(errors.count) items couldn't be cleaned (\(first))")
        }
        return parts.isEmpty ? "Nothing was cleaned" : parts.joined(separator: ". ")
    }
}

/// Caches and logs that belong to macOS itself. Sweep never lists or removes these.
enum AppleOwned {
    static let names: Set<String> = [
        "CloudKit", "GeoServices", "FamilyCircle", "familycircled", "PassKit", "GameKit", "Animoji",
        "EnergyKit", "AMSDataMigratorTool", "askpermissiond", "mbuseragent", "JetPackCache", "Metadata",
        "Assistant", "Baseband", "CrashReporter", "DiagnosticReports", "DiscRecording.log",
        "PrivacyPreservingMeasurement", "SiriTTSService", "fsck_hfs.log",
    ]
    static let prefixes = ["com.apple.", "Photos", "Siri", "AAProfilePicture"]

    static func contains(_ name: String) -> Bool {
        if name.hasPrefix("com.apple.dt.") { return false }   // Xcode's caches are developer caches
        return names.contains(name) || prefixes.contains { name.hasPrefix($0) }
    }
}

enum Cleaner {
    /// Top-level folders that must never be removed as a whole.
    static let protectedNames: Set<String> = [
        "Library", "Documents", "Desktop", "Downloads", "Pictures", "Movies", "Music",
        "Applications", "Public", ".ssh", ".Trash", ".gnupg", ".config",
    ]

    /// Top-level folders whose *contents* are off-limits too: keys, credentials and settings.
    static let protectedTrees: Set<String> = [".ssh", ".gnupg", ".config", ".Trash", ".aws", ".kube", ".docker"]

    /// The only parts of ~/Library Sweep may remove anything from (never the folders themselves).
    static let libraryAllowed: Set<String> = ["Caches", "Logs", "Developer", "pnpm"]

    /// The single gate every removal goes through (cleanup sections, Space Map and Applications).
    /// Allowed: things inside your home folder outside ~/Library and credential folders, things inside
    /// ~/Library/{Caches, Logs, Developer, pnpm} that aren't Apple's, and third-party apps in /Applications.
    static func isSafeTarget(_ url: URL) -> Bool {
        let std = url.standardizedFileURL
        let path = std.path
        if path.hasPrefix("/Applications/") {
            return std.pathExtension == "app"
                && std.deletingLastPathComponent().path == "/Applications"
                && !isSystemProtected(std)
        }
        let home = FS.home.path
        guard path.hasPrefix(home + "/") else { return false }
        let parts = path.dropFirst(home.count + 1).split(separator: "/").map(String.init)
        guard let top = parts.first else { return false }
        if parts.count == 1 && protectedNames.contains(top) { return false }
        if protectedTrees.contains(top) { return false }
        if top == "Library" {
            guard parts.count >= 3, libraryAllowed.contains(parts[1]) else { return false }
            if AppleOwned.contains(parts[2]) { return false }
        }
        return !isSystemProtected(std)
    }

    /// True for things macOS's System Integrity Protection owns, like Safari (a link into /System).
    static func isSystemProtected(_ url: URL) -> Bool {
        if url.resolvingSymlinksInPath().path.hasPrefix("/System/") { return true }
        var st = stat()
        if lstat(url.path, &st) == 0 && (st.st_flags & UInt32(SF_RESTRICTED)) != 0 { return true }
        return false
    }

    static func remove(_ url: URL, permanently: Bool) throws {
        guard isSafeTarget(url) else {
            throw NSError(domain: "Sweep", code: 1, userInfo: [NSLocalizedDescriptionKey: "this location is protected"])
        }
        if permanently {
            try FS.fm.removeItem(at: url)
        } else {
            try FS.fm.trashItem(at: url, resultingItemURL: nil)
        }
    }

    static func clean(_ items: [ScanItem], permanently: Bool) -> CleanOutcome {
        var o = CleanOutcome()
        var dockerCleaned = false
        // Docker parts run in a fixed order: containers first, so their images become unused too.
        func order(_ i: ScanItem) -> Int { if case .docker(let p) = i.removal { p.order } else { -1 } }
        for item in items.sorted(by: { order($0) < order($1) }) {
            switch item.removal {
            case .trash:
                guard let url = item.url else { continue }
                do {
                    try remove(url, permanently: permanently)
                    if permanently { o.freed += item.size } else { o.trashed += item.size }
                } catch {
                    o.errors.append("\(item.name): \(error.localizedDescription)")
                }

            case .ollama(let model):
                guard let ollama = Shell.which("ollama") else { o.errors.append("ollama not found"); continue }
                let r = Shell.run(ollama, ["rm", model], timeout: 60)
                if r.status == 0 { o.freed += item.size } else { o.errors.append("\(model): \(r.err.trimmed)") }

            case .docker(let part):
                guard let docker = Shell.which("docker") else { o.errors.append("Docker: command-line tool not found"); continue }
                var r = Shell.run(docker, part.args, timeout: 900)
                if r.status != 0 && part == .volumes && r.err.contains("unknown") {
                    r = Shell.run(docker, ["volume", "prune", "-f"], timeout: 900)   // Docker < 23 has no --all
                }
                if r.status == 0 {
                    // Prune commands end with e.g. "Total reclaimed space: 27.5GB" or "Total:\t18.26GB".
                    let last = r.out.split(separator: "\n").last { $0.hasPrefix("Total") }
                    let reported = last.map { Scanner.dockerBytes(String($0.split(separator: ":").last ?? "").trimmed) } ?? 0
                    o.freed += reported > 0 ? reported : item.size
                    dockerCleaned = true
                } else {
                    o.errors.append("\(part.title): " + (r.err.contains("daemon") ? "start Docker Desktop first" : r.err.trimmed))
                }

            case .unavailableSimulators:
                let r = Shell.run("/usr/bin/xcrun", ["simctl", "delete", "unavailable"], timeout: 600)
                if r.status == 0 { o.freed += item.size } else { o.errors.append("Simulators: \(r.err.trimmed)") }

            case .emptyTrash:
                let before = item.size
                if emptyTrash() { o.freed += before } else { o.errors.append("the Trash: macOS refused. Empty it from the Dock instead") }

            case .manual:
                continue
            }
        }
        if dockerCleaned { o.messages.append("Docker's disk image shrinks over the next few minutes") }
        return o
    }

    static func emptyTrash() -> Bool {
        let t = FS.h(".Trash")
        if let kids = try? FS.fm.contentsOfDirectory(at: t, includingPropertiesForKeys: nil) {
            var failed = false
            for k in kids {
                do { try FS.fm.removeItem(at: k) } catch { failed = true }
            }
            if !failed { return true }
        }
        let r = Shell.run("/usr/bin/osascript", ["-e", "tell application \"Finder\" to empty trash"], timeout: 600)
        return r.status == 0
    }
}

extension String {
    var trimmed: String { trimmingCharacters(in: .whitespacesAndNewlines) }
}
