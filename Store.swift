import SwiftUI
import Combine

final class Store: ObservableObject {
    @Published var places: [String] = []
    @Published var sheets: [CostSheet] = []
    @Published var groups: [SheetGroup] = []
    @Published var categories: [Category] = []
    @Published var icons: [IconItem] = []
    @Published var budget: [BudgetItem] = []
    /// Custom ribbon colour (hex); nil keeps the default pink.
    @Published var ribbonHex: String?
    /// Category used for stand-alone charge entries; together with attached fees it forms the fee statistics.
    @Published var feeCategoryID: UUID?
    /// Sheets the Overview "Spent this month" graph draws from; nil = every own (non third-party) sheet.
    @Published var overviewSheetIDs: [UUID]?
    /// Addresses of places, keyed by the lowercased place name.
    @Published var placeAddresses: [String: String] = [:]
    /// Saved order of category group names; groups not listed follow A to Z.
    @Published var categoryGroupOrder: [String]?
    @Published var currencyCode: String = Locale.current.currency?.identifier ?? "USD"

    private var bag = Set<AnyCancellable>()
    private let imageCache = NSCache<NSString, UIImage>()

    struct Snapshot: Codable {
        var sheets: [CostSheet]
        var groups: [SheetGroup]
        var categories: [Category]
        var icons: [IconItem]
        var currencyCode: String
        var places: [String]?
        var budget: [BudgetItem]?
        var ribbonHex: String?
        var feeCategoryID: UUID?
        var overviewSheetIDs: [UUID]?
        var placeAddresses: [String: String]?
        var categoryGroupOrder: [String]?
    }

    private static var fileURL: URL { URL.documentsDirectory.appending(path: "costtracker.json") }
    private static var iconsDir: URL { URL.documentsDirectory.appending(path: "icons", directoryHint: .isDirectory) }

    init() {
        if !load() { seedDefaults() }
        // Auto-save shortly after any change.
        objectWillChange
            .debounce(for: .seconds(0.5), scheduler: RunLoop.main)
            .sink { [weak self] _ in self?.save() }
            .store(in: &bag)
    }

    // MARK: Persistence

    private func load() -> Bool {
        guard let data = try? Data(contentsOf: Self.fileURL),
              let snap = try? JSONDecoder().decode(Snapshot.self, from: data) else { return false }
        apply(snap)
        return true
    }

    private func apply(_ snap: Snapshot) {
        sheets = snap.sheets; groups = snap.groups
        categories = snap.categories; icons = snap.icons
        currencyCode = snap.currencyCode
        places = snap.places ?? []
        budget = snap.budget ?? []
        ribbonHex = snap.ribbonHex
        feeCategoryID = snap.feeCategoryID
        overviewSheetIDs = snap.overviewSheetIDs
        placeAddresses = snap.placeAddresses ?? [:]
        categoryGroupOrder = snap.categoryGroupOrder
        Theme.storeRibbon(snap.ribbonHex)
    }

    // MARK: Backup support

    func makeSnapshot() -> Snapshot {
        Snapshot(sheets: sheets, groups: groups, categories: categories, icons: icons,
                 currencyCode: currencyCode, places: places, budget: budget, ribbonHex: ribbonHex,
                 feeCategoryID: feeCategoryID, overviewSheetIDs: overviewSheetIDs, placeAddresses: placeAddresses,
                 categoryGroupOrder: categoryGroupOrder)
    }

    /// Every photo-icon file, by file name, so a backup carries the artwork too.
    func iconFileData() -> [String: Data] {
        let names = (try? FileManager.default.contentsOfDirectory(atPath: Self.iconsDir.path)) ?? []
        var out: [String: Data] = [:]
        for n in names { if let d = try? Data(contentsOf: Self.iconsDir.appending(path: n)) { out[n] = d } }
        return out
    }

    /// Replaces everything with the contents of a backup.
    func restoreSnapshot(_ snap: Snapshot, iconFiles: [String: Data]) {
        let fm = FileManager.default
        try? fm.removeItem(at: Self.iconsDir)
        try? fm.createDirectory(at: Self.iconsDir, withIntermediateDirectories: true)
        for (name, data) in iconFiles where !name.contains("/") {
            try? data.write(to: Self.iconsDir.appending(path: name))
        }
        imageCache.removeAllObjects()
        apply(snap)
        save()
    }

    func save() {
        let snap = Snapshot(sheets: sheets, groups: groups, categories: categories,
                            icons: icons, currencyCode: currencyCode, places: places, budget: budget, ribbonHex: ribbonHex, feeCategoryID: feeCategoryID,
                            overviewSheetIDs: overviewSheetIDs, placeAddresses: placeAddresses,
                 categoryGroupOrder: categoryGroupOrder)
        guard let data = try? JSONEncoder().encode(snap) else { return }
        try? data.write(to: Self.fileURL, options: .atomic)
        writeWidgetSnapshot()   // keeps the Home Screen widget in step (StoreWidget.swift)
    }

