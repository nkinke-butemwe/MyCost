import SwiftUI
import PhotosUI

struct EntryDraft: Identifiable {
    var id: UUID { entry.id }
    var entry: Entry
    var isNew: Bool
    /// Set when this draft splits an amount off an existing entry.
    var splitOf: Entry? = nil
    /// A copy of an existing entry: opens as a new entry with every field already filled in.
    var prefilled: Bool = false
}

/// Search result destination: a sheet, opened at one entry.
struct EntryTarget: Hashable {
    let sheetID: UUID
    let entryID: UUID
}

struct SheetDetailView: View {
    @EnvironmentObject private var store: Store
    let sheetID: UUID
    let focusEntryID: UUID?
    @State private var didFocus = false
    @State private var draft: EntryDraft?
    @State private var moveRequest: MoveRequest?
    @State private var showSettings = false
    @State private var collapsedDays: Set<Date> = []
    @State private var scrollTarget: UUID?
    @State private var newDraftID: UUID?
    @State private var showOverview = false
    @State private var selecting = false
    @State private var picked: Set<UUID> = []
    @State private var showBatchMove = false

    init(sheetID: UUID, focusEntryID: UUID? = nil) {
        self.sheetID = sheetID
        self.focusEntryID = focusEntryID
    }

    private var sheet: CostSheet? { store.sheets.first { $0.id == sheetID } }

