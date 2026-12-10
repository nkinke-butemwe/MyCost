import SwiftUI
import UIKit
import Charts

@main
struct CostTrackerApp: App {
    @StateObject private var store = Store()
    @StateObject private var extras = ExtrasStore()
    @StateObject private var backup = BackupManager()

    init() {
        // White bar buttons and back chevrons on the pink ribbon.
        UINavigationBar.appearance().tintColor = .white
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(store)
                .environmentObject(extras)
                .environmentObject(backup)
        }
    }
}

// MARK: - Tabs

enum AppTab: String, CaseIterable, Identifiable {
    case overview = "Overview", wallets = "Wallets", budget = "Budget", tools = "Tools"
    var id: String { rawValue }
    var icon: String {
        switch self {
        case .overview: "eye.fill"
        case .wallets: "wallet.pass.fill"
        case .budget: "chart.pie.fill"
        case .tools: "briefcase.fill"
        }
    }
}

struct RootView: View {
    @EnvironmentObject private var store: Store
    @EnvironmentObject private var extras: ExtrasStore
    @EnvironmentObject private var backup: BackupManager
    @Environment(\.scenePhase) private var scenePhase
    @State private var tab: AppTab = .wallets

    var body: some View {
        // Native tab bar: floating Liquid Glass on iOS 26, the classic bar on older systems.
        TabView(selection: $tab) {
            ForEach(AppTab.allCases) { t in
                content(for: t)
                    // Keep the app's normal accent inside pages; purple is only for the bar.
                    .tint(Color.accentColor)
                    .tabItem { Label(t.rawValue, systemImage: t.icon) }
                    .tag(t)
            }
        }
        .tint(Color(hex: "B26EFF"))
        .onChange(of: scenePhase) { _, phase in
            if phase != .active { store.save(); extras.save(); backup.backupIfDue(minAge: 600) }
            else { backup.backupIfDue(minAge: BackupManager.interval) }
        }
        .onAppear { backup.attach(store: store, extras: extras) }
        // A deleted sheet takes its loans with it.
        .onChange(of: store.sheets.map(\.id)) { _, _ in
            extras.dropLoans(forMissingSheetsIn: store)
        }
    }

    @ViewBuilder
    private func content(for t: AppTab) -> some View {
        switch t {
        case .overview: OverviewView()
        case .wallets: HomeView()
        case .budget: BudgetView()
        case .tools: ToolsView()
        }
    }
}

// MARK: - Page header and placeholders

struct PageHero: View {
    @EnvironmentObject private var store: Store   // redraws when the ribbon colour changes
    let title: String
    let subtitle: String
    var body: some View {
        VStack(spacing: 2) {
            Text(title)
                .font(.subheadline.weight(.bold)).textCase(.uppercase).tracking(3)
            Text(subtitle)
                .font(.caption2).textCase(.uppercase).tracking(3).opacity(0.85)
                .multilineTextAlignment(.center)
        }
        .foregroundStyle(.white)
        .padding(.horizontal, 24).padding(.top, 8).padding(.bottom, 18)
        .frame(maxWidth: .infinity)
        .background { Theme.heroGradient.ignoresSafeArea(edges: .top) }
    }
}

struct PlaceholderTabView: View {
    let title: String
    let icon: String
    var body: some View {
        VStack(spacing: 0) {
            PageHero(title: title, subtitle: "Coming soon")
            ContentUnavailableView(title, systemImage: icon,
                                   description: Text("This page is a placeholder for now."))
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .background(Theme.background.ignoresSafeArea())
    }
}

// MARK: - Overview (spending calendar and month graph)

private struct DayPoint: Identifiable {
    let id: Int
    let day: Int
    let value: Double
}

struct OverviewView: View {
    @EnvironmentObject private var store: Store
    /// Set for a single cost sheet's own overview; nil = the app-wide Overview.
    var sheetID: UUID? = nil
    @State private var monthOffset = 0
    @State private var showSheetPicker = false
    @State private var selectedDay: SelectedDay?
    private let cal = Calendar.current
    private let purple = Color(hex: "B26EFF")

    private var sheetsUsed: [CostSheet] {
        if let id = sheetID { return store.sheets.filter { $0.id == id } }
        return store.overviewSheets
    }

    // MARK: Data

