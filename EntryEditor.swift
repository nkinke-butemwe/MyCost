import SwiftUI
import PhotosUI

// MARK: - Entry editor (amount on top, icon bar, description)

struct EntryEditorView: View {
    @EnvironmentObject private var store: Store
    @EnvironmentObject private var extras: ExtrasStore
    @Environment(\.dismiss) private var dismiss
    let sheetID: UUID
    let isNew: Bool
    let splitOf: Entry?
    let prefilled: Bool
    @State private var entry: Entry
    @State private var amountText: String
    @State private var entryType: EntryType
    @State private var showPlaces = false
    @State private var showCategories = false
    @State private var showDate = false
    @State private var dateMode: DateMode = .both
    @State private var showPresets = false
    @State private var photo: PhotosPickerItem?
    @State private var photoLoading = false
    @State private var photoError: String?
    @State private var presetID: UUID?
    @State private var saveAsPreset = false
    @State private var feeText: String
    @State private var homeText: String
    @State private var feeTouched: Bool
    @State private var tags: [String] = []
    @State private var tagText = ""
    @State private var transferMode = false
    @State private var transferTarget: UUID?
    @State private var noteRefresh = UUID()
    @State private var showFee = false
    @State private var showPad = false
    @FocusState private var focus: Field?
    private enum Field { case amount, note, fee, tag }

    /// What the inline date scroller shows.
    private enum DateMode: String, CaseIterable, Identifiable {
        case both = "Date and time", date = "Date", time = "Time"
        var id: String { rawValue }
        var components: DatePickerComponents {
            switch self {
            case .both: [.date, .hourAndMinute]
            case .date: [.date]
            case .time: [.hourAndMinute]
            }
        }
    }

    init(sheetID: UUID, draft: EntryDraft) {
        self.sheetID = sheetID
        self.isNew = draft.isNew
        self.splitOf = draft.splitOf
        self.prefilled = draft.prefilled
        _feeTouched = State(initialValue: draft.prefilled)
        _tags = State(initialValue: draft.entry.tags)
        _entry = State(initialValue: draft.entry)
        _entryType = State(initialValue: draft.entry.type)
        _feeText = State(initialValue: draft.entry.fee.map { Self.plain($0) } ?? "")
        _homeText = State(initialValue: draft.entry.homeAmount.map { Self.plain($0) } ?? "")
        _amountText = State(initialValue: draft.isNew && !draft.prefilled ? "" : Self.plain(abs(draft.entry.amount)))
    }

    private static func plain(_ v: Double) -> String {
        v.formatted(.number.grouping(.never).precision(.fractionLength(0...2)))
    }

    // MARK: Derived

    private var thirdPartySheet: CostSheet? { store.sheets.first { $0.id == sheetID && $0.isThirdParty } }
    private var fundingOptions: [CostSheet] {
        guard let s = thirdPartySheet else { return [] }
        return store.sheets.filter { s.linkedSheetIDs.contains($0.id) || $0.id == entry.fundingSheetID }
    }
    private var needsFunding: Bool { thirdPartySheet != nil && entry.fundingSheetID == nil }
    private var thisSheet: CostSheet? { store.sheets.first { $0.id == sheetID } }
    /// The sheet's own currency (the app currency unless the sheet was given another one).
    private var sheetCode: String { thisSheet.map { store.currency(of: $0) } ?? store.currencyCode }
    private var sheetSymbol: String { Store.currencySymbol(for: sheetCode) }
    private func money(_ v: Double) -> String { Store.money(v, code: sheetCode) }
    private var foreignSheet: Bool { thisSheet.map { store.isForeign($0) } ?? false }
    /// Money coming in to a foreign-currency sheet can say what it cost in the app currency.
    private var showsHome: Bool { foreignSheet && splitOf == nil && entryType == .income && !transferMode }
    private var parsedHome: Double? {
        guard !homeText.trimmed.isEmpty, let v = AmountMath.evaluate(homeText), v > 0 else { return nil }
        return (v * 100).rounded() / 100
    }
    private var homeInvalid: Bool { showsHome && !homeText.trimmed.isEmpty && parsedHome == nil }

