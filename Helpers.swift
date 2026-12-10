import SwiftUI
import UIKit

extension String {
    var trimmed: String { trimmingCharacters(in: .whitespacesAndNewlines) }
}

extension Color {
    init(hex: String) {
        var v: UInt64 = 0
        Scanner(string: hex.trimmingCharacters(in: CharacterSet(charactersIn: "#"))).scanHexInt64(&v)
        self.init(red: Double((v >> 16) & 255) / 255,
                  green: Double((v >> 8) & 255) / 255,
                  blue: Double(v & 255) / 255)
    }

    var hexString: String {
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        UIColor(self).getRed(&r, green: &g, blue: &b, alpha: &a)
        return String(format: "%02X%02X%02X", Int(r * 255), Int(g * 255), Int(b * 255))
    }
}

// MARK: - Theme (adapts to dark / light mode)

enum Theme {
    static let background = Color(UIColor {
        $0.userInterfaceStyle == .dark
            ? UIColor(red: 0.082, green: 0.110, blue: 0.125, alpha: 1) : .systemGroupedBackground
    })
    static let card = Color(UIColor {
        $0.userInterfaceStyle == .dark
            ? UIColor(red: 0.165, green: 0.200, blue: 0.220, alpha: 1) : .secondarySystemGroupedBackground
    })
    /// Default ribbon colour (the original pink).
    static let defaultRibbonHex = "F0508E"
    private static let ribbonKey = "ribbonHex"

    /// The user's custom ribbon colour, or nil for the default pink. Mirrored in UserDefaults
    /// (by `Store.setRibbon`) so every view can read it without holding the store.
    static var customRibbonHex: String? { UserDefaults.standard.string(forKey: ribbonKey) }

    static func storeRibbon(_ hex: String?) {
        if let hex { UserDefaults.standard.set(hex, forKey: ribbonKey) }
        else { UserDefaults.standard.removeObject(forKey: ribbonKey) }
    }

    /// The ribbon gradient: a lighter tint of the base colour fading into the colour itself.
    /// With no custom colour this is exactly the original pink gradient.
    static var heroGradient: LinearGradient {
        guard let hex = customRibbonHex else {
            return LinearGradient(colors: [Color(hex: "FB8FB0"), Color(hex: defaultRibbonHex)],
                                  startPoint: .topLeading, endPoint: .bottomTrailing)
        }
        return LinearGradient(colors: [Color(hex: lighten(hex, by: 0.33)), Color(hex: hex)],
                              startPoint: .topLeading, endPoint: .bottomTrailing)
    }

    /// Mixes a hex colour with white.
    private static func lighten(_ hex: String, by t: Double) -> String {
        var v: UInt64 = 0
        Scanner(string: hex.trimmingCharacters(in: CharacterSet(charactersIn: "#"))).scanHexInt64(&v)
        func mix(_ c: UInt64) -> Int { Int((Double(c) + (255 - Double(c)) * t).rounded()) }
        return String(format: "%02X%02X%02X", mix((v >> 16) & 255), mix((v >> 8) & 255), mix(v & 255))
    }
    static let expenseGradient = LinearGradient(colors: [Color(hex: "F58A96"), Color(hex: "E0434F")],
                                                startPoint: .topLeading, endPoint: .bottomTrailing)
    static let incomeGradient = LinearGradient(colors: [Color(hex: "6FDDA6"), Color(hex: "2FAE6B")],
                                               startPoint: .topLeading, endPoint: .bottomTrailing)
    static let sheetTint = Color(hex: "6FAEF0")
    static let positive = Color(hex: "5CCB92")
    static let negative = Color(hex: "F26D7D")
}

// MARK: - Page chrome (pink ribbon, dark/light body)

extension View {
    /// Pink gradient ribbon with white items, themed body background.
    func themedBar() -> some View { themedBar(Theme.heroGradient) }

    /// Same ribbon with a custom fill (e.g. red for expense, green for income).
    func themedBar<S: ShapeStyle>(_ style: S) -> some View {
        self
            .toolbarBackground(style, for: .navigationBar)
            .toolbarBackground(.visible, for: .navigationBar)
            .toolbarColorScheme(.dark, for: .navigationBar)
            .scrollContentBackground(.hidden)
            .background(Theme.background.ignoresSafeArea())
    }