    private var monthStart: Date {
        let thisMonth = cal.date(from: cal.dateComponents([.year, .month], from: .now)) ?? .now
        return cal.date(byAdding: .month, value: monthOffset, to: thisMonth) ?? thisMonth
    }
    private func daysIn(_ start: Date) -> Int { cal.range(of: .day, in: .month, for: start)?.count ?? 30 }

    /// Spending and income per day of a month for the given sheets. Transfers between sheets and loan
    /// principal movements are left out, since they are not real spending. Fees count as spending
    /// (also on income entries); stand-alone charge entries are ordinary expenses.
    private func totals(for start: Date, sheets list: [CostSheet]) -> (spent: [Double], income: [Double]) {
        let n = daysIn(start)
        var spent = [Double](repeating: 0, count: n)
        var income = [Double](repeating: 0, count: n)
        guard let end = cal.date(byAdding: .month, value: 1, to: start) else { return (spent, income) }
        let vals = store.valuations()   // foreign-currency sheets, valued first in, first out
        for s in list {
            for e in s.entries where e.transferID == nil && !e.isStashMove && e.date >= start && e.date < end {
                let d = cal.component(.day, from: e.date) - 1
                guard d >= 0, d < n else { continue }
                let amt = e.transfer == "Loan" ? 0 : store.homeAmount(e, s.id, vals)   // loan principal is not spending, its fee is
                if amt > 0 { spent[d] += amt } else { income[d] += -amt }
                let fee = store.homeFee(e, s.id, vals)
                if fee > 0 { spent[d] += fee }
            }
        }
        return (spent, income)
    }

    private func cumulative(_ a: [Double], upTo count: Int) -> [Double] {
        var run = 0.0
        return a.prefix(max(0, count)).map { run += $0; return run }
    }

    private func compact(_ v: Double) -> String {
        let sym = store.currencySymbol
        if v >= 1000 {
            let k = (v / 100).rounded() / 10
            let s = k == k.rounded() ? String(format: "%.0f", k) : String(format: "%.1f", k)
            return sym + s + "K"
        }
        return sym + String(format: "%.0f", v)
    }

    // MARK: Body

    var body: some View {
        let data = totals(for: monthStart, sheets: sheetsUsed)
        VStack(spacing: 0) {
            if sheetID == nil { PageHero(title: "Overview", subtitle: "Your spending at a glance") }
            ScrollView {
                VStack(spacing: 14) {
                    calendarCard(data.spent, data.income)
                    graphCard(totals(for: monthStart, sheets: sheetsUsed).spent)
                }
                .padding(16)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Theme.background.ignoresSafeArea())
        .sheet(isPresented: $showSheetPicker) { OverviewSheetPickerView() }
        .sheet(item: $selectedDay) { DaySummaryView(day: $0.date, sheetID: sheetID) }
    }

    // MARK: Calendar

    private func calendarCard(_ spent: [Double], _ income: [Double]) -> some View {
        let n = spent.count
        let weekday = cal.component(.weekday, from: monthStart)
        let lead = (weekday - cal.firstWeekday + 7) % 7
        let cells: [Int?] = Array(repeating: nil, count: lead) + (0..<n).map { Optional($0) }
        let symbols = cal.shortWeekdaySymbols
        let shift = cal.firstWeekday - 1
        let heads = Array(symbols[shift...] + symbols[..<shift])
        let net = zip(spent, income).map { $0 - $1 }   // positive = net spent, negative = net income
        let maxNet = max(net.max() ?? 0, 1)
        let startOfToday = cal.startOfDay(for: .now)

        return VStack(spacing: 14) {
            HStack {
                Button { withAnimation { monthOffset -= 1 } } label: {
                    Image(systemName: "chevron.left").font(.title3.weight(.semibold)).padding(8)
                }
                .accessibilityLabel("Previous month")
                Spacer()
                Text(monthStart.formatted(.dateTime.month(.wide).year()))
                    .font(.title3.weight(.semibold))
                Spacer()
                Button { withAnimation { monthOffset += 1 } } label: {
                    Image(systemName: "chevron.right").font(.title3.weight(.semibold)).padding(8)
                }
                .accessibilityLabel("Next month")
            }
            .foregroundStyle(.primary)
            .buttonStyle(.plain)

            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: 7), spacing: 6) {
                ForEach(Array(heads.enumerated()), id: \.offset) { _, h in
                    Text(h.uppercased()).font(.caption.weight(.bold)).foregroundStyle(.secondary)
                }
                ForEach(Array(cells.enumerated()), id: \.offset) { _, d in
                    if let d {
                        let date = cal.date(byAdding: .day, value: d, to: monthStart) ?? monthStart
                        dayCell(day: d + 1, date: date, net: net[d], maxNet: maxNet,
                                future: date > startOfToday, today: cal.isDateInToday(date))
                    } else {
                        Color.clear.aspectRatio(1, contentMode: .fit)
                    }
                }
            }
        }
        .padding(16)
        .background(RoundedRectangle(cornerRadius: 24, style: .continuous).fill(Theme.card))
    }

