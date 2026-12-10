import SwiftUI
import PhotosUI
import UniformTypeIdentifiers

// MARK: - Settings root

struct SettingsView: View {
    @EnvironmentObject private var store: Store
    @Environment(\.dismiss) private var dismiss
    @State private var showImporter = false
    @State private var importRequest: ImportRequest?
    @State private var importError: String?

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    NavigationLink {
                        CurrencyPickerView()
                    } label: {
                        LabeledContent("Default currency", value: store.currencySymbol)
                    }
                } header: {
                    Text("Currency")
                } footer: {
                    Text("Used to display every amount and in PDF reports.")
                }
                .listRowBackground(Theme.card)

                Section {
                    Picker("Charge category", selection: $store.feeCategoryID) {
                        Text("None").tag(UUID?.none)
                        ForEach(store.categories) { Text($0.name).tag(Optional($0.id)) }
                    }
                } header: {
                    Text("Transaction charges")
                } footer: {
                    Text("Entries in this category count as fees in the chart statistics, together with the fee attached to each entry. Use it for stand-alone charges such as a monthly account fee.")
                }
                .listRowBackground(Theme.card)

                Section {
                    NavigationLink {
                        GroupsView()
                    } label: {
                        LabeledContent("Groups", value: "\(store.groups.count)")
                    }
                } header: {
                    Text("Cost Sheet Groups")
                } footer: {
                    Text("Create and order groups here. Assign a sheet to a group from the sheet's own settings.")
                }
                .listRowBackground(Theme.card)

                Section("Categories & Icons") {
                    NavigationLink {
                        CategoriesView()
                    } label: {
                        LabeledContent("Categories", value: "\(store.categories.count)")
                    }
                    NavigationLink {
                        IconLibraryView()
                    } label: {
                        LabeledContent("Icon library", value: "\(store.icons.count)")
                    }
                    NavigationLink {
                        PlacesManagerView()
                    } label: {
                        LabeledContent("Places", value: "\(store.allPlaces.count)")
                    }
                }
                .listRowBackground(Theme.card)

                Section {
                    Button { showImporter = true } label: {
                        Label("Import from CSV", systemImage: "square.and.arrow.down")
                    }
                    NavigationLink {
                        ExportCSVView()
                    } label: {
                        Label("Export to CSV", systemImage: "square.and.arrow.up")
                    }
                } header: {
                    Text("Data")
                } footer: {
                    Text("CSV columns: Date and time, Cost sheet, Amount (Income), Amount (Expenses), Currency, Transfer, Category, Comment, Place, Address.")
                }
                .listRowBackground(Theme.card)
                BackupSection()
            }
            .fileImporter(isPresented: $showImporter,
                          allowedContentTypes: [.commaSeparatedText, .plainText]) { handleImport($0) }
            .sheet(item: $importRequest) { ImportWizardView(table: $0.table, fileName: $0.name) }
            .alert("Import failed",
                   isPresented: Binding(get: { importError != nil }, set: { if !$0 { importError = nil } })) {
                Button("OK", role: .cancel) {}
            } message: { Text(importError ?? "") }
            .themedNav("Settings")
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
            }
        }
    }
}

extension SettingsView {
    fileprivate func handleImport(_ result: Result<URL, Error>) {
        switch result {
        case .failure(let error):
            importError = error.localizedDescription
        case .success(let url):
            let scoped = url.startAccessingSecurityScopedResource()
            defer { if scoped { url.stopAccessingSecurityScopedResource() } }
            guard let data = try? Data(contentsOf: url),
                  let text = String(data: data, encoding: .utf8) ?? String(data: data, encoding: .isoLatin1),
                  let table = CSVTable.parse(text), !table.rows.isEmpty else {
                importError = "This file could not be read as a CSV with a header row and at least one entry."
                return
            }
            importRequest = ImportRequest(table: table, name: url.deletingPathExtension().lastPathComponent)
        }
    }
}

// MARK: - Currency

struct CurrencyPickerView: View {
    @EnvironmentObject private var store: Store
    @Environment(\.dismiss) private var dismiss
    @State private var query = ""

    private struct Option: Identifiable {
        let code: String
        let name: String
        var id: String { code }
    }

    private var options: [Option] {
        let all = Locale.commonISOCurrencyCodes.map {
            Option(code: $0, name: Locale.current.localizedString(forCurrencyCode: $0) ?? $0)
        }.sorted { $0.code < $1.code }
        let q = query.trimmed
        guard !q.isEmpty else { return all }
        return all.filter {
            $0.code.localizedCaseInsensitiveContains(q) || $0.name.localizedCaseInsensitiveContains(q)
        }
    }

