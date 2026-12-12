import SwiftUI
import AppKit

private let byteFormatter: ByteCountFormatter = {
    let f = ByteCountFormatter()
    f.countStyle = .file
    f.allowsNonnumericFormatting = false   // "0 KB", not "Zero KB"
    f.allowedUnits = [.useKB, .useMB, .useGB, .useTB]
    return f
}()

func formatBytes(_ n: Int64) -> String { byteFormatter.string(fromByteCount: n) }

extension Color {
    init(hex: UInt32, opacity: Double = 1) {
        self.init(.sRGB,
                  red: Double((hex >> 16) & 0xFF) / 255,
                  green: Double((hex >> 8) & 0xFF) / 255,
                  blue: Double(hex & 0xFF) / 255,
                  opacity: opacity)
    }
}

enum Theme {
    static let cyan = Color(hex: 0x22D3EE)
    static let violet = Color(hex: 0x8B5CF6)
    static let pink = Color(hex: 0xEC4899)
    static let accent = [cyan, violet, pink]
    static var accentGradient: LinearGradient {
        LinearGradient(colors: accent, startPoint: .leading, endPoint: .trailing)
    }
    static let palette: [Color] = [
        Color(hex: 0x22D3EE), Color(hex: 0x8B5CF6), Color(hex: 0xEC4899), Color(hex: 0xF59E0B),
        Color(hex: 0x10B981), Color(hex: 0x3B82F6), Color(hex: 0xF43F5E), Color(hex: 0xA3E635),
    ]
}

struct AppBackground: View {
    var body: some View {
        ZStack {
            LinearGradient(colors: [Color(hex: 0x0A0C18), Color(hex: 0x140F26)], startPoint: .top, endPoint: .bottom)
            RadialGradient(colors: [Theme.violet.opacity(0.22), .clear], center: .topTrailing, startRadius: 0, endRadius: 650)
            RadialGradient(colors: [Theme.cyan.opacity(0.12), .clear], center: .bottomLeading, startRadius: 0, endRadius: 550)
        }
        .ignoresSafeArea()
    }
}

struct GlassCard<Content: View>: View {
    var padding: CGFloat = 20
    @ViewBuilder var content: Content

    var body: some View {
        content
            .padding(padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(Color.white.opacity(0.045)))
            .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(Color.white.opacity(0.08)))
    }
}

struct IconBadge: View {
    let symbol: String
    let colors: [Color]
    var size: CGFloat = 40

    var body: some View {
        RoundedRectangle(cornerRadius: size * 0.28, style: .continuous)
            .fill(LinearGradient(colors: colors, startPoint: .topLeading, endPoint: .bottomTrailing))
            .frame(width: size, height: size)
            .overlay(
                Image(systemName: symbol)
                    .font(.system(size: size * 0.46, weight: .semibold))
                    .foregroundStyle(.white)
            )
            .shadow(color: (colors.last ?? .clear).opacity(size > 30 ? 0.45 : 0), radius: 8, y: 3)
    }
}

struct SafetyBadge: View {
    let safety: Safety
    var compact = false

    var body: some View {
        HStack(spacing: 5) {
            Image(systemName: safety.symbol)
            if !compact { Text(safety.label) }
        }
        .font(.system(size: 11, weight: .semibold))
        .foregroundStyle(safety.color)
        .padding(.horizontal, compact ? 7 : 9)
        .padding(.vertical, 4)
        .background(Capsule().fill(safety.color.opacity(0.14)))
        .help(safety.label)
    }
}

struct SizeBar: View {
    let fraction: Double
    let colors: [Color]

    var body: some View {
        GeometryReader { g in
            ZStack(alignment: .leading) {
                Capsule().fill(Color.white.opacity(0.06))
                Capsule()
                    .fill(LinearGradient(colors: colors, startPoint: .leading, endPoint: .trailing))
                    .frame(width: max(4, g.size.width * min(max(fraction, 0), 1)))
            }
        }
        .frame(height: 6)
    }
}

struct RingGauge: View {
    let fraction: Double
    var lineWidth: CGFloat = 22
    @State private var shown = 0.0

    var body: some View {
        ZStack {
            Circle().stroke(Color.white.opacity(0.07), lineWidth: lineWidth)
            Circle()
                .trim(from: 0, to: shown)
                .stroke(AngularGradient(colors: [Theme.cyan, Theme.violet, Theme.pink, Theme.cyan], center: .center),
                        style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
                .rotationEffect(.degrees(-90))
                .shadow(color: Theme.violet.opacity(0.6), radius: 14)
        }
        .onAppear { withAnimation(.easeOut(duration: 1.2)) { shown = fraction } }
        .onChange(of: fraction) { _, new in withAnimation(.easeOut(duration: 0.8)) { shown = new } }
    }
}

struct GradientButtonStyle: ButtonStyle {
    var colors: [Color] = Theme.accent