    /// The amount after any arithmetic the user typed (e.g. 12+3*2).
    private var parsedAmount: Double? {
        guard let v = AmountMath.evaluate(amountText), v > 0 else { return nil }
        return (v * 100).rounded() / 100
    }
    private var splitRemaining: Double? {
        guard let o = splitOf, let a = parsedAmount else { return nil }
        return abs(o.amount) - a
    }
    private var parsedFee: Double? {
        guard !feeText.trimmed.isEmpty, let v = AmountMath.evaluate(feeText), v > 0 else { return nil }
        return (v * 100).rounded() / 100
    }
    private var feeInvalid: Bool {
        !feeText.trimmed.isEmpty && (AmountMath.evaluate(feeText).map { $0 < 0 } ?? true)
    }
    /// Splits keep the fee on the original; the receiving half of a transfer carries no fee.
    private var showsFee: Bool { splitOf == nil && !(entry.transferID != nil && entryType == .income) }
    private var feeFooter: String {
        if feeInvalid { return "Check the fee calculation." }
        if transferMode { return "Optional charge, paid by the sending sheet and kept with the transfer." }
        if let f = parsedFee, let a = parsedAmount {
            return entryType == .income
                ? "You receive \(money(max(a - f, 0))) after the \(money(f)) fee."
                : "Total cost \(money(a + f)) including the \(money(f)) fee."
        }
        return "Optional transaction charge, kept with this entry instead of a separate one. You can type 2+0.5."
    }
    /// Other ordinary sheets a transfer can go to / come from.
    private var transferOptions: [CostSheet] { store.sheets.filter { !$0.isThirdParty && $0.id != sheetID && store.currency(of: $0) == sheetCode } }
    private var canTransfer: Bool { isNew && splitOf == nil && thirdPartySheet == nil && !transferOptions.isEmpty }
    private var tagSuggestions: [String] {
        let q = tagText.trimmed.replacingOccurrences(of: "#", with: "")
        return store.allTags.filter { t in
            !tags.contains { $0.compare(t, options: .caseInsensitive) == .orderedSame }
                && (q.isEmpty || t.localizedCaseInsensitiveContains(q))
        }.prefix(8).map { $0 }
    }
    private var splitInvalid: Bool { splitOf != nil && (splitRemaining ?? 0) <= 0 }
    private var ribbon: LinearGradient { entryType == .income ? Theme.incomeGradient : Theme.expenseGradient }
    private var category: Category? { store.category(entry.categoryID) }
    private var canUsePresets: Bool { isNew && splitOf == nil }

