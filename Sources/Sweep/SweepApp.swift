import SwiftUI

@main
enum Entry {
    static func main() {
        if let i = CommandLine.arguments.firstIndex(of: "--safety-check") {
            // Prints whether Sweep would allow removing each given path (for testing the guard).
            for p in CommandLine.arguments.dropFirst(i + 1) {
                let path = p.hasPrefix("~/") ? FS.home.path + p.dropFirst(1) : p
                print(Cleaner.isSafeTarget(URL(fileURLWithPath: path)) ? "ALLOW " : "block ", p)
            }
            return
        }
        if CommandLine.arguments.contains("--report") {
            Report.run()
            return
        }
        SweepApp.main()
    }
}

struct SweepApp: App {
    @StateObject private var store = Store()

    var body: some Scene {
        WindowGroup("Sweep") {
            ContentView()
                .environmentObject(store)
                .frame(minWidth: 1000, minHeight: 660)
        }
        .defaultSize(width: 1220, height: 820)
        .windowToolbarStyle(.unified(showsTitle: false))
        .commands {
            CommandMenu("Scan") {
                Button("Scan Now") { Task { await store.scanAll() } }
                    .keyboardShortcut("r", modifiers: .command)
                    .disabled(store.scanning)
            }
        }

        Settings {
            SettingsView().environmentObject(store)
        }
    }
}

/// `Sweep --report` prints the same scan in the terminal (used for testing).
/// `Sweep --report devCaches` scans only that category (any CategoryKind raw value).
enum Report {
    static func run() {
        let args = CommandLine.arguments
        let only = args.firstIndex(of: "--report").flatMap { i in
            i + 1 < args.count ? CategoryKind(rawValue: args[i + 1]) : nil
        }
        if let only {
            let r = Scanner.scan(only)
            print("[\(only.title)] \(formatBytes(r.total))  (\(r.items.count) items)")
            for i in r.items {
                let flags = [i.preselected ? "ticked" : "unticked", i.excludedFromTotal ? "not in total" : nil]
                    .compactMap { $0 }.joined(separator: ", ")
                print("   \(formatBytes(i.size).padding(toLength: 10, withPad: " ", startingAt: 0)) \(i.name)  [\(flags)]")
            }
            return
        }
        let d = Scanner.diskInfo()
        print("Disk: \(formatBytes(d.used)) used, \(formatBytes(d.available)) available of \(formatBytes(d.total))")
        for k in CategoryKind.allCases {
            let r = Scanner.scan(k)
            print("\n[\(k.title)] \(formatBytes(r.total))  (\(r.items.count) items)")
            for i in r.items.prefix(6) {
                print("   \(formatBytes(i.size).padding(toLength: 10, withPad: " ", startingAt: 0)) \(i.name)")
            }
            if let n = r.note { print("   note: \(n.replacingOccurrences(of: "\n", with: " | "))") }
        }
        print("\n[Home folder]")
        for e in Scanner.homeBreakdown().prefix(8) {
            print("   \(formatBytes(e.size).padding(toLength: 10, withPad: " ", startingAt: 0)) \(e.name)")
        }
        if let n = Scanner.updateNote() { print("\nNote: \(n)") }
        print("\nPermission blocked: \(PermissionFlag.shared.hit)")
    }
}