    var body: some View {
        List {
            Section {
                Text(store.money(1234.5))
                    .font(.title2.monospacedDigit())
            } header: { Text("Preview") }
            .listRowBackground(Theme.card)

            Section {
                ForEach(options) { o in
                    Button {
                        store.currencyCode = o.code
                        dismiss()
                    } label: {
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(Store.currencySymbol(for: o.code)).font(.headline)
                                Text(o.name).font(.caption).foregroundStyle(.secondary).lineLimit(2)
                            }
                            Spacer(minLength: 8)
                            if o.code == store.currencyCode {
                                Image(systemName: "checkmark").foregroundStyle(.tint)
                            }
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
            .listRowBackground(Theme.card)
        }
        .themedNav("Currency")
        .searchable(text: $query, prompt: "Search currencies")
        .scrollDismissesKeyboard(.interactively)
    }
}

// MARK: - Groups

struct GroupsView: View {
    @EnvironmentObject private var store: Store
    @State private var nameRequest: NameRequest?
    @State private var toDelete: SheetGroup?

    var body: some View {
        List {
            if store.groups.isEmpty {
                Text("No groups yet. Tap + to add one.").foregroundStyle(.secondary)
                    .listRowBackground(Theme.card)
            }
            ForEach(store.groups) { g in
                Button {
                    nameRequest = NameRequest(title: "Rename Group", initial: g.name) {
                        store.renameGroup(g.id, to: $0)
                    }
                } label: {
                    HStack {
                        Image(systemName: "folder").foregroundStyle(.tint)
                        Text(g.name).lineLimit(2)
                        Spacer(minLength: 8)
                        Text("\(store.sheets(in: g.id).count)").foregroundStyle(.secondary).monospacedDigit()
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .swipeActions {
                    Button(role: .destructive) { toDelete = g } label: { Label("Delete", systemImage: "trash") }
                }
                .listRowBackground(Theme.card)
            }
            .onMove { store.moveGroups(from: $0, to: $1) }

            if !store.groups.isEmpty {
                Text("Tap Edit, then drag to reorder. This is the order shown on the home page.")
                    .font(.footnote).foregroundStyle(.secondary)
                    .listRowBackground(Color.clear)
            }
        }
        .themedNav("Groups")
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button {
                    nameRequest = NameRequest(title: "New Group") { store.addGroup($0) }
                } label: { Image(systemName: "plus") }
            }
            ToolbarItem(placement: .secondaryAction) { EditButton() }
        }
        .sheet(item: $nameRequest) { NameEditorView(request: $0) }
        .alert("Delete \(toDelete?.name ?? "group")?",
               isPresented: Binding(get: { toDelete != nil }, set: { if !$0 { toDelete = nil } }),
               presenting: toDelete) { g in
            Button("Delete", role: .destructive) { store.deleteGroup(g.id) }
            Button("Cancel", role: .cancel) {}
        } message: { _ in
            Text("Its sheets are kept and become ungrouped.")
        }
    }
}

// MARK: - Categories

struct CategoryDraft: Identifiable {
    var id: UUID { category.id }
    var category: Category
    var isNew: Bool
}

struct CategoriesView: View {
    @EnvironmentObject private var store: Store
    @State private var draft: CategoryDraft?
    @State private var toDelete: Category?
    @State private var query = ""

    /// Alphabetical, filtered by the search text.
    private var shown: [Category] {
        let q = query.trimmed
        return store.categories
            .filter { q.isEmpty || $0.name.localizedCaseInsensitiveContains(q) }
            .sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }

    var body: some View {
        List {
            if store.categories.isEmpty {
                Text("No categories yet. Tap + to add one.").foregroundStyle(.secondary)
                    .listRowBackground(Theme.card)
            }
            if !store.categories.isEmpty && shown.isEmpty {
                Text("No matching categories.").foregroundStyle(.secondary)
                    .listRowBackground(Theme.card)
            }
            ForEach(shown) { c in
                Button { draft = CategoryDraft(category: c, isNew: false) } label: {
                    HStack(spacing: 12) {
                        CategoryBadge(category: c)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(c.name).lineLimit(2)
                            if let g = c.groupName, !g.trimmed.isEmpty {
                                Text(g.trimmed).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                            }
                            if let ids = c.sheetIDs, !ids.isEmpty {
                                Text("Only in \(ids.count) \(ids.count == 1 ? "sheet" : "sheets")")
                                    .font(.caption).foregroundStyle(.secondary).lineLimit(1)
                            }
                        }
                        Spacer(minLength: 8)
                        Image(systemName: "chevron.right")
                            .font(.footnote.weight(.semibold))
                            .foregroundStyle(.tertiary)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .swipeActions {
                    Button(role: .destructive) { toDelete = c } label: { Label("Delete", systemImage: "trash") }
                }
                .listRowBackground(Theme.card)
            }
        }
        .themedNav("Categories")
        .searchable(text: $query, prompt: "Search categories")
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                NavigationLink { CategoryGroupOrderView() } label: { Image(systemName: "arrow.up.arrow.down") }
                    .disabled(store.categoryGroupNames.count < 2)
                    .accessibilityLabel("Reorder category groups")
            }
            ToolbarItem(placement: .primaryAction) {
                Button {
                    draft = CategoryDraft(
                        category: Category(name: "", iconID: store.icons.first?.id, colorHex: "3B82F6"),
                        isNew: true)
                } label: { Image(systemName: "plus") }
            }
        }
        .sheet(item: $draft) { CategoryEditorView(draft: $0) }
        .alert("Delete \(toDelete?.name ?? "category")?",
               isPresented: Binding(get: { toDelete != nil }, set: { if !$0 { toDelete = nil } }),
               presenting: toDelete) { c in
            Button("Delete", role: .destructive) { store.deleteCategory(c.id) }
            Button("Cancel", role: .cancel) {}
        } message: { _ in
            Text("Entries using this category will become uncategorized.")
        }
    }
}

struct CategoryEditorView: View {
    @EnvironmentObject private var store: Store
    @Environment(\.dismiss) private var dismiss
    @State private var category: Category
    @State private var showAddIcon = false
    @FocusState private var nameFocused: Bool
    private let isNew: Bool

    private static let swatches = ["F59E0B", "3B82F6", "10B981", "EC4899", "8B5CF6",
                                   "EF4444", "14B8A6", "6366F1", "F97316", "6B7280"]

    init(draft: CategoryDraft) {
        _category = State(initialValue: draft.category)
        isNew = draft.isNew
    }

    private var colorBinding: Binding<Color> {
        Binding(get: { category.color },
                set: { category.colorHex = $0.hexString })
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    HStack(spacing: 12) {
                        CategoryBadge(category: category, size: 44)
                        TextField("Category name", text: $category.name)
                            .focused($nameFocused)
                            .submitLabel(.done)
                            .onSubmit { nameFocused = false }
                    }
                }
                .listRowBackground(Theme.card)

                Section {
                    TextField("Group (optional)", text: Binding(
                        get: { category.groupName ?? "" },
                        set: { category.groupName = $0.isEmpty ? nil : $0 }))
                    if !store.categoryGroupNames.isEmpty {
                        Menu {
                            Button("No group") { category.groupName = nil }
                            ForEach(store.categoryGroupNames, id: \.self) { g in
                                Button(g) { category.groupName = g }
                            }
                        } label: { Label("Choose existing group", systemImage: "folder") }
                    }
                } header: {
                    Text("Group")
                } footer: {
                    Text("Categories with the same group name are shown together in the category picker.")
                }
                .listRowBackground(Theme.card)