    /// One amount per day: what was spent after income is taken off. Green with + when income won.
    private func dayCell(day: Int, date: Date, net: Double, maxNet: Double, future: Bool, today: Bool) -> some View {
        let netSpent = max(net, 0)
        let isIncome = net < -0.005
        let ratio = netSpent / maxNet
        let fill: Color = future ? Color.clear
            : (netSpent > 0.005 ? purple.opacity(0.22 + 0.78 * ratio.squareRoot()) : Theme.background)
        let text: Color = future ? Color.secondary.opacity(0.6) : (netSpent > 0.005 ? Color.white : Color.primary)
        let cell = VStack(spacing: 1) {
            Text("\(day)").font(.system(size: 15, weight: today ? .bold : .regular))
            Text(isIncome ? "+" + compact(-net) : compact(netSpent))
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(isIncome && !future ? Theme.positive : text)
        }
        .lineLimit(1).minimumScaleFactor(0.5)
        .foregroundStyle(text)
        .padding(2)
        .frame(maxWidth: .infinity)
        .aspectRatio(1, contentMode: .fit)   // square: height follows the width
        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(fill))
        .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous)
            .strokeBorder(future ? Color.secondary.opacity(0.25) : Color.clear, lineWidth: 1))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Day \(day), " + (isIncome ? "net income \(store.money(-net))" : "net spent \(store.money(netSpent))"))
        return Button { selectedDay = SelectedDay(date: date) } label: { cell }
            .buttonStyle(.plain)
    }

    // MARK: Graph

    private func graphCard(_ spent: [Double]) -> some View {
        let n = spent.count
        let shown = monthOffset == 0 ? cal.component(.day, from: .now) : (monthOffset < 0 ? n : 0)
        let cum = cumulative(spent, upTo: shown).enumerated().map {
            DayPoint(id: $0.offset + 1, day: $0.offset + 1, value: $0.element)
        }
        let avg = averageSeries(n: n)
        let total = spent.reduce(0, +)
        let title = monthOffset == 0 ? "Spent this month"
            : "Spent in " + monthStart.formatted(.dateTime.month(.wide))

        return VStack(alignment: .leading, spacing: 12) {
            Text(title).font(.caption.weight(.bold)).textCase(.uppercase).tracking(2)
                .foregroundStyle(.secondary)
            Text(store.money(total))
                .font(.system(size: 36, weight: .bold, design: .rounded).monospacedDigit())
                .lineLimit(1).minimumScaleFactor(0.5)

            if sheetID == nil {
            Button { showSheetPicker = true } label: {
                HStack(spacing: 6) {
                    Image(systemName: "line.3.horizontal.decrease.circle")
                    Text(sheetSelectionLabel).lineLimit(1)
                    Image(systemName: "chevron.down").font(.caption2.weight(.bold))
                }
                .font(.subheadline.weight(.semibold))
                .padding(.horizontal, 12).padding(.vertical, 7)
                .background(Capsule().fill(Color(.tertiarySystemFill)))
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Choose sheets for the graph")
            }

            Chart {
                ForEach(avg) { p in
                    LineMark(x: .value("Day", p.day), y: .value("Amount", p.value),
                             series: .value("Series", "Average"))
                        .interpolationMethod(.monotone)
                        .foregroundStyle(Color.gray.opacity(0.7))
                        .lineStyle(StrokeStyle(lineWidth: 2, dash: [5, 4]))
                }
                ForEach(cum) { p in
                    AreaMark(x: .value("Day", p.day), y: .value("Amount", p.value),
                             series: .value("Series", "Area"))
                        .interpolationMethod(.monotone)
                        .foregroundStyle(LinearGradient(colors: [purple.opacity(0.35), purple.opacity(0.02)],
                                                        startPoint: .top, endPoint: .bottom))
                    LineMark(x: .value("Day", p.day), y: .value("Amount", p.value),
                             series: .value("Series", "This"))
                        .interpolationMethod(.monotone)
                        .foregroundStyle(purple)
                        .lineStyle(StrokeStyle(lineWidth: 3, lineCap: .round))
                }
                if let last = cum.last {
                    PointMark(x: .value("Day", last.day), y: .value("Amount", last.value))
                        .foregroundStyle(purple)
                        .symbolSize(120)
                }
            }
            .chartXScale(domain: 1...max(n, 2))
            .chartXAxis {
                AxisMarks(values: Array(stride(from: 1, through: n, by: 5))) { _ in
                    AxisValueLabel().foregroundStyle(Color.secondary)
                }
            }
            .chartYAxis(.hidden)
            .chartLegend(.hidden)
            .frame(height: 200)

            HStack(spacing: 16) {
                HStack(spacing: 6) { Circle().fill(purple).frame(width: 10, height: 10); Text("This period") }
                HStack(spacing: 6) { Circle().fill(Color.gray).frame(width: 10, height: 10); Text("Average") }
            }
            .font(.subheadline).foregroundStyle(.secondary)

            if sheetID == nil { Divider(); Text("Cost Sheets").font(.headline) }
            let own = sheetID == nil ? store.sheets.filter { !$0.isThirdParty } : []
            if own.isEmpty && sheetID == nil {
                Text("No cost sheets yet.").font(.subheadline).foregroundStyle(.secondary)
            }
            ForEach(own) { sheet in
                HStack(spacing: 6) {
                    Text(sheet.name).lineLimit(1)
                    Line()
                        .stroke(Color.secondary.opacity(0.6), style: StrokeStyle(lineWidth: 1, lineCap: .round, dash: [0.5, 5]))
                        .frame(height: 1).padding(.top, 10)
                    Text(store.money(store.balance(of: sheet), in: sheet)).monospacedDigit().lineLimit(1)
                }
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 24, style: .continuous).fill(Theme.card))
    }

    private var sheetSelectionLabel: String {
        let chosen = store.overviewSheets
        if chosen.isEmpty { return "No sheets" }
        if chosen.count == store.sheets.count { return "All sheets" }
        if chosen.count == 1 { return chosen[0].name }
        return "\(chosen.count) of \(store.sheets.count) sheets"
    }

    /// Average cumulative spending over up to three previous months that have data.
    private func averageSeries(n: Int) -> [DayPoint] {
        var curves: [[Double]] = []
        for k in 1...3 {
            guard let s = cal.date(byAdding: .month, value: -k, to: monthStart) else { continue }
            let t = totals(for: s, sheets: sheetsUsed).spent
            if t.contains(where: { $0 > 0 }) { curves.append(cumulative(t, upTo: t.count)) }
        }
        guard !curves.isEmpty, n > 0 else { return [] }
        return (1...n).map { d in
            let sum = curves.reduce(0.0) { $0 + $1[min(d, $1.count) - 1] }
            return DayPoint(id: d, day: d, value: sum / Double(curves.count))
        }
    }
}