    // MARK: Body

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                amountBand
                iconBar
                Form {
                    if showsHome {
                        Section {
                            HStack {
                                Text("Worth in \(store.currencyCode)").foregroundStyle(.secondary)
                                Spacer()
                                Text(store.currencySymbol).foregroundStyle(.secondary)
                                TextField("Optional", text: $homeText)
                                    .keyboardType(.numbersAndPunctuation)
                                    .multilineTextAlignment(.trailing)
                                    .autocorrectionDisabled()
                                    .frame(maxWidth: 140)
                            }
                        } footer: {
                            Text(homeInvalid ? "Check the calculation."
                                 : "What this money cost in \(store.currencyCode). Spending is valued first in, first out. If empty, the latest known rate is used.")
                        }
                        .listRowBackground(Theme.card)
                    }
                    if transferMode {
                        Section {
                            Picker(entryType == .income ? "From sheet" : "To sheet", selection: $transferTarget) {
                                ForEach(transferOptions) { Text($0.name).tag(Optional($0.id)) }
                            }
                        } footer: {
                            Text(entryType == .income
                                 ? "Adds an expense to the chosen sheet and an income here."
                                 : "Adds an expense here and an income to the chosen sheet.")
                        }
                        .listRowBackground(Theme.card)
                    }
                    if let o = splitOf {
                        Section {
                            if let r = splitRemaining, r > 0 {
                                Text("The original keeps \(money(r)).")
                            } else {
                                Text("Enter an amount below \(money(abs(o.amount))). It is taken from the original entry.")
                            }
                        }
                        .foregroundStyle(.secondary)
                        .listRowBackground(Theme.card)
                    }
                    if let data = entry.photoData, let image = UIImage(data: data) {
                        Section("Photo") {
                            Image(uiImage: image).resizable().scaledToFit().frame(maxHeight: 220)
                            Button("Remove photo", role: .destructive) { entry.photoData = nil; photo = nil }
                        }
                        .listRowBackground(Theme.card)
                    }
                    if photoLoading || photoError != nil {
                        Section {
                            if photoLoading { ProgressView("Loading photo…") }
                            if let photoError { Text(photoError).foregroundStyle(.red) }
                        }
                        .listRowBackground(Theme.card)
                    }
                    Section {
                        TextField("Description", text: $entry.note, axis: .vertical)
                            .lineLimit(6...14)
                            .focused($focus, equals: .note)
                            .id(noteRefresh)
                    }
                    .listRowBackground(Theme.card)
                    Section {
                        if !tags.isEmpty {
                            LazyVGrid(columns: [GridItem(.adaptive(minimum: 90), spacing: 8, alignment: .leading)],
                                      alignment: .leading, spacing: 8) {
                                ForEach(tags, id: \.self) { t in
                                    HStack(spacing: 4) {
                                        Text("#" + t).lineLimit(1)
                                        Button { tags.removeAll { $0 == t } } label: {
                                            Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary)
                                        }
                                        .buttonStyle(.borderless)
                                        .accessibilityLabel("Remove tag \(t)")
                                    }
                                    .font(.footnote.weight(.medium))
                                    .padding(.horizontal, 10).padding(.vertical, 6)
                                    .background(Capsule().fill(Color(.tertiarySystemFill)))
                                }
                            }
                        }
                        HStack {
                            TextField("Add tag", text: $tagText)
                                .focused($focus, equals: .tag)
                                .submitLabel(.done)
                                .onSubmit(addTag)
                                .autocorrectionDisabled()
                                .textInputAutocapitalization(.never)
                            Button("Add", action: addTag)
                                .buttonStyle(.borderless)
                                .disabled(tagText.trimmed.isEmpty)
                        }
                        if !tagSuggestions.isEmpty {
                            ScrollView(.horizontal, showsIndicators: false) {
                                HStack(spacing: 8) {
                                    ForEach(tagSuggestions, id: \.self) { t in
                                        Button { tags.append(t); tagText = "" } label: {
                                            Text("#" + t).font(.footnote)
                                                .padding(.horizontal, 10).padding(.vertical, 6)
                                                .background(Capsule().stroke(Color.secondary.opacity(0.5)))
                                        }
                                        .buttonStyle(.borderless)
                                    }
                                }
                            }
                        }
                    } header: {
                        Text("Tags")
                    } footer: {
                        Text("Add as many as you like; separate several with commas.")
                    }
                    .listRowBackground(Theme.card)
                    if canUsePresets {
                        Section {
                            Toggle("Save as preset", isOn: $saveAsPreset)
                        } footer: {
                            Text("Keeps the amount, fee, category, place and description for quick reuse.")
                        }
                        .listRowBackground(Theme.card)
                    }
                }
                .scrollDismissesKeyboard(.interactively)
                if showDate { datePanel }
                if showPad {
                    CalcKeypad(text: $amountText) { withAnimation { showPad = false } }
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                }
            }
            .navigationBarTitleDisplayMode(.inline)
            .themedBar(ribbon)
            .toolbar {
                ToolbarItem(placement: .principal) {
                    if splitOf != nil {
                        Text("Split · \(entryType.rawValue)").font(.headline).foregroundStyle(.white)
                    } else {
                        Button {
                            withAnimation { entryType = entryType == .expense ? .income : .expense }
                        } label: {
                            HStack(spacing: 5) {
                                Text(entryType.rawValue).font(.headline)
                                Image(systemName: "arrow.left.arrow.right").font(.caption)
                            }
                            .foregroundStyle(.white)
                        }
                        .accessibilityLabel("Entry type: \(entryType.rawValue)")
                        .accessibilityHint("Tap to switch between expense and income")
                    }
                }
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save", action: save)
                        .disabled(parsedAmount == nil || photoLoading || needsFunding || splitInvalid || feeInvalid || homeInvalid
                                   || (transferMode && transferTarget == nil))
                }
                ToolbarItemGroup(placement: .keyboard) {
                    
                    Spacer()
                    Button("Done") { focus = nil }
                }
            }
            .sheet(isPresented: $showPlaces) { PlacePickerView(selection: $entry.place) }
            .sheet(isPresented: $showCategories) {
                CategoryPickerSheet(selection: $entry.categoryID, sheetID: sheetID,
                                    allowsTransfer: canTransfer, transfer: $transferMode)
            }
            .sheet(isPresented: $showPresets) { PresetPickerView { load($0) } }
            .sheet(isPresented: $showFee) { FeeSheet(text: $feeText, footer: feeFooter, symbol: sheetSymbol) }
            .onChange(of: feeText) { _, _ in if showFee { feeTouched = true } }
            .task(id: photo) { await loadPhoto() }
            .onAppear { if isNew && !prefilled { showPad = true } }
            .onChange(of: entry.place) { _, p in
                prefillFee(p)
                entry.address = store.address(forPlace: p)
            }
            .onChange(of: transferMode) { _, on in
                if on && transferTarget == nil { transferTarget = transferOptions.first?.id }
            }
            .onChange(of: focus) { _, f in if f != nil { withAnimation { showDate = false; showPad = false } } }
        }
    }

    // MARK: Amount band

    private var amountBand: some View {
        VStack(spacing: 4) {
            HStack(spacing: 8) {
                Text(sheetSymbol)
                    .font(.system(size: 26, weight: .semibold, design: .rounded))
                    .opacity(0.85)
                Text(amountText.isEmpty ? "0" : amountText)
                    .font(.system(size: 44, weight: .medium, design: .rounded).monospacedDigit())
                    .opacity(amountText.isEmpty ? 0.5 : 1)
                    .lineLimit(1).minimumScaleFactor(0.5)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(.horizontal, 24)
            if AmountMath.hasOperator(amountText) {
                if let v = parsedAmount {
                    Text("= \(money(v))").font(.subheadline.weight(.semibold).monospacedDigit()).opacity(0.9)
                } else {
                    Text("Check the calculation").font(.subheadline).opacity(0.9)
                }
            } else if !amountText.trimmed.isEmpty && parsedAmount == nil {
                Text("Enter an amount greater than 0").font(.subheadline).opacity(0.9)
            }
        }
        .foregroundStyle(.white)
        .frame(maxWidth: .infinity, minHeight: 84)
        .padding(.bottom, 8)
        .background(ribbon.ignoresSafeArea(edges: .top))
        .contentShape(Rectangle())
        .onTapGesture { focus = nil; withAnimation { showPad = true; showDate = false } }
    }

    // MARK: Icon bar: category, place, photo, time

    private var hasExtraRow: Bool { showsFee || canUsePresets || thirdPartySheet != nil }

    private var iconBar: some View {
        VStack(spacing: 0) {
            topBarRow
            if hasExtraRow {
                Rectangle().fill(Color.primary.opacity(0.12)).frame(height: 1)
                extraBarRow
            }
        }
        .background(Theme.card)
    }

    /// Fee, preset and account share the icon bar's look, in a second row with the same column width.
    private var extraBarRow: some View {
        let items = [showsFee, canUsePresets, thirdPartySheet != nil].filter { $0 }.count
        return HStack(spacing: 0) {
            if showsFee {
                barButton(label: feeInvalid ? "Check fee" : (parsedFee.map { money($0) } ?? "Fee")) {
                    Image(systemName: "banknote.fill").font(.title2)
                } action: { focus = nil; showFee = true }
                if items > 1 { divider }
            }
            if canUsePresets {
                barButton(label: presetID != nil ? "Preset loaded" : "Preset") {
                    Image(systemName: "square.stack.3d.up.fill").font(.title2)
                } action: { focus = nil; showPresets = true }
                .disabled(extras.presets.isEmpty)
                .opacity(extras.presets.isEmpty ? 0.45 : 1)
                if thirdPartySheet != nil { divider }
            }
            if thirdPartySheet != nil {
                Menu {
                    Picker("Account", selection: $entry.fundingSheetID) {
                        Text("Select account").tag(UUID?.none)
                        ForEach(fundingOptions) { Text($0.name).tag(Optional($0.id)) }
                    }
                } label: {
                    barLabel(label: store.sheets.first { $0.id == entry.fundingSheetID }?.name ?? "Select account") {
                        Image(systemName: "arrow.left.arrow.right.circle.fill").font(.title2)
                    }
                }
            }
            ForEach(0..<max(0, 4 - items), id: \.self) { _ in
                Color.clear.frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .frame(height: 74)
    }

    private var topBarRow: some View {
        HStack(spacing: 0) {
            barButton(label: transferMode ? "Transfer" : (category?.name ?? "Category")) {
                if transferMode { Image(systemName: "arrow.left.arrow.right.circle.fill").font(.title2) }
                else if let category { CategoryBadge(category: category, size: 30) }
                else { Image(systemName: "square.grid.2x2.fill").font(.title2) }
            } action: { focus = nil; showCategories = true }
            divider
            barButton(label: entry.place.trimmed.isEmpty ? "Place" : entry.place.trimmed) {
                Image(systemName: "mappin.circle.fill").font(.title2)
            } action: { focus = nil; showPlaces = true }
            divider
            PhotosPicker(selection: $photo, matching: .images) {
                barLabel(label: entry.photoData == nil ? "Photo" : "Replace") {
                    if let d = entry.photoData, let ui = UIImage(data: d) {
                        Image(uiImage: ui).resizable().scaledToFill()
                            .frame(width: 30, height: 30).clipShape(RoundedRectangle(cornerRadius: 6))
                    } else {
                        Image(systemName: "photo.fill").font(.title2)
                    }
                }
            }
            .buttonStyle(.plain)
            divider
            barButton(label: timeLabel) {
                Image(systemName: "clock.fill").font(.title2)
            } action: { focus = nil; withAnimation { showDate.toggle(); if showDate { showPad = false } } }
            .background(showDate ? Color.primary.opacity(0.08) : Color.clear)
        }
        .frame(height: 74)
    }

    /// Inline date and time scroller (wheels), shown at the bottom instead of a separate screen.
    private var datePanel: some View {
        VStack(spacing: 4) {
            Picker("Show", selection: $dateMode) {
                ForEach(DateMode.allCases) { Text($0.rawValue).tag($0) }
            }
            .pickerStyle(.segmented)
            DatePicker("", selection: $entry.date, displayedComponents: dateMode.components)
                .datePickerStyle(.wheel)
                .labelsHidden()
                .frame(maxWidth: .infinity)
        }
        .padding(.horizontal, 16).padding(.top, 10).padding(.bottom, 4)
        .background(Theme.card)
        .overlay(alignment: .top) { Divider() }
        .transition(.move(edge: .bottom).combined(with: .opacity))
    }

    private var timeLabel: String {
        let d = Calendar.current.isDateInToday(entry.date)
            ? "Today" : entry.date.formatted(.dateTime.day().month(.abbreviated))
        return d + " " + entry.date.formatted(date: .omitted, time: .shortened)
    }

    private var divider: some View { Rectangle().fill(Color.primary.opacity(0.12)).frame(width: 1) }

    private func barButton<Icon: View>(label: String, @ViewBuilder icon: () -> Icon,
                                       action: @escaping () -> Void) -> some View {
        Button(action: action) { barLabel(label: label, icon: icon) }.buttonStyle(.plain)
    }

    private func barLabel<Icon: View>(label: String, @ViewBuilder icon: () -> Icon) -> some View {
        VStack(spacing: 4) {
            icon().frame(height: 30)
            Text(label).font(.caption2.weight(.medium)).lineLimit(1).minimumScaleFactor(0.7)
        }
        .foregroundStyle(.primary)
        .padding(.horizontal, 4)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .contentShape(Rectangle())
    }

    // MARK: Actions

    private func addTag() {
        for part in tagText.split(separator: ",") {
            let t = part.trimmingCharacters(in: CharacterSet(charactersIn: "# ").union(.whitespacesAndNewlines))
            guard !t.isEmpty, !tags.contains(where: { $0.compare(t, options: .caseInsensitive) == .orderedSame }) else { continue }
            tags.append(t)
        }
        tagText = ""
    }

    private func load(_ p: EntryPreset) {
        transferMode = false
        tags = p.tags ?? []
        noteRefresh = UUID()       // makes the description field redraw with the preset's text
        entryType = p.type
        amountText = Self.plain(p.amount)
        feeTouched = true
        feeText = p.fee.map { Self.plain($0) } ?? ""
        entry.categoryID = p.categoryID
        entry.place = p.place
        entry.note = p.note
        entry.date = .now          // always today, never the date the preset was made
        presetID = p.id
    }

    /// New entries pick up the fee last used at the same place, until the user touches the field.
    private func prefillFee(_ place: String) {
        guard isNew, showsFee, !feeTouched, feeText.trimmed.isEmpty,
              let f = store.lastFee(forPlace: place) else { return }
        feeText = Self.plain(f)
    }

    private func save() {
        guard let amount = parsedAmount else { return }
        addTag()
        entry.tags = tags
        if transferMode, canTransfer, let dest = transferTarget {
            // A transfer made from this sheet: an expense in the sending sheet, an income in the receiving one.
            let out = entryType == .expense
            store.addTransfer(from: out ? sheetID : dest, to: out ? dest : sheetID, amount: amount,
                              date: entry.date, note: entry.note.trimmed, fee: parsedFee,
                              outID: out ? entry.id : nil, inID: out ? nil : entry.id)
            store.save()
            dismiss()
            return
        }
        entry.amount = entryType == .income ? -amount : amount
        entry.fee = showsFee ? parsedFee : nil
        entry.homeAmount = showsHome ? parsedHome : nil
        entry.place = entry.place.trimmed
        entry.note = entry.note.trimmed
        if let original = splitOf {
            store.splitEntry(original.id, in: sheetID, with: entry)
        } else {
            store.upsertEntry(entry, in: sheetID)
        }
        if let presetID { extras.bumpPreset(presetID) }
        if saveAsPreset && canUsePresets {
            let name = !entry.place.isEmpty ? entry.place
                : (!entry.note.isEmpty ? String(entry.note.prefix(30)) : (category?.name ?? entryType.rawValue))
            extras.addPreset(EntryPreset(name: name, amount: amount, type: entryType,
                                         categoryID: entry.categoryID, place: entry.place, note: entry.note,
                                         uses: presetID == nil ? 1 : 0, fee: parsedFee,
                                         tags: tags.isEmpty ? nil : tags))
        }
        store.save()
        extras.save()
        dismiss()
    }

    private func loadPhoto() async {
        guard let photo else { return }
        photoLoading = true
        photoError = nil
        defer { photoLoading = false }
        do {
            guard let data = try await photo.loadTransferable(type: Data.self),
                  let image = UIImage(data: data) else { throw PhotoLoadError.invalidImage }
            try Task.checkCancellation()
            let scale = min(1, 1600 / max(image.size.width, image.size.height))
            let size = CGSize(width: image.size.width * scale, height: image.size.height * scale)
            let format = UIGraphicsImageRendererFormat()
            format.scale = 1
            let resized = UIGraphicsImageRenderer(size: size, format: format).image { _ in
                image.draw(in: CGRect(origin: .zero, size: size))
            }
            guard let encoded = resized.jpegData(compressionQuality: 0.8) else { throw PhotoLoadError.invalidImage }
            entry.photoData = encoded
        } catch is CancellationError { return }
        catch { photoError = "Unable to load this photo. Please choose another." }
    }
    private enum PhotoLoadError: Error { case invalidImage }
}

// MARK: - Small pickers

struct DateTimeSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Binding var date: Date

    var body: some View {
        NavigationStack {
            Form {
                DatePicker("Date and time", selection: $date, displayedComponents: [.date, .hourAndMinute])
                    .datePickerStyle(.graphical)
                    .listRowBackground(Theme.card)
                Button("Set to now") { date = .now }.listRowBackground(Theme.card)
            }
            .themedNav("Date and time")
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
        }
        .presentationDetents([.large])
    }
}

struct CategoryPickerSheet: View {
    @EnvironmentObject private var store: Store
    @Environment(\.dismiss) private var dismiss
    @Binding var selection: UUID?
    /// Only categories available in this sheet are listed.
    var sheetID: UUID? = nil
    /// Offers "Transfer" as a category (a transfer to another sheet).
    var allowsTransfer = false
    @Binding var transfer: Bool
    @State private var query = ""
    @State private var hidden: Set<String> = []
    @State private var draft: CategoryDraft?

    /// Groups A to Z with their categories A to Z; categories without a group come last.
    private var sections: [(title: String, items: [Category])] {
        let q = query.trimmed
        let all = store.categories
            .filter { $0.isAvailable(in: sheetID) }
            .filter { q.isEmpty || $0.name.localizedCaseInsensitiveContains(q) }
            .sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
        var out: [(title: String, items: [Category])] = []
        for g in store.categoryGroupNames {
            let items = all.filter { ($0.groupName ?? "").trimmed.compare(g, options: .caseInsensitive) == .orderedSame }
            if !items.isEmpty { out.append((g, items)) }
        }
        let loose = all.filter { ($0.groupName ?? "").trimmed.isEmpty }
        if !loose.isEmpty { out.append((store.categoryGroupNames.isEmpty ? "Categories" : "Other", loose)) }
        return out
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 22) {
                    if query.trimmed.isEmpty {
                        Button { selection = nil; transfer = false; dismiss() } label: {
                            HStack(spacing: 10) {
                                Image(systemName: "minus.circle")
                                Text("No category")
                                Spacer()
                                if selection == nil && !transfer { Image(systemName: "checkmark").foregroundStyle(.tint) }
                            }
                            .padding(14)
                            .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Theme.card))
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                    if allowsTransfer && query.trimmed.isEmpty {
                        Button { selection = nil; transfer = true; dismiss() } label: {
                            HStack(spacing: 10) {
                                Image(systemName: "arrow.left.arrow.right")
                                Text("Transfer")
                                Spacer()
                                if transfer { Image(systemName: "checkmark").foregroundStyle(.tint) }
                            }
                            .padding(14)
                            .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Theme.card))
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                    ForEach(sections, id: \.title) { sec in
                        let open = !query.trimmed.isEmpty || !hidden.contains(sec.title)
                        VStack(alignment: .leading, spacing: 12) {
                            HStack {
                                Text(sec.title).font(.title3.weight(.semibold)).lineLimit(1)
                                Spacer()
                                Button {
                                    withAnimation(.snappy) {
                                        if hidden.contains(sec.title) { hidden.remove(sec.title) }
                                        else { hidden.insert(sec.title) }
                                    }
                                } label: {
                                    Image(systemName: open ? "eye" : "eye.slash").font(.title3).padding(4)
                                }
                                .buttonStyle(.plain)
                                .accessibilityLabel(open ? "Hide \(sec.title)" : "Show \(sec.title)")
                            }
                            Divider()
                            if open {
                                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), alignment: .top), count: 3),
                                          spacing: 18) {
                                    ForEach(sec.items) { cell($0) }
                                }
                            }
                        }
                    }
                    if sections.isEmpty {
                        Text(store.categories.isEmpty ? "No categories yet. Tap + to add one." : "No matching categories.")
                            .foregroundStyle(.secondary).frame(maxWidth: .infinity).padding(.top, 20)
                    }
                }
                .padding(.horizontal, 20).padding(.top, 12).padding(.bottom, 12)
            }
            .scrollDismissesKeyboard(.interactively)
            .safeAreaInset(edge: .bottom) { searchBar }
            .themedNav("Categories")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button { dismiss() } label: { Image(systemName: "xmark") }
                        .accessibilityLabel("Close")
                }
                ToolbarItemGroup(placement: .primaryAction) {
                    NavigationLink { CategoriesView() } label: { Image(systemName: "square.and.pencil") }
                        .accessibilityLabel("Edit categories")
                    Button {
                        draft = CategoryDraft(
                            category: Category(name: "", iconID: store.icons.first?.id, colorHex: "3B82F6"),
                            isNew: true)
                    } label: { Image(systemName: "plus") }
                        .accessibilityLabel("New category")
                }
            }
            .sheet(item: $draft) { CategoryEditorView(draft: $0) }
        }
        .presentationDetents([.medium, .large])
    }

    private func cell(_ c: Category) -> some View {
        Button { selection = c.id; transfer = false; dismiss() } label: {
            VStack(spacing: 8) {
                CategoryBadge(category: c, size: 60)
                    .overlay(alignment: .bottomTrailing) {
                        if selection == c.id {
                            Image(systemName: "checkmark.circle.fill")
                                .font(.title3).foregroundStyle(Color.white, Theme.sheetTint)
                        }
                    }
                Text(c.name)
                    .font(.footnote.weight(.semibold)).multilineTextAlignment(.center).lineLimit(2)
            }
            .frame(maxWidth: .infinity)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private var searchBar: some View {
        HStack(spacing: 10) {
            Image(systemName: "magnifyingglass").font(.title3.weight(.bold))
            TextField("Search", text: $query)
                .autocorrectionDisabled()
                .submitLabel(.search)
            if !query.isEmpty {
                Button { query = "" } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary) }
                    .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 18).padding(.vertical, 14)
        .background(Capsule().fill(.regularMaterial))
        .overlay(Capsule().stroke(Color.primary.opacity(0.1), lineWidth: 1))
        .padding(.horizontal, 20).padding(.bottom, 6)
    }

}

