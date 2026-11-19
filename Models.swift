import SwiftUI

struct IconItem: Identifiable, Codable, Hashable {
    enum Kind: String, Codable { case symbol, emoji, image }
    var id = UUID()
    var name: String
    var kind: Kind
    /// SF Symbol name, an emoji character, or an image filename (kind == .image)
    var value: String
    /// Image icons only: a single-colour mask that takes the colour of its surroundings.
    var template: Bool?
}

struct Category: Identifiable, Codable, Hashable {
    var id = UUID()
    var name: String
    var iconID: UUID?
    var colorHex: String
    var color: Color { Color(hex: colorHex) }
    /// Draw the icon directly (full-colour artwork keeps its colours), with no circle behind it.
    var iconNoBackground: Bool?
    /// Optional parent group (e.g. "Entertainment"); the category picker shows categories under it.
    var groupName: String?
    /// Only these cost sheets offer the category; nil or empty = every sheet.
    var sheetIDs: [UUID]?
    func isAvailable(in sheetID: UUID?) -> Bool {
        guard let ids = sheetIDs, !ids.isEmpty, let sheetID else { return true }
        return ids.contains(sheetID)
    }
}

enum EntryType: String, Codable, CaseIterable, Identifiable {
    case expense = "Expense", income = "Income"
    var id: String { rawValue }
}

struct Entry: Identifiable, Codable, Hashable {
    var id = UUID()
    // Positive amounts are costs; negative amounts are income/credits.
    var amount: Double
    var date: Date = .now
    var categoryID: UUID?
    var place: String = ""
    var note: String = ""
    var photoData: Data?
    /// Counter-account for transfers and the place address; kept for CSV round-trips.
    var transfer: String = ""
    var address: String = ""
    /// Third-party sheets only: the sheet that funds this expense or receives this income.
    var fundingSheetID: UUID?
    /// Shared by the two entries of an inter-account transfer, so they stay linked.
    var transferID: UUID?
    /// Optional transaction charge kept with this entry (no separate row). It is extra cost:
    /// for an expense it adds to what was spent, for income it reduces what was received.
    var fee: Double?
    /// Amount plus attached fee: the real effect on balances and totals.
    var cost: Double { amount + (fee ?? 0) }
    /// Free-form labels; an entry can have several.
    var tags: [String] = []
    /// Money coming in to a foreign-currency sheet: what it cost in the app currency (e.g. the kwacha paid).
    var homeAmount: Double?
    var type: EntryType {
        get { amount < 0 ? .income : .expense }
        set { amount = newValue == .income ? -abs(amount) : abs(amount) }
    }
    var displayName: String { !place.trimmed.isEmpty ? place : (!note.trimmed.isEmpty ? note : type.rawValue) }

    init(amount: Double) { self.amount = amount }

    private enum CodingKeys: String, CodingKey {
        case id, amount, date, categoryID, place, note, photoData, title, transfer, address, fundingSheetID, transferID, fee, tags, homeAmount
    }
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(UUID.self, forKey: .id)
        amount = try c.decode(Double.self, forKey: .amount)
        date = try c.decodeIfPresent(Date.self, forKey: .date) ?? .now
        categoryID = try c.decodeIfPresent(UUID.self, forKey: .categoryID)
        place = try c.decodeIfPresent(String.self, forKey: .place) ?? ""
        note = try c.decodeIfPresent(String.self, forKey: .note) ?? ""
        let legacyTitle = try c.decodeIfPresent(String.self, forKey: .title) ?? ""
        if !legacyTitle.isEmpty { note = note.isEmpty ? legacyTitle : legacyTitle + "\n" + note }
        photoData = try c.decodeIfPresent(Data.self, forKey: .photoData)
        transfer = try c.decodeIfPresent(String.self, forKey: .transfer) ?? ""
        address = try c.decodeIfPresent(String.self, forKey: .address) ?? ""
        fundingSheetID = try c.decodeIfPresent(UUID.self, forKey: .fundingSheetID)
        transferID = try c.decodeIfPresent(UUID.self, forKey: .transferID)
        fee = try c.decodeIfPresent(Double.self, forKey: .fee)
        tags = try c.decodeIfPresent([String].self, forKey: .tags) ?? []
        homeAmount = try c.decodeIfPresent(Double.self, forKey: .homeAmount)
    }
    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(id, forKey: .id)
        try c.encode(amount, forKey: .amount)
        try c.encode(date, forKey: .date)
        try c.encodeIfPresent(categoryID, forKey: .categoryID)
        try c.encode(place, forKey: .place)
        try c.encode(note, forKey: .note)
        try c.encodeIfPresent(photoData, forKey: .photoData)
        try c.encode(transfer, forKey: .transfer)
        try c.encode(address, forKey: .address)
        try c.encodeIfPresent(fundingSheetID, forKey: .fundingSheetID)
        try c.encodeIfPresent(transferID, forKey: .transferID)
        try c.encodeIfPresent(fee, forKey: .fee)
        if !tags.isEmpty { try c.encode(tags, forKey: .tags) }
        try c.encodeIfPresent(homeAmount, forKey: .homeAmount)
    }
}