// MARK: - Overview calendar: summary of one day

struct SelectedDay: Identifiable {
    let date: Date
    var id: Date { date }
}

/// Opened by tapping a day in the Overview calendar. Lists the same entries the calendar counts for that day
/// (the sheets chosen for the graph; transfers, loan principal and savings moves are left out), grouped by cost sheet.
struct DaySummaryView: View {
    @EnvironmentObject private var store: Store
    @Environment(\.dismiss) private var dismiss
    let day: Date
    var sheetID: UUID? = nil
    private let cal = Calendar.current

    private struct DayGroup: Identifiable {
        let sheet: CostSheet
        let entries: [Entry]
        /// In the app currency (foreign-currency sheets valued first in, first out).
        let spent: Double
        let income: Double
        let values: SheetValuation?
        var id: UUID { sheet.id }
        var net: Double { spent - income }
    }

    private func counted(_ e: Entry) -> Bool {
        e.transferID == nil && !e.isStashMove && (e.transfer != "Loan" || (e.fee ?? 0) > 0)
    }

    private var ownSheets: [CostSheet] {
        if let id = sheetID { return store.sheets.filter { $0.id == id } }
        return store.overviewSheets
    }

    private var groups: [DayGroup] {
        let vals = store.valuations()
        return ownSheets.compactMap { s -> DayGroup? in
            let es = s.entries.filter { cal.isDate($0.date, inSameDayAs: day) && counted($0) }
                .sorted { $0.date > $1.date }
            guard !es.isEmpty else { return nil }
            var spent = 0.0, income = 0.0
            for e in es {
                let a = e.transfer == "Loan" ? 0 : store.homeAmount(e, s.id, vals)
                spent += max(a, 0) + store.homeFee(e, s.id, vals)
                income += max(-a, 0)
            }
            return DayGroup(sheet: s, entries: es, spent: spent, income: income, values: vals[s.id])
        }
    }

