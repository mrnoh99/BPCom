import Foundation

/// A tiny summary of the app's data for the Home Screen widget, kept in the shared App Group
/// UserDefaults. Only Foundation is used so this file can also belong to the widget target.
struct WidgetSnapshot: Codable {
    var updated: Date = .now
    var systolic: Int?
    var diastolic: Int?
    var pulse: Int?
    var readingDate: Date?
    /// Calories eaten today and the daily goal (0 = no goal).
    var todayKcal: Int = 0
    var kcalGoal: Int = 0
    var todayWaterMl: Int = 0
    var todayMeals: Int = 0

    static let appGroup = "group.com.jaisungnoh.BPCompanion"
    private static let key = "widgetSnapshot.v1"

    static var store: UserDefaults? { UserDefaults(suiteName: appGroup) }

    func save() {
        guard let data = try? JSONEncoder().encode(self) else { return }
        Self.store?.set(data, forKey: Self.key)
    }

    static func load() -> WidgetSnapshot? {
        guard let data = store?.data(forKey: key) else { return nil }
        return try? JSONDecoder().decode(WidgetSnapshot.self, from: data)
    }
}