    /// Coming from a search result: open that entry's day, scroll to it and open it.
    private func openFocused() {
        guard let id = focusEntryID, !didFocus,
              let e = sheet?.entries.first(where: { $0.id == id }) else { return }
        didFocus = true
        collapsedDays.remove(Calendar.current.startOfDay(for: e.date))
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
            scrollTarget = id
            draft = EntryDraft(entry: e, isNew: false)
        }
    }

    var body: some View {
        if let sheet {
            content(sheet)
        } else {
            ContentUnavailableView("Sheet not found", systemImage: "questionmark.folder")
        }
    }

    /// After a new entry (a copy, fork, split or ordinary add) is saved, open its day and scroll to it.
    private func focusNewEntry() {
        guard let id = newDraftID else { return }
        newDraftID = nil
        guard let e = sheet?.entries.first(where: { $0.id == id }) else { return }
        collapsedDays.remove(Calendar.current.startOfDay(for: e.date))
        DispatchQueue.main.async { scrollTarget = id }
    }

    private func selectBar(_ sheet: CostSheet) -> some View {
        HStack(spacing: 10) {
            if selecting {
                Button(picked.count == sheet.entries.count ? "Clear" : "Select All") {
                    picked = picked.count == sheet.entries.count ? [] : Set(sheet.entries.map(\.id))
                }
                .lineLimit(1).fixedSize()
                Text("\(picked.count) selected").font(.footnote).foregroundStyle(.secondary)
                    .lineLimit(1).minimumScaleFactor(0.6)
                Spacer(minLength: 4)
                Button { showBatchMove = true } label: {
                    Label("Move", systemImage: "arrow.right.square").lineLimit(1).fixedSize()
                }
                .buttonStyle(.borderedProminent).controlSize(.small).tint(Color(hex: "F59E0B"))
                .layoutPriority(1)
                .disabled(picked.isEmpty)
                Button("Done") { selecting = false; picked = [] }
                    .lineLimit(1).fixedSize()
            } else {
                Spacer()
                Button { selecting = true } label: { Label("Select", systemImage: "checkmark.circle") }
            }
        }
        .font(.subheadline.weight(.semibold))
        .padding(.horizontal, 16).padding(.vertical, 8)
        .background(Theme.background)
    }

    private func content(_ sheet: CostSheet) -> some View {
        let grouped = Dictionary(grouping: sheet.entries) { Calendar.current.startOfDay(for: $0.date) }
        let days = grouped.keys.sorted(by: >)
        let valuation: SheetValuation? = store.isForeign(sheet) ? store.valuation(of: sheet) : nil
        return VStack(spacing: 0) {
            SheetHeroPager(sheet: sheet,
                           onAdd: { draft = EntryDraft(entry: Entry(amount: 0), isNew: true) },
                           onSettings: { showSettings = true },
                           onOverview: { showOverview = true })
            if !sheet.entries.isEmpty { selectBar(sheet) }
            ScrollViewReader { proxy in
            List {
                if days.isEmpty {
                    Section {
                        Text("No entries yet. Tap + to add one.").foregroundStyle(.secondary)
                    }
                    .listRowBackground(Theme.card)
                }
                ForEach(days, id: \.self) { day in
                    // Newest first; entries with the same timestamp keep their stored (draggable) order.
                    let entries = (grouped[day] ?? []).enumerated().sorted { a, b in
                        a.element.date != b.element.date ? a.element.date > b.element.date : a.offset < b.offset
                    }.map(\.element)
                    let dayBalance = -entries.reduce(0) { $0 + $1.cost }
                    let isCollapsed = collapsedDays.contains(day)
                    Section {
                        if !isCollapsed {
                            ForEach(entries) { entry in
                                Button {
                                    if selecting {
                                        if picked.contains(entry.id) { picked.remove(entry.id) } else { picked.insert(entry.id) }
                                    } else { draft = EntryDraft(entry: entry, isNew: false) }
                                } label: {
                                    HStack(spacing: 10) {
                                        if selecting {
                                            Image(systemName: picked.contains(entry.id) ? "checkmark.circle.fill" : "circle")
                                                .font(.title3)
                                                .foregroundStyle(picked.contains(entry.id) ? Theme.sheetTint : Color.secondary)
                                        }
                                        EntryRow(entry: entry, noBackground: sheet.iconNoBackground == true,
                                                 currencyCode: store.currency(of: sheet), homeValue: valuation?.amount[entry.id])
                                    }
                                }
                                .buttonStyle(.plain)
                                .id(entry.id)
                                .modifier(TieReorder(enabled: entries.filter { $0.date == entry.date }.count > 1,
                                                     id: entry.id) { dragged in
                                    withAnimation(.snappy) { store.moveEntry(dragged, onto: entry.id, in: sheetID) }
                                })
                                .entrySwipeActions(entry, in: sheetID,
                                                   onDraft: { draft = $0 },
                                                   onMove: { moveRequest = MoveRequest(id: entry.id) })
                            }
                        }
                    } header: {
                        Button {
                            withAnimation(.snappy) {
                                if isCollapsed { collapsedDays.remove(day) } else { collapsedDays.insert(day) }
                            }
                        } label: {
                            HStack(alignment: .firstTextBaseline, spacing: 8) {
                                Image(systemName: "chevron.up")
                                    .font(.footnote.weight(.bold)).foregroundStyle(.secondary)
                                    .rotationEffect(.degrees(isCollapsed ? 180 : 0))
                                Text(day.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated).year()))
                                    .font(.footnote.weight(.bold)).textCase(.uppercase).tracking(2)
                                    .foregroundStyle(.secondary)
                                Spacer(minLength: 8)
                                Text(store.money(dayBalance, in: sheet))
                                    .font(.footnote.weight(.bold).monospacedDigit())
                                    .foregroundStyle(dayBalance >= 0 ? Theme.positive : Theme.negative)
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityHint(isCollapsed ? "Expand day" : "Collapse day")
                        .textCase(nil)
                    }
                    .listRowBackground(Theme.card)
                }
            }
            .listStyle(.insetGrouped)
            .scrollContentBackground(.hidden)
            .onChange(of: scrollTarget) { _, id in
                guard let id else { return }
                withAnimation { proxy.scrollTo(id, anchor: .center) }
                scrollTarget = nil
            }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Theme.background.ignoresSafeArea())
        .toolbar(.hidden, for: .navigationBar)
        .onAppear { openFocused() }
        .onChange(of: draft?.id) { _, _ in
            if let d = draft { newDraftID = d.isNew ? d.id : nil }
        }
        .sheet(item: $draft, onDismiss: focusNewEntry) { EntryEditorView(sheetID: sheetID, draft: $0) }
        .sheet(item: $moveRequest) { MoveEntryView(sheetID: sheetID, entryID: $0.id) }
        .sheet(isPresented: $showSettings) { SheetSettingsView(sheetID: sheetID) }
        .sheet(isPresented: $showOverview) { SheetOverviewScreen(sheetID: sheetID) }
        .sheet(isPresented: $showBatchMove) {
            BatchMoveView(sheetID: sheetID, entryIDs: picked) { selecting = false; picked = [] }
        }
    }
}

/// The swipe-left actions of an entry (Delete, Split, Copy, Fork, Move), shared by the sheet and the search results.
/// `onDraft` receives the entry form to open; `onMove` asks the caller to show the Move picker.
private struct EntrySwipeActions: ViewModifier {
    @EnvironmentObject private var store: Store
    @EnvironmentObject private var extras: ExtrasStore
    let entry: Entry
    let sheetID: UUID
    let onDraft: (EntryDraft) -> Void
    let onMove: () -> Void

