import Foundation
import SwiftData
import WidgetKit

/// Fills the widget's shared summary from the store and asks WidgetKit to redraw.
/// Harmless until a widget extension and the App Group are set up (see BPCompanionWidget/README.md).
enum WidgetSnapshotWriter {
    @MainActor
    static func update(context: ModelContext) {
        var snap = WidgetSnapshot()
        var latest = FetchDescriptor<Reading>(sortBy: [SortDescriptor(\.date, order: .reverse)])
        latest.fetchLimit = 1
        if let r = try? context.fetch(latest).first {
            snap.systolic = r.systolic
            snap.diastolic = r.diastolic
            snap.pulse = r.pulse
            snap.readingDate = r.date
        }
        let cal = Calendar.current
        let start = cal.startOfDay(for: .now)
        let end = cal.date(byAdding: .day, value: 1, to: start) ?? start
        let meals = (try? context.fetch(FetchDescriptor<MealEntry>(
            predicate: #Predicate { $0.date >= start && $0.date < end }))) ?? []
        snap.todayMeals = meals.count
        snap.todayKcal = meals.reduce(0) { $0 + ($1.kcal ?? 0) }
        snap.kcalGoal = UserDefaults.standard.integer(forKey: SettingsKey.dailyKcalGoal)
        let days = (try? context.fetch(FetchDescriptor<DietDay>(
            predicate: #Predicate { $0.day >= start && $0.day < end }))) ?? []
        snap.todayWaterMl = days.first?.waterMl ?? 0
        snap.save()
        WidgetCenter.shared.reloadAllTimelines()
    }
}
