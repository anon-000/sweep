import SwiftUI

private struct Segment: Identifiable {
    let id: String
    let name: String
    let size: Int64
    let color: Color
    let url: URL?
}

struct DashboardView: View {
    @EnvironmentObject var store: Store

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                header
                if store.showAccessBanner { PermissionBanner() }
                HStack(alignment: .top, spacing: 18) {
                    gaugeCard.frame(width: 330)
                    VStack(spacing: 14) {
                        HStack(spacing: 14) {
                            StatTile(title: "Used", value: formatBytes(store.disk.used), symbol: "chart.pie.fill",
                                     color: Theme.violet, caption: "\(Int(store.disk.fraction * 100))% of your disk")
                            StatTile(title: "Available", value: formatBytes(store.disk.available), symbol: "checkmark.circle.fill",
                                     color: Color(hex: 0x34D399),
                                     caption: store.disk.purgeable > 500_000_000 ? "incl. \(formatBytes(store.disk.purgeable)) purgeable" : "ready to use")
                        }
                        HStack(spacing: 14) {
                            StatTile(title: "Safe to clean", value: tileValue(store.safeTotal),
                                     symbol: "sparkles", color: Theme.cyan,
                                     caption: store.scanning ? "adding up so far…" : "caches and logs")
                            StatTile(title: "Worth reviewing", value: tileValue(store.reviewTotal),
                                     symbol: "eye.fill", color: Color(hex: 0xFBBF24),
                                     caption: store.scanning ? "adding up so far…" : "Docker, downloads, big files…")
                        }
                        if store.scanning {
                            progressCard
                        } else if let note = store.updateNote {
                            noteCard(note)
                        } else if store.lastScan == nil {
                            hintCard
                        }
                    }
                }
                breakdownCard
                if store.lastScan != nil || store.scanning {
                    Text("Cleanup opportunities").font(.title3.weight(.semibold)).padding(.top, 4)
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 220), spacing: 16)], spacing: 16) {
                        ForEach(sortedKinds) { k in
                            CategoryCard(kind: k)
                                .onTapGesture { store.route = .category(k) }
                        }
                    }
                }
            }
            .padding(28)
        }
    }

    /// "—" until there's something to show, so a scan in progress never claims "0 KB".
    private func tileValue(_ bytes: Int64) -> String {
        if store.scanning && bytes == 0 { return "—" }
        if !store.scanning && store.lastScan == nil { return "—" }
        return formatBytes(bytes)
    }

    private var sortedKinds: [CategoryKind] {
        CategoryKind.allCases.sorted { (store.results[$0]?.total ?? -1) > (store.results[$1]?.total ?? -1) }
    }

    private var header: some View {
        HStack(alignment: .center) {
            VStack(alignment: .leading, spacing: 4) {
                Text("Storage Overview").font(.system(size: 30, weight: .bold))
                Group {
                    if store.scanning {
                        Text("Scanning your Mac. Results appear as each check finishes")
                    } else if let d = store.lastScan {
                        Text("Last scanned \(d.formatted(.relative(presentation: .named)))")
                    } else {
                        Text("Run a scan to find out what's filling up your Mac")
                    }
                }
                .foregroundStyle(.secondary)
            }
            Spacer()
            ScanButton()
        }
    }

    private var gaugeCard: some View {
        GlassCard(padding: 26) {
            VStack(spacing: 18) {
                ZStack {
                    RingGauge(fraction: store.disk.fraction)
                    VStack(spacing: 2) {
                        Text(formatBytes(store.disk.available))
                            .font(.system(size: 32, weight: .bold, design: .rounded))
                            .foregroundStyle(Theme.accentGradient)
                        Text("available").font(.callout).foregroundStyle(.secondary)
                        Text("of \(formatBytes(store.disk.total))").font(.caption).foregroundStyle(.tertiary)
                    }
                }
                .frame(width: 220, height: 220)
                Text(healthText).font(.callout.weight(.medium)).foregroundStyle(healthColor)
            }
            .frame(maxWidth: .infinity)
        }
    }

    private var healthText: String {
        switch store.disk.fraction {
        case ..<0.75: "Plenty of room"
        case ..<0.9: "Getting full"
        default: "Almost full: time to clean up"
        }
    }

    private var healthColor: Color {
        switch store.disk.fraction {
        case ..<0.75: Color(hex: 0x34D399)
        case ..<0.9: Color(hex: 0xFBBF24)
        default: Color(hex: 0xF87171)
        }
    }

    private var progressCard: some View {
        GlassCard(padding: 16) {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Text(store.scanStatus).font(.callout)
                    Spacer()
                    Text("\(Int(store.scanProgress * 100))%").font(.callout.monospacedDigit()).foregroundStyle(.secondary)
                }
                ProgressView(value: store.scanProgress).tint(Theme.violet)
            }
        }
    }

    private var hintCard: some View {
        GlassCard(padding: 16) {
            Label("Scanning reads folder sizes only. Nothing is deleted until you choose what to clean.",
                  systemImage: "info.circle.fill")
                .font(.callout).foregroundStyle(.secondary)
        }
    }

    private func noteCard(_ note: String) -> some View {
        GlassCard(padding: 16) {
            Label { Text(note).font(.callout).fixedSize(horizontal: false, vertical: true) } icon: {
                Image(systemName: "arrow.down.app.fill").foregroundStyle(Theme.cyan)
            }
        }
    }

    // MARK: Breakdown

    private var segments: [Segment] {
        guard !store.breakdown.isEmpty else { return [] }
        let top = store.breakdown.prefix(7)
        var out = top.enumerated().map { i, e in
            Segment(id: e.url.path, name: e.name, size: e.size, color: Theme.palette[i % Theme.palette.count], url: e.url)
        }
        let homeTotal = store.breakdown.reduce(0) { $0 + $1.size }
        let rest = homeTotal - top.reduce(0) { $0 + $1.size }
        if rest > 0 { out.append(Segment(id: "other", name: "Other in home", size: rest, color: Color(hex: 0x64748B), url: FS.home)) }
        let system = store.disk.used - homeTotal
        if system > 0 { out.append(Segment(id: "system", name: "macOS & system", size: system, color: Color(hex: 0x334155), url: nil)) }
        return out
    }

    private var breakdownCard: some View {
        GlassCard {
            VStack(alignment: .leading, spacing: 16) {
                HStack {
                    Text("Where your space goes").font(.headline)
                    Spacer()
                    if segments.isEmpty {
                        Text(store.scanning ? "Mapping…" : "Scan to see the breakdown").font(.caption).foregroundStyle(.secondary)
                    } else {
                        Text("Click a folder to explore it").font(.caption).foregroundStyle(.secondary)
                    }
                }
                StackedBar(segments: segments, total: store.disk.total, used: store.disk.used)
                if !segments.isEmpty {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 190), alignment: .leading)], alignment: .leading, spacing: 10) {
                        ForEach(segments) { s in
                            Button {
                                if let u = s.url { store.openMap(u) }
                            } label: {
                                HStack(spacing: 8) {
                                    Circle().fill(s.color).frame(width: 9, height: 9)
                                    Text(s.name).lineLimit(1)
                                    Spacer(minLength: 4)
                                    Text(formatBytes(s.size)).monospacedDigit().foregroundStyle(.secondary)
                                }
                                .font(.callout)
                                .padding(.trailing, 14)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .disabled(s.url == nil)
                        }
                    }
                }
            }
        }
    }
}