    /// Transfers and loan entries are tied to other records, so they cannot move; others need a destination.
    private var canMove: Bool {
        guard entry.transferID == nil else { return false }
        let inLoan = extras.loans.contains { l in
            l.entryID == entry.id || l.feeEntryID == entry.id
                || l.repayments.contains { $0.entryID == entry.id || $0.interestEntryID == entry.id || $0.feeEntryID == entry.id }
        }
        let inStash = extras.stashes.contains { s in
            s.moves.contains { $0.entryID == entry.id || $0.interestEntryID == entry.id }
        }
        return !inLoan && !inStash && !store.moveDestinations(for: entry, from: sheetID).isEmpty
    }

    func body(content: Content) -> some View {
        content.swipeActions(edge: .trailing) {
            Button(role: .destructive) {
                store.deleteEntries([entry.id], in: sheetID)
            } label: { Label("Delete", systemImage: "trash") }
            if entry.transferID == nil {
                Button { onDraft(split()) } label: { Label("Split", systemImage: "square.split.2x1") }
                    .tint(Theme.sheetTint)
            }
            Button { onDraft(copy()) } label: { Label("Copy", systemImage: "doc.on.doc") }
                .tint(Color(hex: "14B8A6"))
            Button { onDraft(fork()) } label: { Label("Fork", systemImage: "arrow.triangle.branch") }
                .tint(Color(hex: "B26EFF"))
            if canMove {
                Button(action: onMove) { Label("Move", systemImage: "arrow.right.square") }
                    .tint(Color(hex: "F59E0B"))
            }
        }
    }

    /// Copy: a new entry form filled with everything from the original (amount, fee, date and time,
    /// category, place, description, photo, funding account). Nothing is saved until Save is tapped.
    private func copy() -> EntryDraft {
        var c = entry
        c.id = UUID()
        // Links to a transfer or a loan belong to the original only.
        if c.transferID != nil || c.transfer == "Loan" || c.transfer == "Loan interest" || c.transfer == "Loan charge"
            || c.isStashMove || c.isStashInterest {
            c.transferID = nil
            c.transfer = ""
        }
        return EntryDraft(entry: c, isNew: true, prefilled: true)
    }

    /// Fork: a blank new entry that only takes over the original's date and time.
    private func fork() -> EntryDraft {
        var blank = Entry(amount: 0)
        blank.date = entry.date
        return EntryDraft(entry: blank, isNew: true)
    }

    /// The entry form as if new, prefilled with the original's type, place, category and date.
    private func split() -> EntryDraft {
        var part = Entry(amount: entry.amount)
        part.date = entry.date
        part.categoryID = entry.categoryID
        part.place = entry.place
        part.fundingSheetID = entry.fundingSheetID
        return EntryDraft(entry: part, isNew: true, splitOf: entry)
    }
}

extension View {
    func entrySwipeActions(_ entry: Entry, in sheetID: UUID,
                           onDraft: @escaping (EntryDraft) -> Void,
                           onMove: @escaping () -> Void) -> some View {
        modifier(EntrySwipeActions(entry: entry, sheetID: sheetID, onDraft: onDraft, onMove: onMove))
    }
}

/// Long-press and drag to reorder entries that share the exact same date and time.
private struct TieReorder: ViewModifier {
    let enabled: Bool
    let id: UUID
    let onDrop: (UUID) -> Void
    func body(content: Content) -> some View {
        if enabled {
            content
                .draggable(id.uuidString)
                .dropDestination(for: String.self) { items, _ in
                    guard let s = items.first, let dragged = UUID(uuidString: s), dragged != id else { return false }
                    onDrop(dragged)
                    return true
                }
        } else {
            content
        }
    }
}

struct MoveRequest: Identifiable { let id: UUID }

/// Moves several selected entries at once. Only sheets that can receive every movable entry are listed;
/// transfers and entries made by loans or savings pots stay where they are.
struct BatchMoveView: View {
    @EnvironmentObject private var store: Store
    @EnvironmentObject private var extras: ExtrasStore
    @Environment(\.dismiss) private var dismiss
    let sheetID: UUID
    let entryIDs: Set<UUID>
    let onMoved: () -> Void

