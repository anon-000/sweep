import Foundation

/// Runs blocking work (shell commands, disk walks) on a regular GCD thread and awaits the result.
/// Never block Swift's cooperative pool: it has one thread per core, and a few blocked
/// tasks are enough to stall every other async task in the app.
func offMain<T>(_ work: @escaping @Sendable () -> T) async -> T {
    await withCheckedContinuation { (c: CheckedContinuation<T, Never>) in
        DispatchQueue.global(qos: .userInitiated).async { c.resume(returning: work()) }
    }
}

/// Records whether macOS privacy protection blocked any read during a scan.
final class PermissionFlag: @unchecked Sendable {
    static let shared = PermissionFlag()
    private let lock = NSLock()
    private var _hit = false
    var hit: Bool { lock.lock(); defer { lock.unlock() }; return _hit }
    func set() { lock.lock(); _hit = true; lock.unlock() }
    func reset() { lock.lock(); _hit = false; lock.unlock() }
}

enum Shell {
    struct Result { let out: String; let err: String; let status: Int32 }

    static func run(_ path: String, _ args: [String], timeout: TimeInterval = 900) -> Result {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: path)
        p.arguments = args
        var env = ProcessInfo.processInfo.environment
        env["PATH"] = "/usr/local/bin:/opt/homebrew/bin:/usr/bin:/bin:/usr/sbin:/sbin:" + (env["PATH"] ?? "")
        p.environment = env
        // Output goes to temporary files rather than pipes: no reader threads, no full-pipe
        // stalls, and nothing to wait on except the process itself (with a hard timeout).
        let tmp = FileManager.default.temporaryDirectory
        let outURL = tmp.appendingPathComponent("sweep-\(UUID().uuidString).out")
        let errURL = tmp.appendingPathComponent("sweep-\(UUID().uuidString).err")
        FileManager.default.createFile(atPath: outURL.path, contents: nil)
        FileManager.default.createFile(atPath: errURL.path, contents: nil)
        defer {
            try? FileManager.default.removeItem(at: outURL)
            try? FileManager.default.removeItem(at: errURL)
        }
        guard let outHandle = try? FileHandle(forWritingTo: outURL),
              let errHandle = try? FileHandle(forWritingTo: errURL) else {
            return Result(out: "", err: "couldn't create temporary files", status: -1)
        }
        defer { try? outHandle.close(); try? errHandle.close() }
        p.standardOutput = outHandle
        p.standardError = errHandle
        p.standardInput = FileHandle.nullDevice

        let exited = DispatchSemaphore(value: 0)
        p.terminationHandler = { _ in exited.signal() }
        do { try p.run() } catch {
            return Result(out: "", err: error.localizedDescription, status: -1)
        }
        var timedOut = false
        if exited.wait(timeout: .now() + timeout) == .timedOut {
            // e.g. macOS is holding the command at a privacy prompt nobody has answered.
            timedOut = true
            p.terminate()
            if exited.wait(timeout: .now() + 5) == .timedOut { kill(p.processIdentifier, SIGKILL) }
        }
        // Keep whatever was written before a timeout: `du` prints each finished folder as it goes.
        let out = (try? Data(contentsOf: outURL)) ?? Data()
        let err = (try? Data(contentsOf: errURL)) ?? Data()
        return Result(out: String(decoding: out, as: UTF8.self),
                      err: String(decoding: err, as: UTF8.self) + (timedOut ? "\ntimed out after \(Int(timeout))s" : ""),
                      status: timedOut ? -2 : p.terminationStatus)
    }

    static func which(_ name: String) -> String? {
        let dirs = ["/usr/local/bin", "/opt/homebrew/bin", "/usr/bin",
                    "/Applications/Docker.app/Contents/Resources/bin",
                    "/Applications/Ollama.app/Contents/Resources"]
        return dirs.map { $0 + "/" + name }.first { FileManager.default.isExecutableFile(atPath: $0) }
    }
}

enum FS {
    static let fm = FileManager.default
    static let home = fm.homeDirectoryForCurrentUser

    static func h(_ relative: String) -> URL { home.appendingPathComponent(relative) }
    static func exists(_ u: URL) -> Bool { fm.fileExists(atPath: u.path) }

    static func isDirectory(_ u: URL) -> Bool {
        let v = try? u.resourceValues(forKeys: [.isDirectoryKey, .isPackageKey])
        return (v?.isDirectory ?? false) && !(v?.isPackage ?? false)
    }

    static func children(_ dir: URL) -> [URL] {
        do {
            return try fm.contentsOfDirectory(at: dir, includingPropertiesForKeys: [.isDirectoryKey], options: [])
        } catch {
            let ns = error as NSError
            if ns.code == NSFileReadNoPermissionError { PermissionFlag.shared.set() }
            return []
        }
    }

    static func tilde(_ u: URL) -> String {
        u.path.hasPrefix(home.path) ? "~" + String(u.path.dropFirst(home.path.count)) : u.path
    }

    static func modified(_ u: URL) -> Date? {
        try? u.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate
    }

    static func allocatedSize(_ u: URL) -> Int64 {
        Int64((try? u.resourceValues(forKeys: [.totalFileAllocatedSizeKey]).totalFileAllocatedSize) ?? 0)
    }

    static func ago(_ d: Date) -> String {
        let f = RelativeDateTimeFormatter()
        f.unitsStyle = .full
        return f.localizedString(for: d, relativeTo: Date())
    }

    /// Real on-disk size of each path, via `du` (counts sparse files like Docker's disk image correctly).
    static func sizes(_ urls: [URL]) -> [String: Int64] {
        let paths = urls.filter { exists($0) }.map(\.path)
        guard !paths.isEmpty else { return [:] }
        var result: [String: Int64] = [:]
        var start = 0
        while start < paths.count {
            let chunk = Array(paths[start..<min(start + 400, paths.count)])
            start += 400
            let r = Shell.run("/usr/bin/du", ["-skx"] + chunk)
            if r.err.contains("Operation not permitted") { PermissionFlag.shared.set() }
            for line in r.out.split(separator: "\n") {
                guard let tab = line.firstIndex(of: "\t") else { continue }
                let kb = Int64(line[..<tab]) ?? 0
                result[String(line[line.index(after: tab)...])] = kb * 1024
            }
        }
        return result
    }

    static func size(_ u: URL) -> Int64 { sizes([u])[u.path] ?? 0 }
}
