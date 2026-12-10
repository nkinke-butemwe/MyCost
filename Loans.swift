import SwiftUI

// MARK: - Sheet header that cycles: balance, then owed to this sheet

struct SheetHeroPager: View {
    @EnvironmentObject private var store: Store
    @EnvironmentObject private var extras: ExtrasStore
    @Environment(\.dismiss) private var dismiss
    let sheet: CostSheet
    let onAdd: () -> Void
    let onSettings: () -> Void
    let onOverview: () -> Void
    @State private var page = 0

    var body: some View {
        VStack(spacing: 8) {
            ZStack(alignment: .top) {
                TabView(selection: $page) {
                    heroPage(title: sheet.name,
                             subtitle: "\(sheet.entries.count.formatted()) \(sheet.entries.count == 1 ? "entry" : "entries")",
                             amountText: store.money(store.balance(of: sheet), in: sheet), caption: "Balance").tag(0)
                    Group {
                        if store.isForeign(sheet) {
                            heroPage(title: sheet.name, subtitle: "First in, first out",
                                     amountText: store.money(store.valuation(of: sheet).balanceHome),
                                     caption: "Worth in \(store.currencyCode)")
                        } else {
                            heroPage(title: sheet.name, subtitle: loanSubtitle,
                                     amountText: store.money(extras.owedToSheet(sheet.id)), caption: "Owed to this sheet")
                        }
                    }
                    .tag(1)
                }
                .tabViewStyle(.page(indexDisplayMode: .never))

                HStack(alignment: .top) {
                    VStack(spacing: 12) {
                        Button { dismiss() } label: { HeroButtonLabel(icon: "chevron.left") }
                            .accessibilityLabel("Back")
                        Button(action: onOverview) { HeroButtonLabel(icon: "chart.xyaxis.line") }
                            .accessibilityLabel("Sheet overview")
                    }
                    Spacer()
                    VStack(spacing: 12) {
                        Button(action: onAdd) { HeroButtonLabel(icon: "plus") }
                            .accessibilityLabel("Add entry")
                        Button(action: onSettings) { HeroButtonLabel(icon: "gearshape") }
                            .accessibilityLabel("Sheet settings")
                    }
                }
                .padding(.horizontal, 16)
            }
            .frame(height: 118)

            HStack(spacing: 14) {
                ForEach(0..<2, id: \.self) { i in
                    Circle().fill(Color.white.opacity(i == page ? 1 : 0.4)).frame(width: 10, height: 10)
                        .onTapGesture { withAnimation { page = i } }
                }
            }
        }
        .padding(.bottom, 12)
        .frame(maxWidth: .infinity)
        .background { Theme.heroGradient.ignoresSafeArea(edges: .top) }
    }

    private var loanSubtitle: String {
        let n = extras.openLoanCount(sheet.id)
        let owes = extras.owedBySheet(sheet.id)
        let base = "\(n) open \(n == 1 ? "loan" : "loans")"
        return owes > 0.004 ? base + " · owes " + store.money(owes) : base
    }

    private func heroPage(title: String, subtitle: String, amountText: String, caption: String) -> some View {
        VStack(spacing: 2) {
            VStack(spacing: 1) {
                Text(title)
                    .font(.subheadline.weight(.bold)).textCase(.uppercase).tracking(3)
                    .lineLimit(1).minimumScaleFactor(0.6)
                Text(subtitle)
                    .font(.caption2).textCase(.uppercase).tracking(3).opacity(0.85)
                    .lineLimit(1).minimumScaleFactor(0.6)
            }
            .padding(.horizontal, 68)
            Text(amountText)
                .font(.system(size: 42, weight: .medium, design: .rounded).monospacedDigit())
                .lineLimit(1).minimumScaleFactor(0.4)
                .padding(.horizontal, 16)
            Text(caption)
                .font(.caption2).textCase(.uppercase).tracking(4).opacity(0.85)
        }
        .foregroundStyle(.white)
        .padding(.top, 4)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    }
}

// MARK: - Loans list

struct LoansView: View {
    @EnvironmentObject private var store: Store
    @EnvironmentObject private var extras: ExtrasStore
    @Environment(\.dismiss) private var dismiss
    @State private var showAdd = false
    @State private var selecting = false
    @State private var picked: Set<UUID> = []
    @State private var mergeMessage: String?