struct PlaceRow: Identifiable {
    let name: String
    let address: String
    var id: String { name }
}

struct PlaceEditTarget: Identifiable {
    let id = UUID()
    let original: String?
    var initialName = ""
}

/// Creates a place or edits one (name and address). A rename updates every entry and preset that used it.
struct PlaceEditorView: View {
    @EnvironmentObject private var store: Store
    @EnvironmentObject private var extras: ExtrasStore
    @Environment(\.dismiss) private var dismiss
    let original: String?
    var initialName = ""
    var onSaved: ((String) -> Void)? = nil
    @State private var name = ""
    @State private var address = ""
    @State private var loaded = false
    @FocusState private var focused: Bool

    var body: some View {
        NavigationStack {
            Form {
                Section("Name") {
                    TextField("Place name", text: $name).focused($focused)
                }
                .listRowBackground(Theme.card)
                Section {
                    TextField("Address (optional)", text: $address, axis: .vertical).lineLimit(1...4)
                } header: { Text("Address") } footer: {
                    Text(original == nil ? "Saved with the place and added to entries that use it."
                                         : "Renaming or changing the address updates every entry at this place.")
                }
                .listRowBackground(Theme.card)
            }
            .themedNav(original == nil ? "New Place" : "Edit Place")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        let final = store.savePlace(original: original, name: name, address: address)
                        if let old = original, old != final {
                            for i in extras.presets.indices
                            where extras.presets[i].place.compare(old, options: [.caseInsensitive, .diacriticInsensitive]) == .orderedSame {
                                extras.presets[i].place = final
                            }
                            extras.save()
                        }
                        store.save()
                        onSaved?(final)
                        dismiss()
                    }.disabled(name.trimmed.isEmpty)
                }
            }
            .keyboardDoneToolbar()
            .onAppear {
                guard !loaded else { return }
                loaded = true
                if let o = original { name = o; address = store.address(forPlace: o) }
                else { name = initialName; focused = true }
            }
        }
        .presentationDetents([.medium, .large])
    }
}