    private func seedDefaults() {
        let symbols: [(String, String)] = [
            ("Food", "fork.knife"), ("Coffee", "cup.and.saucer.fill"), ("Transport", "car.fill"),
            ("Fuel", "fuelpump.fill"), ("Home", "house.fill"), ("Shopping", "bag.fill"),
            ("Health", "cross.case.fill"), ("Travel", "airplane"), ("Fun", "gamecontroller.fill"),
            ("Bills", "doc.text.fill"), ("Gifts", "gift.fill"), ("Education", "book.fill"),
            ("Pets", "pawprint.fill"), ("Work", "briefcase.fill"), ("Phone", "iphone"),
            ("Other", "tag.fill")
        ]
        icons = symbols.map { IconItem(name: $0.0, kind: .symbol, value: $0.1) }
        func iconID(_ n: String) -> UUID? { icons.first { $0.name == n }?.id }
        categories = [
            Category(name: "Food", iconID: iconID("Food"), colorHex: "F59E0B"),
            Category(name: "Transport", iconID: iconID("Transport"), colorHex: "3B82F6"),
            Category(name: "Home", iconID: iconID("Home"), colorHex: "10B981"),
            Category(name: "Shopping", iconID: iconID("Shopping"), colorHex: "EC4899"),
            Category(name: "Bills", iconID: iconID("Bills"), colorHex: "8B5CF6"),
            Category(name: "Health", iconID: iconID("Health"), colorHex: "EF4444"),
            Category(name: "Other", iconID: iconID("Other"), colorHex: "6B7280")
        ]
    }

    // MARK: Formatting

    static func currencySymbol(for code: String) -> String {
        if code == "ZMW" { return "K" }
        if code == "ZAR" { return "R" }
        let locale = Locale.availableIdentifiers.lazy.map { Locale(identifier: $0) }
            .first { $0.currency?.identifier == code }
        let formatter = NumberFormatter()
        formatter.locale = locale ?? .current
        formatter.numberStyle = .currency
        formatter.currencyCode = code
        return formatter.currencySymbol ?? code
    }

    static func money(_ value: Double, code: String) -> String {
        let formatter = NumberFormatter()
        formatter.locale = .current
        formatter.numberStyle = .currency
        formatter.currencyCode = code
        formatter.currencySymbol = currencySymbol(for: code)
        // Avoid "-0.00": anything that rounds to zero is shown as plain zero.
        let v = abs(value) < 0.005 ? 0.0 : value
        return formatter.string(from: NSNumber(value: v)) ?? "\(currencySymbol(for: code)) \(v)"
    }

    var currencySymbol: String { Self.currencySymbol(for: currencyCode) }
    func money(_ value: Double) -> String { Self.money(value, code: currencyCode) }

    // MARK: Sheets & groups

    func sheets(in groupID: UUID?) -> [CostSheet] { sheets.filter { $0.groupID == groupID } }
    func groupTotal(_ groupID: UUID?) -> Double { sheets(in: groupID).reduce(0) { $0 + $1.total } }
    /// Balance shown for a sheet: income minus expenses, plus money moved by third-party sheets.
    /// Third-party entries wire into the funding sheet's balance but never appear in its entry list.
    func balance(of sheet: CostSheet) -> Double {
        var b = sheet.balance
        if !sheet.isThirdParty {
            for s in sheets where s.isThirdParty {
                for e in s.entries where e.fundingSheetID == sheet.id { b -= e.cost }
            }
        }
        return b
    }
    /// Group balance. Third-party sheets are left out so money is not counted twice.
    func groupBalance(_ groupID: UUID?) -> Double {
        sheets(in: groupID).filter { countsInTotals($0) }.reduce(0) { $0 + balanceInHome(of: $1) }
    }
    var totalBalance: Double { sheets.filter { countsInTotals($0) }.reduce(0) { $0 + balanceInHome(of: $1) } }

    private func mutateSheet(_ id: UUID, _ body: (inout CostSheet) -> Void) {
        guard let i = sheets.firstIndex(where: { $0.id == id }) else { return }
        body(&sheets[i])
    }

    func reorderSheets(in groupID: UUID?, from source: IndexSet, to destination: Int) {
        let slots = sheets.indices.filter { sheets[$0].groupID == groupID }
        var ordered = slots.map { sheets[$0] }
        ordered.move(fromOffsets: source, toOffset: destination)
        for (slot, sheet) in zip(slots, ordered) { sheets[slot] = sheet }
        save()
    }

