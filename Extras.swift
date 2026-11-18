import SwiftUI
import Combine
import UIKit

// MARK: - Models

struct Repayment: Identifiable, Codable, Hashable {
    var id = UUID()
    var amount: Double
    var date: Date
    var entryID: UUID?
    /// Part of a payment above what was outstanding; recorded as a separate loan-interest entry.
    var interest: Double?
    var interestEntryID: UUID?
    /// Transaction charge paid with this repayment, kept as its own expense entry.
    var fee: Double?
    var feeEntryID: UUID?
}

/// A loan tied to one cost sheet. `lent == true`: someone owes the sheet. `false`: the sheet owes someone.
struct Loan: Identifiable, Codable, Hashable {
    var id = UUID()
    var person: String
    var sheetID: UUID
    var lent: Bool
    var principal: Double
    var date: Date
    var note: String = ""
    var entryID: UUID?
    var repayments: [Repayment] = []
    /// Transaction charge paid when the loan was made, kept as its own expense entry.
    var fee: Double?
    var feeEntryID: UUID?
    var repaid: Double { repayments.reduce(0) { $0 + $1.amount } }
    var outstanding: Double { max(0, principal - repaid) }
    var interest: Double { repayments.reduce(0) { $0 + ($1.interest ?? 0) } }
}

/// A reusable entry template. It never creates an entry by itself; it only prefills the entry form.
struct EntryPreset: Identifiable, Codable, Hashable {
    var id = UUID()
    var name: String
    var amount: Double          // always positive
    var type: EntryType
    var categoryID: UUID?
    var place: String = ""
    var note: String = ""
    var uses: Int = 0
    var fee: Double?
    var tags: [String]?
}

// MARK: - Store for loans and presets (own file, so existing data is untouched)

final class ExtrasStore: ObservableObject {
    @Published var loans: [Loan] = []
    @Published var presets: [EntryPreset] = []
    @Published var stashes: [Stash] = []
    private var bag = Set<AnyCancellable>()

    struct Snapshot: Codable { var loans: [Loan]; var presets: [EntryPreset]; var stashes: [Stash]? }
    private static var fileURL: URL { URL.documentsDirectory.appending(path: "costtracker-extras.json") }

    init() {
        if let data = try? Data(contentsOf: Self.fileURL),
           let snap = try? JSONDecoder().decode(Snapshot.self, from: data) {
            loans = snap.loans; presets = snap.presets; stashes = snap.stashes ?? []
        }
        objectWillChange.debounce(for: .seconds(0.5), scheduler: RunLoop.main)
            .sink { [weak self] _ in self?.save() }.store(in: &bag)
    }

    func makeSnapshot() -> Snapshot { Snapshot(loans: loans, presets: presets, stashes: stashes) }
    func restore(_ s: Snapshot) { loans = s.loans; presets = s.presets; stashes = s.stashes ?? []; save() }

    func save() {
        guard let data = try? JSONEncoder().encode(Snapshot(loans: loans, presets: presets, stashes: stashes)) else { return }
        try? data.write(to: Self.fileURL, options: .atomic)
    }

    // MARK: Loans

    /// Total still owed TO this sheet by other people.
    func owedToSheet(_ id: UUID) -> Double {
        loans.filter { $0.sheetID == id && $0.lent }.reduce(0) { $0 + $1.outstanding }
    }
    /// Total this sheet still owes to other people.
    func owedBySheet(_ id: UUID) -> Double {
        loans.filter { $0.sheetID == id && !$0.lent }.reduce(0) { $0 + $1.outstanding }
    }
    func openLoanCount(_ id: UUID) -> Int {
        loans.filter { $0.sheetID == id && $0.outstanding > 0.004 }.count
    }
    var totalOwedToYou: Double { loans.filter(\.lent).reduce(0) { $0 + $1.outstanding } }
    var totalYouOwe: Double { loans.filter { !$0.lent }.reduce(0) { $0 + $1.outstanding } }

    private static func principalEntry(_ loan: Loan) -> Entry {
        var e = Entry(amount: loan.lent ? loan.principal : -loan.principal)
        if let id = loan.entryID { e.id = id }
        e.date = loan.date
        e.note = (loan.lent ? "Loan to " : "Loan from ") + loan.person + (loan.note.isEmpty ? "" : " · " + loan.note)
        e.transfer = "Loan"
        return e
    }
    /// A transaction charge as its own expense entry (it stays in the sheet even when the loan is settled).
    private static func chargeEntry(_ fee: Double, date: Date, note: String, store: Store) -> Entry {
        var e = Entry(amount: fee)
        e.date = date
        e.note = "Charge: " + note
        e.transfer = "Loan charge"
        e.categoryID = store.feeCategoryID
        return e
    }
    private static func repaymentEntry(_ loan: Loan, _ r: Repayment) -> Entry {
        var e = Entry(amount: loan.lent ? -r.amount : r.amount)
        if let id = r.entryID { e.id = id }
        e.date = r.date
        e.note = (loan.lent ? "Repayment from " : "Repayment to ") + loan.person
        e.transfer = "Loan"
        return e
    }