    /// Inline title in spaced uppercase, plus the themed ribbon.
    func themedNav(_ title: String) -> some View {
        self
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .principal) {
                    Text(title)
                        .font(.subheadline.weight(.bold)).textCase(.uppercase).tracking(3)
                        .foregroundStyle(.white).lineLimit(1).minimumScaleFactor(0.6)
                }
            }
            .themedBar()
    }
}

// MARK: - Keyboard handling

extension UIApplication {
    func endEditing() {
        sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
    }
}

extension View {
    /// Adds a "Done" button above the keyboard and lets the user drag a
    /// scroll view to dismiss it. Apply to every Form / List / ScrollView
    /// that contains text fields.
    func keyboardDoneToolbar() -> some View {
        self
            .scrollDismissesKeyboard(.interactively)
            .toolbar {
                ToolbarItemGroup(placement: .keyboard) {
                    Spacer()
                    Button("Done") { UIApplication.shared.endEditing() }
                }
            }
    }
}

// MARK: - Icon rendering

struct IconGlyph: View {
    @EnvironmentObject private var store: Store
    let icon: IconItem?

    var body: some View {
        if let icon {
            switch icon.kind {
            case .symbol:
                Image(systemName: icon.value).resizable().scaledToFit()
            case .emoji:
                Text(icon.value).font(.system(size: 100)).minimumScaleFactor(0.01).lineLimit(1)
            case .image:
                if let ui = store.uiImage(for: icon) {
                    if icon.template == true {
                        Image(uiImage: ui).renderingMode(.template).resizable().scaledToFit()
                    } else {
                        Image(uiImage: ui).resizable().scaledToFit()
                    }
                } else {
                    Image(systemName: "photo").resizable().scaledToFit()
                }
            }
        } else {
            Image(systemName: "tag").resizable().scaledToFit()
        }
    }
}

struct CategoryBadge: View {
    @EnvironmentObject private var store: Store
    let category: Category?
    var size: CGFloat = 34
    /// Draw the icon directly in the category colour, with no circle behind it.
    var noBackground = false

    var body: some View {
        if noBackground || category?.iconNoBackground == true {
            IconGlyph(icon: store.icon(category?.iconID))
                .foregroundStyle(category?.color ?? .gray)
                .padding(size * 0.02)
                .frame(width: size, height: size)
        } else {
            ZStack {
                Circle().fill(category?.color ?? .gray)
                IconGlyph(icon: store.icon(category?.iconID))
                    .foregroundStyle(.white)
                    .padding(size * 0.24)
            }
            .frame(width: size, height: size)
        }
    }
}

// MARK: - Name prompt (used for sheets and groups)

struct NameRequest: Identifiable {
    let id = UUID()
    var title: String
    var initial: String = ""
    var onSave: (String) -> Void
}

struct NameEditorView: View {
    @Environment(\.dismiss) private var dismiss
    let request: NameRequest
    @State private var text = ""
    @FocusState private var focused: Bool

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Name", text: $text)
                        .focused($focused)
                        .submitLabel(.done)
                        .onSubmit(save)
                }
                .listRowBackground(Theme.card)
            }
            .themedNav(request.title)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save", action: save).disabled(text.trimmed.isEmpty)
                }
            }
            .keyboardDoneToolbar()
            .onAppear { text = request.initial; focused = true }
        }
        .presentationDetents([.medium, .large])
    }

    private func save() {
        guard !text.trimmed.isEmpty else { return }
        request.onSave(text.trimmed)
        dismiss()
    }
}

// MARK: - Inline date and time scroller (same wheels as the entry form)

enum DateScrollMode: String, CaseIterable, Identifiable {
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

/// A row showing the date; tapping it slides open wheels for Date and time / Date / Time. Use inside a Form section.
struct DateScroller: View {
    let title: String
    @Binding var date: Date
    @State private var open = false
    @State private var mode: DateScrollMode = .both

