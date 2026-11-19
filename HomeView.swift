import SwiftUI

private struct HeroPage: Identifiable {
    let id: String
    let title: String
    let sheetCount: Int
    let balance: Double
    let caption: String
}

struct HeroButtonLabel: View {
    let icon: String
    var body: some View {
        Image(systemName: icon)
            .font(.system(size: 18, weight: .semibold))
            .foregroundStyle(.white)
            .frame(width: 48, height: 48)
            .background(Circle().fill(Color.white.opacity(0.28)))
    }
}

struct HomeView: View {
    @EnvironmentObject private var store: Store
    @State private var showNewSheet = false
    @State private var showReorderSheets = false
    @State private var showTransfer = false
    @State private var showChart = false
    @State private var nameRequest: NameRequest?
    @State private var sheetToDelete: CostSheet?
    @State private var showSettings = false
    @State private var showSearch = false
    @State private var pageID = "total"
    @State private var collapsed: Set<String> = []
    @State private var dropTarget: UUID?

    // MARK: Hero pages

    private var pages: [HeroPage] {
        var out = [HeroPage(id: "total", title: "Cost Sheets", sheetCount: store.sheets.count,
                            balance: store.totalBalance, caption: "Total balance")]
        for g in store.groups {
            out.append(HeroPage(id: g.id.uuidString, title: g.name, sheetCount: store.sheets(in: g.id).count,
                                balance: store.groupBalance(g.id), caption: "Group balance"))
        }
        let loose = store.sheets(in: nil)
        if !store.groups.isEmpty && !loose.isEmpty {
            out.append(HeroPage(id: "ungrouped", title: "Ungrouped", sheetCount: loose.count,
                                balance: store.groupBalance(nil), caption: "Group balance"))
        }
        return out
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                hero
                Group {
                    if store.sheets.isEmpty && store.groups.isEmpty {
                        ContentUnavailableView {
                            Label("No Cost Sheets", systemImage: "tray")
                        } description: {
                            Text("Create your first cost sheet to start tracking.")
                        } actions: {
                            Button("New Cost Sheet") { showNewSheet = true }
                                .buttonStyle(.borderedProminent)
                        }
                    } else {
                        tiles
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Theme.background.ignoresSafeArea())
            .toolbar(.hidden, for: .navigationBar)
            .navigationDestination(for: UUID.self) { SheetDetailView(sheetID: $0) }
            .onChange(of: pages.map(\.id)) { _, ids in
                if !ids.contains(pageID) { pageID = "total" }
            }
            .sheet(isPresented: $showChart) { PieChartView() }
            .fullScreenCover(isPresented: $showSearch) { EntrySearchView() }
            .sheet(isPresented: $showReorderSheets) { ReorderSheetsView() }
            .sheet(isPresented: $showTransfer) { TransferView() }
            .sheet(isPresented: $showSettings) { SettingsView() }
            .sheet(isPresented: $showNewSheet) { NewSheetView() }
            .sheet(item: $nameRequest) { NameEditorView(request: $0) }
            .alert("Delete \(sheetToDelete?.name ?? "sheet")?",
                   isPresented: Binding(get: { sheetToDelete != nil }, set: { if !$0 { sheetToDelete = nil } }),
                   presenting: sheetToDelete) { sheet in
                Button("Delete", role: .destructive) { store.deleteSheet(sheet.id) }
                Button("Cancel", role: .cancel) {}
            } message: { _ in
                Text("This sheet and all its entries will be removed.")
            }
        }
    }

    // MARK: Hero