    private var open: [Loan] { extras.loans.filter { !$0.isClosed }.sorted { $0.date > $1.date } }
    private var settled: [Loan] { extras.loans.filter { $0.isClosed }.sorted { $0.date > $1.date } }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    LabeledContent("Owed to you") {
                        Text(store.money(extras.totalOwedToYou)).foregroundStyle(Theme.positive).monospacedDigit()
                    }
                    LabeledContent("You owe") {
                        Text(store.money(extras.totalYouOwe)).foregroundStyle(Theme.negative).monospacedDigit()
                    }
                }
                .listRowBackground(Theme.card)
                if extras.loans.isEmpty {
                    Section { Text("No loans yet. Tap + to add one.").foregroundStyle(.secondary) }
                        .listRowBackground(Theme.card)
                }
                if !open.isEmpty { loanSection("Open", open, selectable: true) }
                if !settled.isEmpty { loanSection("Settled", settled, selectable: false) }
            }
            .navigationDestination(for: UUID.self) { LoanDetailView(loanID: $0) }
            .themedNav("Loans")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Done") { dismiss() } }
                ToolbarItemGroup(placement: .primaryAction) {
                    if open.count >= 2 {
                        Button(selecting ? "Cancel" : "Merge") { selecting.toggle(); picked = [] }
                    }
                    Button { showAdd = true } label: { Image(systemName: "plus") }
                        .disabled(store.sheets.filter { !$0.isThirdParty && !store.isForeign($0) }.isEmpty)
                }
            }
            .safeAreaInset(edge: .bottom) {
                if selecting {
                    Button { merge() } label: {
                        Text(picked.count < 2 ? "Select two or more loans" : "Merge \(picked.count) loans")
                            .font(.headline).frame(maxWidth: .infinity).padding(.vertical, 6)
                    }
                    .buttonStyle(.borderedProminent).controlSize(.large).tint(Theme.sheetTint)
                    .disabled(picked.count < 2)
                    .padding(.horizontal, 20).padding(.vertical, 8)
                    .background(Theme.background)
                }
            }
            .sheet(isPresented: $showAdd) { AddLoanView() }
            .alert("Can't merge", isPresented: Binding(get: { mergeMessage != nil }, set: { if !$0 { mergeMessage = nil } })) {
                Button("OK", role: .cancel) {}
            } message: { Text(mergeMessage ?? "") }
        }
    }

    private func merge() {
        if extras.mergeLoans(Array(picked), store: store) {
            store.save(); extras.save()
            picked = []; selecting = false
        } else {
            mergeMessage = "Only open loans with the same person, cost sheet and direction (lent or borrowed) can be merged."
        }
    }

    private func loanSection(_ title: String, _ loans: [Loan], selectable: Bool) -> some View {
        Section(title) {
            ForEach(loans) { l in loanRow(l, selectable: selectable) }
        }
        .listRowBackground(Theme.card)
    }

    @ViewBuilder
    private func loanRow(_ l: Loan, selectable: Bool) -> some View {
        let content = HStack(spacing: 12) {
            Image(systemName: l.lent ? "arrow.up.right" : "arrow.down.left")
                .font(.footnote.bold()).foregroundStyle(.white)
                .frame(width: 30, height: 30)
                .background(Circle().fill(l.lent ? Theme.positive : Theme.negative))
            VStack(alignment: .leading, spacing: 2) {
                Text(l.person).lineLimit(1)
                Text(store.sheets.first { $0.id == l.sheetID }?.name ?? "—")
                    .font(.caption).foregroundStyle(.secondary).lineLimit(1)
            }
            Spacer(minLength: 8)
            VStack(alignment: .trailing, spacing: 2) {
                Text(store.money(l.outstanding)).font(.subheadline.weight(.semibold).monospacedDigit())
                Text("of " + store.money(l.principal)).font(.caption).foregroundStyle(.secondary)
            }
        }
        if selectable && selecting {
            Button {
                if picked.contains(l.id) { picked.remove(l.id) } else { picked.insert(l.id) }
            } label: {
                HStack(spacing: 10) {
                    Image(systemName: picked.contains(l.id) ? "checkmark.circle.fill" : "circle")
                        .font(.title3).foregroundStyle(picked.contains(l.id) ? Theme.sheetTint : Color.secondary)
                    content
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        } else {
            NavigationLink(value: l.id) { content }
        }
    }
}

// MARK: - Add loan

struct AddLoanView: View {
    @EnvironmentObject private var store: Store
    @EnvironmentObject private var extras: ExtrasStore
    @Environment(\.dismiss) private var dismiss
    @State private var person = ""
    @State private var lent = true
    @State private var sheetID: UUID?
    @State private var amountText = ""
    @State private var date = Date.now
    @State private var note = ""
    @State private var feeText = ""
    @FocusState private var focused: Bool

    private var sheets: [CostSheet] { store.sheets.filter { !$0.isThirdParty && !store.isForeign($0) } }
    private var feeParsed: (value: Double?, invalid: Bool) { AmountMath.fee(feeText) }
    private var amount: Double? {
        guard let v = AmountMath.evaluate(amountText), v > 0 else { return nil }
        return (v * 100).rounded() / 100
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Picker("Type", selection: $lent) {
                        Text("I lent").tag(true)
                        Text("I borrowed").tag(false)
                    }
                    .pickerStyle(.segmented)
                    TextField(lent ? "Who owes you?" : "Who do you owe?", text: $person)
                        .focused($focused)
                }
                .listRowBackground(Theme.card)
                Section {
                    Picker("Sheet", selection: $sheetID) {
                        Text("Select sheet").tag(UUID?.none)
                        ForEach(sheets) { Text($0.name).tag(Optional($0.id)) }
                    }
                } footer: {
                    Text(lent ? "An expense is added to this sheet now. Repayments come back as income."
                              : "An income is added to this sheet now. Repayments go out as expenses.")
                }
                .listRowBackground(Theme.card)
                Section {
                    HStack {
                        Text(store.currencySymbol).foregroundStyle(.secondary)
                        CalcField(placeholder: "Amount (you can type 20+5)", text: $amountText)
                    }
                    if AmountMath.hasOperator(amountText), let amount {
                        LabeledContent("Result", value: store.money(amount))
                    }
                    HStack {
                        Text("Fee").foregroundStyle(.secondary)
                        Spacer()
                        Text(store.currencySymbol).foregroundStyle(.secondary)
                        CalcField(placeholder: "0", text: $feeText).frame(maxWidth: 120)
                    }
                    DateScroller(title: "Date", date: $date)
                    TextField("Note (optional)", text: $note, axis: .vertical).lineLimit(1...4)
                        .focused($focused)
                }
                .listRowBackground(Theme.card)
            }
            .themedNav("New Loan")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        guard let amount, let sheetID else { return }
                        extras.addLoan(Loan(person: person.trimmed, sheetID: sheetID, lent: lent,
                                            principal: amount, date: date, note: note.trimmed,
                                            fee: feeParsed.value), store: store)
                        store.save(); extras.save()
                        dismiss()
                    }
                    .disabled(person.trimmed.isEmpty || amount == nil || sheetID == nil || feeParsed.invalid)
                }
            }
            .keyboardDoneToolbar()
            .onAppear { focused = true; if sheetID == nil, sheets.count == 1 { sheetID = sheets[0].id } }
        }
        .presentationDetents([.large])
    }
}