                Section {
                    Toggle("All cost sheets", isOn: Binding(
                        get: { (category.sheetIDs ?? []).isEmpty },
                        set: { on in category.sheetIDs = on ? nil : store.sheets.first.map { [$0.id] } }))
                    if !(category.sheetIDs ?? []).isEmpty {
                        ForEach(store.sheets) { s in
                            Button {
                                var ids = category.sheetIDs ?? []
                                if let i = ids.firstIndex(of: s.id) { if ids.count > 1 { ids.remove(at: i) } }
                                else { ids.append(s.id) }
                                category.sheetIDs = ids
                            } label: {
                                HStack {
                                    Text(s.name)
                                    Spacer()
                                    if (category.sheetIDs ?? []).contains(s.id) {
                                        Image(systemName: "checkmark").foregroundStyle(.tint)
                                    }
                                }
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                        }
                    }
                } header: {
                    Text("Available in")
                } footer: {
                    Text("Turn off All cost sheets to keep this category local to the sheets you tick (at least one). Other sheets will not offer it.")
                }
                .listRowBackground(Theme.card)

                Section("Color") {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 40), spacing: 12)], spacing: 12) {
                        ForEach(Self.swatches, id: \.self) { hex in
                            Button { category.colorHex = hex } label: {
                                Circle().fill(Color(hex: hex))
                                    .frame(width: 34, height: 34)
                                    .overlay {
                                        if category.colorHex.uppercased() == hex {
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
                }
                .listRowBackground(Theme.card)

                Section {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 56), spacing: 12)], spacing: 12) {
                        ForEach(store.icons) { icon in
                            Button { category.iconID = icon.id } label: {
                                IconTile(icon: icon, selected: category.iconID == icon.id, tint: category.color,
                                         plain: category.iconNoBackground == true)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.vertical, 4)
                    Toggle("No background", isOn: Binding(get: { category.iconNoBackground == true },
                                                          set: { category.iconNoBackground = $0 ? true : nil }))
                    Button { showAddIcon = true } label: {
                        Label("Add Icon to Library", systemImage: "plus.circle")
                    }
                } header: {
                    Text("Icon")
                } footer: {
                    Text("Pick from your icon library, or add SF Symbols, emoji and photos. No background draws the icon directly, in its own colours for artwork, everywhere this category is shown.")
                }
                .listRowBackground(Theme.card)
            }
            .themedNav(isNew ? "New Category" : "Edit Category")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        category.name = category.name.trimmed
                        let g = (category.groupName ?? "").trimmed
                        category.groupName = g.isEmpty ? nil : g
                        let valid = (category.sheetIDs ?? []).filter { id in store.sheets.contains { $0.id == id } }
                        category.sheetIDs = valid.isEmpty ? nil : valid
                        store.upsertCategory(category)
                        dismiss()
                    }.disabled(category.name.trimmed.isEmpty)
                }
            }
            .keyboardDoneToolbar()
            .sheet(isPresented: $showAddIcon) {
                AddIconView { newIcon in category.iconID = newIcon.id }
            }
        }
    }
}

// MARK: - Icon library

struct IconTile: View {
    let icon: IconItem
    var selected: Bool = false
    var tint: Color = .accentColor
    /// Draw the icon directly, with no tile behind it (full-colour artwork keeps its colours).
    var plain: Bool = false

    var body: some View {
        if plain {
            IconGlyph(icon: icon)
                .foregroundStyle(selected ? tint : Color.primary)
                .padding(4)
                .frame(width: 56, height: 56)
                .overlay(RoundedRectangle(cornerRadius: 12).stroke(selected ? tint : .clear, lineWidth: 2))
                .accessibilityLabel(icon.name)
        } else {
        IconGlyph(icon: icon)
            .foregroundStyle(selected ? Color.white : Color.primary)
            .padding(14)
            .frame(width: 56, height: 56)
            .background(RoundedRectangle(cornerRadius: 12).fill(selected ? tint : Color(.tertiarySystemFill)))
            .overlay(RoundedRectangle(cornerRadius: 12).stroke(selected ? tint : .clear, lineWidth: 2))
            .accessibilityLabel(icon.name)
        }
    }
}

struct IconLibraryView: View {
    @EnvironmentObject private var store: Store
    @State private var showAdd = false
    @State private var toDelete: IconItem?

    var body: some View {
        ScrollView {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 84), spacing: 12)], spacing: 16) {
                ForEach(store.icons) { icon in
                    VStack(spacing: 6) {
                        IconTile(icon: icon, plain: true)
                        Text(icon.name).font(.caption).lineLimit(1).foregroundStyle(.secondary)
                    }
                    .contextMenu {
                        Button(role: .destructive) { toDelete = icon } label: {
                            Label("Delete", systemImage: "trash")
                        }
                    }
                }
            }
            .padding()

            if store.icons.isEmpty {
                ContentUnavailableView("No Icons", systemImage: "square.grid.2x2",
                                       description: Text("Tap + to add your first icon."))
            } else {
                Text("Touch and hold an icon to delete it.")
                    .font(.footnote).foregroundStyle(.secondary).padding(.bottom)
            }
        }
        .background(Theme.background)
        .themedNav("Icon Library")
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button { showAdd = true } label: { Image(systemName: "plus") }
            }
        }
        .sheet(isPresented: $showAdd) { AddIconView() }
        .alert("Delete \(toDelete?.name ?? "icon")?",
               isPresented: Binding(get: { toDelete != nil }, set: { if !$0 { toDelete = nil } }),
               presenting: toDelete) { icon in
            Button("Delete", role: .destructive) { store.deleteIcon(icon.id) }
            Button("Cancel", role: .cancel) {}
        } message: { _ in
            Text("Categories using this icon will fall back to the default tag.")
        }
    }
}

struct AddIconView: View {
    @EnvironmentObject private var store: Store
    @Environment(\.dismiss) private var dismiss
    var onAdded: ((IconItem) -> Void)? = nil

    @State private var kind: IconItem.Kind = .symbol
    @State private var name = ""
    @State private var symbol = ""
    @State private var emoji = ""
    @State private var pickerItem: PhotosPickerItem?
    @State private var picked: UIImage?
    @State private var original: UIImage?
    @State private var cropRequest: CropRequest?
    @State private var style: ImageStyle = .original
    @FocusState private var focus: Bool