    func addSheet(name: String, groupID: UUID?, isThirdParty: Bool = false, linked: [UUID] = [],
                  initialBalance: Double? = nil, currencyCode: String? = nil,
                  initialHomeValue: Double? = nil, includeInTotals: Bool? = nil) {
        var s = CostSheet(name: name, groupID: groupID, isThirdParty: isThirdParty,
                          linkedSheetIDs: isThirdParty ? linked : [])
        s.initialBalance = initialBalance
        if !isThirdParty, let c = currencyCode, c != self.currencyCode {
            s.currencyCode = c
            s.initialHomeValue = initialHomeValue
        }
        s.includeInTotals = includeInTotals
        sheets.append(s)
    }
    func setInitialBalance(_ id: UUID, _ value: Double?) { mutateSheet(id) { $0.initialBalance = value } }
    /// Gives a sheet another currency (nil or the app currency = a normal sheet).
    func setSheetCurrency(_ id: UUID, code: String?, homeValue: Double?, includeInTotals: Bool?) {
        mutateSheet(id) { s in
            if let c = code, c != self.currencyCode {
                s.currencyCode = c
                s.initialHomeValue = homeValue
            } else {
                s.currencyCode = nil
                s.initialHomeValue = nil
            }
            s.includeInTotals = includeInTotals
        }
    }
    func setThirdParty(_ id: UUID, enabled: Bool, linked: [UUID]) {
        mutateSheet(id) { $0.isThirdParty = enabled; if enabled { $0.linkedSheetIDs = linked } }
    }
    func renameSheet(_ id: UUID, to name: String) { mutateSheet(id) { $0.name = name } }
    func moveSheet(_ id: UUID, to groupID: UUID?) { mutateSheet(id) { $0.groupID = groupID } }
    func setSheetIcon(_ id: UUID, to iconID: UUID?, colorHex: String? = nil, noBackground: Bool = false) {
        mutateSheet(id) { $0.iconID = iconID; $0.iconColorHex = colorHex; $0.iconNoBackground = noBackground ? true : nil }
    }
    func deleteSheet(_ id: UUID) {
        sheets.removeAll { $0.id == id }
        for i in sheets.indices { sheets[i].linkedSheetIDs.removeAll { $0 == id } }
        overviewSheetIDs?.removeAll { $0 == id }
        // A category that was local to this sheet only becomes available everywhere.
        for i in categories.indices where categories[i].sheetIDs?.contains(id) == true {
            categories[i].sheetIDs?.removeAll { $0 == id }
            if categories[i].sheetIDs?.isEmpty == true { categories[i].sheetIDs = nil }
        }
    }

    /// Drag and drop: puts a sheet in the slot of `targetID` (and into that sheet's group).
    /// Dragging down inside a group lands after the target, dragging up lands before it.
    func moveSheet(_ id: UUID, before targetID: UUID) {
        guard id != targetID,
              let from = sheets.firstIndex(where: { $0.id == id }),
              let target = sheets.firstIndex(where: { $0.id == targetID }) else { return }
        let sameGroup = sheets[from].groupID == sheets[target].groupID
        let group = sheets[target].groupID
        var moved = sheets.remove(at: from)
        moved.groupID = group
        let index: Int
        if from < target { index = sameGroup ? target : target - 1 } else { index = target }
        sheets.insert(moved, at: index)
    }

    /// Drag and drop onto a group header: the sheet joins that group, last.
    func moveSheet(_ id: UUID, toEndOf groupID: UUID?) {
        guard let from = sheets.firstIndex(where: { $0.id == id }) else { return }
        var moved = sheets.remove(at: from)
        moved.groupID = groupID
        sheets.append(moved)
    }

    // MARK: Overview graph sheets

    /// Sheets used by the Overview graph.
    var overviewSheets: [CostSheet] {
        if let ids = overviewSheetIDs {
            let set = Set(ids)
            return sheets.filter { set.contains($0.id) }
        }
        return sheets.filter { !$0.isThirdParty }
    }
    func setOverviewSheets(_ ids: Set<UUID>?) { overviewSheetIDs = ids.map { Array($0) } }

    func addGroup(_ name: String) { groups.append(SheetGroup(name: name)) }
    func renameGroup(_ id: UUID, to name: String) {
        if let i = groups.firstIndex(where: { $0.id == id }) { groups[i].name = name }
    }
    /// Deleting a group keeps its sheets; they just become ungrouped.
    func deleteGroup(_ id: UUID) {
        for i in sheets.indices where sheets[i].groupID == id { sheets[i].groupID = nil }
        groups.removeAll { $0.id == id }
    }

    /// Groups are created and ordered from Settings.
    func moveGroups(from source: IndexSet, to destination: Int) {
        groups.move(fromOffsets: source, toOffset: destination)
    }

    // MARK: Ribbon

    /// Sets the colour of the top ribbon; nil restores the default pink.
    func setRibbon(_ hex: String?) {
        ribbonHex = hex
        Theme.storeRibbon(hex)
    }

    // MARK: Budget

    func addBudgetItem(_ item: BudgetItem) { budget.append(item) }
    func deleteBudgetItem(_ id: UUID) { budget.removeAll { $0.id == id } }
    func clearBudget() { budget = [] }

    // MARK: Entries