// MARK: - Loan detail

struct LoanDetailView: View {
    @EnvironmentObject private var store: Store
    @EnvironmentObject private var extras: ExtrasStore
    @Environment(\.dismiss) private var dismiss
    let loanID: UUID
    @State private var amountText = ""
    @State private var date = Date.now
    @State private var feeText = ""
    @State private var confirmDelete = false

    private var loan: Loan? { extras.loans.first { $0.id == loanID } }
    private var repayFee: (value: Double?, invalid: Bool) { AmountMath.fee(feeText) }
    private var payAmount: Double? {
        guard let v = AmountMath.evaluate(amountText), v > 0 else { return nil }
        return (v * 100).rounded() / 100
    }

    var body: some View {
        if let loan {
            List {
                Section {
                    LabeledContent(loan.lent ? "Owed by" : "Owed to", value: loan.person)
                    LabeledContent("Sheet", value: store.sheets.first { $0.id == loan.sheetID }?.name ?? "—")
                    LabeledContent("Original", value: store.money(loan.principal))
                    LabeledContent("Repaid", value: store.money(loan.repaid))
                    if loan.interest > 0.004 {
                        LabeledContent("Interest", value: store.money(loan.interest))
                    }
                    LabeledContent("Outstanding") {
                        Text(store.money(loan.outstanding)).font(.headline.monospacedDigit())
                            .foregroundStyle(loan.outstanding > 0.004 ? (loan.lent ? Theme.positive : Theme.negative) : .secondary)
                    }
                    if !loan.note.isEmpty { Text(loan.note).foregroundStyle(.secondary) }
                }
                .listRowBackground(Theme.card)

                if !loan.isClosed {
                    Section {
                        HStack {
                            Text(store.currencySymbol).foregroundStyle(.secondary)
                            CalcField(placeholder: "Repayment amount", text: $amountText)
                        }
                        HStack {
                            Text("Fee").foregroundStyle(.secondary)
                            Spacer()
                            Text(store.currencySymbol).foregroundStyle(.secondary)
                            CalcField(placeholder: "0", text: $feeText).frame(maxWidth: 120)
                        }
                        DateScroller(title: "Date", date: $date)
                        Button("Record repayment") {
                            guard let payAmount else { return }
                            extras.addRepayment(loan.id, amount: payAmount, date: date, fee: repayFee.value, store: store)
                            store.save(); extras.save()
                            amountText = ""; feeText = ""
                        }
                        .disabled(payAmount == nil || repayFee.invalid)
                        Button("Mark fully repaid") {
                            extras.addRepayment(loan.id, amount: loan.outstanding, date: .now, store: store)
                            store.save(); extras.save()
                        }
                        .disabled(loan.outstanding <= 0.004)
                    } header: { Text("Repayment") } footer: {
                        Text("Adds \(loan.lent ? "an income" : "an expense") to the sheet. Anything above the outstanding amount is recorded as loan interest. The fee is kept on the first entry it creates. The loan stays open, even when overpaid, until you close it.")
                    }
                    .listRowBackground(Theme.card)
                }

                if !loan.repayments.isEmpty {
                    Section("Repayments") {
                        ForEach(loan.repayments.sorted { $0.date > $1.date }) { r in
                            HStack {
                                Text(r.date.formatted(date: .abbreviated, time: .shortened))
                                Spacer()
                                VStack(alignment: .trailing, spacing: 2) {
                                    Text(store.money(r.amount + (r.interest ?? 0))).monospacedDigit()
                                    if let i = r.interest, i > 0.004 {
                                        Text("incl. " + store.money(i) + " interest")
                                            .font(.caption).foregroundStyle(.secondary)
                                    }
                                }
                            }
                            .swipeActions {
                                Button(role: .destructive) {
                                    extras.deleteRepayment(loan.id, r.id, store: store)
                                } label: { Label("Delete", systemImage: "trash") }
                            }
                        }
                    }
                    .listRowBackground(Theme.card)
                }

                if loan.entryID != nil {
                    Section {
                        Button(loan.isClosed ? "Reopen loan" : "Close loan") {
                            extras.setClosed(loan.id, !loan.isClosed)
                            store.save(); extras.save()
                        }
                    } footer: {
                        Text("Loans stay open until you close them, even after being fully repaid or overpaid. Closed loans move to Settled.")
                    }
                    .listRowBackground(Theme.card)
                }

                Section {
                    Button("Delete loan", role: .destructive) { confirmDelete = true }
                }
                .listRowBackground(Theme.card)
            }
            .themedNav("Loan")
            .keyboardDoneToolbar()
            .alert("Delete this loan?", isPresented: $confirmDelete) {
                Button("Delete", role: .destructive) {
                    extras.deleteLoan(loan.id, store: store)
                    store.save(); extras.save()
                    dismiss()
                }
                Button("Cancel", role: .cancel) {}
            } message: { Text("The loan and any entries it created in the sheet, including interest, are removed.") }
        } else {
            ContentUnavailableView("Loan not found", systemImage: "questionmark.folder")
        }
    }
}