struct PlacePickerView: View {
    @EnvironmentObject private var store: Store
    @Environment(\.dismiss) private var dismiss
    @Binding var selection: String
    @State private var query = ""
    // The place list is built once (and after an edit), not on every keystroke, so typing stays fast.
    @State private var rows: [PlaceRow] = []
    @State private var editing: PlaceEditTarget?

    private var matches: [PlaceRow] {
        let q = query.trimmed
        guard !q.isEmpty else { return rows }
        return rows.filter { $0.name.localizedCaseInsensitiveContains(q) || $0.address.localizedCaseInsensitiveContains(q) }
    }
    private var exists: Bool {
        let q = query.trimmed
        return rows.contains { $0.name.compare(q, options: [.caseInsensitive, .diacriticInsensitive]) == .orderedSame }
    }

    private func reload() {
        let addresses = store.placeAddressMap()
        rows = store.placesByRecency.map { PlaceRow(name: $0, address: addresses[$0.lowercased()] ?? "") }
    }

    var body: some View {
        NavigationStack {
            List {
                Button { selection = ""; dismiss() } label: {
                    HStack {
                        Text("—")
                        Spacer()
                        if selection.trimmed.isEmpty { Image(systemName: "checkmark") }
                    }
                }
                .listRowBackground(Theme.card)
                if !query.trimmed.isEmpty && !exists {
                    Button { editing = PlaceEditTarget(original: nil, initialName: query.trimmed) } label: {
                        VStack(alignment: .leading, spacing: 3) {
                            Text("Create '\(query.trimmed)'").font(.headline)
                            Text("Create a custom location, with an optional address").foregroundStyle(.secondary)
                        }
                    }
                    .listRowBackground(Theme.card)
                }
                Section("Recently used") {
                    ForEach(matches) { row in
                        HStack(spacing: 10) {
                            Button { selection = row.name; dismiss() } label: {
                                HStack {
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(row.name)
                                        if !row.address.isEmpty {
                                            Text(row.address).font(.caption).foregroundStyle(.secondary).lineLimit(2)
                                        }
                                    }
                                    Spacer()
                                    if row.name == selection { Image(systemName: "checkmark") }
                                }
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.borderless)
                            Button { editing = PlaceEditTarget(original: row.name) } label: {
                                Image(systemName: "pencil.circle").font(.title3).foregroundStyle(.secondary)
                            }
                            .buttonStyle(.borderless)
                            .accessibilityLabel("Edit \(row.name)")
                        }
                    }
                    if matches.isEmpty { Text("Search for a place to create it.").foregroundStyle(.secondary) }
                }
                .listRowBackground(Theme.card)
            }
            .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: "Search places")
            .themedNav("Select place")
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } } }
            .onAppear { if rows.isEmpty { reload() } }
            .sheet(item: $editing) { target in
                PlaceEditorView(original: target.original, initialName: target.initialName) { final in
                    if let old = target.original {
                        if selection.compare(old, options: [.caseInsensitive, .diacriticInsensitive]) == .orderedSame { selection = final }
                        reload()
                    } else {
                        selection = final
                        dismiss()
                    }
                }
            }
        }
    }
}