    private var symbolValid: Bool {
        !symbol.trimmed.isEmpty && UIImage(systemName: symbol.trimmed) != nil
    }

    private var canSave: Bool {
        switch kind {
        case .symbol: return symbolValid
        case .emoji: return !emoji.trimmed.isEmpty
        case .image: return picked != nil
        }
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Picker("Type", selection: $kind) {
                        Text("Symbol").tag(IconItem.Kind.symbol)
                        Text("Emoji").tag(IconItem.Kind.emoji)
                        Text("Photo").tag(IconItem.Kind.image)
                    }
                    .pickerStyle(.segmented)
                }
                .listRowBackground(Theme.card)

                Section {
                    switch kind {
                    case .symbol:
                        TextField("e.g. cart.fill", text: $symbol)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                            .focused($focus)
                        if !symbol.trimmed.isEmpty {
                            HStack {
                                Text(symbolValid ? "Preview" : "Not a valid SF Symbol name")
                                    .foregroundStyle(symbolValid ? Color.secondary : Color.red)
                                Spacer()
                                if symbolValid {
                                    Image(systemName: symbol.trimmed).font(.title2)
                                }
                            }
                        }
                    case .emoji:
                        TextField("Type one emoji", text: $emoji)
                            .focused($focus)
                            .onChange(of: emoji) { _, new in
                                if new.count > 1, let f = new.first { emoji = String(f) }
                            }
                    case .image:
                        PhotosPicker(selection: $pickerItem, matching: .images) {
                            Label(picked == nil ? "Choose Photo" : "Choose Another", systemImage: "photo")
                        }
                        if let original {
                            Button { cropRequest = CropRequest(image: original) } label: {
                                Label("Crop Again", systemImage: "crop")
                            }
                        }
                    }
                } header: {
                    Text(kind == .symbol ? "SF Symbol name" : kind == .emoji ? "Emoji" : "Image")
                } footer: {
                    if kind == .image {
                        Text("Pick a photo, then drag and zoom to crop it to a square.")
                    }
                }
                .listRowBackground(Theme.card)

                if kind == .image, let picked {
                    Section {
                        Picker("Style", selection: $style) {
                            ForEach(ImageStyle.allCases) { Text($0.rawValue).tag($0) }
                        }
                        .pickerStyle(.segmented)
                        HStack {
                            Spacer()
                            Group {
                                if style == .mono {
                                    Image(uiImage: picked.styled(.mono)).renderingMode(.template)
                                        .resizable().scaledToFit().foregroundStyle(Color.primary)
                                } else {
                                    Image(uiImage: picked.styled(style)).resizable().scaledToFit()
                                }
                            }
                            .padding(10)
                            .frame(width: 96, height: 96)
                            .background(RoundedRectangle(cornerRadius: 16).fill(Color(.tertiarySystemFill)))
                            Spacer()
                        }
                    } header: {
                        Text("Style")
                    } footer: {
                        Text("No background turns white into transparency and keeps the colours. Single color keeps only the shape, which then takes the colour of the badge or tile it sits on.")
                    }
                    .listRowBackground(Theme.card)
                }

                Section("Name") {
                    TextField("Optional", text: $name)
                        .focused($focus)
                        .submitLabel(.done)
                        .onSubmit { focus = false }
                }
                .listRowBackground(Theme.card)
            }
            .themedNav("Add Icon")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Add", action: save).disabled(!canSave)
                }
            }
            .keyboardDoneToolbar()
            .sheet(item: $cropRequest) { req in
                ImageCropView(image: req.image) { picked = $0 }
            }
            .onChange(of: pickerItem) { _, item in
                guard let item else { return }
                Task {
                    if let data = try? await item.loadTransferable(type: Data.self),
                       let img = UIImage(data: data) {
                        let up = img.normalizedUp()
                        original = up
                        cropRequest = CropRequest(image: up)
                        pickerItem = nil
                    }
                }
            }
        }
        .presentationDetents([.medium, .large])
    }

    private func save() {
        let given = name.trimmed
        let icon: IconItem?
        switch kind {
        case .symbol:
            let v = symbol.trimmed
            icon = IconItem(name: given.isEmpty ? v : given, kind: .symbol, value: v)
        case .emoji:
            let v = emoji.trimmed
            icon = IconItem(name: given.isEmpty ? v : given, kind: .emoji, value: v)
        case .image:
            if let picked, let file = store.saveIconImage(picked.styled(style)) {
                icon = IconItem(name: given.isEmpty ? "Photo" : given, kind: .image, value: file,
                                template: style == .mono ? true : nil)
            } else {
                icon = nil
            }
        }
        guard let icon else { return }
        store.addIcon(icon)
        onAdded?(icon)
        dismiss()
    }
}

// MARK: - CSV parsing

struct CSVTable {
    var headers: [String]
    var rows: [[String]]

    /// Quote-aware parser; detects comma, semicolon or tab delimiters and ignores a BOM.
    static func parse(_ text: String) -> CSVTable? {
        let scalars = Array(text.unicodeScalars.drop { $0 == "\u{FEFF}" })
        var counts: [Unicode.Scalar: Int] = [",": 0, ";": 0, "\t": 0]
        var inQ = false
        for u in scalars {
            if u == "\"" { inQ.toggle() }
            else if !inQ {
                if u == "\n" || u == "\r" { break }
                if let n = counts[u] { counts[u] = n + 1 }
            }
        }
        let best = counts.max { $0.value < $1.value }
        let delim: Unicode.Scalar = (best?.value ?? 0) > 0 ? best!.key : ","

        var rows: [[String]] = []
        var row: [String] = []
        var field = String.UnicodeScalarView()
        var inQuotes = false
        var i = 0
        let n = scalars.count
        while i < n {
            let u = scalars[i]
            if inQuotes {
                if u == "\"" {
                    if i + 1 < n && scalars[i + 1] == "\"" { field.append(u); i += 1 }
                    else { inQuotes = false }
                } else { field.append(u) }
            } else if u == "\"" {
                inQuotes = true
            } else if u == delim {
                row.append(String(field)); field = String.UnicodeScalarView()
            } else if u == "\n" || u == "\r" {
                if u == "\r", i + 1 < n, scalars[i + 1] == "\n" { i += 1 }
                row.append(String(field)); field = String.UnicodeScalarView()
                rows.append(row); row = []
            } else {
                field.append(u)
            }
            i += 1
        }
        if !field.isEmpty || !row.isEmpty { row.append(String(field)); rows.append(row) }
        rows.removeAll { $0.allSatisfy { $0.trimmed.isEmpty } }
        guard let head = rows.first else { return nil }
        return CSVTable(headers: head.map(\.trimmed), rows: Array(rows.dropFirst()))
    }
}