    private var hero: some View {
        VStack(spacing: 8) {
            ZStack(alignment: .top) {
                TabView(selection: $pageID) {
                    ForEach(pages) { p in heroPage(p).tag(p.id) }
                }
                .tabViewStyle(.page(indexDisplayMode: .never))

                HStack(alignment: .top) {
                    VStack(spacing: 12) {
                        Menu {
                            Button { showNewSheet = true } label: { Label("New Cost Sheet", systemImage: "plus") }
                            Button { showReorderSheets = true } label: {
                                Label("Reorder Sheets", systemImage: "arrow.up.arrow.down")
                            }
                            .disabled(store.sheets.count < 2)
                            Button { showTransfer = true } label: {
                                Label("Transfer Between Sheets", systemImage: "arrow.left.arrow.right")
                            }
                            .disabled(store.sheets.filter { !$0.isThirdParty }.count < 2)
                        } label: { HeroButtonLabel(icon: "plus") }
                        .accessibilityLabel("Add or reorder sheets")
                        Button { showChart = true } label: { HeroButtonLabel(icon: "chart.pie.fill") }
                            .accessibilityLabel("Chart")
                    }
                    Spacer()
                    VStack(spacing: 12) {
                        Button { showSettings = true } label: { HeroButtonLabel(icon: "gearshape") }
                            .accessibilityLabel("Settings")
                        Button { showSearch = true } label: { HeroButtonLabel(icon: "magnifyingglass") }
                            .accessibilityLabel("Search")
                    }
                }
                .padding(.horizontal, 16)
            }
            .frame(height: 118)

            if pages.count > 1 {
                HStack(spacing: 14) {
                    ForEach(pages) { p in
                        Circle()
                            .fill(Color.white.opacity(p.id == pageID ? 1 : 0.4))
                            .frame(width: 10, height: 10)
                            .onTapGesture { withAnimation { pageID = p.id } }
                    }
                }
            }
        }
        .padding(.bottom, 12)
        .frame(maxWidth: .infinity)
        .background { Theme.heroGradient.ignoresSafeArea(edges: .top) }
    }

    private func heroPage(_ p: HeroPage) -> some View {
        VStack(spacing: 2) {
            VStack(spacing: 1) {
                Text(p.title)
                    .font(.subheadline.weight(.bold)).textCase(.uppercase).tracking(3)
                    .lineLimit(1).minimumScaleFactor(0.6)
                Text("\(p.sheetCount) \(p.sheetCount == 1 ? "sheet" : "sheets")")
                    .font(.caption2).textCase(.uppercase).tracking(3).opacity(0.85)
            }
            .padding(.horizontal, 68)
            Text(store.money(p.balance))
                .font(.system(size: 42, weight: .medium, design: .rounded).monospacedDigit())
                .lineLimit(1).minimumScaleFactor(0.4)
                .padding(.horizontal, 16)
            Text(p.caption)
                .font(.caption2).textCase(.uppercase).tracking(4).opacity(0.85)
        }
        .foregroundStyle(.white)
        .padding(.top, 4)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    }

    // MARK: Groups and cards