    /// Moves money between two sheets: an expense in `from` and an income in `to`.
    func addTransfer(from: UUID, to: UUID, amount: Double, date: Date, note: String,
                     fee: Double? = nil, outID: UUID? = nil, inID: UUID? = nil, received: Double? = nil) {
        guard from != to, amount > 0,
              let src = sheets.first(where: { $0.id == from }),
              let dst = sheets.first(where: { $0.id == to }) else { return }
        let link = UUID()
        var out = Entry(amount: amount)
        out.date = date; out.note = note; out.transfer = dst.name; out.transferID = link
        if let outID { out.id = outID }
        if let fee, fee > 0 { out.fee = fee }   // the charge is paid by the sending sheet
        var inn = Entry(amount: -(received ?? amount))   // `received` differs from `amount` between currencies
        inn.date = date; inn.note = note; inn.transfer = src.name; inn.transferID = link
        if let inID { inn.id = inID }
        mutateSheet(from) { $0.entries.append(out) }
        if isForeign(dst) {
            // What the money coming in cost in the app currency: what was sent, or the FIFO value of what left another foreign sheet.
            if !isForeign(src) { inn.homeAmount = amount }
            else if let updated = sheets.first(where: { $0.id == from }) { inn.homeAmount = valuation(of: updated).amount[out.id] }
        }
        mutateSheet(to) { $0.entries.append(inn) }
    }

    /// Splits `part` off an entry: the original is reduced by the part's amount and the part is added as a new entry.
    func splitEntry(_ originalID: UUID, in sheetID: UUID, with part: Entry) {
        mutateSheet(sheetID) { s in
            guard let i = s.entries.firstIndex(where: { $0.id == originalID }) else { return }
            let original = abs(s.entries[i].amount), taken = abs(part.amount)
            guard taken > 0, taken < original else { return }
            let sign: Double = s.entries[i].amount < 0 ? -1 : 1
            s.entries[i].amount = sign * (original - taken)
            var new = part
            new.amount = sign * taken
            if let h = s.entries[i].homeAmount, original > 0 {
                s.entries[i].homeAmount = h * (original - taken) / original
                new.homeAmount = h * taken / original
            }
            s.entries.append(new)
        }
    }

    func upsertEntry(_ entry: Entry, in sheetID: UUID) {
        mutateSheet(sheetID) { s in
            if let i = s.entries.firstIndex(where: { $0.id == entry.id }) { s.entries[i] = entry }
            else { s.entries.append(entry) }
        }
        // Keep the other half of a transfer in step (amount, date, description).
        if let tid = entry.transferID {
            for si in sheets.indices {
                for ei in sheets[si].entries.indices
                where sheets[si].entries[ei].transferID == tid && sheets[si].entries[ei].id != entry.id {
                    let other = sheets[si]
                    if let here = sheets.first(where: { $0.id == sheetID }), currency(of: here) != currency(of: other) {
                        // Different currencies: the amounts differ on purpose. A foreign receiving half follows what was sent.
                        if !isForeign(here) && isForeign(other) && entry.amount > 0 {
                            sheets[si].entries[ei].homeAmount = abs(entry.amount)
                        }
                    } else {
                        sheets[si].entries[ei].amount = -entry.amount
                    }
                    sheets[si].entries[ei].date = entry.date
                    sheets[si].entries[ei].note = entry.note
                }
            }
        }
    }

    /// Drag and drop for entries made at exactly the same moment: the dragged entry takes the target's
    /// place (after it when dragged down, before it when dragged up). Other timestamps are ignored.
    func moveEntry(_ id: UUID, onto targetID: UUID, in sheetID: UUID) {
        mutateSheet(sheetID) { s in
            guard id != targetID,
                  let from = s.entries.firstIndex(where: { $0.id == id }),
                  let to = s.entries.firstIndex(where: { $0.id == targetID }),
                  s.entries[from].date == s.entries[to].date else { return }
            let e = s.entries.remove(at: from)
            s.entries.insert(e, at: to)
        }
    }

    /// Sheets an entry may be moved to.
    /// - Third-party entry: another third-party sheet that is connected to the account the entry draws from
    ///   (it keeps drawing from it), or that account's own sheet itself.
    /// - Ordinary entry: any other ordinary sheet, or a third-party sheet connected to this sheet
    ///   (the entry then draws from this sheet).
    func moveDestinations(for entry: Entry, from sheetID: UUID) -> [CostSheet] {
        guard let src = sheets.first(where: { $0.id == sheetID }) else { return [] }
        if src.isThirdParty {
            guard let funding = entry.fundingSheetID else { return [] }
            return sheets.filter { s in
                s.id != sheetID && currency(of: s) == currency(of: src) && (s.id == funding || (s.isThirdParty && s.linkedSheetIDs.contains(funding)))
            }
        }
        return sheets.filter { s in
            s.id != sheetID && currency(of: s) == currency(of: src) && (!s.isThirdParty || s.linkedSheetIDs.contains(sheetID))
        }
    }

    /// Moves an entry to another sheet if the rules in `moveDestinations` allow it.
    @discardableResult
    func moveEntry(_ id: UUID, from sheetID: UUID, to destID: UUID) -> Bool {
        guard let src = sheets.first(where: { $0.id == sheetID }),
              var entry = src.entries.first(where: { $0.id == id }),
              let dest = moveDestinations(for: entry, from: sheetID).first(where: { $0.id == destID })
        else { return false }
        if dest.isThirdParty {
            // Keep drawing from the original account; an ordinary entry draws from the sheet it leaves.
            if !src.isThirdParty { entry.fundingSheetID = sheetID }
        } else {
            entry.fundingSheetID = nil   // now an ordinary entry of the sheet it was drawing from
        }
        mutateSheet(sheetID) { $0.entries.removeAll { $0.id == id } }
        mutateSheet(destID) { $0.entries.append(entry) }
        return true
    }

