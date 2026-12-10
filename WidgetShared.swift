import SwiftUI

// Shared by BOTH targets (MyCost app and MyCostWidget): tick both in Target Membership.
// The app writes this snapshot into the App Group folder; the widget only reads it.

struct WidgetSnapshot: Codable, Equatable {
    var totalBalance: Double
    var totalBalanceText: String
    var monthSpentText: String
    var monthName: String
    /// Change in spending vs the same stretch of last month (0.12 = 12% more); nil when there is nothing to compare.
    var spentTrend: Double?
    var ribbonHex: String?
    var sheets: [SheetLine]
    var updated: Date

    struct SheetLine: Codable, Equatable, Identifiable {
        var id: UUID
        var name: String
        var balance: Double
        var balanceText: String
        /// PNG of the sheet's icon tile, rendered by the app into the App Group folder.
        var iconFile: String?
    }

    /// CHANGE THIS to the App Group you created (same text in both targets' capabilities).
    static let groupID = "group.com.lukavo.MyCost.MZ8LZ2X6C8"

    static var iconsDir: URL? {
        FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: groupID)?
            .appending(path: "widget-icons", directoryHint: .isDirectory)
    }

    static func iconImage(_ file: String?) -> UIImage? {
        guard let file, let dir = iconsDir else { return nil }
        return UIImage(contentsOfFile: dir.appending(path: file).path)
    }

    static var url: URL? {
        FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: groupID)?
            .appending(path: "widget.json")
    }

    static func load() -> WidgetSnapshot? {
        guard let url, let d = try? Data(contentsOf: url) else { return nil }
        return try? JSONDecoder().decode(WidgetSnapshot.self, from: d)
    }

    /// Writes the file; returns false when nothing changed (so the widget is not reloaded needlessly).
    @discardableResult
    func write() -> Bool {
        guard let url = Self.url else { return false }
        if var old = Self.load() {
            old.updated = updated
            if old == self { return false }
        }
        guard let d = try? JSONEncoder().encode(self) else { return false }
        try? d.write(to: url, options: .atomic)
        return true
    }
}

extension Color {
    /// Named differently from the app's Color(hex:) so the file can sit in both targets without a clash.
    init(widgetHex: String) {
        var v: UInt64 = 0
        Scanner(string: widgetHex.trimmingCharacters(in: CharacterSet(charactersIn: "#"))).scanHexInt64(&v)
        self.init(red: Double((v >> 16) & 255) / 255,
                  green: Double((v >> 8) & 255) / 255,
                  blue: Double(v & 255) / 255)
    }
}