    private var tiles: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                ForEach(store.groups) { group in
                    section(id: group.id.uuidString, title: group.name,
                            total: store.groupBalance(group.id),
                            sheets: store.sheets(in: group.id), showHint: true, groupID: group.id)
                }
                let loose = store.sheets(in: nil)
                if !loose.isEmpty {
                    section(id: "ungrouped", title: store.groups.isEmpty ? "Sheets" : "Ungrouped",
                            total: store.groupBalance(nil), sheets: loose, showHint: false, groupID: nil)
                }
            }
            .padding(.horizontal, 16).padding(.vertical, 14)
        }
        .scrollDismissesKeyboard(.interactively)
    }

    private func section(id: String, title: String, total: Double,
                         sheets: [CostSheet], showHint: Bool, groupID: UUID?) -> some View {
        let open = !collapsed.contains(id)
        return VStack(alignment: .leading, spacing: 10) {
            Button {
                withAnimation(.snappy) {
                    if open { collapsed.insert(id) } else { collapsed.remove(id) }
                }
            } label: {
                header(title, total: total, open: open)
            }
            .buttonStyle(.plain)
            .accessibilityHint(open ? "Collapse group" : "Expand group")
            // Dropping a sheet on a group header moves it to the end of that group.
            .dropDestination(for: String.self) { items, _ in
                guard let s = items.first, let dragged = UUID(uuidString: s) else { return false }
                withAnimation(.snappy) { store.moveSheet(dragged, toEndOf: groupID) }
                return true
            }

            if open {
                if sheets.isEmpty {
                    if showHint {
                        Text("No sheets in this group yet. Open a sheet's settings to move it here.")
                            .font(.subheadline).foregroundStyle(.secondary)
                    }
                } else {
                    cards(sheets)
                }
            }
        }
    }

    private func header(_ title: String, total: Double, open: Bool) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Image(systemName: "chevron.up")
                .font(.footnote.weight(.bold))
                .foregroundStyle(.secondary)
                .rotationEffect(.degrees(open ? 0 : 180))
            Text(title)
                .font(.footnote.weight(.bold)).textCase(.uppercase).tracking(2)
                .foregroundStyle(.secondary).lineLimit(1).truncationMode(.tail)
            Spacer(minLength: 4)
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Text((abs(total) < 0.005 ? 0 : total).formatted(.number.precision(.fractionLength(2))))
                    .font(.subheadline.weight(.bold).monospacedDigit())
                Text(store.currencyCode).font(.caption2.weight(.bold))
            }
            .foregroundStyle(total >= 0 ? Theme.positive : Theme.negative)
            .lineLimit(1).fixedSize()
        }
        .padding(.horizontal, 4)
        .contentShape(Rectangle())
    }

    private func cards(_ sheets: [CostSheet]) -> some View {
        VStack(spacing: 10) {
            ForEach(sheets) { sheet in
                NavigationLink(value: sheet.id) { SheetCard(sheet: sheet) }
                    .buttonStyle(.plain)
                    // Long-press and drag a card onto another to reorder (or to change group).
                    .draggable(sheet.id.uuidString)
                    .dropDestination(for: String.self) { items, _ in
                        guard let s = items.first, let dragged = UUID(uuidString: s) else { return false }
                        withAnimation(.snappy) { store.moveSheet(dragged, before: sheet.id) }
                        return true
                    } isTargeted: { on in
                        if on { dropTarget = sheet.id } else if dropTarget == sheet.id { dropTarget = nil }
                    }
                    .overlay {
                        if dropTarget == sheet.id {
                            RoundedRectangle(cornerRadius: 24, style: .continuous)
                                .stroke(Theme.sheetTint, lineWidth: 2)
                        }
                    }
                    .contextMenu {
                        Button {
                            nameRequest = NameRequest(title: "Rename Sheet", initial: sheet.name) {
                                store.renameSheet(sheet.id, to: $0)
                            }
                        } label: { Label("Rename", systemImage: "pencil") }
                        Button(role: .destructive) { sheetToDelete = sheet } label: {
                            Label("Delete", systemImage: "trash")
                        }
                    }
            }
        }
    }
}

struct SheetCard: View {
    @EnvironmentObject private var store: Store
    let sheet: CostSheet

    var body: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                Text(sheet.name)
                    .font(.caption.weight(.medium)).textCase(.uppercase).tracking(3)
                    .foregroundStyle(.secondary).lineLimit(2).multilineTextAlignment(.leading)
                Text(store.money(store.balance(of: sheet), in: sheet))
                    .font(.system(size: 26, weight: .bold, design: .rounded).monospacedDigit())
                    .foregroundStyle(.primary)
                    .lineLimit(1).minimumScaleFactor(0.5)
                Text("\(sheet.entries.count.formatted()) \(sheet.entries.count == 1 ? "entry" : "entries")" + (sheet.isThirdParty ? " · Third-party" : ""))
                    .font(.caption2).textCase(.uppercase).tracking(2)
                    .foregroundStyle(.secondary)
                if store.isForeign(sheet) {
                    Text("≈ " + store.money(store.valuation(of: sheet).balanceHome)
                         + (store.countsInTotals(sheet) ? "" : " · not in totals"))
                        .font(.caption2).textCase(.uppercase).tracking(2)
                        .foregroundStyle(.secondary)
                }
            }
            Spacer(minLength: 8)
            Group {
                if let icon = store.icon(sheet.iconID) {
                    IconGlyph(icon: icon)
                } else {
                    Image(systemName: "doc.fill").resizable().scaledToFit()
                }
            }
            .modifier(SheetIconStyle(color: sheet.iconColor, noBackground: sheet.iconNoBackground == true))
        }
        .padding(.horizontal, 20).padding(.vertical, 14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 24, style: .continuous).fill(Theme.card))
        .contentShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
    }
}

