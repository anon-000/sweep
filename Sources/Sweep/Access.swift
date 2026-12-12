import Foundation
import AppKit
import CoreServices
import SwiftUI

/// Something Sweep depends on to see or clean everything.
enum AccessKind: String, CaseIterable, Identifiable, Sendable {
    case fullDiskAccess, finderAutomation, docker, ollama

    var id: String { rawValue }

    var title: String {
        switch self {
        case .fullDiskAccess: "Full Disk Access"
        case .finderAutomation: "Finder Control"
        case .docker: "Docker Desktop"
        case .ollama: "Ollama"
        }
    }

    var symbol: String {
        switch self {
        case .fullDiskAccess: "lock.shield.fill"
        case .finderAutomation: "gearshape.2.fill"
        case .docker: "shippingbox.fill"
        case .ollama: "brain.head.profile"
        }
    }

    var colors: [Color] {
        switch self {
        case .fullDiskAccess: [Color(hex: 0x34D399), Color(hex: 0x0D9488)]
        case .finderAutomation: [Color(hex: 0x60A5FA), Color(hex: 0x2563EB)]
        case .docker: [Color(hex: 0x38BDF8), Color(hex: 0x0284C7)]
        case .ollama: [Color(hex: 0xF472B6), Color(hex: 0xDB2777)]
        }
    }

    var purpose: String {
        switch self {
        case .fullDiskAccess: "Lets Sweep measure and empty the Trash, see other apps' data (like Docker and chat apps), and scan every folder without extra prompts."
        case .finderAutomation: "A backup way to empty the Trash, used only when Sweep can't empty it directly."
        case .docker: "Needed to show and clean images, build cache and volumes separately."
        case .ollama: "Needed to list and remove individual AI models."
        }
    }

    var importance: String { self == .fullDiskAccess ? "Recommended" : "Optional" }
}

struct AccessStatus: Equatable, Sendable {
    enum Level: Sendable { case good, warning, neutral }
    var level: Level
    var label: String
    var detail: String

    var color: Color {
        switch level {
        case .good: Color(hex: 0x34D399)
        case .warning: Color(hex: 0xFBBF24)
        case .neutral: Color(hex: 0x94A3B8)
        }
    }
    var symbol: String {
        switch level {
        case .good: "checkmark.circle.fill"
        case .warning: "exclamationmark.triangle.fill"
        case .neutral: "minus.circle.fill"
        }
    }
}

/// Blocking checks; call through `offMain`.
enum AccessChecks {
    static func all() -> [AccessKind: AccessStatus] {
        [.fullDiskAccess: fullDiskAccess(),
         .finderAutomation: finderAutomation(),
         .docker: docker(),
         .ollama: ollama()]
    }

    /// macOS only lets apps with Full Disk Access read the privacy database or list the Trash.
    static func hasFullDiskAccess() -> Bool {
        let tcc = FS.h("Library/Application Support/com.apple.TCC/TCC.db")
        if let handle = try? FileHandle(forReadingFrom: tcc) {
            try? handle.close()
            return true
        }
        return (try? FS.fm.contentsOfDirectory(atPath: FS.h(".Trash").path)) != nil
    }

    static func fullDiskAccess() -> AccessStatus {
        hasFullDiskAccess()
            ? AccessStatus(level: .good, label: "Granted", detail: "Sweep can see your whole disk.")
            : AccessStatus(level: .warning, label: "Not granted",
                           detail: "The Trash and some app data are hidden, so scans show less than is really there.")
    }

    static let errAEEventWouldRequireUserConsent: OSStatus = -1744
    static let errAEEventNotPermitted: OSStatus = -1743

    /// Asks macOS whether Sweep may send Apple Events to Finder. With `ask`, macOS shows its prompt if needed.
    static func finderPermission(ask: Bool) -> OSStatus {
        var address = AEAddressDesc()
        let bundleID = "com.apple.finder"
        let created = bundleID.withCString {
            AECreateDesc(DescType(typeApplicationBundleID), $0, bundleID.utf8.count, &address)
        }
        guard created == noErr else { return OSStatus(created) }
        defer { AEDisposeDesc(&address) }
        return AEDeterminePermissionToAutomateTarget(&address, AEEventClass(typeWildCard), AEEventID(typeWildCard), ask)
    }

    static func finderAutomation() -> AccessStatus {
        switch finderPermission(ask: false) {
        case noErr:
            return AccessStatus(level: .good, label: "Allowed", detail: "Sweep can ask Finder to empty the Trash.")
        case errAEEventWouldRequireUserConsent:
            return AccessStatus(level: .neutral, label: "Not asked yet", detail: "macOS asks the first time Sweep needs it.")
        case errAEEventNotPermitted:
            return AccessStatus(level: .warning, label: "Denied",
                                detail: "Allow Sweep under Automation in Privacy & Security if emptying the Trash fails.")
        default:
            return AccessStatus(level: .neutral, label: "Unavailable", detail: "Finder isn't responding right now.")
        }
    }

    static func docker() -> AccessStatus {
        let installed = FS.exists(URL(fileURLWithPath: "/Applications/Docker.app")) || Shell.which("docker") != nil
        guard installed else {
            return AccessStatus(level: .neutral, label: "Not installed", detail: "Only needed if you use Docker.")
        }
        guard let docker = Shell.which("docker") else {
            return AccessStatus(level: .warning, label: "CLI missing", detail: "Docker Desktop is installed but its command-line tool wasn't found.")
        }
        let r = Shell.run(docker, ["version", "--format", "{{.Server.Version}}"], timeout: 8)
        if r.status == 0 && !r.out.trimmed.isEmpty {
            return AccessStatus(level: .good, label: "Running", detail: "Docker \(r.out.trimmed)")
        }
        return AccessStatus(level: .warning, label: "Not running",
                            detail: "Start Docker Desktop to see and clean images, build cache and volumes.")
    }

    static func ollama() -> AccessStatus {
        let installed = FS.exists(URL(fileURLWithPath: "/Applications/Ollama.app")) || Shell.which("ollama") != nil
        guard installed, let ollama = Shell.which("ollama") else {
            return AccessStatus(level: .neutral, label: "Not installed", detail: "Only needed if you run local AI models.")
        }
        let r = Shell.run(ollama, ["list"], timeout: 8)
        if r.status == 0 {
            let models = max(0, r.out.split(separator: "\n").count - 1)
            return AccessStatus(level: .good, label: "Running", detail: "\(models) model\(models == 1 ? "" : "s") installed")
        }
        return AccessStatus(level: .warning, label: "Not running", detail: "Start Ollama to list and remove individual models.")
    }
}