// MARK: - Tools tiles

struct LoansToolTile: View {
    @State private var show = false
    var body: some View {
        ToolTile(title: "Loans", subtitle: "Money lent and borrowed, with repayments",
                 icon: "arrow.left.arrow.right.circle.fill", color: Color(hex: "F59E0B")) { show = true }
            .sheet(isPresented: $show) { LoansView() }
    }
}

struct PresetsToolTile: View {
    @State private var show = false
    var body: some View {
        ToolTile(title: "Presets", subtitle: "Entry templates, sorted by category and use",
                 icon: "square.stack.3d.up.fill", color: Color(hex: "10B981")) { show = true }
            .sheet(isPresented: $show) { PresetPickerView() }
    }
}

struct StashToolTile: View {
    @State private var show = false
    var body: some View {
        ToolTile(title: "Savings & Coins", subtitle: "Money set aside that comes back later",
                 icon: "dollarsign.arrow.circlepath", color: Color(hex: "14B8A6")) { show = true }
            .sheet(isPresented: $show) { StashView() }
    }
}

// MARK: - Savings and coins

struct StashView: View {
    @EnvironmentObject private var store: Store
    @EnvironmentObject private var extras: ExtrasStore
    @Environment(\.dismiss) private var dismiss
    @State private var showAdd = false