    private var movable: [Entry] {
        (store.sheets.first { $0.id == sheetID }?.entries ?? [])
            .filter { entryIDs.contains($0.id) && $0.transferID == nil && !extras.isTied($0) }
    }
    private var options: [CostSheet] {
        guard let first = movable.first else { return [] }
        var opts = store.moveDestinations(for: first, from: sheetID)
        for e in movable.dropFirst() {
            let ids = Set(store.moveDestinations(for: e, from: sheetID).map(\.id))
            opts = opts.filter { ids.contains($0.id) }
        }
        return opts
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    if options.isEmpty {
                        Text("No sheet can receive all of these entries.").foregroundStyle(.secondary)
                    }
                    ForEach(options) { s in
                        Button {
                            for e in movable { store.moveEntry(e.id, from: sheetID, to: s.id) }
                            store.save()
                            onMoved()
                            dismiss()
                        } label: {
                            HStack {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(s.name)
                                    if s.isThirdParty { Text("Third-party").font(.caption).foregroundStyle(.secondary) }
                                }
                                Spacer()
                                Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(.tertiary)
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                } header: {
                    Text("Move \(movable.count) \(movable.count == 1 ? "entry" : "entries") to")
                } footer: {
                    let skipped = entryIDs.count - movable.count
                    Text(skipped > 0 ? "\(skipped) selected \(skipped == 1 ? "entry is" : "entries are") tied to a transfer, loan or savings pot and stay in this sheet."
                         : "Entries keep their date, category, place and fee.")
                }
                .listRowBackground(Theme.card)
            }
            .themedNav("Move Entries")
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } } }
        }
        .presentationDetents([.medium, .large])
    }
}

/// Picks the sheet an entry moves to (only sheets the rules allow are listed).
struct MoveEntryView: View {
    @EnvironmentObject private var store: Store
    @Environment(\.dismiss) private var dismiss
    let sheetID: UUID
    let entryID: UUID

    private var entry: Entry? { store.sheets.first { $0.id == sheetID }?.entries.first { $0.id == entryID } }
    private var fromThirdParty: Bool { store.sheets.first { $0.id == sheetID }?.isThirdParty == true }
    private var options: [CostSheet] { entry.map { store.moveDestinations(for: $0, from: sheetID) } ?? [] }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    if options.isEmpty {
                        Text("No sheet can receive this entry.").foregroundStyle(.secondary)
                    }
                    ForEach(options) { s in
                        Button {
                            store.moveEntry(entryID, from: sheetID, to: s.id)
                            store.save()
                            dismiss()
                        } label: {
                            HStack {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(s.name)
                                    if s.isThirdParty {
                                        Text("Third-party").font(.caption).foregroundStyle(.secondary)
                                    }
                                }
                                Spacer()
                                Image(systemName: "chevron.right")
                                    .font(.footnote.weight(.semibold)).foregroundStyle(.tertiary)
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                } header: {
                    Text("Move to")
                } footer: {
                    Text(fromThirdParty
                         ? "A third-party entry keeps drawing from its account: it can move to another third-party sheet connected to that account, or into the account's own sheet."
                         : "An entry can move to another sheet, or to a third-party sheet connected to this one (it then draws from this sheet).")
                }
                .listRowBackground(Theme.card)
            }
            .themedNav("Move Entry")
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } } }
        }
        .presentationDetents([.medium, .large])
    }
}

