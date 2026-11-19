import SwiftUI
import Charts
import PDFKit

enum SliceMode: String, CaseIterable, Identifiable {
    case category = "Category", place = "Place", sheet = "Sheet"
    var id: String { rawValue }
}

struct PieSlice: Identifiable {
    let id: String
    let label: String
    let value: Double
    let color: Color
}

private let uncategorizedKey = "uncategorized"
private let palette: [Color] = [.blue, .orange, .green, .pink, .purple, .teal, .red, .indigo, .mint, .brown, .cyan, .yellow]

private struct FlatEntry {
    let sheetID: UUID
    let sheetName: String
    let entry: Entry
}

struct PDFFile: Identifiable {
    let id = UUID()
    let url: URL
}

struct FilterItem<Key: Hashable>: Identifiable {
    let id: Key
    let label: String
    var color: Color? = nil
}

// MARK: - Main view

struct PieChartView: View {
    @EnvironmentObject private var store: Store
    @State private var mode: SliceMode = .category
    // We store what is EXCLUDED, so new sheets/categories/places are included by default.
    @State private var excludedSheets: Set<UUID> = []
    @State private var excludedCategories: Set<String> = []
    @State private var excludedPlaces: Set<String> = []
    @State private var feesOwnSlice = true
    @State private var pdfFile: PDFFile?
    @Environment(\.dismiss) private var dismiss

    // MARK: Derived data

    private var sheetItems: [FilterItem<UUID>] {
        store.sheets.map { FilterItem(id: $0.id, label: $0.name) }
    }

    private var categoryItems: [FilterItem<String>] {
        store.categories.map { FilterItem(id: $0.id.uuidString, label: $0.name, color: $0.color) }
        + [FilterItem(id: uncategorizedKey, label: "Uncategorized", color: .gray)]
    }

    private var placeItems: [FilterItem<String>] {
        let places = Set(store.sheets.filter { !excludedSheets.contains($0.id) }
            .flatMap(\.entries).map { $0.place.trimmed })
        return places.sorted { a, b in
            if a.isEmpty != b.isEmpty { return a.isEmpty }   // "—" first
            return a.localizedCaseInsensitiveCompare(b) == .orderedAscending
        }.map { FilterItem(id: $0, label: $0.isEmpty ? "—" : $0) }
    }

    private var filteredEntries: [FlatEntry] {
        store.sheets.filter { !excludedSheets.contains($0.id) }.flatMap { sheet in
            sheet.entries.compactMap { e -> FlatEntry? in
                let ck = e.categoryID?.uuidString ?? uncategorizedKey
                guard e.transferID == nil, !e.isStashMove, !excludedCategories.contains(ck), !excludedPlaces.contains(e.place.trimmed) else { return nil }
                return FlatEntry(sheetID: sheet.id, sheetName: sheet.name, entry: e)
            }
        }
    }

    private var slices: [PieSlice] {
        var totals: [String: (label: String, value: Double, color: Color?)] = [:]
        let feeColor: Color? = .orange
        let vals = store.valuations()   // foreign-currency sheets, valued first in, first out
        for row in filteredEntries {
            let e = row.entry
            let key: String, label: String, color: Color?
            switch mode {
            case .category:
                let c = store.category(e.categoryID)
                key = c?.id.uuidString ?? uncategorizedKey
                label = c?.name ?? "Uncategorized"
                color = c?.color ?? .gray
            case .place:
                let p = e.place.trimmed
                key = p; label = p.isEmpty ? "—" : p; color = nil
            case .sheet:
                key = row.sheetID.uuidString; label = row.sheetName; color = nil
            }
            let feePart = store.feePortion(e, in: row.sheetID, vals)
            let amt = store.homeAmount(e, row.sheetID, vals)
            if feesOwnSlice && feePart > 0 {
                // Attached fees and charge entries are pulled out of their slice into one "Fees" slice.
                let rest = store.isFeeEntry(e) ? 0 : amt
                if rest != 0 { totals[key, default: (label, 0, color)].value += rest }
                totals["fees-slice", default: ("Fees", 0, feeColor)].value += feePart
            } else {
                totals[key, default: (label, 0, color)].value += amt + store.homeFee(e, row.sheetID, vals)
            }
        }
        // Pie charts can only show positive values.
        let positive = totals.values.filter { $0.value > 0 }.sorted { $0.value > $1.value }
        return positive.enumerated().map { i, t in
            PieSlice(id: t.label, label: t.label, value: t.value, color: t.color ?? palette[i % palette.count])
        }
    }

