import Foundation

enum PeriodKind: String, CaseIterable, Identifiable {
    /// `week` is a two-week window ("2W"): 14 days ending on the anchor day.
    case day = "D", week = "2W", month = "M", year = "Y", custom = "Custom"
    var id: String { rawValue }
}

enum TimeFilter: String, CaseIterable, Identifiable {
    case all = "All", am = "AM", pm = "PM"
    var id: String { rawValue }

    func includes(_ date: Date) -> Bool {
        switch self {
        case .all: return true
        case .am: return Calendar.current.component(.hour, from: date) < 12
        case .pm: return Calendar.current.component(.hour, from: date) >= 12
        }
    }
}

/// The From / To window shown on every Reports page.
/// D/W/M/Y windows end on `anchor` (inclusive) and are shifted with the ‹ › arrows.
struct ReportPeriod: Equatable {
    var kind: PeriodKind = .week
    var anchor: Date = Calendar.current.startOfDay(for: .now)
    var customFrom: Date = ReportPeriod.defaultCustomStart
    var customTo: Date = Calendar.current.startOfDay(for: .now)

    private var cal: Calendar { .current }

    /// Where the Custom period starts until it is changed: 2026-12-21 at first, then the start
    /// date chosen last time (kept across launches), never after today.
    static let customStartKey = "reportCustomStart"
    static var defaultCustomStart: Date {
        let cal = Calendar.current
        let first = cal.date(from: DateComponents(year: 2026, month: 12, day: 21)) ?? cal.startOfDay(for: .now)
        let saved = (UserDefaults.standard.object(forKey: customStartKey) as? Date) ?? first
        return min(cal.startOfDay(for: saved), cal.startOfDay(for: .now))
    }

    static func rememberCustomStart(_ date: Date) {
        UserDefaults.standard.set(Calendar.current.startOfDay(for: date), forKey: customStartKey)
    }

    /// First day (start of day) of the window.
    var from: Date {
        let end = cal.startOfDay(for: anchor)
        switch kind {
        case .day: return end
        case .week: return cal.date(byAdding: .day, value: -13, to: end)!   // 2W
        case .month: return cal.date(byAdding: .day, value: 1, to: cal.date(byAdding: .month, value: -1, to: end)!)!
        case .year: return cal.date(byAdding: .day, value: 1, to: cal.date(byAdding: .year, value: -1, to: end)!)!
        case .custom: return cal.startOfDay(for: min(customFrom, customTo))
        }
    }

    /// Last day (start of day) of the window, inclusive.
    var to: Date {
        kind == .custom ? cal.startOfDay(for: max(customFrom, customTo)) : cal.startOfDay(for: anchor)
    }

    /// Exclusive upper bound.
    var end: Date { cal.date(byAdding: .day, value: 1, to: to)! }

    var dayCount: Int { (cal.dateComponents([.day], from: from, to: end).day ?? 1) }

    func contains(_ d: Date) -> Bool { d >= from && d < end }

    var canGoForward: Bool { end <= cal.startOfDay(for: .now) }

    /// The window ends today (no need for the Today button).
    var endsToday: Bool { to == cal.startOfDay(for: .now) }

    /// Reports open on 2W: the last 14 days including today.
    static var lastTwoWeeks: ReportPeriod { ReportPeriod(kind: .week) }

    /// Back to a window ending today, same length.
    mutating func goToToday() {
        let today = cal.startOfDay(for: .now)
        if kind == .custom {
            let n = dayCount
            customTo = today
            customFrom = cal.date(byAdding: .day, value: -(n - 1), to: today)!
        } else {
            anchor = today
        }
    }

    /// Custom window from the wheels or the This 2 Weeks / This Month / This Year buttons.
    mutating func setCustom(from: Date, to: Date) {
        kind = .custom
        customFrom = cal.startOfDay(for: from)
        customTo = cal.startOfDay(for: to)
    }

    mutating func shift(_ direction: Int) {
        switch kind {
        case .day: anchor = cal.date(byAdding: .day, value: direction, to: anchor)!
        case .week: anchor = cal.date(byAdding: .day, value: 14 * direction, to: anchor)!
        case .month: anchor = cal.date(byAdding: .month, value: direction, to: anchor)!
        case .year: anchor = cal.date(byAdding: .year, value: direction, to: anchor)!
        case .custom:
            let n = dayCount * direction
            customFrom = cal.date(byAdding: .day, value: n, to: from)!
            customTo = cal.date(byAdding: .day, value: n, to: to)!
        }
    }
}