enum CSVValue {
    static func clean(_ s: String?) -> String {
        let t = (s ?? "").trimmed
        return t == "(null)" ? "" : t
    }

    static func amount(_ s: String?) -> Double? {
        var t = clean(s)
        guard !t.isEmpty else { return nil }
        t = t.replacingOccurrences(of: "\u{00A0}", with: "").replacingOccurrences(of: " ", with: "")
        if t.contains(",") && !t.contains(".") { t = t.replacingOccurrences(of: ",", with: ".") }
        else { t = t.replacingOccurrences(of: ",", with: "") }
        return Double(t)
    }

    private static let formatters: [DateFormatter] = [
        "yyyy-MM-dd HH:mm:ss Z", "yyyy-MM-dd HH:mm:ss", "yyyy-MM-dd HH:mm", "yyyy-MM-dd",
        "yyyy/MM/dd HH:mm:ss", "yyyy/MM/dd HH:mm", "yyyy/MM/dd",
        "dd/MM/yyyy HH:mm:ss", "dd/MM/yyyy HH:mm", "dd/MM/yyyy",
        "dd.MM.yyyy HH:mm:ss", "dd.MM.yyyy HH:mm", "dd.MM.yyyy"
    ].map { f in
        let d = DateFormatter()
        d.locale = Locale(identifier: "en_US_POSIX")
        d.dateFormat = f
        return d
    }

    static func date(_ s: String) -> Date? {
        for f in formatters { if let d = f.date(from: s) { return d } }
        return ISO8601DateFormatter().date(from: s)
    }
}

// MARK: - Column mapping

extension String {
    /// Lowercased letters/digits only; folds the Cyrillic "с" some exports use in "Cost sheet".
    fileprivate var csvKey: String {
        lowercased().replacingOccurrences(of: "\u{0441}", with: "c").filter { $0.isLetter || $0.isNumber }
    }
}

struct CSVColumns {
    var category: Int?, sheet: Int?, dateTime: Int?, date: Int?, time: Int?
    var amount: Int?, expense: Int?, income: Int?, currency: Int?
    var place: Int?, comment: Int?, transfer: Int?, address: Int?

    static func detect(_ headers: [String]) -> CSVColumns {
        let keys = headers.map(\.csvKey)
        func find(_ names: [String]) -> Int? { keys.firstIndex { names.contains($0) } }
        var c = CSVColumns()
        c.category = find(["category"])
        c.sheet = find(["costsheet", "sheet", "account", "accountname"])
        c.dateTime = find(["dateandtime", "datetime", "timestamp"])
        if c.dateTime == nil { c.date = find(["date"]); c.time = find(["time"]) }
        c.amount = find(["amount"])
        c.expense = find(["amountexpenses", "expenses", "expense"])
        c.income = find(["amountincome", "income"])
        c.currency = find(["currency"])
        c.place = find(["place", "location"])
        c.comment = find(["comment", "comments", "description", "note", "notes"])
        c.transfer = find(["transfer"])
        c.address = find(["address"])
        return c
    }

    var isUsable: Bool {
        (dateTime != nil || date != nil) && (amount != nil || expense != nil || income != nil)
    }
}

enum SheetTarget: Hashable { case new, existing(UUID) }
enum CategoryTarget: Hashable { case new, uncategorized, existing(UUID) }

struct ImportRequest: Identifiable {
    let id = UUID()
    let table: CSVTable
    let name: String
}

// MARK: - Import wizard

struct ImportWizardView: View {
    @EnvironmentObject private var store: Store
    @Environment(\.dismiss) private var dismiss
    let table: CSVTable
    let fileName: String

    @State private var step = 1
    @State private var columns: CSVColumns
    @State private var sheetNames: [String] = []
    @State private var sheetMap: [String: SheetTarget] = [:]
    @State private var categoryNames: [String] = []
    @State private var categoryMap: [String: CategoryTarget] = [:]
    @State private var plan = ImportPlan()

    init(table: CSVTable, fileName: String) {
        self.table = table
        self.fileName = fileName
        _columns = State(initialValue: CSVColumns.detect(table.headers))
    }

    private var title: String { step <= 3 ? "Step \(step) of 3" : "Results" }