    var body: some View {
        NavigationStack {
            List {
                Section {
                    LabeledContent("Held in pots") {
                        Text(store.money(extras.totalHeld)).monospacedDigit().foregroundStyle(Theme.positive)
                    }
                } footer: {
                    Text("Money put into a pot leaves its cost sheet but is not counted as spending. When you cash out, it comes back as income, and any extra (interest, bonus coins) is income too.")
                }
                .listRowBackground(Theme.card)
                if extras.stashes.isEmpty {
                    Section { Text("No pots yet. Tap + to add a coin jar or a savings pot.").foregroundStyle(.secondary) }
                        .listRowBackground(Theme.card)
                } else {
                    Section("Pots") {
                        ForEach(extras.stashes) { s in
                            NavigationLink(value: s.id) {
                                HStack(spacing: 12) {
                                    Image(systemName: s.coins ? "circle.circle.fill" : "banknote.fill")
                                        .font(.footnote.bold()).foregroundStyle(.white)
                                        .frame(width: 30, height: 30)
                                        .background(Circle().fill(Color(hex: "14B8A6")))
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(s.name).lineLimit(1)
                                        Text(store.sheets.first { $0.id == s.sheetID }?.name ?? "—")
                                            .font(.caption).foregroundStyle(.secondary).lineLimit(1)
                                    }
                                    Spacer(minLength: 8)
                                    Text(store.money(s.held)).font(.subheadline.weight(.semibold).monospacedDigit())
                                }
                            }
                        }
                    }
                    .listRowBackground(Theme.card)
                }
            }
            .navigationDestination(for: UUID.self) { StashDetailView(stashID: $0) }
            .themedNav("Savings & Coins")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Done") { dismiss() } }
                ToolbarItem(placement: .primaryAction) {
                    Button { showAdd = true } label: { Image(systemName: "plus") }
                        .disabled(store.sheets.filter { !$0.isThirdParty && !store.isForeign($0) }.isEmpty)
                }
            }
            .sheet(isPresented: $showAdd) { AddStashView() }
        }
    }
}

struct AddStashView: View {
    @EnvironmentObject private var store: Store
    @EnvironmentObject private var extras: ExtrasStore
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var coins = true
    @State private var sheetID: UUID?
    @FocusState private var focused: Bool
    private var sheets: [CostSheet] { store.sheets.filter { !$0.isThirdParty && !store.isForeign($0) } }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Picker("Type", selection: $coins) {
                        Text("Coins").tag(true)
                        Text("Savings").tag(false)
                    }
                    .pickerStyle(.segmented)
                    TextField(coins ? "Name (e.g. Coin jar)" : "Name (e.g. Savings)", text: $name).focused($focused)
                }
                .listRowBackground(Theme.card)
                Section {
                    Picker("Sheet", selection: $sheetID) {
                        Text("Select sheet").tag(UUID?.none)
                        ForEach(sheets) { Text($0.name).tag(Optional($0.id)) }
                    }
                } footer: {
                    Text("Deposits leave this sheet and cash-outs come back to it. The name cannot be changed later.")
                }
                .listRowBackground(Theme.card)
            }
            .themedNav("New Pot")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Create") {
                        guard let sheetID else { return }
                        extras.addStash(Stash(name: name.trimmed, sheetID: sheetID, coins: coins))
                        extras.save()
                        dismiss()
                    }.disabled(name.trimmed.isEmpty || sheetID == nil)
                }
            }
            .keyboardDoneToolbar()
            .onAppear { focused = true; if sheetID == nil, sheets.count == 1 { sheetID = sheets[0].id } }
        }
        .presentationDetents([.medium, .large])
    }
}

struct StashDetailView: View {
    @EnvironmentObject private var store: Store
    @EnvironmentObject private var extras: ExtrasStore
    @Environment(\.dismiss) private var dismiss
    let stashID: UUID
    @State private var depositText = ""
    @State private var depositDate = Date.now
    @State private var cashText = ""
    @State private var cashDate = Date.now
    @State private var confirmDelete = false