    /// Entries of the day that the calendar does not count (transfers, loans, savings).
    private var leftOut: Int {
        ownSheets.reduce(0) { $0 + $1.entries.filter { cal.isDate($0.date, inSameDayAs: day) && !counted($0) }.count }
    }

    private var all: [Entry] { groups.flatMap(\.entries) }
    private var spent: Double { groups.reduce(0) { $0 + $1.spent } }
    private var income: Double { groups.reduce(0) { $0 + $1.income } }
    private var net: Double { spent - income }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    LabeledContent("Spent") { Text(store.money(spent)).monospacedDigit() }
                    LabeledContent("Income") {
                        Text(store.money(income)).monospacedDigit().foregroundStyle(Theme.positive)
                    }
                    LabeledContent(net >= 0 ? "Net spent" : "Net income") {
                        Text(store.money(abs(net))).font(.headline.monospacedDigit())
                            .foregroundStyle(net >= 0 ? Color.primary : Theme.positive)
                    }
                    LabeledContent("Entries", value: "\(all.count)")
                } footer: {
                    if leftOut > 0 {
                        Text("\(leftOut) transfer, loan or savings \(leftOut == 1 ? "entry is" : "entries are") not counted, as in the calendar.")
                    }
                }
                .listRowBackground(Theme.card)

                if groups.isEmpty {
                    Section { Text("No transactions on this day.").foregroundStyle(.secondary) }
                        .listRowBackground(Theme.card)
                }
                ForEach(groups) { g in
                    Section {
                        ForEach(g.entries) { e in
                            EntryRow(entry: e, noBackground: g.sheet.iconNoBackground == true,
                                     currencyCode: store.currency(of: g.sheet), homeValue: g.values?.amount[e.id])
                        }
                    } header: {
                        HStack {
                            Text(g.sheet.name).lineLimit(1)
                            Spacer(minLength: 8)
                            Text(store.money(-g.net)).monospacedDigit()
                                .foregroundStyle(g.net <= 0 ? Theme.positive : Theme.negative)
                        }
                    }
                    .listRowBackground(Theme.card)
                }
            }
            .themedNav(day.formatted(.dateTime.day().month(.abbreviated).year()))
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
            }
        }
        .presentationDetents([.medium, .large])
    }
}

// MARK: - Overview of one cost sheet

struct SheetOverviewScreen: View {
    @EnvironmentObject private var store: Store
    @Environment(\.dismiss) private var dismiss
    let sheetID: UUID

    var body: some View {
        NavigationStack {
            OverviewView(sheetID: sheetID)
                .themedNav(store.sheets.first { $0.id == sheetID }?.name ?? "Overview")
                .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
        }
    }
}

// MARK: - Overview graph: choose sheets

struct OverviewSheetPickerView: View {
    @EnvironmentObject private var store: Store
    @Environment(\.dismiss) private var dismiss

    private var selected: Set<UUID> { Set(store.overviewSheets.map(\.id)) }

    /// Back to "default" (nil) when the choice equals every own sheet, so new sheets join automatically.
    private func apply(_ ids: Set<UUID>) {
        let def = Set(store.sheets.filter { !$0.isThirdParty }.map(\.id))
        store.setOverviewSheets(ids == def ? nil : ids)
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    ForEach(store.sheets) { sheet in
                        Toggle(isOn: Binding(
                            get: { selected.contains(sheet.id) },
                            set: { on in
                                var s = selected
                                if on { s.insert(sheet.id) } else { s.remove(sheet.id) }
                                apply(s)
                            })) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(sheet.name)
                                if sheet.isThirdParty {
                                    Text("Third-party").font(.caption).foregroundStyle(.secondary)
                                }
                            }
                        }
                    }
                } header: {
                    Text("Sheets in the graph")
                } footer: {
                    Text("The calendar and the graph add up the real entries of the chosen sheets, fees and charges included. Transfers between sheets and loan principal are left out.")
                }
                .listRowBackground(Theme.card)
            }
            .themedNav("Graph Sheets")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(selected.count == store.sheets.count ? "Clear" : "Select All") {
                        apply(selected.count == store.sheets.count ? [] : Set(store.sheets.map(\.id)))
                    }
                }
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
            }
        }
        .presentationDetents([.medium, .large])
    }
}