    /// Lending is money out of the sheet (expense); borrowing is money in (income).
    func addLoan(_ loan: Loan, store: Store) {
        var l = loan
        let e = Self.principalEntry(l)
        l.entryID = e.id
        store.upsertEntry(e, in: loan.sheetID)
        if let f = l.fee, f > 0 {
            let c = Self.chargeEntry(f, date: l.date, note: (l.lent ? "Loan to " : "Loan from ") + l.person, store: store)
            l.feeEntryID = c.id
            store.upsertEntry(c, in: loan.sheetID)
        }
        loans.append(l)
    }

    /// A repayment moves money the other way. Up to the outstanding amount it repays the loan;
    /// anything above that is recorded as loan interest. When the loan is fully repaid the original
    /// entry and the repayment entries are removed from the sheet (they cancel out); only interest stays.
    func addRepayment(_ loanID: UUID, amount: Double, date: Date, fee: Double? = nil, store: Store) {
        guard let i = loans.firstIndex(where: { $0.id == loanID }) else { return }
        let loan = loans[i]
        let pay = min(amount, loan.outstanding)
        guard pay > 0 else { return }
        let extra = ((amount - pay) * 100).rounded() / 100
        var r = Repayment(amount: pay, date: date)
        let pe = Self.repaymentEntry(loan, r)
        r.entryID = pe.id
        store.upsertEntry(pe, in: loan.sheetID)
        if extra > 0.004 {
            var ie = Entry(amount: loan.lent ? -extra : extra)
            ie.date = date
            ie.note = (loan.lent ? "Interest from " : "Interest to ") + loan.person
            ie.transfer = "Loan interest"
            store.upsertEntry(ie, in: loan.sheetID)
            r.interest = extra
            r.interestEntryID = ie.id
        }
        if let fee, fee > 0 {
            let c = Self.chargeEntry(fee, date: date, note: (loan.lent ? "Repayment from " : "Repayment to ") + loan.person, store: store)
            r.fee = fee
            r.feeEntryID = c.id
            store.upsertEntry(c, in: loan.sheetID)
        }
        loans[i].repayments.append(r)
        if loans[i].outstanding <= 0.004 { settle(i, store: store) }
    }

    /// Removes the original loan entry and the repayment entries; their net effect on the balance is zero.
    private func settle(_ i: Int, store: Store) {
        let ids = [loans[i].entryID].compactMap { $0 } + loans[i].repayments.compactMap(\.entryID)
        store.deleteEntries(ids, in: loans[i].sheetID)
        loans[i].entryID = nil
        for j in loans[i].repayments.indices { loans[i].repayments[j].entryID = nil }
    }

    func deleteRepayment(_ loanID: UUID, _ repaymentID: UUID, store: Store) {
        guard let i = loans.firstIndex(where: { $0.id == loanID }),
              let r = loans[i].repayments.first(where: { $0.id == repaymentID }) else { return }
        let sheetID = loans[i].sheetID
        let wasSettled = loans[i].entryID == nil
        let gone = [r.entryID, r.interestEntryID, r.feeEntryID].compactMap { $0 }
        if !gone.isEmpty { store.deleteEntries(gone, in: sheetID) }
        loans[i].repayments.removeAll { $0.id == repaymentID }
        if wasSettled {
            // The loan is open again: bring back the original entry and the remaining repayment entries.
            var l = loans[i]
            let pe = Self.principalEntry(l)
            l.entryID = pe.id
            store.upsertEntry(pe, in: sheetID)
            for j in l.repayments.indices {
                let e = Self.repaymentEntry(l, l.repayments[j])
                l.repayments[j].entryID = e.id
                store.upsertEntry(e, in: sheetID)
            }
            loans[i] = l
        }
    }

    /// Deleting a loan also removes the entries it created, interest included.
    func deleteLoan(_ id: UUID, store: Store) {
        guard let loan = loans.first(where: { $0.id == id }) else { return }
        let ids = [loan.entryID].compactMap { $0 }
            + loan.repayments.compactMap(\.entryID) + loan.repayments.compactMap(\.interestEntryID)
            + loan.repayments.compactMap(\.feeEntryID) + [loan.feeEntryID].compactMap { $0 }
        store.deleteEntries(ids, in: loan.sheetID)
        loans.removeAll { $0.id == id }
    }