    func deleteEntries(_ ids: [UUID], in sheetID: UUID) {
        // Deleting one half of a transfer deletes the other half too.
        let linked = Set(sheets.flatMap(\.entries).filter { ids.contains($0.id) }.compactMap(\.transferID))
        mutateSheet(sheetID) { $0.entries.removeAll { ids.contains($0.id) } }
        guard !linked.isEmpty else { return }
        for i in sheets.indices {
            sheets[i].entries.removeAll { $0.transferID != nil && linked.contains($0.transferID!) }
        }
    }

    struct SearchHit: Identifiable {
        let sheet: CostSheet
        let entry: Entry
        var id: UUID { entry.id }
    }

    /// Searches every entry (type, place, description, category, sheet name, amount).
    func searchEntries(_ query: String) -> [SearchHit] {
        let q = query.trimmed
        guard !q.isEmpty else { return [] }
        var hits: [SearchHit] = []
        for sheet in sheets {
            for e in sheet.entries {
                let fields = [e.type.rawValue, e.place, e.note, e.transfer, e.address, category(e.categoryID)?.name ?? "",
                              sheet.name, e.amount.formatted(.number.grouping(.never)),
                              e.fee.map { $0.formatted(.number.grouping(.never)) } ?? "",
                              e.tags.joined(separator: " ")]
                if fields.contains(where: { $0.localizedCaseInsensitiveContains(q) }) {
                    hits.append(SearchHit(sheet: sheet, entry: e))
                }
            }
        }
        return hits.sorted { $0.entry.date > $1.entry.date }
    }

    var allPlaces: [String] {
        // One pass with a set (the old version compared every place with every other, which made typing slow).
        var seen = Set<String>()
        var out: [String] = []
        for p in places + sheets.flatMap(\.entries).map({ $0.place.trimmed }) where !p.isEmpty {
            if seen.insert(p.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)).inserted { out.append(p) }
        }
        return out.sorted { $0.localizedCaseInsensitiveCompare($1) == .orderedAscending }
    }

    @discardableResult
    func createPlace(_ name: String) -> String {
        let name = name.trimmed
        if let existing = allPlaces.first(where: { $0.compare(name, options: [.caseInsensitive, .diacriticInsensitive]) == .orderedSame }) { return existing }
        guard !name.isEmpty else { return "" }
        places.append(name)
        return name
    }

    // MARK: Categories & icons

    func category(_ id: UUID?) -> Category? { id.flatMap { id in categories.first { $0.id == id } } }
    func icon(_ id: UUID?) -> IconItem? { id.flatMap { id in icons.first { $0.id == id } } }

    func upsertCategory(_ c: Category) {
        if let i = categories.firstIndex(where: { $0.id == c.id }) { categories[i] = c } else { categories.append(c) }
    }

    func deleteCategory(_ id: UUID) {
        categories.removeAll { $0.id == id }
        if feeCategoryID == id { feeCategoryID = nil }
        for i in sheets.indices {
            for j in sheets[i].entries.indices where sheets[i].entries[j].categoryID == id {
                sheets[i].entries[j].categoryID = nil
            }
        }
    }

    func addIcon(_ icon: IconItem) { icons.append(icon) }

    func deleteIcon(_ id: UUID) {
        if let icon = icon(id), icon.kind == .image {
            try? FileManager.default.removeItem(at: Self.iconsDir.appending(path: icon.value))
        }
        icons.removeAll { $0.id == id }
        for i in categories.indices where categories[i].iconID == id { categories[i].iconID = nil }
    }

    func saveIconImage(_ image: UIImage) -> String? {
        let side: CGFloat = 192
        let fmt = UIGraphicsImageRendererFormat()
        fmt.scale = 1
        let square = UIGraphicsImageRenderer(size: CGSize(width: side, height: side), format: fmt).image { _ in
            let s = max(side / image.size.width, side / image.size.height)
            let w = image.size.width * s, h = image.size.height * s
            image.draw(in: CGRect(x: (side - w) / 2, y: (side - h) / 2, width: w, height: h))
        }
        guard let data = square.pngData() else { return nil }
        let name = UUID().uuidString + ".png"
        try? FileManager.default.createDirectory(at: Self.iconsDir, withIntermediateDirectories: true)
        do { try data.write(to: Self.iconsDir.appending(path: name)); return name } catch { return nil }
    }

    func uiImage(for icon: IconItem) -> UIImage? {
        guard icon.kind == .image else { return nil }
        let key = icon.value as NSString
        if let cached = imageCache.object(forKey: key) { return cached }
        guard let img = UIImage(contentsOfFile: Self.iconsDir.appending(path: icon.value).path) else { return nil }
        imageCache.setObject(img, forKey: key)
        return img
    }
}

// MARK: - CSV import / export

