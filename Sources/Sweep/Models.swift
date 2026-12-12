import SwiftUI

/// How an item gets cleaned.
enum Removal: Hashable, Sendable {
    case trash                                   // move to Trash or delete
    case ollama(model: String)                   // `ollama rm <model>`
    case docker(DockerPart)                      // `docker <part> prune`
    case unavailableSimulators                   // `xcrun simctl delete unavailable`
    case emptyTrash                              // empty ~/.Trash
    case manual(bundleID: String, appName: String) // must be cleaned inside the app

    var isCleanable: Bool {
        if case .manual = self { return false }
        return true
    }
}

/// The separately cleanable pieces of Docker's storage, in the order they're pruned
/// (containers first, so the images they used become unused too).
enum DockerPart: String, CaseIterable, Hashable, Sendable {
    case containers, images, buildCache, volumes

    var title: String {
        switch self {
        case .containers: "Stopped containers"
        case .images: "Unused images"
        case .buildCache: "Build cache"
        case .volumes: "Unused volumes"
        }
    }

    var symbol: String {
        switch self {
        case .containers: "cube.fill"
        case .images: "square.stack.3d.down.right.fill"
        case .buildCache: "hammer.fill"
        case .volumes: "externaldrive.fill"
        }
    }

    var hint: String {
        switch self {
        case .containers: "Containers that aren't running"
        case .images: "Downloaded or rebuilt again when needed"
        case .buildCache: "Your next builds are slower once"
        case .volumes: "Can hold database data, so it's unchecked by default"
        }
    }

    var args: [String] {
        switch self {
        case .containers: ["container", "prune", "-f"]
        case .images: ["image", "prune", "-af"]
        case .buildCache: ["builder", "prune", "-af"]
        case .volumes: ["volume", "prune", "-af"]
        }
    }

    var order: Int { Self.allCases.firstIndex(of: self) ?? 0 }
}

struct ScanItem: Identifiable, Hashable, Sendable {
    let id: String
    var name: String
    var url: URL?
    var size: Int64
    var detail: String?
    var removal: Removal
    var preselected: Bool
    var symbol: String?
    /// Risky, opt-in items (like Docker volumes) are listed but not counted in the category total.
    var excludedFromTotal: Bool

    init(name: String, url: URL?, size: Int64, detail: String? = nil,
         removal: Removal = .trash, preselected: Bool = false, id: String? = nil, symbol: String? = nil,
         excludedFromTotal: Bool = false) {
        self.id = id ?? url?.path ?? name
        self.name = name
        self.url = url
        self.size = size
        self.detail = detail
        self.removal = removal
        self.preselected = preselected
        self.symbol = symbol
        self.excludedFromTotal = excludedFromTotal
    }

    /// True when there's something here a clean-up would actually remove.
    var canClean: Bool { removal.isCleanable && size > 0 }
}

enum Safety: Sendable {
    case safe, review, manual

    var label: String {
        switch self {
        case .safe: "Safe to clean"
        case .review: "Review first"
        case .manual: "Clean in the app"
        }
    }
    var color: Color {
        switch self {
        case .safe: Color(hex: 0x34D399)
        case .review: Color(hex: 0xFBBF24)
        case .manual: Color(hex: 0x60A5FA)
        }
    }
    var symbol: String {
        switch self {
        case .safe: "checkmark.shield.fill"
        case .review: "eye.fill"
        case .manual: "hand.tap.fill"
        }
    }
}

enum CategoryKind: String, CaseIterable, Identifiable, Sendable {
    case devCaches, browserCaches, appCaches, logs, docker, messaging, aiModels, downloads, largeFiles, trash

    var id: String { rawValue }

    var title: String {
        switch self {
        case .devCaches: "Developer Caches"
        case .browserCaches: "Browser Caches"
        case .appCaches: "App Caches"
        case .logs: "Logs"
        case .docker: "Docker"
        case .messaging: "Chat App Media"
        case .aiModels: "AI Models"
        case .downloads: "Downloads"
        case .largeFiles: "Large Files"
        case .trash: "Trash"
        }
    }

    var symbol: String {
        switch self {
        case .devCaches: "hammer.fill"
        case .browserCaches: "globe"
        case .appCaches: "square.stack.3d.up.fill"
        case .logs: "doc.text.fill"
        case .docker: "shippingbox.fill"
        case .messaging: "bubble.left.and.bubble.right.fill"
        case .aiModels: "brain.head.profile"
        case .downloads: "arrow.down.circle.fill"
        case .largeFiles: "doc.richtext.fill"
        case .trash: "trash.fill"
        }
    }