struct CostSheet: Identifiable, Codable, Hashable {
    var id = UUID()
    var name: String
    var groupID: UUID?
    /// Optional icon from the icon library; nil shows the default document icon.
    var iconID: UUID?
    /// Background colour of the icon tile on the home card; nil uses the default blue.
    var iconColorHex: String?
    var iconColor: Color { iconColorHex.map { Color(hex: $0) } ?? Theme.sheetTint }
    /// Home card: draw the icon directly in the icon colour, with no tile behind it.
    var iconNoBackground: Bool?
    var entries: [Entry] = []
    /// Third-party money sheet: every entry names the linked sheet that funds / receives it.
    var isThirdParty: Bool = false
    var linkedSheetIDs: [UUID] = []
    /// Money already in the sheet before any entry; added to the balance.
    var initialBalance: Double?
    /// Another currency (ISO code) for this sheet; nil = the app currency.
    var currencyCode: String?
    /// Foreign-currency sheets: what the opening balance cost in the app currency (optional).
    var initialHomeValue: Double?
    /// Whether the sheet counts in group and total balances; nil = yes for app-currency sheets, no for foreign ones.
    var includeInTotals: Bool?
    /// Cost total: expenses minus income (used by charts and reports).
    var total: Double { entries.reduce(0) { $0 + $1.cost } }
    /// The sheet's own balance: income minus expenses. Use `Store.balance(of:)` for the displayed value.
    var balance: Double { (initialBalance ?? 0) - total }

    init(name: String, groupID: UUID? = nil, isThirdParty: Bool = false, linkedSheetIDs: [UUID] = []) {
        self.name = name
        self.groupID = groupID
        self.isThirdParty = isThirdParty
        self.linkedSheetIDs = linkedSheetIDs
    }

    private enum CodingKeys: String, CodingKey {
        case id, name, groupID, iconID, iconColorHex, iconNoBackground, entries, isThirdParty, linkedSheetIDs, initialBalance, currencyCode, initialHomeValue, includeInTotals
    }
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(UUID.self, forKey: .id)
        name = try c.decode(String.self, forKey: .name)
        groupID = try c.decodeIfPresent(UUID.self, forKey: .groupID)
        iconID = try c.decodeIfPresent(UUID.self, forKey: .iconID)
        iconColorHex = try c.decodeIfPresent(String.self, forKey: .iconColorHex)
        iconNoBackground = try c.decodeIfPresent(Bool.self, forKey: .iconNoBackground)
        entries = try c.decodeIfPresent([Entry].self, forKey: .entries) ?? []
        isThirdParty = try c.decodeIfPresent(Bool.self, forKey: .isThirdParty) ?? false
        linkedSheetIDs = try c.decodeIfPresent([UUID].self, forKey: .linkedSheetIDs) ?? []
        initialBalance = try c.decodeIfPresent(Double.self, forKey: .initialBalance)
        currencyCode = try c.decodeIfPresent(String.self, forKey: .currencyCode)
        initialHomeValue = try c.decodeIfPresent(Double.self, forKey: .initialHomeValue)
        includeInTotals = try c.decodeIfPresent(Bool.self, forKey: .includeInTotals)
    }
}

struct SheetGroup: Identifiable, Codable, Hashable {
    var id = UUID()
    var name: String
}

/// One line in the Budget tab: a positive amount that is either income or an expense.
struct BudgetItem: Identifiable, Codable, Hashable {
    var id = UUID()
    var name: String
    var amount: Double
    var type: EntryType
}

// MARK: - Savings and coins markers

extension Entry {
    /// Money put into / taken out of a savings or coins pot (not spending). transfer = "Savings|<pot name>".
    var isStashMove: Bool { transfer.hasPrefix("Savings|") }
    /// Extra received when cashing out a pot (interest, bonus coins). transfer = "Savings interest|<pot name>".
    var isStashInterest: Bool { transfer.hasPrefix("Savings interest|") }
    var stashLabel: String { transfer.split(separator: "|", maxSplits: 1).dropFirst().first.map(String.init) ?? "" }
}