struct ImportPlan {
    var newSheets: [CostSheet] = []
    var entriesForExisting: [UUID: [Entry]] = [:]
    var newCategories: [Category] = []
    var newPlaces: [String] = []
    var imported = 0
    var skipped = 0
    var currencies: Set<String> = []
}

extension Store {
    /// Builds (without applying) the result of an import so the user can review it first.
    func makeImportPlan(table: CSVTable, columns c: CSVColumns, defaultSheetName: String,
                        sheetMap: [String: SheetTarget],
                        categoryMap: [String: CategoryTarget]) -> ImportPlan {
        var plan = ImportPlan()
        var newSheetIndex: [String: Int] = [:]
        var newCategoryIDs: [String: UUID] = [:]
        var places = Set<String>()
        let defaultIcon = icons.first { $0.name == "Other" }?.id ?? icons.first?.id
        let hexes = ["F59E0B", "3B82F6", "10B981", "EC4899", "8B5CF6",
                     "EF4444", "14B8A6", "6366F1", "F97316", "6B7280"]
        let existingSheetIDs = Set(sheets.map(\.id))

        func get(_ row: [String], _ i: Int?) -> String {
            guard let i, i < row.count else { return "" }
            return CSVValue.clean(row[i])
        }

        for row in table.rows {
            let date: Date?
            if c.dateTime != nil {
                date = CSVValue.date(get(row, c.dateTime))
            } else {
                let d = get(row, c.date), t = get(row, c.time)
                date = CSVValue.date(t.isEmpty ? d : d + " " + t)
            }
            guard let date else { plan.skipped += 1; continue }

            // Expenses are positive and income negative inside the app.
            let exp = CSVValue.amount(get(row, c.expense))
            let inc = CSVValue.amount(get(row, c.income))
            let value: Double
            if exp != nil || inc != nil { value = (exp ?? 0) - (inc ?? 0) }
            else if let a = CSVValue.amount(get(row, c.amount)) { value = -a }   // single column: + income, - expense
            else { plan.skipped += 1; continue }
            guard value.isFinite else { plan.skipped += 1; continue }

            var e = Entry(amount: value)
            e.date = date
            e.place = get(row, c.place)
            e.note = get(row, c.comment)
            e.transfer = get(row, c.transfer)
            e.address = get(row, c.address)
            let cur = get(row, c.currency).uppercased()
            if !cur.isEmpty { plan.currencies.insert(cur) }
            if !e.place.isEmpty { places.insert(e.place) }

            let catName = get(row, c.category)
            if !catName.isEmpty {
                switch categoryMap[catName] ?? .new {
                case .uncategorized: break
                case .existing(let id): e.categoryID = id
                case .new:
                    if let id = newCategoryIDs[catName] {
                        e.categoryID = id
                    } else {
                        let cat = Category(name: catName, iconID: defaultIcon,
                                           colorHex: hexes[plan.newCategories.count % hexes.count])
                        plan.newCategories.append(cat)
                        newCategoryIDs[catName] = cat.id
                        e.categoryID = cat.id
                    }
                }
            }

            let rawSheet = get(row, c.sheet)
            let sheetName = rawSheet.isEmpty ? defaultSheetName : rawSheet
            switch sheetMap[sheetName] ?? .new {
            case .existing(let id) where existingSheetIDs.contains(id):
                plan.entriesForExisting[id, default: []].append(e)
            default:
                if let i = newSheetIndex[sheetName] {
                    plan.newSheets[i].entries.append(e)
                } else {
                    var s = CostSheet(name: sheetName)
                    s.entries = [e]
                    newSheetIndex[sheetName] = plan.newSheets.count
                    plan.newSheets.append(s)
                }
            }
            plan.imported += 1
        }
        plan.newPlaces = places.sorted { $0.localizedCaseInsensitiveCompare($1) == .orderedAscending }
        return plan
    }

    func applyImport(_ plan: ImportPlan) {
        categories.append(contentsOf: plan.newCategories)
        for (id, es) in plan.entriesForExisting { mutateSheet(id) { $0.entries.append(contentsOf: es) } }
        sheets.append(contentsOf: plan.newSheets)
        let known = Set(places.map { $0.lowercased() })
        places.append(contentsOf: plan.newPlaces.filter { !known.contains($0.lowercased()) })
        save()
    }

    /// CSV with the same columns the importer understands.
    func exportCSV(sheetIDs: Set<UUID>) -> String {
        let df = DateFormatter()
        df.locale = Locale(identifier: "en_US_POSIX")
        df.dateFormat = "yyyy-MM-dd HH:mm:ss Z"
        func q(_ s: String) -> String { "\"" + s.replacingOccurrences(of: "\"", with: "\"\"") + "\"" }
        func amt(_ v: Double) -> String { String(format: "%.3f", v) }
        var lines = [["Date and time", "Cost sheet", "Amount (Income)", "Amount (Expenses)", "Currency",
                      "Transfer", "Category", "Comment", "Place", "Address"].map(q).joined(separator: ",")]
        for sheet in sheets where sheetIDs.contains(sheet.id) {
            for e in sheet.entries.sorted(by: { $0.date > $1.date }) {
                let income = e.amount < 0 ? amt(-e.amount) : ""
                let expense = e.amount < 0 ? "" : amt(e.amount)
                lines.append([df.string(from: e.date), sheet.name, income, expense, currency(of: sheet),
                              e.transfer, category(e.categoryID)?.name ?? "", e.note, e.place, e.address]
                    .map(q).joined(separator: ","))
                // An attached fee is exported as its own charge entry (always an expense).
                if let fee = e.fee, fee > 0 {
                    lines.append([df.string(from: e.date), sheet.name, "", amt(fee), currency(of: sheet),
                                  "", category(feeCategoryID)?.name ?? "Transaction charges",
                                  "Charge: " + e.displayName, e.place, ""]
                        .map(q).joined(separator: ","))
                }
            }
        }
        return "\u{FEFF}" + lines.joined(separator: "\r\n") + "\r\n"
    }
}