    private var feeTotal: Double {
        let vals = store.valuations()
        return filteredEntries.reduce(0) { $0 + store.feePortion($1.entry, in: $1.sheetID, vals) }
    }

    /// "Fees: K 12.00 (3.4% of spending)": attached fees plus charge entries, against the charted total.
    private var feeLine: String? {
        guard feeTotal > 0.004 else { return nil }
        let pct = total > 0
            ? " (" + (feeTotal / total).formatted(.percent.precision(.fractionLength(1))) + " of spending)" : ""
        return "Fees: " + store.money(feeTotal) + pct
    }

    private var total: Double { slices.reduce(0) { $0 + $1.value } }

    // MARK: Body

    var body: some View {
        NavigationStack {
            GeometryReader { geo in
                let wide = geo.size.width >= 700
                let filterWidth = min(380, geo.size.width * 0.4)
                let side = wide
                    ? min(geo.size.width - 32 - 24 - filterWidth - 32, 440)
                    : min(geo.size.width - 64, 420)
                ScrollView {
                    if wide {
                        HStack(alignment: .top, spacing: 24) {
                            chartCard(side: max(side, 200)).frame(maxWidth: .infinity)
                            filters.frame(width: filterWidth)
                        }
                        .padding()
                    } else {
                        VStack(spacing: 16) {
                            chartCard(side: max(side, 200))
                            filters
                        }
                        .padding()
                    }
                }
            }
            .background(Theme.background)
            .themedNav("Pie Chart")
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
            }
            .sheet(item: $pdfFile) { PDFPreviewSheet(file: $0) }
        }
    }

    private func chartCard(side: CGFloat) -> some View {
        VStack(spacing: 16) {
            Picker("Slice by", selection: $mode) {
                ForEach(SliceMode.allCases) { Text($0.rawValue).tag($0) }
            }
            .pickerStyle(.segmented)

            Toggle("Show fees as own slice", isOn: $feesOwnSlice).font(.subheadline)

            if slices.isEmpty {
                ContentUnavailableView("Nothing to chart", systemImage: "chart.pie",
                                       description: Text("Select sheets, categories and places that have positive entries."))
                    .frame(minHeight: 240)
            } else {
                PieGraphic(slices: slices, totalText: store.money(total))
                    .frame(width: side, height: side)
                    .frame(maxWidth: .infinity)
                legend
                if let feeLine { Text(feeLine).font(.subheadline.weight(.semibold)).frame(maxWidth: .infinity, alignment: .leading) }
            }

            Button { generatePDF() } label: {
                Label("Generate PDF Report", systemImage: "doc.richtext").frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
            .tint(Theme.sheetTint)
            .disabled(slices.isEmpty)
        }
        .padding()
        .background(RoundedRectangle(cornerRadius: 24, style: .continuous).fill(Theme.card))
    }

    private var legend: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 220), spacing: 8, alignment: .top)], spacing: 8) {
            ForEach(slices) { s in
                HStack(spacing: 8) {
                    Circle().fill(s.color).frame(width: 12, height: 12)
                    Text(s.label).lineLimit(2)
                    Spacer(minLength: 4)
                    VStack(alignment: .trailing, spacing: 0) {
                        Text(store.money(s.value)).font(.subheadline.monospacedDigit()).lineLimit(1).minimumScaleFactor(0.7)
                        Text((s.value / total).formatted(.percent.precision(.fractionLength(1))))
                            .font(.caption).foregroundStyle(.secondary)
                    }
                }
            }
        }
    }

    private var filters: some View {
        VStack(spacing: 12) {
            FilterSection(title: "Cost Sheets", items: sheetItems, excluded: $excludedSheets)
            FilterSection(title: "Categories", items: categoryItems, excluded: $excludedCategories)
            FilterSection(title: "Places", items: placeItems, excluded: $excludedPlaces)
        }
    }

    // MARK: PDF

    private func summary<K>(_ items: [FilterItem<K>], excluded: Set<K>) -> String {
        let included = items.filter { !excluded.contains($0.id) }.map(\.label)
        if included.count == items.count { return "All (\(items.count))" }
        if included.isEmpty { return "None" }
        return included.joined(separator: ", ")
    }

    private func generatePDF() {
        let report = ReportView(
            mode: mode,
            slices: slices,
            currencyCode: store.currencyCode,
            filterLines: [
                "Cost sheets: " + summary(sheetItems, excluded: excludedSheets),
                "Categories: " + summary(categoryItems, excluded: excludedCategories),
                "Places: " + summary(placeItems, excluded: excludedPlaces)
            ],
            feeLine: feeLine,
            date: .now
        )
        let renderer = ImageRenderer(content: report)
        renderer.proposedSize = ProposedViewSize(ReportView.pageSize)
        let name = "Cost Report \(Date.now.formatted(.iso8601.year().month().day())).pdf"
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(name)
        var ok = false
        renderer.render { size, draw in
            var box = CGRect(origin: .zero, size: size)
            guard let ctx = CGContext(url as CFURL, mediaBox: &box, nil) else { return }
            ctx.beginPDFPage(nil)
            draw(ctx)
            ctx.endPDFPage()
            ctx.closePDF()
            ok = true
        }
        if ok { pdfFile = PDFFile(url: url) }
    }
}