    var body: some View {
        NavigationStack {
            Group {
                switch step {
                case 1: mappingForm
                case 2: sheetsForm
                case 3: categoriesForm
                default: resultsForm
                }
            }
            .themedNav(title)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    if step == 2 || step == 3 {
                        Button { step -= 1 } label: { Label("Back", systemImage: "chevron.left") }
                    } else {
                        Button("Cancel") { dismiss() }
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    switch step {
                    case 1: Button("Next") { prepare(); step = 2 }.disabled(!columns.isUsable)
                    case 2: Button("Next") { step = 3 }
                    case 3: Button("Import") { runImport(); step = 4 }
                    default: Button("Save") { store.applyImport(plan); dismiss() }
                    }
                }
            }
        }
        .interactiveDismissDisabled()
    }

    // MARK: Step 1 – columns

    private func columnPicker(_ title: String, _ selection: Binding<Int?>) -> some View {
        Picker(title, selection: selection) {
            Text("Not selected").tag(Int?.none)
            ForEach(table.headers.indices, id: \.self) { i in
                Text(table.headers[i].isEmpty ? "Column \(i + 1)" : table.headers[i]).tag(Int?.some(i))
            }
        }
        .pickerStyle(.navigationLink)
    }

    private var mappingForm: some View {
        Form {
            Section {
                columnPicker("Category", $columns.category)
            } header: {
                Text("Match the columns in the CSV file with the app fields.")
                    .textCase(nil)
            } footer: { Text("Specify a column with category names") }
            .listRowBackground(Theme.card)

            Section {
                columnPicker("Cost sheet", $columns.sheet)
            } footer: { Text("Specify a column with cost sheet/account names. Without it everything goes to one sheet named \"\(fileName)\".") }
            .listRowBackground(Theme.card)

            Section {
                columnPicker("Date and time", $columns.dateTime)
            } footer: { Text("Specify a column containing the date and time of entries") }
            .listRowBackground(Theme.card)

            Section {
                columnPicker("Date", $columns.date)
                columnPicker("Time", $columns.time)
            } footer: { Text("Use these lines in case the date and time are split in different file columns") }
            .listRowBackground(Theme.card)

            Section {
                columnPicker("Amount", $columns.amount)
            } footer: { Text("Specify a column containing amounts of income and expenses (positive = income, negative = expense)") }
            .listRowBackground(Theme.card)

            Section {
                columnPicker("Amount (Expenses)", $columns.expense)
                columnPicker("Amount (Income)", $columns.income)
            } footer: { Text("Use these lines in case income and expenses are split in different file columns") }
            .listRowBackground(Theme.card)

            Section {
                columnPicker("Currency", $columns.currency)
            } footer: { Text("Optional. Amounts are imported as they are, without conversion.") }
            .listRowBackground(Theme.card)

            Section {
                columnPicker("Place", $columns.place)
                columnPicker("Comment", $columns.comment)
                columnPicker("Transfer", $columns.transfer)
                columnPicker("Address", $columns.address)
            } header: { Text("Other fields") } footer: {
                Text("Comment becomes the description. Transfer and Address are kept with each entry.")
            }
            .listRowBackground(Theme.card)
        }
    }

    // MARK: Step 2 – cost sheets

    private var sheetsForm: some View {
        List {
            Section {
                ForEach(sheetNames, id: \.self) { name in
                    Picker(name, selection: Binding(get: { sheetMap[name] ?? .new },
                                                    set: { sheetMap[name] = $0 })) {
                        Text("Create new").tag(SheetTarget.new)
                        ForEach(store.sheets) { Text($0.name).tag(SheetTarget.existing($0.id)) }
                    }
                    .pickerStyle(.navigationLink)
                }
            } header: {
                Text("Match cost sheet names in the CSV file with cost sheet names in the app:")
                    .textCase(nil)
            }
            .listRowBackground(Theme.card)
        }
    }

    // MARK: Step 3 – categories

    private var categoriesForm: some View {
        List {
            Section {
                if categoryNames.isEmpty {
                    Text("This file has no categories.").foregroundStyle(.secondary)
                }
                ForEach(categoryNames, id: \.self) { name in
                    Picker(name, selection: Binding(get: { categoryMap[name] ?? .new },
                                                    set: { categoryMap[name] = $0 })) {
                        Text("Create new").tag(CategoryTarget.new)
                        Text("Uncategorized").tag(CategoryTarget.uncategorized)
                        ForEach(store.categories) { Text($0.name).tag(CategoryTarget.existing($0.id)) }
                    }
                    .pickerStyle(.navigationLink)
                }
            } header: {
                Text("Match category names in the CSV file with category names in the app:")
                    .textCase(nil)
            }
            .listRowBackground(Theme.card)
        }
    }

    // MARK: Results

    private var resultsForm: some View {
        Form {
            Section {
                LabeledContent("Entries imported:", value: "\(plan.imported)")
                LabeledContent("Entries skipped:", value: "\(plan.skipped)")
            } header: {
                Text(plan.imported > 0 ? "Import completed successfully!" : "Nothing could be imported.")
                    .textCase(nil)
            } footer: {
                if plan.skipped > 0 { Text("Skipped entries had no readable date or amount.") }
            }
            .listRowBackground(Theme.card)
            if plan.imported > 0 {
                Section("Will be added") {
                    LabeledContent("New cost sheets", value: "\(plan.newSheets.count)")
                    LabeledContent("New categories", value: "\(plan.newCategories.count)")
                    LabeledContent("Places", value: "\(plan.newPlaces.count)")
                }
                .listRowBackground(Theme.card)
            }
            if !plan.currencies.isEmpty, plan.currencies != [store.currencyCode] {
                Section {
                    Text("The file uses \(plan.currencies.sorted().joined(separator: ", ")), the app currency is \(store.currencyCode). Amounts are imported without conversion.")
                        .foregroundStyle(.secondary)
                }
                .listRowBackground(Theme.card)
            }
            Section { } footer: { Text("Tap Save to add these entries, or Cancel to discard the import.") }
            .listRowBackground(Theme.card)
        }
    }

    // MARK: Logic

    private func distinct(_ column: Int?) -> [String] {
        guard let column else { return [] }
        var seen = Set<String>(), out: [String] = []
        for row in table.rows where column < row.count {
            let v = CSVValue.clean(row[column])
            if !v.isEmpty, seen.insert(v).inserted { out.append(v) }
        }
        return out
    }

    private func prepare() {
        var sheets = distinct(columns.sheet)
        if columns.sheet == nil || table.rows.contains(where: { r in
            columns.sheet.map { $0 >= r.count || CSVValue.clean(r[$0]).isEmpty } ?? true }) {
            sheets.append(fileName)
        }
        sheetNames = sheets
        for n in sheets where sheetMap[n] == nil {
            sheetMap[n] = store.sheets.first { $0.name.compare(n, options: [.caseInsensitive, .diacriticInsensitive]) == .orderedSame }
                .map { .existing($0.id) } ?? .new
        }
        categoryNames = distinct(columns.category)
        for n in categoryNames where categoryMap[n] == nil {
            categoryMap[n] = store.categories.first { $0.name.compare(n, options: [.caseInsensitive, .diacriticInsensitive]) == .orderedSame }
                .map { .existing($0.id) } ?? .new
        }
    }

    private func runImport() {
        plan = store.makeImportPlan(table: table, columns: columns, defaultSheetName: fileName,
                                    sheetMap: sheetMap, categoryMap: categoryMap)
    }
}

// MARK: - Export

struct ExportCSVView: View {
    @EnvironmentObject private var store: Store
    @State private var selected: Set<UUID> = []
    @State private var loaded = false
    @State private var url: URL?