private struct Line: Shape {
    func path(in rect: CGRect) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: 0, y: rect.midY))
        p.addLine(to: CGPoint(x: rect.maxX, y: rect.midY))
        return p
    }
}

// MARK: - Budget

private struct BudgetSlice: Identifiable {
    let id: Int
    let value: Double
    let color: Color
}

private let budgetPalette: [Color] = [
    Color(hex: "D4A843"), Color(hex: "5CB87A"), Color(hex: "6AA6E8"), Color(hex: "C77DD6"),
    Color(hex: "E8885F"), Color(hex: "4FC3C3"), Color(hex: "E0709A"), Color(hex: "A3C75A")
]

struct BudgetView: View {
    @EnvironmentObject private var store: Store
    @State private var type: EntryType = .expense
    @State private var name = ""
    @State private var amountText = ""
    @State private var error: String?
    @State private var confirmClear = false
    @FocusState private var focus: Field?
    private enum Field { case name, amount }

    private var income: Double { store.budget.filter { $0.type == .income }.reduce(0) { $0 + $1.amount } }
    private var spent: Double { store.budget.filter { $0.type == .expense }.reduce(0) { $0 + $1.amount } }
    private var left: Double { income - spent }

    private var slices: [BudgetSlice] {
        let exps = store.budget.filter { $0.type == .expense }
        var out = exps.enumerated().map {
            BudgetSlice(id: $0.offset, value: $0.element.amount,
                        color: left < 0 ? Theme.negative : budgetPalette[$0.offset % budgetPalette.count])
        }
        if left > 0 { out.append(BudgetSlice(id: -1, value: left, color: Color.gray.opacity(0.35))) }
        if out.isEmpty { out = [BudgetSlice(id: -2, value: 1, color: Color.gray.opacity(0.2))] }
        return out
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                PageHero(title: "Budget", subtitle: "Track what comes in and what goes out")
                ScrollView {
                    VStack(spacing: 14) {
                        summaryCard
                        addCard
                        entriesCard
                        if !store.budget.isEmpty {
                            Button(role: .destructive) { confirmClear = true } label: {
                                Text("Clear all").font(.headline).frame(maxWidth: .infinity).padding(.vertical, 6)
                            }
                            .buttonStyle(.bordered).controlSize(.large).tint(Theme.negative)
                        }
                    }
                    .padding(16)
                }
                .scrollDismissesKeyboard(.interactively)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Theme.background.ignoresSafeArea())
            .toolbar(.hidden, for: .navigationBar)
            .keyboardDoneToolbar()
            .alert("Clear all budget entries?", isPresented: $confirmClear) {
                Button("Clear all", role: .destructive) { store.clearBudget() }
                Button("Cancel", role: .cancel) {}
            } message: { Text("This removes every income and expense on this page.") }
        }
    }

    // MARK: Cards

    private var summaryCard: some View {
        VStack(spacing: 14) {
            Chart(slices) { s in
                SectorMark(angle: .value("Amount", s.value), innerRadius: .ratio(0.72), angularInset: 1.5)
                    .cornerRadius(4)
                    .foregroundStyle(s.color)
            }
            .chartLegend(.hidden)
            .frame(width: 240, height: 240)
            .overlay {
                VStack(spacing: 4) {
                    Text(store.money(left))
                        .font(.system(size: 28, weight: .bold, design: .rounded).monospacedDigit())
                        .foregroundStyle(left < 0 ? Theme.negative : Color.primary)
                        .lineLimit(1).minimumScaleFactor(0.4)
                    Text("left to spend").font(.footnote).foregroundStyle(.secondary)
                }
                .frame(width: 240 * 0.5)
            }
            HStack(spacing: 8) {
                pill("Income", income, Theme.positive)
                pill("Expenses", spent, Color.primary)
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity)
        .background(RoundedRectangle(cornerRadius: 24, style: .continuous).fill(Theme.card))
    }

    private func pill(_ title: String, _ value: Double, _ color: Color) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).font(.caption).foregroundStyle(.secondary)
            Text(store.money(value)).font(.headline.monospacedDigit()).foregroundStyle(color)
                .lineLimit(1).minimumScaleFactor(0.6)
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Color(.tertiarySystemFill)))
    }

    private var addCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Add entry").font(.caption.weight(.bold)).textCase(.uppercase).tracking(2)
                .foregroundStyle(.secondary)
            Picker("Type", selection: $type) {
                ForEach(EntryType.allCases) { Text($0.rawValue).tag($0) }
            }
            .pickerStyle(.segmented)
            TextField("Name (e.g. Rent, Salary)", text: $name)
                .focused($focus, equals: .name)
                .submitLabel(.next)
                .onSubmit { focus = .amount }
                .padding(14)
                .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Color(.tertiarySystemFill)))
            HStack {
                Text(store.currencySymbol).font(.title3.weight(.semibold)).foregroundStyle(Theme.sheetTint)
                TextField("0.00", text: $amountText)
                    .keyboardType(.decimalPad)
                    .font(.title3.weight(.semibold).monospacedDigit())
                    .focused($focus, equals: .amount)
            }
            .padding(14)
            .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Color(.tertiarySystemFill)))
            if let error {
                Text(error).font(.subheadline).foregroundStyle(Theme.negative)
            }
            Button(action: add) {
                Text("Add").font(.headline).frame(maxWidth: .infinity).padding(.vertical, 6)
            }
            .buttonStyle(.borderedProminent).controlSize(.large).tint(Theme.sheetTint)
        }
        .padding(16)
        .background(RoundedRectangle(cornerRadius: 24, style: .continuous).fill(Theme.card))
    }

    private var entriesCard: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("Entries").font(.caption.weight(.bold)).textCase(.uppercase).tracking(2)
                .foregroundStyle(.secondary).padding(.bottom, 6)
            if store.budget.isEmpty {
                Text("No entries yet").font(.subheadline).foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity).padding(.vertical, 6)
            }
            let expenseIDs = store.budget.filter { $0.type == .expense }.map(\.id)
            ForEach(store.budget) { item in
                let isIn = item.type == .income
                let color = isIn ? Theme.positive
                    : budgetPalette[(expenseIDs.firstIndex(of: item.id) ?? 0) % budgetPalette.count]
                HStack(spacing: 12) {
                    Circle().fill(left < 0 && !isIn ? Theme.negative : color).frame(width: 10, height: 10)
                    Text(item.name).lineLimit(1)
                    Spacer(minLength: 8)
                    Text((isIn ? "+" : "−") + store.money(item.amount))
                        .font(.subheadline.weight(.semibold).monospacedDigit())
                        .foregroundStyle(isIn ? Theme.positive : Color.primary)
                        .lineLimit(1).minimumScaleFactor(0.7)
                    Button { withAnimation { store.deleteBudgetItem(item.id) } } label: {
                        Image(systemName: "xmark").font(.footnote.weight(.bold)).foregroundStyle(.secondary)
                            .padding(6)
                    }
                    .buttonStyle(.plain).accessibilityLabel("Remove \(item.name)")
                }
                .padding(.vertical, 8)
                if item.id != store.budget.last?.id { Divider() }
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 24, style: .continuous).fill(Theme.card))
    }

    // MARK: Actions

    private func add() {
        error = nil
        var t = amountText.trimmed
        if t.contains(",") && !t.contains(".") { t = t.replacingOccurrences(of: ",", with: ".") }
        else { t = t.replacingOccurrences(of: ",", with: "") }
        guard let amount = Double(t), amount.isFinite, amount > 0 else {
            error = "Enter an amount greater than 0."
            return
        }
        let label = name.trimmed.isEmpty ? type.rawValue : name.trimmed
        withAnimation { store.addBudgetItem(BudgetItem(name: label, amount: amount, type: type)) }
        name = ""; amountText = ""
        focus = .name
    }
}