struct SheetSettingsView: View {
    @EnvironmentObject private var store: Store
    @Environment(\.dismiss) private var dismiss
    let sheetID: UUID
    @State private var name = ""
    @State private var groupID: UUID?
    @State private var iconID: UUID?
    @State private var isThirdParty = false
    @State private var linked: Set<UUID> = []
    @State private var iconColorHex: String?
    @State private var noBackground = false
    @State private var initialText = ""
    @State private var currencyCode: String?
    @State private var homeText = ""
    @State private var includeInTotals: Bool?
    @State private var loaded = false
    private static let defaultHex = "6FAEF0"
    private static let colorSwatches = ["6FAEF0", "F59E0B", "10B981", "EC4899", "8B5CF6",
                                        "EF4444", "14B8A6", "6366F1", "F97316", "6B7280"]
    private var tint: Color { Color(hex: iconColorHex ?? Self.defaultHex) }
    @FocusState private var focused: Bool
    /// A third-party sheet (or one a third-party sheet draws from) stays in the app currency.
    private var currencyLocked: Bool {
        isThirdParty || store.sheets.contains { $0.isThirdParty && $0.linkedSheetIDs.contains(sheetID) }
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("Name") {
                    TextField("Sheet name", text: $name)
                        .focused($focused)
                        .submitLabel(.done)
                        .onSubmit { focused = false }
                }
                .listRowBackground(Theme.card)
                Section {
                    Picker("Group", selection: $groupID) {
                        Text("None").tag(UUID?.none)
                        ForEach(store.groups) { Text($0.name).tag(Optional($0.id)) }
                    }
                } footer: {
                    Text(store.groups.isEmpty
                         ? "No groups yet. Create groups in the main app Settings."
                         : "The sheet appears in this group on the home page.")
                }
                .listRowBackground(Theme.card)
                Section {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 56), spacing: 12)], spacing: 12) {
                        Button { iconID = nil } label: {
                            Image(systemName: "doc.fill").font(.title3)
                                .foregroundStyle(iconID == nil ? Color.white : Color.primary)
                                .frame(width: 56, height: 56)
                                .background(RoundedRectangle(cornerRadius: 12)
                                    .fill(iconID == nil ? tint : Color(.tertiarySystemFill)))
                        }
                        .buttonStyle(.plain)
                        ForEach(store.icons) { icon in
                            Button { iconID = icon.id } label: {
                                IconTile(icon: icon, selected: iconID == icon.id, tint: tint)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.vertical, 4)
                    Toggle("No background", isOn: $noBackground)
                } header: {
                    Text("Icon")
                } footer: {
                    Text("Shows icons directly in their colour, without a tile or circle: the sheet icon on the home card and the category icons in this sheet's entries.")
                }
                .listRowBackground(Theme.card)
                Section("Icon color") {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 40), spacing: 12)], spacing: 12) {
                        ForEach(Self.colorSwatches, id: \.self) { hex in
                            Button { iconColorHex = hex == Self.defaultHex ? nil : hex } label: {
                                Circle().fill(Color(hex: hex))
                                    .frame(width: 34, height: 34)
                                    .overlay {
                                        if (iconColorHex ?? Self.defaultHex).uppercased() == hex {
                                            Image(systemName: "checkmark")
                                                .font(.footnote.bold()).foregroundStyle(.white)
                                        }
                                    }
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.vertical, 4)
                    ColorPicker("Custom color",
                                selection: Binding(get: { tint }, set: { iconColorHex = $0.hexString }),
                                supportsOpacity: false)
                }
                .listRowBackground(Theme.card)
                SheetCurrencySection(code: $currencyCode, includeInTotals: $includeInTotals, locked: currencyLocked)
                InitialBalanceSection(text: $initialText, code: currencyLocked ? nil : currencyCode)
                SheetCurrencyDetailsSection(code: currencyCode, homeText: $homeText,
                                            includeInTotals: $includeInTotals, isThirdParty: currencyLocked)
                ThirdPartySection(excluding: sheetID, isOn: $isThirdParty, linked: $linked)
            }
            .themedNav("Sheet Settings")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        store.renameSheet(sheetID, to: name.trimmed)
                        store.moveSheet(sheetID, to: groupID)
                        store.setSheetIcon(sheetID, to: iconID, colorHex: iconColorHex, noBackground: noBackground)
                        store.setThirdParty(sheetID, enabled: isThirdParty, linked: Array(linked))
                        store.setInitialBalance(sheetID, InitialBalanceSection.parse(initialText).value)
                        store.setSheetCurrency(sheetID, code: currencyLocked ? nil : currencyCode,
                                               homeValue: SheetCurrencyDetailsSection.parse(homeText).value,
                                               includeInTotals: includeInTotals)
                        dismiss()
                    }.disabled(name.trimmed.isEmpty || (isThirdParty && linked.isEmpty)
                               || InitialBalanceSection.parse(initialText).invalid
                               || SheetCurrencyDetailsSection.parse(homeText).invalid)
                }
            }
            .keyboardDoneToolbar()
            .onAppear {
                guard !loaded, let s = store.sheets.first(where: { $0.id == sheetID }) else { return }
                name = s.name; groupID = s.groupID; iconID = s.iconID; iconColorHex = s.iconColorHex; noBackground = s.iconNoBackground == true
                initialText = s.initialBalance.map { InitialBalanceSection.plain($0) } ?? ""
                currencyCode = s.currencyCode
                homeText = s.initialHomeValue.map { InitialBalanceSection.plain($0) } ?? ""
                includeInTotals = s.includeInTotals
                isThirdParty = s.isThirdParty; linked = Set(s.linkedSheetIDs); loaded = true
            }
        }
        .presentationDetents([.medium, .large])
    }
}