    var colors: [Color] {
        switch self {
        case .devCaches: [Color(hex: 0x22D3EE), Color(hex: 0x3B82F6)]
        case .browserCaches: [Color(hex: 0x60A5FA), Color(hex: 0x6366F1)]
        case .appCaches: [Color(hex: 0xA78BFA), Color(hex: 0x7C3AED)]
        case .logs: [Color(hex: 0x94A3B8), Color(hex: 0x64748B)]
        case .docker: [Color(hex: 0x38BDF8), Color(hex: 0x0284C7)]
        case .messaging: [Color(hex: 0x34D399), Color(hex: 0x059669)]
        case .aiModels: [Color(hex: 0xF472B6), Color(hex: 0xDB2777)]
        case .downloads: [Color(hex: 0xFCD34D), Color(hex: 0xF59E0B)]
        case .largeFiles: [Color(hex: 0xFB923C), Color(hex: 0xEF4444)]
        case .trash: [Color(hex: 0xF87171), Color(hex: 0xDC2626)]
        }
    }

    var safety: Safety {
        switch self {
        case .devCaches, .browserCaches, .appCaches, .logs: .safe
        case .messaging: .manual
        default: .review
        }
    }

    var blurb: String {
        switch self {
        case .devCaches: "Package downloads, build caches and updater leftovers from Yarn, npm, Go, Homebrew, VS Code and friends."
        case .browserCaches: "Cached web pages, images and scripts saved by your browsers."
        case .appCaches: "Temporary files other apps keep in ~/Library/Caches."
        case .logs: "Diagnostic logs and crash reports written by apps."
        case .docker: "Docker Desktop keeps every image, container, volume and build cache inside one virtual disk."
        case .messaging: "Photos, videos and files cached by Telegram, WhatsApp, Slack and other chat apps."
        case .aiModels: "Local language models from Ollama, Hugging Face and LM Studio."
        case .downloads: "Everything in your Downloads folder, largest first."
        case .largeFiles: "Files over 500 MB elsewhere in your home folder."
        case .trash: "Files you've deleted still use space until the Trash is emptied."
        }
    }

    var advice: String {
        switch self {
        case .devCaches: "These rebuild automatically the next time a tool needs them. Your projects and code are never touched. Quit Xcode before clearing its caches. Xcode archives and unavailable simulators start unticked and aren't counted in the total."
        case .browserCaches: "Safe to clear. Quit the browser first; pages may load a little slower the first time afterwards."
        case .appCaches: "Apps recreate these as needed. Quit an app before clearing its cache. macOS system caches (com.apple.*) are left alone."
        case .logs: "Only useful when troubleshooting a problem. Safe to remove."
        case .docker: "Pick what to clean. Images and build cache come back when you pull or build again. Unused volumes are unchecked because they can hold database data. Docker Desktop must be running, and its disk image shrinks over a few minutes after cleaning."
        case .messaging: "Clear these from inside each app so its database stays consistent. Use the Open button, then go to the app's storage settings."
        case .aiModels: "Each model is several GB. Remove ones you no longer use; you can download them again any time."
        case .downloads: "Installers (.dmg, .pkg) are preselected because you don't need them once an app is installed. Check everything else before removing it."
        case .largeFiles: "These are your own files. Check each one before removing it."
        case .trash: "Emptying the Trash permanently deletes everything in it."
        }
    }
}

struct CategoryResult: Identifiable, Sendable {
    let kind: CategoryKind
    var items: [ScanItem]
    var note: String? = nil
    var id: CategoryKind { kind }
    var total: Int64 { items.filter { !$0.excludedFromTotal }.reduce(0) { $0 + $1.size } }
}

struct FolderEntry: Identifiable, Hashable, Sendable {
    var id: String { url.path }
    let url: URL
    let name: String
    let size: Int64
    let isDirectory: Bool
}

struct AppEntry: Identifiable, Hashable, Sendable {
    var id: String { url.path }
    let url: URL
    let name: String
    let size: Int64
    let bundleID: String?
    let lastUsed: Date?
    /// Part of macOS (e.g. Safari): shown for information, never removable.
    let isSystem: Bool
}

struct DiskInfo: Sendable {
    var total: Int64
    var available: Int64      // what Finder calls "available" (includes purgeable)
    var strictFree: Int64     // truly free blocks
    var used: Int64 { max(0, total - available) }
    var fraction: Double { total > 0 ? Double(used) / Double(total) : 0 }
    var purgeable: Int64 { max(0, available - strictFree) }
}

enum Route: Hashable {
    case dashboard
    case category(CategoryKind)
    case spaceMap
    case apps
}