private struct StackedBar: View {
    let segments: [Segment]
    let total: Int64
    let used: Int64

    var body: some View {
        GeometryReader { g in
            let width = g.size.width
            HStack(spacing: 2) {
                if segments.isEmpty {
                    Rectangle().fill(Theme.accentGradient)
                        .frame(width: width * CGFloat(used) / CGFloat(max(total, 1)))
                } else {
                    ForEach(segments) { s in
                        Rectangle().fill(s.color)
                            .frame(width: max(2, (width - CGFloat(segments.count) * 2) * CGFloat(s.size) / CGFloat(max(total, 1))))
                            .help("\(s.name): \(formatBytes(s.size))")
                    }
                }
                Spacer(minLength: 0)
            }
        }
        .frame(height: 20)
        .background(Color.white.opacity(0.06))
        .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
    }
}

struct StatTile: View {
    let title: String
    let value: String
    let symbol: String
    let color: Color
    var caption: String? = nil

    var body: some View {
        GlassCard(padding: 16) {
            HStack(spacing: 12) {
                Image(systemName: symbol)
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(color)
                    .frame(width: 38, height: 38)
                    .background(Circle().fill(color.opacity(0.15)))
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(.caption).foregroundStyle(.secondary)
                    Text(value).font(.system(size: 21, weight: .bold, design: .rounded)).contentTransition(.numericText())
                    if let caption { Text(caption).font(.caption2).foregroundStyle(.tertiary).lineLimit(1) }
                }
            }
        }
    }
}

struct CategoryCard: View {
    let kind: CategoryKind
    @EnvironmentObject var store: Store
    @State private var hover = false

    var body: some View {
        let r = store.results[kind]
        GlassCard(padding: 16) {
            VStack(alignment: .leading, spacing: 12) {
                HStack(alignment: .top) {
                    IconBadge(symbol: kind.symbol, colors: kind.colors, size: 38)
                    Spacer()
                    SafetyBadge(safety: kind.safety, compact: true)
                }
                VStack(alignment: .leading, spacing: 3) {
                    Text(kind.title).font(.headline)
                    Text(subtitle(r)).font(.caption).foregroundStyle(.secondary)
                }
                HStack {
                    if r == nil && store.scanning {
                        ProgressView().controlSize(.small)
                    } else {
                        Text(r.map { formatBytes($0.total) } ?? "—")
                            .font(.system(size: 26, weight: .bold, design: .rounded))
                            .foregroundStyle(LinearGradient(colors: kind.colors, startPoint: .leading, endPoint: .trailing))
                    }
                    Spacer()
                    Image(systemName: "chevron.right").foregroundStyle(.tertiary).opacity(hover ? 1 : 0)
                }
                .frame(height: 32)
            }
        }
        .overlay(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .strokeBorder(LinearGradient(colors: kind.colors, startPoint: .topLeading, endPoint: .bottomTrailing), lineWidth: 1.5)
                .opacity(hover ? 0.8 : 0)
        )
        .scaleEffect(hover ? 1.02 : 1)
        .animation(.spring(duration: 0.25), value: hover)
        .contentShape(Rectangle())
        .onHover { hover = $0 }
    }

    private func subtitle(_ r: CategoryResult?) -> String {
        guard let r else { return store.scanning ? "Scanning…" : "Not scanned yet" }
        if r.items.isEmpty { return "Nothing found" }
        return "\(r.items.count) item\(r.items.count == 1 ? "" : "s")"
    }
}