    private var stash: Stash? { extras.stashes.first { $0.id == stashID } }
    private func amount(_ t: String) -> Double? {
        guard let v = AmountMath.evaluate(t), v > 0 else { return nil }
        return (v * 100).rounded() / 100
    }

    var body: some View {
        if let stash {
            List {
                Section {
                    LabeledContent("Sheet", value: store.sheets.first { $0.id == stash.sheetID }?.name ?? "—")
                    LabeledContent("Put in", value: store.money(stash.deposited))
                    LabeledContent("Cashed out", value: store.money(stash.cashedOut))
                    if stash.interest > 0.004 { LabeledContent("Extra received", value: store.money(stash.interest)) }
                    LabeledContent("Held now") {
                        Text(store.money(stash.held)).font(.headline.monospacedDigit()).foregroundStyle(Theme.positive)
                    }
                }
                .listRowBackground(Theme.card)

                Section {
                    HStack {
                        Text(store.currencySymbol).foregroundStyle(.secondary)
                        CalcField(placeholder: "Amount (you can type 5+5)", text: $depositText)
                    }
                    DateScroller(title: "Date", date: $depositDate)
                    Button(stash.coins ? "Add coins" : "Deposit") {
                        guard let a = amount(depositText) else { return }
                        extras.deposit(stash.id, amount: a, date: depositDate, store: store)
                        store.save(); extras.save()
                        depositText = ""
                    }
                    .disabled(amount(depositText) == nil)
                } header: { Text("Put in") } footer: {
                    Text("Adds an expense to the sheet marked as savings. It is not counted as spending.")
                }
                .listRowBackground(Theme.card)

                if stash.held > 0.004 {
                    Section {
                        HStack {
                            Text(store.currencySymbol).foregroundStyle(.secondary)
                            CalcField(placeholder: "Amount received (\(store.money(stash.held)) held)", text: $cashText)
                        }
                        DateScroller(title: "Date", date: $cashDate)
                        Button("Cash out") {
                            guard let a = amount(cashText) else { return }
                            extras.cashOut(stash.id, received: a, date: cashDate, store: store)
                            store.save(); extras.save()
                            cashText = ""
                        }
                        .disabled(amount(cashText) == nil)
                        Button("Cash out everything held") {
                            extras.cashOut(stash.id, received: stash.held, date: .now, store: store)
                            store.save(); extras.save()
                        }
                    } header: { Text("Cash out") } footer: {
                        Text("Adds income to the sheet. Receiving more than is held (interest, extra coins) records the difference as separate income. You can cash out part of the pot.")
                    }
                    .listRowBackground(Theme.card)
                }

                if !stash.moves.isEmpty {
                    Section("History") {
                        ForEach(stash.moves.sorted { $0.date > $1.date }) { m in
                            HStack {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(m.isDeposit ? (stash.coins ? "Coins added" : "Deposit") : "Cash out")
                                    Text(m.date.formatted(date: .abbreviated, time: .shortened))
                                        .font(.caption).foregroundStyle(.secondary)
                                }
                                Spacer()
                                VStack(alignment: .trailing, spacing: 2) {
                                    Text(store.money(m.amount + (m.interest ?? 0))).monospacedDigit()
                                    if let i = m.interest, i > 0.004 {
                                        Text("incl. " + store.money(i) + " extra").font(.caption).foregroundStyle(.secondary)
                                    }
                                }
                            }
                            .swipeActions {
                                Button(role: .destructive) {
                                    extras.deleteMove(stash.id, m.id, store: store)
                                    store.save(); extras.save()
                                } label: { Label("Delete", systemImage: "trash") }
                            }
                        }
                    }
                    .listRowBackground(Theme.card)
                }

                Section {
                    Button("Delete pot", role: .destructive) { confirmDelete = true }
                }
                .listRowBackground(Theme.card)
            }
            .themedNav(stash.name)
            .keyboardDoneToolbar()
            .alert("Delete this pot?", isPresented: $confirmDelete) {
                Button("Delete", role: .destructive) {
                    extras.deleteStash(stash.id, store: store)
                    store.save(); extras.save()
                    dismiss()
                }
                Button("Cancel", role: .cancel) {}
            } message: { Text("The pot and every entry it created in the sheet are removed.") }
        } else {
            ContentUnavailableView("Pot not found", systemImage: "questionmark.folder")
        }
    }
}
