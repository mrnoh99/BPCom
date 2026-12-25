import Foundation
import SwiftData
import SwiftUI

/// One day of the diet diary: mood, exercise and symptoms/questions (the lines above and
/// below the meal table of the paper diary). Synced through iCloud like the readings.
///
/// CloudKit rules: every property has a default or is optional, no unique constraints.
@Model
final class DietDay {
    var id: UUID = UUID()
    /// Start of the day.
    var day: Date = Date()
    /// `Mood.rawValue`, nil = not set.
    var mood: Int?
    var exerciseType: String = ""
    var exerciseMinutes: Int?
    /// Water (and other drinks) drunk that day in ml, nil = not recorded.
    var waterMl: Int?
    /// Symptoms (itching, constipation …) or questions for the doctor.
    var notes: String = ""

    init(day: Date) {
        self.id = UUID()
        self.day = Calendar.current.startOfDay(for: day)
    }

    var isEmpty: Bool {
        mood == nil && exerciseType.isEmpty && exerciseMinutes == nil && waterMl == nil && notes.isEmpty
    }
}

/// One meal: time, place, kind of food, amount and how hungry you were.
@Model
final class MealEntry {
    var id: UUID = UUID()
    /// Date and time of the meal.
    var date: Date = Date()
    var place: String = ""
    var food: String = ""
    var amount: String = ""
    /// 1 (not hungry) … 5 (starving).
    var hunger: Int = 3
    /// Calories in kcal (optional).
    var kcal: Int?
    /// Nutrition estimates for the portion (optional): grams, grams, grams, milligrams.
    var carbsG: Int?
    var proteinG: Int?
    var fatG: Int?
    var sodiumMg: Int?
    /// How much of the food (the photographed or listed amount) was actually eaten, in percent.
    /// nil = all of it. Calories and nutrition above are already the eaten share.
    var portionPercent: Int?
    /// How many of the item (3 dumplings, 2 slices …): the per-item calories and nutrition
    /// are multiplied by this. nil = 1. Calories and nutrition above already include it.
    var count: Int?
    /// Small JPEG of the meal (kept out of the main store, synced as an iCloud asset).
    @Attribute(.externalStorage) var photo: Data?

    init(date: Date, place: String = "", food: String = "", amount: String = "",
         hunger: Int = 3, kcal: Int? = nil, carbsG: Int? = nil, proteinG: Int? = nil,
         fatG: Int? = nil, sodiumMg: Int? = nil, portionPercent: Int? = nil, count: Int? = nil,
         photo: Data? = nil) {
        self.id = UUID()
        self.date = date
        self.place = place
        self.food = food
        self.amount = amount
        self.hunger = hunger
        self.kcal = kcal
        self.carbsG = carbsG
        self.proteinG = proteinG
        self.fatG = fatG
        self.sodiumMg = sodiumMg
        self.portionPercent = portionPercent
        self.count = count
        self.photo = photo
    }
}

extension MealEntry {
    /// Portion eaten in percent (100 = all).
    var portion: Int { max(portionPercent ?? 100, 1) }

    /// Number of items (1 = a single one).
    var quantity: Int { max(count ?? 1, 1) }

    /// Eaten share × count in percent (3 items, half eaten = 150).
    var multiplier: Int { portion * quantity }

    /// The value for ONE whole item, from a saved value (which includes count and portion).
    func whole(_ eaten: Int?) -> Int? {
        eaten.map { ($0 * 100 + multiplier / 2) / multiplier }
    }
}

/// A meal kept for one-tap re-use (Diet › Add Meal › Favorites).
@Model
final class FavoriteMeal {
    var id: UUID = UUID()
    var created: Date = Date()
    var food: String = ""
    var amount: String = ""
    var place: String = ""
    var kcal: Int?
    var carbsG: Int?
    var proteinG: Int?
    var fatG: Int?
    var sodiumMg: Int?

    init(food: String, amount: String = "", place: String = "", kcal: Int? = nil,
         carbsG: Int? = nil, proteinG: Int? = nil, fatG: Int? = nil, sodiumMg: Int? = nil) {
        self.id = UUID()
        self.created = Date()
        self.food = food
        self.amount = amount
        self.place = place
        self.kcal = kcal
        self.carbsG = carbsG
        self.proteinG = proteinG
        self.fatG = fatG
        self.sodiumMg = sodiumMg
    }
}

/// 기분상태: 좋음 / 양호 / 나쁨 / 매우나쁨
enum Mood: Int, CaseIterable {
    case good, fair, bad, veryBad

    var title: String {
        switch self {
        case .good: return "Good"
        case .fair: return "Fair"
        case .bad: return "Bad"
        case .veryBad: return "Very Bad"
        }
    }

    var symbol: String {
        switch self {
        case .good: return "face.smiling"
        case .fair: return "face.smiling.inverse"
        case .bad: return "cloud.rain"
        case .veryBad: return "cloud.bolt.rain"
        }
    }

    var color: Color {
        switch self {
        case .good: return Theme.normal
        case .fair: return Theme.orangeLight
        case .bad: return Theme.elevated
        case .veryBad: return Theme.high
        }
    }
}

enum Hunger {
    static let labels = ["Not hungry", "Slightly hungry", "Hungry", "Very hungry", "Starving"]

    static func label(_ level: Int) -> String {
        labels[min(max(level, 1), 5) - 1]
    }

    /// Green (1) … red (5).
    static func color(_ level: Int) -> Color {
        switch level {
        case ...1: return Theme.normal
        case 2: return Theme.orangeLight
        case 3: return Theme.elevated
        case 4: return Theme.orange
        default: return Theme.high
        }
    }
}