struct SearchResultRow: View {
    @EnvironmentObject private var store: Store
    let hit: Store.SearchHit

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            Text("\(hit.sheet.name) · \(hit.entry.date.formatted(date: .abbreviated, time: .omitted))")
                .font(.caption).foregroundStyle(.secondary)
            EntryRow(entry: hit.entry, noBackground: hit.sheet.iconNoBackground == true,
                     currencyCode: store.currency(of: hit.sheet))
        }
    }
}

struct NewSheetView: View {
    @EnvironmentObject private var store: Store
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var groupID: UUID?
    @State private var isThirdParty = false
    @State private var linked: Set<UUID> = []
    @State private var initialText = ""
    @State private var currencyCode: String?
    @State private var homeText = ""
    @State private var includeInTotals: Bool?
    @FocusState private var focused: Bool

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Sheet name", text: $name)
                        .focused($focused)
                        .submitLabel(.done)
                        .onSubmit { focused = false }
                }
                .listRowBackground(Theme.card)
                if !store.groups.isEmpty {
                    Section {
                        Picker("Group", selection: $groupID) {
                            Text("None").tag(UUID?.none)
                            ForEach(store.groups) { Text($0.name).tag(Optional($0.id)) }
                        }
                    }
                    .listRowBackground(Theme.card)
                }
                SheetCurrencySection(code: $currencyCode, includeInTotals: $includeInTotals, locked: isThirdParty)
                InitialBalanceSection(text: $initialText, code: isThirdParty ? nil : currencyCode)
                SheetCurrencyDetailsSection(code: currencyCode, homeText: $homeText,
                                            includeInTotals: $includeInTotals, isThirdParty: isThirdParty)
                ThirdPartySection(excluding: nil, isOn: $isThirdParty, linked: $linked)
            }
            .themedNav("New Cost Sheet")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Create") {
                        store.addSheet(name: name.trimmed, groupID: groupID,
                                       isThirdParty: isThirdParty, linked: Array(linked),
                                       initialBalance: InitialBalanceSection.parse(initialText).value,
                                       currencyCode: isThirdParty ? nil : currencyCode,
                                       initialHomeValue: SheetCurrencyDetailsSection.parse(homeText).value,
                                       includeInTotals: includeInTotals)
                        dismiss()
                    }.disabled(name.trimmed.isEmpty || (isThirdParty && linked.isEmpty)
                               || InitialBalanceSection.parse(initialText).invalid
                               || SheetCurrencyDetailsSection.parse(homeText).invalid)
                }
            }
            .keyboardDoneToolbar()
            .onAppear { focused = true }
        }
        .presentationDetents([.medium, .large])
    }
}

struct ReorderSheetsView: View {
    @EnvironmentObject private var store: Store
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                ForEach(store.groups) { group in
                    sheetSection(group.name, groupID: group.id)
                }
                sheetSection(store.groups.isEmpty ? "Sheets" : "Ungrouped", groupID: nil)
            }
            .environment(\.editMode, .constant(.active))
            .themedNav("Reorder Sheets")
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
            }
        }
    }

    @ViewBuilder
    private func sheetSection(_ title: String, groupID: UUID?) -> some View {
        let sheets = store.sheets(in: groupID)
        if !sheets.isEmpty {
            Section(title) {
                ForEach(sheets) { sheet in Text(sheet.name) }
                    .onMove { source, destination in
                        store.reorderSheets(in: groupID, from: source, to: destination)
                    }
            }
            .listRowBackground(Theme.card)
        }
    }
}

// MARK: - Inter-account transfer

struct TransferView: View {
    @EnvironmentObject private var store: Store
    @Environment(\.dismiss) private var dismiss
    @State private var fromID: UUID?
    @State private var toID: UUID?
    @State private var amountText = ""
    @State private var date = Date.now
    @State private var note = ""
    @State private var feeText = ""
    @State private var receivedText = ""
    @FocusState private var focused: Bool

