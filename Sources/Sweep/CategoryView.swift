import SwiftUI

struct CategoryView: View {
    let kind: CategoryKind
    @EnvironmentObject var store: Store
    @State private var confirming = false

    private var result: CategoryResult? { store.results[kind] }
    private var selected: [ScanItem] { store.selectedItems(kind) }
    private var selectedSize: Int64 { selected.reduce(0) { $0 + $1.size } }
    private var maxSize: Int64 { result?.items.map(\.size).max() ?? 1 }

    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    PageHeader(symbol: kind.symbol, colors: kind.colors, title: kind.title, subtitle: kind.blurb) {
                        VStack(alignment: .trailing, spacing: 8) {
                            Text(result.map { formatBytes($0.total) } ?? "—")
                                .font(.system(size: 30, weight: .bold, design: .rounded))
                                .foregroundStyle(LinearGradient(colors: kind.colors, startPoint: .leading, endPoint: .trailing))
                            HStack(spacing: 8) {
                                SafetyBadge(safety: kind.safety)
                                Button {
                                    Task { await store.rescan(kind) }
                                } label: { Image(systemName: "arrow.clockwise") }
                                    .buttonStyle(.borderless)
                                    .help("Scan this category again")
                            }
                        }
                    }
                    GlassCard(padding: 16) {
                        Label { Text(kind.advice).fixedSize(horizontal: false, vertical: true) } icon: {
                            Image(systemName: "lightbulb.fill").foregroundStyle(.yellow)
                        }
                        .font(.callout)
                    }
                    if let note = result?.note {
                        GlassCard(padding: 16) {
                            Label { Text(note).font(.callout.monospaced()).fixedSize(horizontal: false, vertical: true) } icon: {
                                Image(systemName: "info.circle.fill").foregroundStyle(kind.colors[0])
                            }
                        }
                    }
                    content
                }
                .padding(28)
            }
            if !store.cleanableItems(kind).isEmpty { actionBar }
        }
        .confirmationDialog(confirmTitle, isPresented: $confirming, titleVisibility: .visible) {
            dialogButtons
        } message: {
            Text(confirmMessage)
        }
    }

    @ViewBuilder private var content: some View {
        if let r = result {
            if r.items.isEmpty {
                GlassCard {
                    VStack(spacing: 10) {
                        Image(systemName: "checkmark.seal.fill").font(.system(size: 42)).foregroundStyle(Color(hex: 0x34D399))
                        Text("All clean here").font(.title3.weight(.semibold))
                        Text("Nothing worth removing was found.").foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 30)
                }
            } else {
                GlassCard(padding: 8) {
                    LazyVStack(spacing: 2) {
                        ForEach(r.items) { item in
                            ItemRow(kind: kind, item: item, maxSize: maxSize)
                        }
                    }
                }
            }
        } else {
            GlassCard {
                VStack(spacing: 14) {
                    if store.scanning {
                        ProgressView()
                        Text("Scanning…").foregroundStyle(.secondary)
                    } else {
                        Text("This category hasn't been scanned yet.").foregroundStyle(.secondary)
                        Button("Scan \(kind.title)") { Task { await store.rescan(kind) } }
                            .buttonStyle(GradientButtonStyle(colors: kind.colors))
                    }
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 30)
            }
        }
    }

    private var actionBar: some View {
        HStack(spacing: 14) {
            Button(store.allSelected(kind) ? "Deselect All" : "Select All") {
                store.setAll(kind, !store.allSelected(kind))
            }
            .buttonStyle(.borderless)
            Text(selected.isEmpty ? "Nothing selected" : "\(selected.count) selected · \(formatBytes(selectedSize))")
                .foregroundStyle(.secondary)
                .monospacedDigit()
            Spacer()
            if store.busy.contains(kind) {
                ProgressView().controlSize(.small)
                Text("Cleaning…").foregroundStyle(.secondary)
            }
            Button { confirming = true } label: {
                Label(actionLabel, systemImage: actionSymbol)
            }
            .buttonStyle(GradientButtonStyle(colors: kind.colors))
            .disabled(selected.isEmpty || store.busy.contains(kind))
        }
        .padding(.horizontal, 28)
        .padding(.vertical, 14)
        .background(.ultraThinMaterial)
        .overlay(alignment: .top) { Divider() }
    }

    // MARK: Confirmation

    private var onlyModels: Bool { selected.allSatisfy { if case .ollama = $0.removal { true } else { false } } }

    private var actionLabel: String {
        switch kind {
        case .docker: selected.isEmpty ? "Clean Up Docker" : "Clean Up Docker · \(formatBytes(selectedSize))"
        case .trash: "Empty Trash"
        default: onlyModels && !selected.isEmpty ? "Remove Models" : "Clean \(selected.isEmpty ? "" : formatBytes(selectedSize))"
        }
    }

    private var actionSymbol: String {
        switch kind {
        case .docker: "shippingbox"
        case .trash: "trash.slash"
        default: "sparkles"
        }
    }

    private var confirmTitle: String {
        switch kind {
        case .docker: "Clean up Docker?"
        case .trash: "Empty the Trash?"
        default: "Clean \(selected.count) item\(selected.count == 1 ? "" : "s") (\(formatBytes(selectedSize)))?"
        }
    }

    private var confirmMessage: String {
        switch kind {
        case .docker:
            let parts = selected.compactMap { item -> DockerPart? in
                if case .docker(let p) = item.removal { return p } else { return nil }
            }
            var msg = "This removes: " + parts.sorted { $0.order < $1.order }.map(\.title).joined(separator: ", ") + "."
            if parts.contains(.volumes) {
                msg += "\n\n⚠️ Unused volumes can hold database data. Deleting them can't be undone."
            } else {
                msg += " Volumes (your databases) are kept."
            }
            if parts.contains(.containers) && parts.contains(.images) {
                msg += "\n\nImages used by the stopped containers are removed too."
            }
            return msg
        case .trash:
            return "Everything in the Trash will be permanently deleted. You can't undo this."
        default:
            if onlyModels { return "The selected models are removed with `ollama rm`. You can download them again later." }
            var msg = "Move to Trash lets you restore items later, but the space only comes back when you empty the Trash. Delete Permanently frees the space right away and can't be undone."
            if selected.contains(where: { $0.removal == .unavailableSimulators }) {
                msg += "\n\nUnavailable simulators are always deleted with Xcode's simctl tool, whichever you choose."
            }
            if selected.contains(where: { $0.name == "Xcode archives" }) {
                msg += "\n\n⚠️ Xcode archives are your app builds. Without them you can't re-upload those builds or read their crash reports."
            }
            return msg
        }
    }

    @ViewBuilder private var dialogButtons: some View {
        switch kind {
        case .docker:
            Button("Clean Up Docker", role: .destructive) { run(permanently: true) }
        case .trash:
            Button("Empty Trash", role: .destructive) { run(permanently: true) }
        default:
            if onlyModels {
                Button("Remove Models", role: .destructive) { run(permanently: true) }
            } else {
                Button("Move to Trash") { run(permanently: false) }
                Button("Delete Permanently", role: .destructive) { run(permanently: true) }
            }
        }
        Button("Cancel", role: .cancel) {}
    }

    private func run(permanently: Bool) {
        Task { await store.clean(kind, permanently: permanently) }
    }
}