    /// Sheets removed from the app take their loans with them.
    func dropLoans(forMissingSheetsIn store: Store) {
        let ids = Set(store.sheets.map(\.id))
        if loans.contains(where: { !ids.contains($0.sheetID) }) { loans.removeAll { !ids.contains($0.sheetID) } }
        if stashes.contains(where: { !ids.contains($0.sheetID) }) { stashes.removeAll { !ids.contains($0.sheetID) } }
    }

    // MARK: Presets

    /// Category order first (as in Settings, uncategorized last), then most used, then name.
    func sortedPresets(_ store: Store) -> [EntryPreset] {
        func rank(_ p: EntryPreset) -> Int {
            store.categories.firstIndex { $0.id == p.categoryID } ?? Int.max
        }
        return presets.sorted {
            let a = rank($0), b = rank($1)
            if a != b { return a < b }
            if $0.uses != $1.uses { return $0.uses > $1.uses }
            return $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending
        }
    }
    func addPreset(_ p: EntryPreset) { presets.append(p) }
    func deletePreset(_ id: UUID) { presets.removeAll { $0.id == id } }
    func bumpPreset(_ id: UUID) {
        if let i = presets.firstIndex(where: { $0.id == id }) { presets[i].uses += 1 }
    }
}

// MARK: - Places by recent use

extension Store {
    /// Every known place, most recently used first; places never used in an entry come last, A to Z.
    var placesByRecency: [String] {
        var last: [String: Date] = [:]
        for s in sheets {
            for e in s.entries {
                let k = e.place.trimmed.lowercased()
                guard !k.isEmpty else { continue }
                if let d = last[k], d >= e.date { continue }
                last[k] = e.date
            }
        }
        return allPlaces.sorted {
            let a = last[$0.lowercased()] ?? .distantPast, b = last[$1.lowercased()] ?? .distantPast
            if a != b { return a > b }
            return $0.localizedCaseInsensitiveCompare($1) == .orderedAscending
        }
    }
}

// MARK: - Amount calculator

enum AmountMath {
    /// Evaluates "12.5+3*2", "(10-4)/3" and similar. Returns nil for anything invalid.
    static func evaluate(_ text: String) -> Double? {
        var t = text.replacingOccurrences(of: "×", with: "*").replacingOccurrences(of: "÷", with: "/")
            .replacingOccurrences(of: "−", with: "-").replacingOccurrences(of: " ", with: "")
        if Locale.current.decimalSeparator == "," && !t.contains(".") {
            t = t.replacingOccurrences(of: ",", with: ".")
        } else {
            t = t.replacingOccurrences(of: ",", with: "")
        }
        guard !t.isEmpty else { return nil }
        var p = Parser(c: Array(t))
        guard let v = p.expr(), p.i == p.c.count, v.isFinite else { return nil }
        return v
    }

    /// A fee field: nil value with invalid == false when empty; invalid when it is not a positive number.
    static func fee(_ text: String) -> (value: Double?, invalid: Bool) {
        guard !text.trimmed.isEmpty else { return (nil, false) }
        guard let v = evaluate(text), v > 0 else { return (nil, true) }
        return ((v * 100).rounded() / 100, false)
    }

    static func hasOperator(_ text: String) -> Bool {
        let body = text.trimmed.dropFirst()   // a leading minus is not an operation
        return body.contains { "+-−×÷*/()".contains($0) }
    }

    private struct Parser {
        let c: [Character]
        var i = 0
        mutating func expr() -> Double? {
            guard var v = term() else { return nil }
            while i < c.count, c[i] == "+" || c[i] == "-" {
                let op = c[i]; i += 1
                guard let r = term() else { return nil }
                v = op == "+" ? v + r : v - r
            }
            return v
        }
        mutating func term() -> Double? {
            guard var v = factor() else { return nil }
            while i < c.count, c[i] == "*" || c[i] == "/" {
                let op = c[i]; i += 1
                guard let r = factor() else { return nil }
                if op == "/" { guard r != 0 else { return nil }; v /= r } else { v *= r }
            }
            return v
        }
        mutating func factor() -> Double? {
            guard i < c.count else { return nil }
            if c[i] == "-" { i += 1; return factor().map { -$0 } }
            if c[i] == "+" { i += 1; return factor() }
            if c[i] == "(" {
                i += 1
                guard let v = expr(), i < c.count, c[i] == ")" else { return nil }
                i += 1
                return v
            }
            let start = i
            while i < c.count, c[i].isNumber || c[i] == "." { i += 1 }
            guard i > start else { return nil }
            return Double(String(c[start..<i]))
        }
    }
}