// MARK: - Pie graphic (shared by screen and PDF)

struct PieGraphic: View {
    let slices: [PieSlice]
    let totalText: String

    var body: some View {
        Chart(slices) { s in
            SectorMark(angle: .value("Amount", s.value), innerRadius: .ratio(0.58), angularInset: 1.5)
                .cornerRadius(4)
                .foregroundStyle(s.color)
        }
        .chartLegend(.hidden)
        .overlay {
            GeometryReader { g in
                VStack(spacing: 2) {
                    Text("Total").font(.caption).foregroundStyle(.secondary)
                    Text(totalText)
                        .font(.title3.bold().monospacedDigit())
                        .lineLimit(1).minimumScaleFactor(0.4)
                }
                .frame(width: g.size.width * 0.42)
                .position(x: g.size.width / 2, y: g.size.height / 2)
            }
        }
    }
}

// MARK: - Filter section

struct FilterSection<Key: Hashable>: View {
    let title: String
    let items: [FilterItem<Key>]
    @Binding var excluded: Set<Key>
    @State private var expanded = false

    private var includedCount: Int { items.filter { !excluded.contains($0.id) }.count }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Button { withAnimation { expanded.toggle() } } label: {
                HStack {
                    Text(title).font(.headline)
                    Spacer()
                    Text("\(includedCount)/\(items.count)").foregroundStyle(.secondary).monospacedDigit()
                    Image(systemName: "chevron.right")
                        .rotationEffect(.degrees(expanded ? 90 : 0))
                        .foregroundStyle(.secondary)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            if expanded {
                HStack {
                    Button("Select All") { excluded.subtract(items.map(\.id)) }
                    Button("Clear") { excluded.formUnion(items.map(\.id)) }
                }
                .buttonStyle(.bordered).controlSize(.small)

                if items.isEmpty {
                    Text("Nothing here yet.").font(.subheadline).foregroundStyle(.secondary)
                }
                ForEach(items) { item in
                    Toggle(isOn: binding(for: item.id)) {
                        HStack(spacing: 8) {
                            if let c = item.color { Circle().fill(c).frame(width: 10, height: 10) }
                            Text(item.label).lineLimit(2)
                        }
                    }
                }
            }
        }
        .padding()
        .background(RoundedRectangle(cornerRadius: 24, style: .continuous).fill(Theme.card))
    }