struct ItemRow: View {
    let kind: CategoryKind
    let item: ScanItem
    let maxSize: Int64
    @EnvironmentObject var store: Store
    @State private var hover = false

    var body: some View {
        let isOn = store.isSelected(kind, item.id)
        let empty = item.removal.isCleanable && item.size == 0
        HStack(spacing: 12) {
            if empty {
                Image(systemName: "checkmark.circle")
                    .font(.system(size: 18))
                    .foregroundStyle(Color(hex: 0x34D399).opacity(0.7))
                    .help("Already clean")
            } else if item.removal.isCleanable {
                Image(systemName: isOn ? "checkmark.circle.fill" : "circle")
                    .font(.system(size: 18))
                    .foregroundStyle(isOn ? AnyShapeStyle(LinearGradient(colors: kind.colors, startPoint: .top, endPoint: .bottom))
                                          : AnyShapeStyle(Color.secondary.opacity(0.6)))
            } else {
                Image(systemName: "hand.tap").font(.system(size: 15)).foregroundStyle(.secondary).frame(width: 18)
            }
            if let symbol = item.symbol {
                IconBadge(symbol: symbol, colors: kind.colors, size: 28)
            } else {
                FileIcon(url: item.url, fallback: kind.symbol)
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(item.name).font(.system(size: 13, weight: .medium)).lineLimit(1).truncationMode(.middle)
                if let d = item.detail {
                    Text(d).font(.caption).foregroundStyle(.secondary).lineLimit(2)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            Spacer(minLength: 12)
            if empty {
                Text("Nothing to clean")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(.secondary)
                    .frame(width: 196, alignment: .trailing)
            } else {
                SizeBar(fraction: Double(item.size) / Double(max(maxSize, 1)), colors: kind.colors).frame(width: 110)
                Text(formatBytes(item.size))
                    .font(.system(size: 13, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                    .frame(width: 78, alignment: .trailing)
            }
            if case let .manual(bundleID, appName) = item.removal {
                Button("Open \(appName)") { Actions.openApp(bundleID) }
                    .buttonStyle(GradientButtonStyle(colors: kind.colors))
                    .controlSize(.small)
            }
            if let url = item.url {
                Button { Actions.reveal(url) } label: { Image(systemName: "magnifyingglass") }
                    .buttonStyle(.borderless)
                    .help("Show in Finder")
                    .opacity(hover ? 1 : 0.35)
            }
        }
        .opacity(empty ? 0.55 : 1)
        .padding(.horizontal, 12)
        .padding(.vertical, 9)
        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Color.white.opacity(hover && !empty ? 0.05 : 0)))
        .contentShape(Rectangle())
        .onTapGesture { if item.canClean { store.toggle(kind, item.id) } }
        .onHover { hover = $0 }
    }
}