    private var candidates: [CostSheet] { store.sheets.filter { !$0.isThirdParty } }
    private var fromSheet: CostSheet? { candidates.first { $0.id == fromID } }
    private var toSheet: CostSheet? { candidates.first { $0.id == toID } }
    private var fromCode: String { fromSheet.map { store.currency(of: $0) } ?? store.currencyCode }
    private var toCode: String { toSheet.map { store.currency(of: $0) } ?? store.currencyCode }
    /// The two sheets hold different currencies, so what was sent and what arrived are typed separately.
    private var crossCurrency: Bool {
        guard let f = fromSheet, let t = toSheet else { return false }
        return store.currency(of: f) != store.currency(of: t)
    }
    /// Two different foreign currencies cannot be linked (go through an app-currency sheet).
    private var unsupportedPair: Bool {
        guard crossCurrency, let f = fromSheet, let t = toSheet else { return false }
        return store.isForeign(f) && store.isForeign(t)
    }
    private var parsedReceived: Double? {
        guard let v = AmountMath.evaluate(receivedText), v > 0 else { return nil }
        return (v * 100).rounded() / 100
    }
    private var rateText: String? {
        guard crossCurrency, !unsupportedPair, let sent = parsedAmount, let got = parsedReceived else { return nil }
        let fromIsHome = fromCode == store.currencyCode
        let rate = fromIsHome ? sent / got : got / sent
        return "1 \(fromIsHome ? toCode : fromCode) = \(store.currencySymbol)" + String(format: "%.4f", rate)
    }

    private var parsedAmount: Double? {
        guard let value = Double(amountText.trimmed.replacingOccurrences(of: Locale.current.decimalSeparator ?? ".", with: ".")),
              value.isFinite, value > 0 else { return nil }
        return value
    }
    private var canSave: Bool {
        parsedAmount != nil && fromID != nil && toID != nil && fromID != toID
            && (!crossCurrency || (parsedReceived != nil && !unsupportedPair))
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("Amount") {
                    HStack {
                        Text(Store.currencySymbol(for: fromCode)).foregroundStyle(.secondary)
                        TextField("Amount", text: $amountText)
                            .keyboardType(.decimalPad)
                            .multilineTextAlignment(.trailing)
                            .focused($focused)
                    }
                }
                .listRowBackground(Theme.card)
                Section {
                    HStack {
                        Text("Fee").foregroundStyle(.secondary)
                        Spacer()
                        Text(Store.currencySymbol(for: fromCode)).foregroundStyle(.secondary)
                        TextField("0", text: $feeText)
                            .keyboardType(.numbersAndPunctuation).multilineTextAlignment(.trailing)
                            .autocorrectionDisabled().frame(maxWidth: 120).focused($focused)
                    }
                } footer: {
                    Text(AmountMath.fee(feeText).invalid ? "Check the fee calculation." : "Optional charge, paid from the From sheet and kept with the transfer.")
                }
                .listRowBackground(Theme.card)
                Section {
                    Picker("From", selection: $fromID) {
                        Text("Select sheet").tag(UUID?.none)
                        ForEach(candidates) { Text($0.name).tag(Optional($0.id)) }
                    }
                    Picker("To", selection: $toID) {
                        Text("Select sheet").tag(UUID?.none)
                        ForEach(candidates) { Text($0.name).tag(Optional($0.id)) }
                    }
                } footer: {
                    Text(fromID != nil && fromID == toID
                         ? "Choose two different sheets."
                         : "Adds an expense to the From sheet and an income to the To sheet. Third-party sheets are not listed.")
                }
                .listRowBackground(Theme.card)
                if crossCurrency {
                    Section {
                        HStack {
                            Text("Received").foregroundStyle(.secondary)
                            Spacer()
                            Text(Store.currencySymbol(for: toCode)).foregroundStyle(.secondary)
                            TextField("Amount received", text: $receivedText)
                                .keyboardType(.numbersAndPunctuation).multilineTextAlignment(.trailing)
                                .autocorrectionDisabled().frame(maxWidth: 160).focused($focused)
                        }
                    } header: { Text("Currency conversion") } footer: {
                        Text(unsupportedPair
                             ? "Moving between two foreign currencies is not supported. Go through a \(store.currencyCode) sheet."
                             : (rateText.map { "Rate: " + $0 + ". Type what really left and what really arrived." }
                                ?? "Type what really left and what really arrived; the rate is worked out from the two."))
                    }
                    .listRowBackground(Theme.card)
                }
                Section("Date and time") {
                    DateScroller(title: "Date and time", date: $date)
                }
                .listRowBackground(Theme.card)
                Section("Description") {
                    TextField("Description", text: $note, axis: .vertical).lineLimit(2...5)
                        .focused($focused)
                }
                .listRowBackground(Theme.card)
            }
            .themedNav("Transfer")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        guard let amount = parsedAmount, let f = fromID, let t = toID else { return }
                        store.addTransfer(from: f, to: t, amount: amount, date: date, note: note.trimmed,
                                          fee: AmountMath.fee(feeText).value,
                                          received: crossCurrency ? parsedReceived : nil)
                        store.save()
                        dismiss()
                    }.disabled(!canSave || AmountMath.fee(feeText).invalid)
                }
            }
            .keyboardDoneToolbar()
        }
        .presentationDetents([.medium, .large])
    }
}