// MARK: - Transaction fees

extension Store {
    /// A stand-alone charge entry: any entry in the fee category.
    func isFeeEntry(_ e: Entry) -> Bool { feeCategoryID != nil && e.categoryID == feeCategoryID }

    /// Everything in an entry that counts as a fee: its attached fee plus, for a charge entry, its own amount.
    func feePortion(_ e: Entry) -> Double { (e.fee ?? 0) + (isFeeEntry(e) ? e.amount : 0) }

    /// The fee on the most recent entry at this place; used to prefill new entries.
    func lastFee(forPlace place: String) -> Double? {
        let p = place.trimmed
        guard !p.isEmpty else { return nil }
        var best: (date: Date, fee: Double)?
        for s in sheets {
            for e in s.entries {
                guard let fee = e.fee, fee > 0,
                      e.place.trimmed.compare(p, options: [.caseInsensitive, .diacriticInsensitive]) == .orderedSame
                else { continue }
                if best == nil || e.date > best!.date { best = (e.date, fee) }
            }
        }
        return best?.fee
    }
}

// MARK: - Category groups

extension Store {
    /// Distinct category group names (case-insensitive), A to Z.
    var categoryGroupNames: [String] {
        var found: [String] = []
        for c in categories {
            let g = (c.groupName ?? "").trimmed
            guard !g.isEmpty else { continue }
            if !found.contains(where: { $0.compare(g, options: .caseInsensitive) == .orderedSame }) { found.append(g) }
        }
        let alpha = found.sorted { $0.localizedCaseInsensitiveCompare($1) == .orderedAscending }
        var out: [String] = []
        for g in categoryGroupOrder ?? [] {
            if let m = alpha.first(where: { $0.compare(g, options: .caseInsensitive) == .orderedSame }), !out.contains(m) { out.append(m) }
        }
        let rest = alpha.filter { !out.contains($0) }
        out.append(contentsOf: rest)
        return out
    }
}

// MARK: - Places (with addresses) and tags

extension Store {
    private static func same(_ a: String, _ b: String) -> Bool {
        a.compare(b, options: [.caseInsensitive, .diacriticInsensitive]) == .orderedSame
    }

    /// Address per lowercased place name: addresses saved on the place win, otherwise the first one found on an entry.
    func placeAddressMap() -> [String: String] {
        var out: [String: String] = [:]
        for s in sheets {
            for e in s.entries {
                let k = e.place.trimmed.lowercased(), a = e.address.trimmed
                if !k.isEmpty, !a.isEmpty, out[k] == nil { out[k] = a }
            }
        }
        for (k, v) in placeAddresses { out[k] = v }
        return out
    }

    func address(forPlace p: String) -> String {
        let k = p.trimmed.lowercased()
        guard !k.isEmpty else { return "" }
        if let a = placeAddresses[k] { return a }
        return placeAddressMap()[k] ?? ""
    }

    /// Creates a place, or edits `original` (rename and/or address). A rename updates every entry that used it.
    @discardableResult
    func savePlace(original: String?, name: String, address: String) -> String {
        let name = name.trimmed, address = address.trimmed
        guard !name.isEmpty else { return original ?? "" }
        if let old = original?.trimmed, !old.isEmpty {
            for si in sheets.indices {
                for ei in sheets[si].entries.indices where Self.same(sheets[si].entries[ei].place.trimmed, old) {
                    sheets[si].entries[ei].place = name
                    sheets[si].entries[ei].address = address
                }
            }
            places.removeAll { Self.same($0, old) }
            placeAddresses = placeAddresses.filter { $0.key != old.lowercased() }
        }
        if !allPlaces.contains(where: { Self.same($0, name) }) { places.append(name) }
        placeAddresses = placeAddresses.filter { $0.key != name.lowercased() }
        if !address.isEmpty { placeAddresses[name.lowercased()] = address }
        return name
    }

    /// Every tag used on an entry, A to Z.
    var allTags: [String] {
        var seen = Set<String>(), out: [String] = []
        for s in sheets { for e in s.entries { for t in e.tags where seen.insert(t.lowercased()).inserted { out.append(t) } } }
        return out.sorted { $0.localizedCaseInsensitiveCompare($1) == .orderedAscending }
    }
}