// MARK: - Presets

struct PresetPickerView: View {
    @EnvironmentObject private var store: Store
    @EnvironmentObject private var extras: ExtrasStore
    @Environment(\.dismiss) private var dismiss
    var onPick: ((EntryPreset) -> Void)? = nil

    /// Presets in category order, most used first inside each category.
    private var groups: [(id: UUID?, presets: [EntryPreset])] {
        var out: [(id: UUID?, presets: [EntryPreset])] = []
        for p in extras.sortedPresets(store) {
            if let i = out.firstIndex(where: { $0.id == p.categoryID }) { out[i].presets.append(p) }
            else { out.append((p.categoryID, [p])) }
        }
        return out
    }

    var body: some View {
        NavigationStack {
            List {
                if extras.presets.isEmpty {
                    Text("No presets yet. Tick Save as preset when adding an entry.")
                        .foregroundStyle(.secondary).listRowBackground(Theme.card)
                }
                ForEach(groups, id: \.id) { g in
                    Section(store.category(g.id)?.name ?? "Uncategorized") {
                        ForEach(g.presets) { p in
                            Button {
                                if let onPick { onPick(p); dismiss() }
                            } label: {
                                HStack {
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(p.name).lineLimit(1)
                                        if !p.note.trimmed.isEmpty {
                                            Text(p.note.trimmed).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                                        }
                                        Text(p.uses == 0 ? "Not used yet" : "Used \(p.uses)×")
                                            .font(.caption).foregroundStyle(.secondary)
                                    }
                                    Spacer()
                                    Text(store.money(p.amount)).font(.subheadline.weight(.semibold).monospacedDigit())
                                        .foregroundStyle(p.type == .expense ? Theme.negative : Theme.positive)
                                }
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .swipeActions {
                                Button(role: .destructive) { extras.deletePreset(p.id) } label: {
                                    Label("Delete", systemImage: "trash")
                                }
                            }
                        }
                    }
                    .listRowBackground(Theme.card)
                }
            }
            .themedNav("Presets")
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button(onPick == nil ? "Done" : "Cancel") { dismiss() } }
            }
        }
        .presentationDetents([.medium, .large])
    }
}

// MARK: - Tiles and fee sheet

private struct FeeSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Binding var text: String
    let footer: String
    let symbol: String

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Text("Fee").foregroundStyle(.secondary)
                        Spacer()
                        Text(symbol + " " + (text.isEmpty ? "0" : text))
                            .font(.system(size: 30, weight: .medium, design: .rounded).monospacedDigit())
                            .foregroundStyle(text.isEmpty ? Color.secondary : Color.primary)
                            .lineLimit(1).minimumScaleFactor(0.4)
                    }
                    Text(footer).font(.footnote).foregroundStyle(.secondary)
                }
                .padding(20)
                Spacer(minLength: 0)
                CalcKeypad(text: $text) { dismiss() }
            }
            .themedNav("Fee")
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
        }
        .presentationDetents([.height(470)])
    }
}