    private func binding(for key: Key) -> Binding<Bool> {
        Binding(get: { !excluded.contains(key) },
                set: { on in if on { excluded.remove(key) } else { excluded.insert(key) } })
    }
}

// MARK: - PDF report (A4)

struct ReportView: View {
    static let pageSize = CGSize(width: 595, height: 842)
    private let maxRows = 14

    let mode: SliceMode
    let slices: [PieSlice]
    let currencyCode: String
    let filterLines: [String]
    let feeLine: String?
    let date: Date

    private var total: Double { slices.reduce(0) { $0 + $1.value } }
    private func money(_ v: Double) -> String { Store.money(v, code: currencyCode) }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            VStack(alignment: .leading, spacing: 4) {
                Text("Cost Report").font(.system(size: 28, weight: .bold))
                Text("Breakdown by \(mode.rawValue.lowercased()) · \(date.formatted(date: .long, time: .omitted))")
                    .font(.system(size: 12)).foregroundStyle(Color.gray)
            }

            PieGraphic(slices: slices, totalText: money(total))
                .frame(width: 290, height: 290)
                .frame(maxWidth: .infinity)

            VStack(spacing: 6) {
                ForEach(slices.prefix(maxRows)) { s in
                    HStack(spacing: 8) {
                        Circle().fill(s.color).frame(width: 10, height: 10)
                        Text(s.label).font(.system(size: 12)).lineLimit(1)
                        Spacer()
                        Text(money(s.value)).font(.system(size: 12).monospacedDigit())
                        Text((s.value / total).formatted(.percent.precision(.fractionLength(1))))
                            .font(.system(size: 12).monospacedDigit())
                            .foregroundStyle(Color.gray)
                            .frame(width: 52, alignment: .trailing)
                    }
                }
                if slices.count > maxRows {
                    let rest = slices.dropFirst(maxRows).reduce(0) { $0 + $1.value }
                    HStack {
                        Text("+ \(slices.count - maxRows) more").font(.system(size: 12)).foregroundStyle(Color.gray)
                        Spacer()
                        Text(money(rest)).font(.system(size: 12).monospacedDigit())
                    }
                }
                Divider()
                HStack {
                    Text("Total").font(.system(size: 13, weight: .bold))
                    Spacer()
                    Text(money(total)).font(.system(size: 13, weight: .bold).monospacedDigit())
                }
            }

            if let feeLine { Text(feeLine).font(.system(size: 12, weight: .semibold)) }

            Spacer(minLength: 0)

            VStack(alignment: .leading, spacing: 3) {
                Text("Included in this report").font(.system(size: 10, weight: .semibold))
                ForEach(filterLines, id: \.self) { line in
                    Text(line).font(.system(size: 9)).foregroundStyle(Color.gray).lineLimit(3)
                }
                Text("Only categories/places/sheets with a positive total are charted.")
                    .font(.system(size: 9)).foregroundStyle(Color.gray)
            }
        }
        .padding(40)
        .frame(width: Self.pageSize.width, height: Self.pageSize.height, alignment: .topLeading)
        .background(Color.white)
        .foregroundStyle(Color.black)
        .environment(\.colorScheme, .light)
    }
}

// MARK: - PDF preview

struct PDFKitView: UIViewRepresentable {
    let url: URL
    func makeUIView(context: Context) -> PDFView {
        let v = PDFView()
        v.autoScales = true
        v.document = PDFDocument(url: url)
        return v
    }
    func updateUIView(_ uiView: PDFView, context: Context) {}
}

struct PDFPreviewSheet: View {
    @Environment(\.dismiss) private var dismiss
    let file: PDFFile

    var body: some View {
        NavigationStack {
            PDFKitView(url: file.url)
                .ignoresSafeArea(edges: .bottom)
                .themedNav("Report")
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) { Button("Done") { dismiss() } }
                    ToolbarItem(placement: .primaryAction) { ShareLink(item: file.url) }
                }
        }
    }
}