    func makeBody(configuration: Configuration) -> some View {
        StyledLabel(configuration: configuration, colors: colors)
    }

    private struct StyledLabel: View {
        let configuration: ButtonStyleConfiguration
        let colors: [Color]
        @Environment(\.isEnabled) private var isEnabled
        @State private var hover = false

        var body: some View {
            configuration.label.lineLimit(1).fixedSize()
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(.white)
                .padding(.horizontal, 16)
                .padding(.vertical, 9)
                .background(Capsule().fill(LinearGradient(colors: colors, startPoint: .leading, endPoint: .trailing)))
                .overlay(Capsule().strokeBorder(Color.white.opacity(0.2)))
                .shadow(color: (colors.last ?? .clear).opacity(hover && isEnabled ? 0.6 : 0.25), radius: hover ? 12 : 6)
                .opacity(isEnabled ? (configuration.isPressed ? 0.8 : 1) : 0.35)
                .scaleEffect(configuration.isPressed ? 0.97 : (hover && isEnabled ? 1.03 : 1))
                .animation(.spring(duration: 0.25), value: hover)
                .onHover { hover = $0 }
        }
    }
}

struct ScanButton: View {
    @EnvironmentObject var store: Store

    var body: some View {
        Button {
            Task { await store.scanAll() }
        } label: {
            HStack(spacing: 8) {
                if store.scanning {
                    ProgressView().controlSize(.small)
                    Text("Scanning…")
                } else {
                    Image(systemName: "sparkles")
                    Text(store.lastScan == nil ? "Scan Now" : "Scan Again")
                }
            }
            .font(.system(size: 15, weight: .semibold))
            .padding(.horizontal, 6)
            .padding(.vertical, 3)
        }
        .buttonStyle(GradientButtonStyle())
        .disabled(store.scanning)
        .help("Scan your disk (⌘R)")
    }
}

struct FileIcon: View {
    let url: URL?
    var fallback: String = "doc"
    var size: CGFloat = 28

    var body: some View {
        Group {
            if let url, FileManager.default.fileExists(atPath: url.path) {
                Image(nsImage: NSWorkspace.shared.icon(forFile: url.path)).resizable()
            } else {
                Image(systemName: fallback).resizable().scaledToFit().padding(5).foregroundStyle(.secondary)
            }
        }
        .frame(width: size, height: size)
    }
}

struct ToastView: View {
    let text: String

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "checkmark.circle.fill").foregroundStyle(Color(hex: 0x34D399))
            Text(text).font(.callout).lineLimit(3)
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 12)
        .background(.ultraThinMaterial, in: Capsule())
        .overlay(Capsule().strokeBorder(Color.white.opacity(0.12)))
        .shadow(color: .black.opacity(0.4), radius: 20, y: 8)
        .frame(maxWidth: 640)
    }
}

struct PermissionBanner: View {
    @Environment(\.openSettings) private var openSettings

    var body: some View {
        GlassCard(padding: 16) {
            HStack(spacing: 14) {
                Image(systemName: "lock.shield.fill").font(.title2).foregroundStyle(.orange)
                VStack(alignment: .leading, spacing: 3) {
                    Text("Sweep can't see your whole disk").font(.headline)
                    Text("Without Full Disk Access, the Trash and some apps' data (like Docker and chat apps) stay hidden, so results show less than is really there.")
                        .font(.callout).foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer()
                Button("Fix Access…") { openSettings() }
                    .buttonStyle(GradientButtonStyle(colors: [Color(hex: 0xFBBF24), Color(hex: 0xF97316)]))
                    .help("Open Access & Status (⌘,)")
            }
        }
    }
}

struct PageHeader<Trailing: View>: View {
    let symbol: String
    let colors: [Color]
    let title: String
    let subtitle: String
    @ViewBuilder var trailing: Trailing

    var body: some View {
        HStack(alignment: .center, spacing: 16) {
            IconBadge(symbol: symbol, colors: colors, size: 56)
            VStack(alignment: .leading, spacing: 4) {
                Text(title).font(.system(size: 28, weight: .bold))
                Text(subtitle).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 16)
            trailing
        }
    }
}