struct EntryRow: View {
    @EnvironmentObject private var store: Store
    let entry: Entry
    /// Same as the sheet's "No background" setting: icons are drawn directly, without circles.
    var noBackground = false
    /// The sheet's currency; nil = the app currency.
    var currencyCode: String? = nil
    /// Foreign-currency sheets: what this entry is worth in the app currency (first in, first out).
    var homeValue: Double? = nil
    private func fmt(_ v: Double) -> String { Store.money(v, code: currencyCode ?? store.currencyCode) }

    /// Direct (no background) icons are drawn larger, like full-colour artwork in a list.
    private var iconSize: CGFloat { 28 }
    /// The sheet's switch or the category's own switch.
    private var direct: Bool { noBackground || store.category(entry.categoryID)?.iconNoBackground == true }

    @ViewBuilder
    private func marker(_ symbol: String, _ color: Color) -> some View {
        if direct {
            Image(systemName: symbol)
                .font(.system(size: 19, weight: .bold)).foregroundStyle(color)
                .frame(width: iconSize, height: iconSize)
        } else {
            Image(systemName: symbol)
                .font(.system(size: 13, weight: .bold)).foregroundStyle(.white)
                .frame(width: iconSize, height: iconSize)
                .background(Circle().fill(color))
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(alignment: .center, spacing: 14) {
                Text(fmt(abs(entry.amount)))
                    .font(.title3.bold().monospacedDigit())
                    .foregroundStyle(entry.type == .expense ? Theme.negative : Theme.positive)
                    .lineLimit(1).minimumScaleFactor(0.7)
                    .accessibilityLabel("\(entry.type.rawValue), \(fmt(abs(entry.amount)))")
                    .frame(minWidth: 110, alignment: .leading)
                    .layoutPriority(1)
                HStack(spacing: 8) {
                    if entry.isStashMove {
                        marker("dollarsign.arrow.circlepath", Color(hex: "14B8A6"))
                        Text("Savings · " + entry.stashLabel).font(.body).lineLimit(1)
                    } else if entry.isStashInterest {
                        marker("percent", Color(hex: "14B8A6"))
                        Text("Savings Interest").font(.body).lineLimit(1)
                    } else if entry.transfer == "Loan charge" {
                        marker("banknote.fill", Color(hex: "F59E0B"))
                        Text("Loan Charge").font(.body).lineLimit(1)
                    } else if entry.transfer == "Loan" && entry.transferID == nil {
                        marker("arrow.left.arrow.right.circle.fill", Color(hex: "F59E0B"))
                        Text("Pending Loan").font(.body).lineLimit(1)
                    } else if entry.transfer == "Loan interest" && entry.transferID == nil {
                        marker("percent", Color(hex: "F59E0B"))
                        Text("Loan Interest").font(.body).lineLimit(1)
                    } else if entry.transferID != nil {
                        marker("arrow.left.arrow.right", Theme.sheetTint)
                        Text("Transfer").font(.body).lineLimit(1)
                    } else {
                        CategoryBadge(category: store.category(entry.categoryID), size: iconSize, noBackground: direct)
                        Text(store.category(entry.categoryID)?.name ?? "Uncategorized")
                            .font(.body).lineLimit(2)
                    }
                }
                Spacer(minLength: 0)
            }
            HStack(alignment: .top, spacing: 10) {
                HStack(spacing: 4) {
                    Image(systemName: "clock.fill")
                        .font(.system(size: 11))
                        .frame(width: 13, height: 15)
                    Text(entry.date.formatted(date: .omitted, time: .shortened))
                        .lineLimit(1)
                }
                .fixedSize(horizontal: true, vertical: true)
                HStack(alignment: .top, spacing: 4) {
                    Image(systemName: "mappin.circle.fill")
                        .font(.system(size: 11))
                        .frame(width: 13, height: 15)
                    Text(entry.place.trimmed.isEmpty ? "—" : entry.place.trimmed)
                        .lineLimit(2)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .font(.caption)
            .foregroundStyle(.secondary)
            .frame(maxWidth: .infinity, alignment: .leading)
            if !entry.transfer.trimmed.isEmpty && entry.transfer != "Loan" && entry.transfer != "Loan interest"
                && entry.transfer != "Loan charge" && !entry.isStashMove && !entry.isStashInterest {
                HStack(spacing: 4) {
                    Image(systemName: "arrow.left.arrow.right.circle.fill")
                        .font(.system(size: 11)).frame(width: 13, height: 15)
                    Text("Transfer · \(entry.transfer.trimmed)").lineLimit(1)
                }
                .font(.caption).foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            if let funding = store.sheets.first(where: { $0.id == entry.fundingSheetID }) {
                HStack(spacing: 4) {
                    Image(systemName: "arrow.left.arrow.right.circle.fill")
                        .font(.system(size: 11)).frame(width: 13, height: 15)
                    Text(funding.name).lineLimit(1)
                }
                .font(.caption).foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            if let fee = entry.fee, fee > 0 {
                HStack(spacing: 4) {
                    Image(systemName: "banknote.fill")
                        .font(.system(size: 11)).frame(width: 13, height: 15)
                    Text("Fee \(fmt(fee))").lineLimit(1)
                }
                .font(.caption).foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            if let h = homeValue, abs(h) > 0.004 {
                HStack(spacing: 4) {
                    Image(systemName: "arrow.triangle.2.circlepath")
                        .font(.system(size: 11)).frame(width: 13, height: 15)
                    Text("≈ " + store.money(abs(h))).lineLimit(1)
                }
                .font(.caption).foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            if !entry.tags.isEmpty {
                HStack(spacing: 4) {
                    Image(systemName: "tag.fill")
                        .font(.system(size: 11)).frame(width: 13, height: 15)
                    Text(entry.tags.map { "#" + $0 }.joined(separator: "  ")).lineLimit(2)
                }
                .font(.caption).foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            if !entry.note.trimmed.isEmpty {
                Text(entry.note.trimmed)
                    .font(.subheadline).lineLimit(3)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .fixedSize(horizontal: false, vertical: true)
        .padding(.vertical, 3)
        .contentShape(Rectangle())
    }
}

// MARK: - Third-party money

/// Toggle plus connected-sheet picker, shared by New Sheet and Sheet Settings.
struct ThirdPartySection: View {
    @EnvironmentObject private var store: Store
    let excluding: UUID?
    @Binding var isOn: Bool
    @Binding var linked: Set<UUID>

    private var candidates: [CostSheet] {
        store.sheets.filter { !$0.isThirdParty && $0.id != excluding && !store.isForeign($0) }
    }

    var body: some View {
        Section {
            Toggle("Third-party money", isOn: $isOn)
        } footer: {
            Text("Money held for someone or something else. Each entry is funded by, or paid into, one of the connected sheets, whose balance changes while the entry stays only in this sheet.")
        }
        .listRowBackground(Theme.card)
        if isOn {
            Section {
                if candidates.isEmpty {
                    Text("No other sheets to connect yet.").foregroundStyle(.secondary)
                }
                ForEach(candidates) { sheet in
                    Button {
                        if linked.contains(sheet.id) { linked.remove(sheet.id) } else { linked.insert(sheet.id) }
                    } label: {
                        HStack {
                            Text(sheet.name)
                            Spacer()
                            if linked.contains(sheet.id) { Image(systemName: "checkmark").foregroundStyle(.tint) }
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            } header: {
                Text("Connected sheets")
            } footer: {
                Text("Choose at least one. Third-party sheets are left out of group and total balances.")
            }
            .listRowBackground(Theme.card)
        }
    }
}

// MARK: - Initial balance

/// Optional starting balance of a cost sheet; shared by New Cost Sheet and Sheet Settings.
struct InitialBalanceSection: View {
    @EnvironmentObject private var store: Store
    @Binding var text: String
    /// The sheet's currency; nil = the app currency.
    var code: String? = nil

    static func parse(_ t: String) -> (value: Double?, invalid: Bool) {
        guard !t.trimmed.isEmpty else { return (nil, false) }
        guard let v = AmountMath.evaluate(t) else { return (nil, true) }
        let r = (v * 100).rounded() / 100
        return (abs(r) < 0.005 ? nil : r, false)
    }

    static func plain(_ v: Double) -> String {
        v.formatted(.number.grouping(.never).precision(.fractionLength(0...2)))
    }

    var body: some View {
        Section {
            HStack {
                Text("Initial balance").foregroundStyle(.secondary)
                Spacer()
                Text(Store.currencySymbol(for: code ?? store.currencyCode)).foregroundStyle(.secondary)
                TextField("0", text: $text)
                    .keyboardType(.numbersAndPunctuation).multilineTextAlignment(.trailing)
                    .autocorrectionDisabled().frame(maxWidth: 140)
            }
        } footer: {
            Text(Self.parse(text).invalid
                 ? "Check the calculation."
                 : "Optional. Money already in this sheet before any entry; it is added to the balance. Use a minus sign to start in the negative.")
        }
        .listRowBackground(Theme.card)
    }
}

// MARK: - Sheet currency

/// Picks another currency for a sheet (a prepaid wallet in rand, say). Changing it resets the "include in totals" choice.
struct SheetCurrencySection: View {
    @EnvironmentObject private var store: Store
    @Binding var code: String?
    @Binding var includeInTotals: Bool?
    var locked = false

    var body: some View {
        if !locked {
            Section {
                NavigationLink {
                    SheetCurrencyPickerView(selection: Binding(get: { code },
                                                               set: { code = $0; includeInTotals = nil }))
                } label: {
                    LabeledContent("Currency",
                                   value: code.map { Store.currencySymbol(for: $0) + " " + $0 } ?? "\(store.currencyCode) (app currency)")
                }
            } header: {
                Text("Currency")
            } footer: {
                Text("A sheet can hold another currency, such as a prepaid wallet. Its entries stay in that currency; charts and totals convert them to \(store.currencyCode), first in, first out.")
            }
            .listRowBackground(Theme.card)
        }
    }
}

/// What the opening balance cost in the app currency, and whether the sheet counts in totals.
struct SheetCurrencyDetailsSection: View {
    @EnvironmentObject private var store: Store
    let code: String?
    @Binding var homeText: String
    @Binding var includeInTotals: Bool?
    let isThirdParty: Bool

    private var foreign: Bool { !isThirdParty && code != nil && code != store.currencyCode }

    static func parse(_ t: String) -> (value: Double?, invalid: Bool) {
        guard !t.trimmed.isEmpty else { return (nil, false) }
        guard let v = AmountMath.evaluate(t), v > 0 else { return (nil, true) }
        return ((v * 100).rounded() / 100, false)
    }

    var body: some View {
        if foreign {
            Section {
                HStack {
                    Text("Opening balance worth").foregroundStyle(.secondary)
                    Spacer()
                    Text(store.currencySymbol).foregroundStyle(.secondary)
                    TextField("Optional", text: $homeText)
                        .keyboardType(.numbersAndPunctuation).multilineTextAlignment(.trailing)
                        .autocorrectionDisabled().frame(maxWidth: 140)
                }
            } footer: {
                Text(Self.parse(homeText).invalid
                     ? "Check the calculation."
                     : "What the opening balance cost in \(store.currencyCode). Optional: if empty it uses the rate of the first amount you move in.")
            }
            .listRowBackground(Theme.card)
        }
        if !isThirdParty {
            Section {
                Toggle("Include in totals", isOn: Binding(get: { includeInTotals ?? !foreign },
                                                          set: { includeInTotals = $0 }))
            } footer: {
                Text(foreign
                     ? "Off by default: money in another currency is not cash. The sheet keeps its own balance and still counts in charts when it is spent."
                     : "When off, this sheet's balance is left out of the group and total balances.")
            }
            .listRowBackground(Theme.card)
        }
    }
}

struct SheetCurrencyPickerView: View {
    @EnvironmentObject private var store: Store
    @Environment(\.dismiss) private var dismiss
    @Binding var selection: String?
    @State private var query = ""

    private struct Option: Identifiable {
        let code: String
        let name: String
        var id: String { code }
    }

    private var options: [Option] {
        let all = Locale.commonISOCurrencyCodes.filter { $0 != store.currencyCode }.map {
            Option(code: $0, name: Locale.current.localizedString(forCurrencyCode: $0) ?? $0)
        }.sorted { $0.code < $1.code }
        let q = query.trimmed
        guard !q.isEmpty else { return all }
        return all.filter { $0.code.localizedCaseInsensitiveContains(q) || $0.name.localizedCaseInsensitiveContains(q) }
    }

    var body: some View {
        List {
            Section {
                Button { selection = nil; dismiss() } label: {
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(store.currencySymbol).font(.headline)
                            Text("App currency (\(store.currencyCode))").font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer(minLength: 8)
                        if selection == nil { Image(systemName: "checkmark").foregroundStyle(.tint) }
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
            .listRowBackground(Theme.card)
            Section {
                ForEach(options) { o in
                    Button { selection = o.code; dismiss() } label: {
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(Store.currencySymbol(for: o.code) + " " + o.code).font(.headline)
                                Text(o.name).font(.caption).foregroundStyle(.secondary).lineLimit(2)
                            }
                            Spacer(minLength: 8)
                            if selection == o.code { Image(systemName: "checkmark").foregroundStyle(.tint) }
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
            .listRowBackground(Theme.card)
        }
        .themedNav("Sheet Currency")
        .searchable(text: $query, prompt: "Search currencies")
        .scrollDismissesKeyboard(.interactively)
    }
}