// MARK: - Tools

struct ToolTile: View {
    let title: String
    let subtitle: String
    let icon: String
    let color: Color
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(spacing: 10) {
                Image(systemName: icon)
                    .font(.system(size: 24, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.9))
                    .frame(width: 56, height: 56)
                    .background(RoundedRectangle(cornerRadius: 19, style: .continuous).fill(color))
                    .shadow(color: color.opacity(0.4), radius: 8, y: 3)
                Text(title)
                    .font(.footnote.weight(.bold)).textCase(.uppercase).tracking(1.5)
                    .foregroundStyle(.primary.opacity(0.8))
                    .lineLimit(1).minimumScaleFactor(0.7)
                // Three lines are reserved so every tile has the same height and the
                // icon and title line up, whatever the subtitle length.
                Text(subtitle)
                    .font(.footnote).foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .lineLimit(3, reservesSpace: true)
                    .minimumScaleFactor(0.85)
                    .frame(maxWidth: .infinity, alignment: .top)
            }
            .padding(.horizontal, 12).padding(.vertical, 16)
            .frame(maxWidth: .infinity)
            .background(RoundedRectangle(cornerRadius: 28, style: .continuous).fill(Theme.card))
            .contentShape(RoundedRectangle(cornerRadius: 28, style: .continuous))
        }
        .buttonStyle(.plain)
    }
}