    private var entryCount: Int {
        store.sheets.filter { selected.contains($0.id) }.reduce(0) { total, sheet in
            total + sheet.entries.count + sheet.entries.filter { ($0.fee ?? 0) > 0 }.count
        }
    }

    var body: some View {
        Form {
            Section {
                ForEach(store.sheets) { sheet in
                    Toggle(isOn: Binding(get: { selected.contains(sheet.id) },
                                         set: { on in if on { selected.insert(sheet.id) } else { selected.remove(sheet.id) } })) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(sheet.name)
                            Text("\(sheet.entries.count) \(sheet.entries.count == 1 ? "entry" : "entries")")
                                .font(.caption).foregroundStyle(.secondary)
                        }
                    }
                }
            } header: { Text("Cost sheets to export") }
            .listRowBackground(Theme.card)

            Section {
                if let url {
                    ShareLink(item: url) { Label("Share CSV File", systemImage: "square.and.arrow.up") }
                } else {
                    Text("Select at least one cost sheet.").foregroundStyle(.secondary)
                }
            } footer: {
                Text("\(entryCount) \(entryCount == 1 ? "entry" : "entries") will be exported. Fees attached to entries are written as separate charge entries.")
            }
            .listRowBackground(Theme.card)
        }
        .themedNav("Export CSV")
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button(selected.count == store.sheets.count ? "Clear" : "Select All") {
                    selected = selected.count == store.sheets.count ? [] : Set(store.sheets.map(\.id))
                }
            }
        }
        .onAppear {
            guard !loaded else { return }
            loaded = true
            selected = Set(store.sheets.map(\.id))
            rebuild()
        }
        .onChange(of: selected) { _, _ in rebuild() }
    }

    private func rebuild() {
        guard !selected.isEmpty else { url = nil; return }
        let name = "Cost Export \(Date.now.formatted(.iso8601.year().month().day())).csv"
        let file = FileManager.default.temporaryDirectory.appendingPathComponent(name)
        do {
            try Data(store.exportCSV(sheetIDs: selected).utf8).write(to: file, options: .atomic)
            url = file
        } catch { url = nil }
    }
}

// MARK: - Photo icons: crop and style

enum ImageStyle: String, CaseIterable, Identifiable {
    case original = "Original", transparent = "No background", mono = "Single color"
    var id: String { rawValue }
}

struct CropRequest: Identifiable {
    let id = UUID()
    let image: UIImage
}

extension UIImage {
    /// Bakes in the orientation (so photos are not shifted or rotated) and limits the size.
    func normalizedUp() -> UIImage {
        let k = min(1, 2000 / max(size.width, size.height))
        let target = CGSize(width: size.width * k, height: size.height * k)
        let f = UIGraphicsImageRendererFormat()
        f.scale = 1
        return UIGraphicsImageRenderer(size: target, format: f).image { _ in
            draw(in: CGRect(origin: .zero, size: target))
        }
    }

    /// Original, white removed (colours kept), or a one-colour mask of everything that is not white.
    func styled(_ style: ImageStyle) -> UIImage {
        guard style != .original, let cg = cgImage else { return self }
        let w = cg.width, h = cg.height
        var px = [UInt8](repeating: 0, count: w * h * 4)
        let out: CGImage? = px.withUnsafeMutableBytes { buf in
            guard let ctx = CGContext(data: buf.baseAddress, width: w, height: h, bitsPerComponent: 8,
                                      bytesPerRow: w * 4, space: CGColorSpaceCreateDeviceRGB(),
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
            ctx.draw(cg, in: CGRect(x: 0, y: 0, width: w, height: h))
            let p = buf.bindMemory(to: UInt8.self)
            for i in stride(from: 0, to: w * h * 4, by: 4) {
                let r = Int(p[i]), g = Int(p[i + 1]), b = Int(p[i + 2]), a0 = Int(p[i + 3])
                let m = min(r, g, b)
                let k = m >= 245 ? 0 : (m <= 200 ? 255 : (245 - m) * 255 / 45)
                let a = k * a0 / 255
                if style == .mono {
                    p[i] = 0; p[i + 1] = 0; p[i + 2] = 0
                } else {
                    p[i] = UInt8(r * k / 255); p[i + 1] = UInt8(g * k / 255); p[i + 2] = UInt8(b * k / 255)
                }
                p[i + 3] = UInt8(a)
            }
            return ctx.makeImage()
        }
        guard let out else { return self }
        return UIImage(cgImage: out, scale: 1, orientation: .up)
    }
}

struct ImageCropView: View {
    @Environment(\.dismiss) private var dismiss
    let image: UIImage
    let onDone: (UIImage) -> Void
    @State private var zoom: CGFloat = 1
    @State private var offset: CGSize = .zero
    @State private var dragBase: CGSize?
    @State private var pinchBase: CGFloat?
    private let box: CGFloat = 300

    private var fill: CGFloat { box / min(image.size.width, image.size.height) }