// MARK: - Savings and coins

/// One deposit into, or cash-out from, a pot. `amount` is the part that is the pot's own money;
/// a cash-out may also carry `interest` (the extra received), recorded as a separate income entry.
struct StashMove: Identifiable, Codable, Hashable {
    var id = UUID()
    var isDeposit: Bool
    var amount: Double
    var date: Date
    var entryID: UUID?
    var interest: Double?
    var interestEntryID: UUID?
}

/// Money that leaves a cost sheet for a while and is expected back: a coin jar, a savings pot.
struct Stash: Identifiable, Codable, Hashable {
    var id = UUID()
    var name: String
    var sheetID: UUID
    var coins: Bool
    var moves: [StashMove] = []
    var held: Double { moves.reduce(0) { $0 + ($1.isDeposit ? $1.amount : -$1.amount) } }
    var deposited: Double { moves.filter(\.isDeposit).reduce(0) { $0 + $1.amount } }
    var cashedOut: Double { moves.filter { !$0.isDeposit }.reduce(0) { $0 + $1.amount } }
    var interest: Double { moves.reduce(0) { $0 + ($1.interest ?? 0) } }
}

extension ExtrasStore {
    var totalHeld: Double { stashes.reduce(0) { $0 + max($1.held, 0) } }

    fileprivate static func stashEntry(_ s: Stash, amount: Double, deposit: Bool, date: Date) -> Entry {
        var e = Entry(amount: deposit ? amount : -amount)
        e.date = date
        e.transfer = "Savings|" + s.name
        e.note = (deposit ? "Put into " : "Taken out of ") + s.name
        return e
    }

    func addStash(_ s: Stash) { stashes.append(s) }

    /// A deposit is money out of the sheet, but not spending: it is marked so charts and the Overview skip it.
    func deposit(_ id: UUID, amount: Double, date: Date, store: Store) {
        guard amount > 0, let i = stashes.firstIndex(where: { $0.id == id }) else { return }
        let e = Self.stashEntry(stashes[i], amount: amount, deposit: true, date: date)
        store.upsertEntry(e, in: stashes[i].sheetID)
        stashes[i].moves.append(StashMove(isDeposit: true, amount: amount, date: date, entryID: e.id))
    }

    /// Cash out `received`. Up to what the pot holds comes back as income; anything above is extra
    /// (interest, bonus coins) and is recorded as a separate income entry that does count as income.
    func cashOut(_ id: UUID, received: Double, date: Date, store: Store) {
        guard received > 0, let i = stashes.firstIndex(where: { $0.id == id }) else { return }
        let s = stashes[i]
        let principal = min(received, max(s.held, 0))
        let extra = ((received - principal) * 100).rounded() / 100
        var m = StashMove(isDeposit: false, amount: principal, date: date)
        if principal > 0.004 {
            let e = Self.stashEntry(s, amount: principal, deposit: false, date: date)
            m.entryID = e.id
            store.upsertEntry(e, in: s.sheetID)
        }
        if extra > 0.004 {
            var ie = Entry(amount: -extra)
            ie.date = date
            ie.transfer = "Savings interest|" + s.name
            ie.note = "Extra from " + s.name
            store.upsertEntry(ie, in: s.sheetID)
            m.interest = extra
            m.interestEntryID = ie.id
        }
        guard m.entryID != nil || m.interestEntryID != nil else { return }
        stashes[i].moves.append(m)
    }

    func deleteMove(_ stashID: UUID, _ moveID: UUID, store: Store) {
        guard let i = stashes.firstIndex(where: { $0.id == stashID }),
              let m = stashes[i].moves.first(where: { $0.id == moveID }) else { return }
        store.deleteEntries([m.entryID, m.interestEntryID].compactMap { $0 }, in: stashes[i].sheetID)
        stashes[i].moves.removeAll { $0.id == moveID }
    }

    func deleteStash(_ id: UUID, store: Store) {
        guard let s = stashes.first(where: { $0.id == id }) else { return }
        store.deleteEntries(s.moves.flatMap { [$0.entryID, $0.interestEntryID] }.compactMap { $0 }, in: s.sheetID)
        stashes.removeAll { $0.id == id }
    }
}

// MARK: - Automatic backup (a real file in Files > MyCost)