struct ToolsView: View {
    @EnvironmentObject private var store: Store
    @State private var showSettings = false

    var body: some View {
        VStack(spacing: 0) {
            PageHero(title: "Tools", subtitle: "Settings and extras")
            ScrollView {
                LazyVGrid(columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible())], spacing: 12) {
                    ToolTile(title: "Settings",
                             subtitle: "Currency, groups, categories and CSV import",
                             icon: "gearshape.fill", color: Theme.sheetTint) { showSettings = true }
                    LoansToolTile()
                    PresetsToolTile()
                    StashToolTile()
                    RibbonToolTile()
                }
                .padding(16)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Theme.background.ignoresSafeArea())
        .sheet(isPresented: $showSettings) { SettingsView() }
    }
}

// MARK: - Ribbon colour

struct RibbonToolTile: View {
    @State private var show = false
    var body: some View {
        ToolTile(title: "Ribbon", subtitle: "Change the colour of the ribbon at the top",
                 icon: "paintbrush.fill", color: Color(hex: "EC4899")) { show = true }
            .sheet(isPresented: $show) { RibbonColorView() }
    }
}

struct RibbonColorView: View {
    @EnvironmentObject private var store: Store
    @Environment(\.dismiss) private var dismiss

    /// The first swatch is the default pink (stored as "no custom colour").
    private static let swatches = [Theme.defaultRibbonHex, "EF4444", "F97316", "F59E0B", "10B981",
                                   "14B8A6", "3B82F6", "6366F1", "8B5CF6", "6B7280"]

    private var current: String { (store.ribbonHex ?? Theme.defaultRibbonHex).uppercased() }

    private var colorBinding: Binding<Color> {
        Binding(get: { Color(hex: current) }, set: { store.setRibbon($0.hexString) })
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("Preview") {
                    Text("Ribbon")
                        .font(.subheadline.weight(.bold)).textCase(.uppercase).tracking(3)
                        .foregroundStyle(.white)
                        .frame(maxWidth: .infinity, minHeight: 72)
                        .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(Theme.heroGradient))
                        .listRowInsets(EdgeInsets(top: 8, leading: 16, bottom: 8, trailing: 16))
                        .listRowBackground(Color.clear)
                }
                Section {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 40), spacing: 12)], spacing: 12) {
                        ForEach(Self.swatches, id: \.self) { hex in
                            Button { store.setRibbon(hex == Theme.defaultRibbonHex ? nil : hex) } label: {
                                Circle().fill(Color(hex: hex))
                                    .frame(width: 34, height: 34)
                                    .overlay {
                                        if current == hex {
                                            Image(systemName: "checkmark")
                                                .font(.footnote.bold()).foregroundStyle(.white)
                                        }
                                    }
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.vertical, 4)
                    ColorPicker("Custom color", selection: colorBinding, supportsOpacity: false)
                } header: {
                    Text("Color")
                } footer: {
                    Text("Applies to the ribbon on every page. White text is used on top, so darker colours read best.")
                }
                .listRowBackground(Theme.card)
                Section {
                    Button("Reset to default pink", role: .destructive) { store.setRibbon(nil) }
                        .disabled(store.ribbonHex == nil)
                }
                .listRowBackground(Theme.card)
            }
            .themedNav("Ribbon Color")
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
            }
        }
        .presentationDetents([.medium, .large])
    }
}