    private func clamped(_ o: CGSize, _ z: CGFloat) -> CGSize {
        let s = fill * z
        let mx = max(0, (image.size.width * s - box) / 2)
        let my = max(0, (image.size.height * s - box) / 2)
        return CGSize(width: min(max(o.width, -mx), mx), height: min(max(o.height, -my), my))
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 20) {
                ZStack {
                    Image(uiImage: image).resizable()
                        .frame(width: image.size.width * fill * zoom, height: image.size.height * fill * zoom)
                        .offset(offset)
                }
                .frame(width: box, height: box)
                .clipped()
                .overlay { Rectangle().stroke(Color.white.opacity(0.8), lineWidth: 1) }
                .background(Color.black)
                .contentShape(Rectangle())
                .gesture(DragGesture()
                    .onChanged { v in
                        if dragBase == nil { dragBase = offset }
                        let b = dragBase ?? .zero
                        offset = clamped(CGSize(width: b.width + v.translation.width,
                                                height: b.height + v.translation.height), zoom)
                    }
                    .onEnded { _ in dragBase = nil })
                .simultaneousGesture(MagnifyGesture()
                    .onChanged { v in
                        if pinchBase == nil { pinchBase = zoom }
                        zoom = min(max((pinchBase ?? 1) * v.magnification, 1), 6)
                    }
                    .onEnded { _ in pinchBase = nil })
                HStack {
                    Image(systemName: "minus.magnifyingglass").foregroundStyle(.secondary)
                    Slider(value: $zoom, in: 1...6)
                    Image(systemName: "plus.magnifyingglass").foregroundStyle(.secondary)
                }
                .padding(.horizontal, 32)
                Text("Drag to move, pinch or use the slider to zoom.")
                    .font(.footnote).foregroundStyle(.secondary)
                Spacer()
            }
            .padding(.top, 24)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .onChange(of: zoom) { _, z in offset = clamped(offset, z) }
            .themedNav("Crop Photo")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Use") { onDone(crop()); dismiss() }
                }
            }
        }
        .presentationDetents([.large])
    }

    private func crop() -> UIImage {
        let side: CGFloat = 256, r = side / box, s = fill * zoom
        let dw = image.size.width * s * r, dh = image.size.height * s * r
        let f = UIGraphicsImageRendererFormat()
        f.scale = 1
        return UIGraphicsImageRenderer(size: CGSize(width: side, height: side), format: f).image { _ in
            image.draw(in: CGRect(x: (side - dw) / 2 + offset.width * r,
                                  y: (side - dh) / 2 + offset.height * r, width: dw, height: dh))
        }
    }
}

// MARK: - Places (edit names and addresses)

struct PlacesManagerView: View {
    @EnvironmentObject private var store: Store
    @State private var rows: [PlaceRow] = []
    @State private var query = ""
    @State private var editing: PlaceEditTarget?

    private var shown: [PlaceRow] {
        let q = query.trimmed
        return q.isEmpty ? rows : rows.filter { $0.name.localizedCaseInsensitiveContains(q) || $0.address.localizedCaseInsensitiveContains(q) }
    }

    private func reload() {
        let addresses = store.placeAddressMap()
        rows = store.allPlaces.map { PlaceRow(name: $0, address: addresses[$0.lowercased()] ?? "") }
    }

    var body: some View {
        List {
            if rows.isEmpty {
                Text("No places yet. Tap + to add one.").foregroundStyle(.secondary).listRowBackground(Theme.card)
            }
            ForEach(shown) { r in
                Button { editing = PlaceEditTarget(original: r.name) } label: {
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(r.name).lineLimit(2)
                            if !r.address.isEmpty {
                                Text(r.address).font(.caption).foregroundStyle(.secondary).lineLimit(2)
                            }
                        }
                        Spacer(minLength: 8)
                        Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(.tertiary)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .listRowBackground(Theme.card)
            }
        }
        .themedNav("Places")
        .searchable(text: $query, prompt: "Search places")
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button { editing = PlaceEditTarget(original: nil) } label: { Image(systemName: "plus") }
            }
        }
        .onAppear(perform: reload)
        .sheet(item: $editing) { t in
            PlaceEditorView(original: t.original, initialName: t.initialName) { _ in reload() }
        }
    }
}

// MARK: - Backup and restore

struct BackupSection: View {
    @EnvironmentObject private var store: Store
    @EnvironmentObject private var extras: ExtrasStore
    @EnvironmentObject private var backup: BackupManager
    @State private var showPicker = false
    @State private var pending: URL?
    @State private var status: String?

    var body: some View {
        Section {
            LabeledContent("Last backup",
                           value: backup.lastBackup.map { $0.formatted(date: .abbreviated, time: .shortened) } ?? "Never")
            Button { backup.backupNow(); status = nil } label: {
                Label("Back up now", systemImage: "externaldrive.badge.timemachine")
            }
            if FileManager.default.fileExists(atPath: BackupManager.latestURL.path) {
                ShareLink(item: BackupManager.latestURL) { Label("Share latest backup", systemImage: "square.and.arrow.up") }
            }
            Button { showPicker = true } label: {
                Label("Restore from backup", systemImage: "arrow.counterclockwise")
            }
            .fileImporter(isPresented: $showPicker, allowedContentTypes: [.json]) { result in
                if case .success(let url) = result { pending = url }
            }
            .alert("Replace all data?", isPresented: Binding(get: { pending != nil }, set: { if !$0 { pending = nil } }),
                   presenting: pending) { url in
                Button("Restore", role: .destructive) {
                    do {
                        try backup.restore(from: url, store: store, extras: extras)
                        status = "Backup restored."
                    } catch { status = error.localizedDescription }
                }
                Button("Cancel", role: .cancel) {}
            } message: { _ in
                Text("Everything in the app is replaced by the backup. The current data is first kept as Backups/Before restore.json.")
            }
            if let status { Text(status).foregroundStyle(.secondary) }
            if let e = backup.lastError { Text("Backup failed: " + e).foregroundStyle(Theme.negative) }
        } header: {
            Text("Backup")
        } footer: {
            Text("A full backup (sheets, entries, photos, categories, icons, places, budget, loans, presets, savings, settings) is saved about every hour while the app is open, and when you leave it, as MyCost Backup.json in Files > On My iPhone > MyCost. Restore it in any copy of MyCost for an identical app.")
        }
        .listRowBackground(Theme.card)
    }
}

// MARK: - Category group order

/// Drag to choose the order of the category groups (used by the category picker).
struct CategoryGroupOrderView: View {
    @EnvironmentObject private var store: Store
    @State private var names: [String] = []

    var body: some View {
        List {
            Section {
                ForEach(names, id: \.self) { n in
                    HStack {
                        Image(systemName: "folder").foregroundStyle(.tint)
                        Text(n).lineLimit(1)
                        Spacer(minLength: 8)
                        Text("\(store.categories.filter { ($0.groupName ?? "").trimmed.compare(n, options: .caseInsensitive) == .orderedSame }.count)")
                            .foregroundStyle(.secondary).monospacedDigit()
                    }
                }
                .onMove { names.move(fromOffsets: $0, toOffset: $1); store.categoryGroupOrder = names }
            } footer: {
                Text("Drag to reorder. This is the order of the groups in the category picker.")
            }
            .listRowBackground(Theme.card)
        }
        .environment(\.editMode, .constant(.active))
        .themedNav("Group Order")
        .onAppear { names = store.categoryGroupNames }
    }
}
