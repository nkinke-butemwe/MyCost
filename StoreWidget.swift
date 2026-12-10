import SwiftUI
import WidgetKit

// App target ONLY. Called from Store.save(); writes the small summary the widget reads.

extension Store {
    func writeWidgetSnapshot() {
        let cal = Calendar.current
        let now = Date.now
        let start = cal.date(from: cal.dateComponents([.year, .month], from: now)) ?? now
        let prevStart = cal.date(byAdding: .month, value: -1, to: start) ?? start
        let prevCut = min(cal.date(byAdding: .month, value: -1, to: now) ?? start, start)
        let vals = valuations()

        // Same rules as the Overview calendar: no transfers, loan principal or savings moves; fees count.
        func spent(from a: Date, to b: Date) -> Double {
            var total = 0.0
            for s in overviewSheets {
                for e in s.entries where e.transferID == nil && e.transfer != "Loan"
                    && !e.isStashMove && e.date >= a && e.date < b {
                    let amt = homeAmount(e, s.id, vals)
                    if amt > 0 { total += amt }
                    total += homeFee(e, s.id, vals)
                }
            }
            return total
        }
        let spentNow = spent(from: start, to: .distantFuture)
        let spentPrev = spent(from: prevStart, to: prevCut)   // same stretch of last month
        let trend: Double? = spentPrev > 0 ? (spentNow - spentPrev) / spentPrev : nil

        let dir = WidgetSnapshot.iconsDir
        var used = Set<String>()
        let lines = sheets.filter { !$0.isThirdParty }.enumerated().map { i, s -> WidgetSnapshot.SheetLine in
            // The widget shows at most 4 sheets, so only those need an icon.
            let file = i < 4 ? widgetIconFile(for: s, in: dir) : nil
            if let file { used.insert(file) }
            return WidgetSnapshot.SheetLine(id: s.id, name: s.name, balance: balanceInHome(of: s),
                                            balanceText: money(balanceInHome(of: s)), iconFile: file)
        }
        // Drop icon files that are no longer used.
        if let dir, let existing = try? FileManager.default.contentsOfDirectory(atPath: dir.path) {
            for n in existing where !used.contains(n) { try? FileManager.default.removeItem(at: dir.appending(path: n)) }
        }

        let snap = WidgetSnapshot(
            totalBalance: totalBalance, totalBalanceText: money(totalBalance),
            monthSpentText: money(spentNow),
            monthName: start.formatted(.dateTime.month(.wide)),
            spentTrend: trend,
            ribbonHex: ribbonHex, sheets: lines, updated: .now)
        if snap.write() { WidgetCenter.shared.reloadAllTimelines() }
    }

    // MARK: Sheet icons for the widget

    /// Renders the sheet's icon tile (as on the home screen) to a small PNG the widget can load.
    /// The file name encodes the look, so it is only redrawn when the icon or colour changes.
    private func widgetIconFile(for s: CostSheet, in dir: URL?) -> String? {
        guard let dir else { return nil }
        let noBG = s.iconNoBackground == true
        let key = "\(s.iconID?.uuidString ?? "doc")|\(s.iconColorHex ?? "default")|\(noBG)|\(icon(s.iconID)?.value ?? "")"
        let name = "\(s.id.uuidString)-\(Self.stableHash(key)).png"
        let url = dir.appending(path: name)
        if FileManager.default.fileExists(atPath: url.path) { return name }

        let side: CGFloat = 96
        let fmt = UIGraphicsImageRendererFormat()
        fmt.scale = 2
        let color = UIColor(s.iconColor)
        let inset = side * (noBG ? 0.1 : 0.24)
        let img = UIGraphicsImageRenderer(size: CGSize(width: side, height: side), format: fmt).image { _ in
            if !noBG {
                color.setFill()
                UIBezierPath(roundedRect: CGRect(x: 0, y: 0, width: side, height: side),
                             cornerRadius: side * 0.31).fill()
            }
            let box = CGRect(x: inset, y: inset, width: side - 2 * inset, height: side - 2 * inset)
            drawWidgetGlyph(icon(s.iconID), in: box, tint: noBG ? color : .white)
        }
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        guard (try? img.pngData()?.write(to: url, options: .atomic)) != nil else { return nil }
        return name
    }

    private func drawWidgetGlyph(_ icon: IconItem?, in box: CGRect, tint: UIColor) {
        func fit(_ img: UIImage) {
            let k = min(box.width / img.size.width, box.height / img.size.height)
            let w = img.size.width * k, h = img.size.height * k
            img.draw(in: CGRect(x: box.midX - w / 2, y: box.midY - h / 2, width: w, height: h))
        }
        func symbol(_ n: String) {
            let cfg = UIImage.SymbolConfiguration(pointSize: 100, weight: .regular)
            if let i = UIImage(systemName: n, withConfiguration: cfg)?
                .withTintColor(tint, renderingMode: .alwaysOriginal) { fit(i) }
        }
        func tinted(_ img: UIImage) -> UIImage {
            let f = UIGraphicsImageRendererFormat(); f.scale = 1
            return UIGraphicsImageRenderer(size: img.size, format: f).image { ctx in
                let r = CGRect(origin: .zero, size: img.size)
                tint.setFill(); ctx.fill(r)
                img.draw(in: r, blendMode: .destinationIn, alpha: 1)
            }
        }
        guard let icon else { symbol("doc.fill"); return }
        switch icon.kind {
        case .symbol:
            symbol(icon.value)
        case .emoji:
            let font = UIFont.systemFont(ofSize: box.height * 0.85)
            let str = icon.value as NSString
            let size = str.size(withAttributes: [.font: font])
            str.draw(at: CGPoint(x: box.midX - size.width / 2, y: box.midY - size.height / 2),
                     withAttributes: [.font: font])
        case .image:
            guard let ui = uiImage(for: icon) else { symbol("photo"); return }
            fit(icon.template == true ? tinted(ui) : ui)
        }
    }

    private static func stableHash(_ s: String) -> String {
        var h: UInt64 = 5381
        for b in s.utf8 { h = (h &* 33) &+ UInt64(b) }
        return String(h, radix: 16)
    }
}