    var body: some View {
        Button {
            UIApplication.shared.endEditing()
            withAnimation { open.toggle() }
        } label: {
            HStack {
                Image(systemName: "clock.fill").foregroundStyle(.secondary)
                Text(title)
                Spacer()
                Text(date.formatted(date: .abbreviated, time: .shortened))
                    .foregroundStyle(open ? Color.accentColor : Color.secondary)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        if open {
            Picker("Show", selection: $mode) {
                ForEach(DateScrollMode.allCases) { Text($0.rawValue).tag($0) }
            }
            .pickerStyle(.segmented)
            DatePicker("", selection: $date, displayedComponents: mode.components)
                .datePickerStyle(.wheel)
                .labelsHidden()
                .frame(maxWidth: .infinity)
        }
    }
}

// MARK: - Calculator keypad (numbers and operators, replaces the system keyboard for amounts)

struct CalcKeypad: View {
    @Binding var text: String
    var onDone: () -> Void
    private let rows: [[String]] = [["(", ")", "÷", "⌫"], ["7", "8", "9", "×"], ["4", "5", "6", "−"],
                                    ["1", "2", "3", "+"], [".", "0", "=", "Done"]]

    var body: some View {
        VStack(spacing: 8) {
            ForEach(rows, id: \.self) { row in
                HStack(spacing: 8) {
                    ForEach(row, id: \.self) { key in keyButton(key) }
                }
            }
        }
        .padding(10)
        .frame(maxWidth: .infinity)
        .background(Theme.card)
    }

    private func keyButton(_ k: String) -> some View {
        let isOp = ["÷", "×", "−", "+", "(", ")", "⌫"].contains(k)
        let fill: Color = k == "Done" ? Theme.sheetTint : (isOp ? Color(.tertiarySystemFill) : Color(.secondarySystemFill))
        return Button { tap(k) } label: {
            Group {
                if k == "⌫" { Image(systemName: "delete.left") } else { Text(k) }
            }
            .font(.title2.weight(.medium))
            .foregroundStyle(k == "Done" ? Color.white : Color.primary)
            .frame(maxWidth: .infinity).frame(height: 48)
            .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(fill))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(k == "⌫" ? "Delete" : k)
    }

    private func tap(_ k: String) {
        switch k {
        case "⌫": if !text.isEmpty { text.removeLast() }
        case "Done": onDone()
        case "=":
            if let v = AmountMath.evaluate(text) {
                text = ((v * 100).rounded() / 100).formatted(.number.grouping(.never).precision(.fractionLength(0...2)))
            }
        default: text += k
        }
    }
}

/// An amount row for Forms: shows the text, and opens the calculator keypad instead of the system keyboard.
struct CalcField: View {
    let placeholder: String
    @Binding var text: String
    @State private var open = false

    var body: some View {
        Button {
            UIApplication.shared.endEditing()
            open = true
        } label: {
            Text(text.isEmpty ? placeholder : text)
                .foregroundStyle(text.isEmpty ? Color.secondary : Color.primary)
                .lineLimit(1)
                .frame(maxWidth: .infinity, alignment: .trailing)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .sheet(isPresented: $open) { CalcSheet(text: $text, placeholder: placeholder) }
    }
}

struct CalcSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Binding var text: String
    let placeholder: String

    private var result: String {
        guard AmountMath.hasOperator(text), let v = AmountMath.evaluate(text) else { return "" }
        return "= " + v.formatted(.number.precision(.fractionLength(0...2)))
    }

    var body: some View {
        VStack(spacing: 8) {
            Text(text.isEmpty ? placeholder : text)
                .font(.system(size: 34, weight: .medium, design: .rounded).monospacedDigit())
                .foregroundStyle(text.isEmpty ? Color.secondary : Color.primary)
                .lineLimit(1).minimumScaleFactor(0.4)
                .frame(maxWidth: .infinity, alignment: .trailing)
                .padding(.horizontal, 20).padding(.top, 24)
            Text(result).font(.subheadline.monospacedDigit()).foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, alignment: .trailing)
                .padding(.horizontal, 20).frame(height: 20)
            Spacer(minLength: 0)
            CalcKeypad(text: $text) { dismiss() }
        }
        .background(Theme.background.ignoresSafeArea())
        .presentationDetents([.height(420)])
    }
}
