import Foundation

/// Small pure helpers for the diet diary (kept apart from the views so they can be tested).
enum DietMath {
    static func totalKcal(_ meals: [MealEntry]) -> Int {
        meals.reduce(0) { $0 + ($1.kcal ?? 0) }
    }

    /// Sum of one nutrient over the meals that have it (nil when none has it).
    static func total(_ meals: [MealEntry], _ value: KeyPath<MealEntry, Int?>) -> Int? {
        let values = meals.compactMap { $0[keyPath: value] }
        return values.isEmpty ? nil : values.reduce(0, +)
    }

    /// Per day (start of day): the sum of one nutrient, only days where it was recorded.
    static func daily(_ meals: [MealEntry], _ value: KeyPath<MealEntry, Int?>,
                      calendar: Calendar = .current) -> [(day: Date, value: Int)] {
        let groups = Dictionary(grouping: meals) { calendar.startOfDay(for: $0.date) }
        return groups.keys.sorted().compactMap { d in total(groups[d]!, value).map { (d, $0) } }
    }

    /// Calories left of the goal (negative = over). nil when no goal is set.
    static func remaining(goal: Int, total: Int) -> Int? {
        goal > 0 ? goal - total : nil
    }

    /// Per day (start of day): calories summed over the day's meals, only days with at least
    /// one meal that has calories, oldest first.
    static func dailyKcal(_ meals: [MealEntry], calendar: Calendar = .current) -> [(day: Date, kcal: Int)] {
        let groups = Dictionary(grouping: meals) { calendar.startOfDay(for: $0.date) }
        return groups.keys.sorted().compactMap { d in
            let list = groups[d]!
            guard list.contains(where: { $0.kcal != nil }) else { return nil }
            return (d, totalKcal(list))
        }
    }

    /// The most recent meal of each distinct food (case-insensitive), newest first.
    /// `meals` must be sorted newest first.
    static func recentFoods(_ meals: [MealEntry], limit: Int) -> [MealEntry] {
        var seen = Set<String>()
        var out: [MealEntry] = []
        for m in meals {
            let key = m.food.trimmingCharacters(in: .whitespaces).lowercased()
            guard !key.isEmpty, seen.insert(key).inserted else { continue }
            out.append(m)
            if out.count == limit { break }
        }
        return out
    }

    /// Calories of the whole amount of the last meal with the same food that had calories
    /// (a half-eaten meal is scaled back up). `meals` newest first.
    static func lastKcal(for food: String, in meals: [MealEntry]) -> Int? {
        let key = food.trimmingCharacters(in: .whitespaces).lowercased()
        guard !key.isEmpty else { return nil }
        guard let m = meals.first(where: {
            $0.food.trimmingCharacters(in: .whitespaces).lowercased() == key && $0.kcal != nil
        }) else { return nil }
        return m.whole(m.kcal)
    }

    /// The eaten share of a whole-amount value.
    static func eaten(_ whole: Int?, percent: Int) -> Int? {
        whole.map { ($0 * percent + 50) / 100 }
    }
}