// MARK: - Foreign-currency sheets (first in, first out)

/// What a foreign-currency sheet's entries are worth in the app currency, worked out first in, first out.
struct SheetValuation {
    /// App-currency value of each entry's amount, with the entry's own sign (expense positive, income negative).
    var amount: [UUID: Double] = [:]
    /// App-currency value of each entry's attached fee.
    var fee: [UUID: Double] = [:]
    /// What the money still in the sheet is worth in the app currency.
    var balanceHome = 0.0
}

extension Store {
    func isForeign(_ s: CostSheet) -> Bool {
        guard let c = s.currencyCode else { return false }
        return c != currencyCode
    }
    func currency(of s: CostSheet) -> String { isForeign(s) ? (s.currencyCode ?? currencyCode) : currencyCode }
    func money(_ value: Double, in s: CostSheet) -> String { Self.money(value, code: currency(of: s)) }
    /// Third-party sheets never count; others follow their switch (default: foreign sheets off).
    func countsInTotals(_ s: CostSheet) -> Bool { !s.isThirdParty && (s.includeInTotals ?? !isForeign(s)) }
    /// Balance in the app currency (a foreign sheet's balance is valued first in, first out).
    func balanceInHome(of s: CostSheet) -> Double { isForeign(s) ? valuation(of: s).balanceHome : balance(of: s) }

    /// Values every entry of a foreign sheet in the app currency. Money coming in forms lots (opening balance,
    /// transfers in, income) with the rate it cost; money going out (expenses, fees, transfers out) uses the oldest lots first.
    /// Incoming money without a known cost uses the latest known rate; the opening balance without a cost uses the first rate found.
    func valuation(of sheet: CostSheet) -> SheetValuation {
        var v = SheetValuation()
        let ordered = sheet.entries.enumerated().sorted { a, b in
            if a.element.date != b.element.date { return a.element.date < b.element.date }
            let ai = a.element.amount < 0, bi = b.element.amount < 0
            if ai != bi { return ai }   // money in before money out at the same moment
            return a.offset < b.offset
        }.map(\.element)

        let opening = sheet.initialBalance ?? 0
        let openingHome = sheet.initialHomeValue ?? 0
        var fallback = 1.0
        if opening > 0, openingHome > 0 {
            fallback = openingHome / opening
        } else if let e = ordered.first(where: { $0.amount < 0 && ($0.homeAmount ?? 0) > 0 }), let h = e.homeAmount {
            fallback = h / -e.amount
        }
        var lots: [(units: Double, rate: Double)] = []
        var short = 0.0            // spent beyond what the lots held
        var last = fallback        // rate of the lot touched last
        var lastPriced = fallback  // rate of the latest incoming money with a known cost
        if opening > 0 {
            let r = openingHome > 0 ? openingHome / opening : fallback
            lots.append((opening, r))
            last = r
            lastPriced = r
        } else if opening < 0 {
            short = -opening
        }

        func take(_ units: Double) -> Double {
            var need = units, cost = 0.0
            while need > 0.000001, !lots.isEmpty {
                let use = min(need, lots[0].units)
                cost += use * lots[0].rate
                last = lots[0].rate
                lots[0].units -= use
                need -= use
                if lots[0].units <= 0.000001 { lots.removeFirst() }
            }
            if need > 0.000001 { cost += need * last; short += need }
            return cost
        }

        for e in ordered {
            if e.amount < 0 {
                let u = -e.amount
                let known = (e.homeAmount ?? 0) > 0
                let h = known ? (e.homeAmount ?? 0) : u * lastPriced
                if known { lastPriced = h / u }
                last = h / u
                let cancel = min(short, u)
                short -= cancel
                if u - cancel > 0.000001 { lots.append((u - cancel, h / u)) }
                v.amount[e.id] = -h
            } else if e.amount > 0 {
                v.amount[e.id] = take(e.amount)
            }
            if let f = e.fee, f > 0 { v.fee[e.id] = take(f) }
        }
        v.balanceHome = lots.reduce(0) { $0 + $1.units * $1.rate } - short * last
        return v
    }

    /// Valuations of every foreign sheet, by sheet id. Compute once per screen, then use the helpers below.
    func valuations() -> [UUID: SheetValuation] {
        var out: [UUID: SheetValuation] = [:]
        for s in sheets where isForeign(s) { out[s.id] = valuation(of: s) }
        return out
    }
    func homeAmount(_ e: Entry, _ sheetID: UUID, _ v: [UUID: SheetValuation]) -> Double {
        v[sheetID]?.amount[e.id] ?? e.amount
    }
    func homeFee(_ e: Entry, _ sheetID: UUID, _ v: [UUID: SheetValuation]) -> Double {
        if let val = v[sheetID] { return val.fee[e.id] ?? 0 }
        return e.fee ?? 0
    }
    /// Like `feePortion(_:)`, in the app currency.
    func feePortion(_ e: Entry, in sheetID: UUID, _ v: [UUID: SheetValuation]) -> Double {
        homeFee(e, sheetID, v) + (isFeeEntry(e) ? homeAmount(e, sheetID, v) : 0)
    }
}