/// Sheet icon either on a rounded colour tile, or drawn directly in the colour with no container.
private struct SheetIconStyle: ViewModifier {
    let color: Color
    let noBackground: Bool
    func body(content: Content) -> some View {
        if noBackground {
            content
                .foregroundStyle(color)
                .padding(6)
                .frame(width: 64, height: 64)
        } else {
            content
                .foregroundStyle(.white)
                .padding(15)
                .frame(width: 64, height: 64)
                .background(RoundedRectangle(cornerRadius: 20, style: .continuous).fill(color))
                .shadow(color: color.opacity(0.4), radius: 10)
        }
    }
}

// MARK: - Entry search (its own screen)

struct EntrySearchView: View {
    @EnvironmentObject private var store: Store
    @Environment(\.dismiss) private var dismiss
    @State private var query = ""
    @State private var active = false
    @State private var searchDraft: SearchDraft?
    @State private var searchMove: SearchMove?

    var body: some View {
        NavigationStack {
            Group {
                if query.trimmed.isEmpty {
                    ContentUnavailableView("Search entries", systemImage: "magnifyingglass",
                                           description: Text("Search by description, place, category, sheet name or amount."))
                } else {
                    let hits = store.searchEntries(query)
                    if hits.isEmpty {
                        ContentUnavailableView.search(text: query.trimmed)
                    } else {
                        List {
                            Section("\(hits.count) \(hits.count == 1 ? "entry" : "entries")") {
                                ForEach(hits) { hit in
                                    NavigationLink(value: EntryTarget(sheetID: hit.sheet.id, entryID: hit.entry.id)) { SearchResultRow(hit: hit) }
                                        .listRowBackground(Theme.card)
                                        .entrySwipeActions(hit.entry, in: hit.sheet.id,
                                                           onDraft: { searchDraft = SearchDraft(sheetID: hit.sheet.id, draft: $0) },
                                                           onMove: { searchMove = SearchMove(sheetID: hit.sheet.id, entryID: hit.entry.id) })
                                }
                            }
                        }
                        .listStyle(.insetGrouped)
                        .scrollDismissesKeyboard(.interactively)
                    }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .searchable(text: $query, isPresented: $active,
                        placement: .navigationBarDrawer(displayMode: .always), prompt: "Search entries")
            .autocorrectionDisabled()
            .navigationDestination(for: EntryTarget.self) { SheetDetailView(sheetID: $0.sheetID, focusEntryID: $0.entryID) }
            .themedNav("Search")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Done") { dismiss() } }
            }
            // Presented a moment later: a full-screen cover is not ready for the keyboard on first appear.
            .task {
                try? await Task.sleep(for: .milliseconds(300))
                active = true
            }
            .sheet(item: $searchDraft) { EntryEditorView(sheetID: $0.sheetID, draft: $0.draft) }
            .sheet(item: $searchMove) { MoveEntryView(sheetID: $0.sheetID, entryID: $0.entryID) }
        }
    }
}

private struct SearchDraft: Identifiable {
    let sheetID: UUID
    let draft: EntryDraft
    var id: UUID { draft.id }
}

private struct SearchMove: Identifiable {
    let sheetID: UUID
    let entryID: UUID
    var id: UUID { entryID }
}
