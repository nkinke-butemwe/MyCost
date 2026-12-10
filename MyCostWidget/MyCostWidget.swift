import WidgetKit
import SwiftUI

// Widget target ONLY. Replace the file Xcode generated with this one.
// (WidgetShared.swift must also be ticked for the widget target.)

struct MyCostTimelineEntry: TimelineEntry {
    let date: Date
    let snap: WidgetSnapshot?
}

struct MyCostProvider: TimelineProvider {
    private static let sample = WidgetSnapshot(
        totalBalance: 1250, totalBalanceText: "K1,250.00", monthSpentText: "K430.00",
        monthName: "Month", spentTrend: 0.12, ribbonHex: nil,
        sheets: [.init(id: UUID(), name: "Cash", balance: 300, balanceText: "K300.00"),
                 .init(id: UUID(), name: "Bank", balance: 950, balanceText: "K950.00")],
        updated: .now)

    func placeholder(in context: Context) -> MyCostTimelineEntry { .init(date: .now, snap: Self.sample) }
    func getSnapshot(in context: Context, completion: @escaping (MyCostTimelineEntry) -> Void) {
        completion(.init(date: .now, snap: context.isPreview ? Self.sample : WidgetSnapshot.load()))
    }
    func getTimeline(in context: Context, completion: @escaping (Timeline<MyCostTimelineEntry>) -> Void) {
        let e = MyCostTimelineEntry(date: .now, snap: WidgetSnapshot.load())
        // The app also forces a reload on every change; this is only a fallback.
        completion(Timeline(entries: [e], policy: .after(.now.addingTimeInterval(1800))))
    }
}

/// The app's own background colours (Theme.background): off-white in light mode, dark slate in dark mode.
enum WidgetTheme {
    static func background(_ scheme: ColorScheme) -> Color {
        scheme == .dark ? Color(widgetHex: "151C20") : Color(widgetHex: "F2F2F7")
    }
}

/// The MyCost ring, drawn in code so the widget needs no extra image asset.
struct MyCostMark: View {
    var body: some View {
        GeometryReader { g in
            let w = g.size.width * 0.26
            ZStack {
                arc(0.54, 0.995, "F545C0", w)
                arc(0.285, 0.48, "F9A98B", w)
                arc(0.075, 0.23, "A23DF7", w)
            }
        }
    }
    private func arc(_ a: CGFloat, _ b: CGFloat, _ hex: String, _ w: CGFloat) -> some View {
        Circle().trim(from: a, to: b)
            .stroke(Color(widgetHex: hex), style: StrokeStyle(lineWidth: w, lineCap: .round))
            .padding(w / 2)
    }
}

struct MyCostWidgetView: View {
    let entry: MyCostTimelineEntry
    @Environment(\.widgetFamily) private var family
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        Group {
            if let s = entry.snap {
                switch family {
                case .accessoryRectangular: lockScreen(s)
                case .systemMedium: medium(s)
                default: small(s)
                }
            } else {
                Text("Open MyCost once to load your data.")
                    .font(.footnote).multilineTextAlignment(.center)
            }
        }
        .containerBackground(for: .widget) { WidgetTheme.background(scheme) }
    }

    // MARK: Left side: logo, total balance (hero), spent this month + trend

    private func hero(_ s: WidgetSnapshot, big: Bool) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 6) {
                MyCostMark().frame(width: 20, height: 20)
                Text("MyCost").font(.caption.weight(.semibold))
            }
            Spacer(minLength: 4)
            Text("Total balance")
                .font(.system(size: 9, weight: .medium)).textCase(.uppercase).tracking(0.8)
                .foregroundStyle(.secondary).lineLimit(1)
            Text(s.totalBalanceText)
                .font(.system(size: big ? 34 : 28, weight: .bold, design: .rounded))
                .minimumScaleFactor(0.6).lineLimit(1)
            Spacer(minLength: 4)
            Text("Spent in \(s.monthName)")
                .font(.system(size: 9, weight: .medium)).textCase(.uppercase).tracking(0.8)
                .foregroundStyle(.secondary).lineLimit(1)
            Text(s.monthSpentText)
                .font(.system(size: big ? 22 : 19, weight: .semibold, design: .rounded))
                .minimumScaleFactor(0.6).lineLimit(1)
            trend(s).padding(.top, 2)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
    }

    /// Spending going down is good (green), going up is bad (red).
    @ViewBuilder private func trend(_ s: WidgetSnapshot) -> some View {
        if let t = s.spentTrend {
            let up = t > 0.005, down = t < -0.005
            let tint: Color = up ? Color(widgetHex: "E5484D") : down ? Color(widgetHex: "2EA043") : .secondary
            HStack(spacing: 3) {
                Image(systemName: up ? "arrow.up.right" : down ? "arrow.down.right" : "arrow.right")
                    .font(.system(size: 9, weight: .bold))
                Text("\(abs(t).formatted(.percent.precision(.fractionLength(0)))) vs last month")
                    .lineLimit(1).minimumScaleFactor(0.7)
            }
            .font(.caption2.weight(.semibold))
            .foregroundStyle(tint)
            .padding(.horizontal, 6).padding(.vertical, 2)
            .background(tint.opacity(0.15), in: Capsule())
        }
    }

    // MARK: Right side: key sheets with their icons

    private func sheetRow(_ line: WidgetSnapshot.SheetLine) -> some View {
        HStack(spacing: 7) {
            sheetIcon(line)
            VStack(alignment: .leading, spacing: 0) {
                Text(line.name).font(.system(size: 11)).foregroundStyle(.secondary).lineLimit(1)
                Text(line.balanceText)
                    .font(.system(size: 13, weight: .semibold)).monospacedDigit()
                    .lineLimit(1).minimumScaleFactor(0.7)
            }
            Spacer(minLength: 0)
        }
    }

    @ViewBuilder private func sheetIcon(_ line: WidgetSnapshot.SheetLine) -> some View {
        if let ui = WidgetSnapshot.iconImage(line.iconFile) {
            Image(uiImage: ui).resizable().scaledToFit().frame(width: 26, height: 26)
        } else {
            Text(String(line.name.prefix(1)).uppercased())
                .font(.system(size: 12, weight: .bold))
                .frame(width: 26, height: 26)
                .background(Color.secondary.opacity(0.2), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
        }
    }

    // MARK: Layouts

    private func small(_ s: WidgetSnapshot) -> some View { hero(s, big: false) }

    private func medium(_ s: WidgetSnapshot) -> some View {
        HStack(alignment: .center, spacing: 14) {
            hero(s, big: true).layoutPriority(1)
            VStack(spacing: 5) {
                ForEach(s.sheets.prefix(4)) { sheetRow($0) }
                if s.sheets.isEmpty { Text("No cost sheets yet").font(.caption).foregroundStyle(.secondary) }
            }
            .frame(width: 124).frame(maxHeight: .infinity, alignment: .center)
        }
    }

    private func lockScreen(_ s: WidgetSnapshot) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text("MyCost").font(.caption2.weight(.bold))
            Text(s.totalBalanceText).font(.headline).minimumScaleFactor(0.6).lineLimit(1)
            Text("Spent \(s.monthSpentText)").font(.caption2).lineLimit(1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

@main
struct MyCostWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "MyCostWidget", provider: MyCostProvider()) { MyCostWidgetView(entry: $0) }
            .configurationDisplayName("MyCost")
            .description("Total balance, this month's spending and your key sheets.")
            .supportedFamilies([.systemSmall, .systemMedium, .accessoryRectangular])
    }
}