/// Everything the app holds, in one file: sheets with entries and photos, groups, categories, icons
/// (including photo-icon artwork), places, budget, settings, loans, presets and savings pots.
struct BackupFile: Codable {
    var format = "MyCostBackup"
    var version = 1
    var createdAt: Date
    var store: Store.Snapshot
    var extras: ExtrasStore.Snapshot
    var iconFiles: [String: Data]
}

enum BackupError: LocalizedError {
    case invalid
    var errorDescription: String? { "This file is not a MyCost backup." }
}

/// Writes `MyCost Backup.json` into the app's Documents folder (shown in Files as On My iPhone > MyCost
/// once file sharing is switched on in Info.plist) about every hour, plus one dated copy per day
/// in `Backups` (the last 14 days are kept).
final class BackupManager: ObservableObject {
    static let interval: TimeInterval = 3600
    @Published private(set) var lastBackup: Date?
    @Published private(set) var lastError: String?
    private weak var store: Store?
    private weak var extras: ExtrasStore?
    private var bag = Set<AnyCancellable>()
    private static let key = "lastBackupDate"

    static var latestURL: URL { URL.documentsDirectory.appending(path: "MyCost Backup.json") }
    private static var historyDir: URL { URL.documentsDirectory.appending(path: "Backups", directoryHint: .isDirectory) }

    init() { lastBackup = UserDefaults.standard.object(forKey: Self.key) as? Date }

    func attach(store: Store, extras: ExtrasStore) {
        guard self.store == nil else { return }
        self.store = store; self.extras = extras
        Timer.publish(every: 300, on: .main, in: .common).autoconnect()
            .sink { [weak self] _ in self?.backupIfDue(minAge: Self.interval) }
            .store(in: &bag)
        backupIfDue(minAge: Self.interval)
    }

    /// Automatic backups never replace a good backup with an empty app (e.g. after a failed load).
    func backupIfDue(minAge: TimeInterval) {
        if let last = lastBackup, Date().timeIntervalSince(last) < minAge { return }
        if store?.sheets.isEmpty == true, FileManager.default.fileExists(atPath: Self.latestURL.path) { return }
        backupNow()
    }

    func backupNow() {
        guard let store, let extras else { return }
        store.save(); extras.save()
        let file = BackupFile(createdAt: .now, store: store.makeSnapshot(), extras: extras.makeSnapshot(),
                              iconFiles: store.iconFileData())
        let task = UIApplication.shared.beginBackgroundTask()
        DispatchQueue.global(qos: .utility).async { [weak self] in
            let result = Result { try Self.write(file) }
            DispatchQueue.main.async {
                switch result {
                case .success:
                    self?.lastBackup = file.createdAt
                    self?.lastError = nil
                    UserDefaults.standard.set(file.createdAt, forKey: Self.key)
                case .failure(let e):
                    self?.lastError = e.localizedDescription
                }
                UIApplication.shared.endBackgroundTask(task)
            }
        }
    }

    private static func write(_ file: BackupFile) throws {
        let data = try JSONEncoder().encode(file)
        try data.write(to: latestURL, options: .atomic)
        let fm = FileManager.default
        try fm.createDirectory(at: historyDir, withIntermediateDirectories: true)
        let day = file.createdAt.formatted(.iso8601.year().month().day())
        try data.write(to: historyDir.appending(path: "MyCost Backup \(day).json"), options: .atomic)
        let names = ((try? fm.contentsOfDirectory(atPath: historyDir.path)) ?? [])
            .filter { $0.hasPrefix("MyCost Backup ") && $0.hasSuffix(".json") }.sorted()
        for n in names.dropLast(14) { try? fm.removeItem(at: historyDir.appending(path: n)) }
    }

    /// Replaces all data with a backup file. The current data is first saved to Backups/Before restore.json.
    func restore(from url: URL, store: Store, extras: ExtrasStore) throws {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        let data = try Data(contentsOf: url)
        guard let file = try? JSONDecoder().decode(BackupFile.self, from: data),
              file.format == "MyCostBackup" else { throw BackupError.invalid }
        store.save(); extras.save()
        let current = BackupFile(createdAt: .now, store: store.makeSnapshot(), extras: extras.makeSnapshot(),
                                 iconFiles: store.iconFileData())
        if let d = try? JSONEncoder().encode(current) {
            try? FileManager.default.createDirectory(at: Self.historyDir, withIntermediateDirectories: true)
            try? d.write(to: Self.historyDir.appending(path: "Before restore.json"), options: .atomic)
        }
        store.restoreSnapshot(file.store, iconFiles: file.iconFiles)
        extras.restore(file.extras)
    }
}
