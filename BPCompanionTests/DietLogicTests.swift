import XCTest
@testable import BPCompanion

/// Unit tests for the diet logic and the CSV export. To run them, add a "Unit Testing Bundle"
/// target named BPCompanionTests in Xcode (File › New › Target…), put this file in it and press ⌘U.
final class DietLogicTests: XCTestCase {
    private let cal = Calendar.current

    private func date(_ y: Int, _ m: Int, _ d: Int, _ h: Int = 12) -> Date {
        cal.date(from: DateComponents(year: y, month: m, day: d, hour: h))!
    }

    func testTotalKcalIgnoresMealsWithoutCalories() {
        let meals = [MealEntry(date: date(2026, 1, 1), food: "A", kcal: 300),
                     MealEntry(date: date(2026, 1, 1), food: "B"),
                     MealEntry(date: date(2026, 1, 1), food: "C", kcal: 200)]
        XCTAssertEqual(DietMath.totalKcal(meals), 500)
    }

    func testRemainingAgainstGoal() {
        XCTAssertEqual(DietMath.remaining(goal: 1800, total: 1500), 300)
        XCTAssertEqual(DietMath.remaining(goal: 1800, total: 2000), -200)
        XCTAssertNil(DietMath.remaining(goal: 0, total: 500))
    }

    func testDailyKcalSkipsDaysWithoutCalories() {
        let meals = [MealEntry(date: date(2026, 1, 1, 8), food: "A", kcal: 300),
                     MealEntry(date: date(2026, 1, 1, 19), food: "B", kcal: 700),
                     MealEntry(date: date(2026, 1, 2), food: "C")]
        let daily = DietMath.dailyKcal(meals)
        XCTAssertEqual(daily.count, 1)
        XCTAssertEqual(daily.first?.kcal, 1000)
    }

    func testRecentFoodsAreDistinctAndNewestFirst() {
        let meals = [MealEntry(date: date(2026, 1, 3), food: "Rice"),
                     MealEntry(date: date(2026, 1, 2), food: "rice"),
                     MealEntry(date: date(2026, 1, 1), food: "Soup")]
        let recent = DietMath.recentFoods(meals, limit: 10)
        XCTAssertEqual(recent.map(\.food), ["Rice", "Soup"])
        XCTAssertEqual(DietMath.recentFoods(meals, limit: 1).count, 1)
    }

    func testLastKcalForSameFood() {
        let meals = [MealEntry(date: date(2026, 1, 3), food: "Rice"),                  // no calories: skipped
                     MealEntry(date: date(2026, 1, 2), food: "rice", kcal: 300),
                     MealEntry(date: date(2026, 1, 1), food: "Rice", kcal: 250)]
        XCTAssertEqual(DietMath.lastKcal(for: " RICE ", in: meals), 300)
        XCTAssertNil(DietMath.lastKcal(for: "Soup", in: meals))
        XCTAssertNil(DietMath.lastKcal(for: "", in: meals))
    }

    func testDietCSVRespectsDateRangeAndHasCaloriesColumn() {
        let meals = [MealEntry(date: date(2026, 1, 1), food: "Before", kcal: 100),
                     MealEntry(date: date(2026, 1, 5, 23), food: "Inside", kcal: 450),
                     MealEntry(date: date(2026, 1, 9), food: "After", kcal: 100)]
        let csv = CSV.exportDiet(meals: meals, days: [], from: date(2026, 1, 5, 0), to: date(2026, 1, 5, 0))
        XCTAssertEqual(csv.count, 1)
        XCTAssertTrue(csv.text.contains("Calories (kcal)"))
        XCTAssertTrue(csv.text.contains("\"Inside\""))
        XCTAssertTrue(csv.text.contains("\"450\""))
        XCTAssertFalse(csv.text.contains("Before"))
        XCTAssertFalse(csv.text.contains("After"))
    }

    func testDietCSVWithoutRangeIncludesEverything() {
        let meals = [MealEntry(date: date(2026, 1, 1), food: "A"), MealEntry(date: date(2026, 2, 1), food: "B")]
        XCTAssertEqual(CSV.exportDiet(meals: meals, days: []).count, 2)
    }

    func testNutrientTotalsAndDaily() {
        let meals = [MealEntry(date: date(2026, 1, 1, 8), food: "A", sodiumMg: 600),
                     MealEntry(date: date(2026, 1, 1, 19), food: "B", sodiumMg: 1500),
                     MealEntry(date: date(2026, 1, 2), food: "C")]
        XCTAssertEqual(DietMath.total(meals, \.sodiumMg), 2100)
        XCTAssertNil(DietMath.total([meals[2]], \.sodiumMg))
        let daily = DietMath.daily(meals, \.sodiumMg)
        XCTAssertEqual(daily.count, 1)
        XCTAssertEqual(daily.first?.value, 2100)
    }

    func testAIAnswerParsingReadsNutrition() {
        let answer = """
        Here you go: {"food":"비빔밥","amount":"1그릇","brand":"","calories_kcal":560,
        "carbs_g":90,"protein_g":18,"fat_g":12,"sodium_mg":1100}
        """
        let food = AIFoodAnalyzer.parse(answer)
        XCTAssertEqual(food?.food, "비빔밥")
        XCTAssertEqual(food?.kcal, 560)
        XCTAssertEqual(food?.carbs, 90)
        XCTAssertEqual(food?.sodium, 1100)
        XCTAssertNil(AIFoodAnalyzer.parse("no json here"))
    }

    func testDietCSVHasNutritionColumns() {
        let meals = [MealEntry(date: date(2026, 1, 1), food: "A", kcal: 300, carbsG: 40, proteinG: 10, fatG: 5, sodiumMg: 700)]
        let csv = CSV.exportDiet(meals: meals, days: [])
        XCTAssertTrue(csv.text.contains("Sodium (mg)"))
        XCTAssertTrue(csv.text.contains("\"700\""))
    }

    func testPortionEatenScalesWholeAmountBothWays() {
        XCTAssertEqual(DietMath.eaten(560, percent: 50), 280)
        XCTAssertEqual(DietMath.eaten(300, percent: 75), 225)
        XCTAssertNil(DietMath.eaten(nil, percent: 50))
        let half = MealEntry(date: date(2026, 1, 1), food: "Pizza", kcal: 280, sodiumMg: 450, portionPercent: 50)
        XCTAssertEqual(half.whole(half.kcal), 560)
        XCTAssertEqual(half.whole(half.sodiumMg), 900)
        let all = MealEntry(date: date(2026, 1, 1), food: "Rice", kcal: 300)
        XCTAssertEqual(all.whole(all.kcal), 300)
    }

    func testCountMultipliesPerItemValues() {
        // 3 dumplings at 60 kcal each, all eaten: saved 180; one item is 60 again.
        let m = MealEntry(date: date(2026, 1, 1), food: "Dumpling", kcal: 180, count: 3)
        XCTAssertEqual(m.whole(m.kcal), 60)
        XCTAssertEqual(DietMath.eaten(60, percent: 100 * 3), 180)
        // Half of 4 items: 4 × 50% = 200%.
        let half = MealEntry(date: date(2026, 1, 1), food: "Roll", kcal: 100, portionPercent: 50, count: 4)
        XCTAssertEqual(half.whole(half.kcal), 50)
    }

    func testLastKcalSuggestsTheWholeAmountOfAPartlyEatenMeal() {
        let meals = [MealEntry(date: date(2026, 1, 1), food: "Pizza", kcal: 280, portionPercent: 50)]
        XCTAssertEqual(DietMath.lastKcal(for: "pizza", in: meals), 560)
    }

    func testDietCSVHasPortionColumn() {
        let meals = [MealEntry(date: date(2026, 1, 1), food: "Pizza", kcal: 280, portionPercent: 50)]
        let csv = CSV.exportDiet(meals: meals, days: [])
        XCTAssertTrue(csv.text.contains("Portion eaten (%)"))
        XCTAssertTrue(csv.text.contains("\"50\""))
    }

    func testWaterCountsAsARecordedDay() {
        let day = DietDay(day: date(2026, 1, 1))
        XCTAssertTrue(day.isEmpty)
        day.waterMl = 500
        XCTAssertFalse(day.isEmpty)
    }

    func testDietCSVHasHealthAndWaterColumns() {
        let d = Calendar.current.startOfDay(for: date(2026, 1, 1))
        let day = DietDay(day: d)
        day.waterMl = 1750
        var h = ActivityStore.Day()
        h.activeKcal = 400; h.restingKcal = 1600; h.steps = 8123
        let csv = CSV.exportDiet(meals: [], days: [day], health: [d: h])
        XCTAssertTrue(csv.text.contains("Water (ml)"))
        XCTAssertTrue(csv.text.contains("\"1750\""))
        XCTAssertTrue(csv.text.contains("\"8123\""))
    }

    func testSameWeighInMatchesWithinAFewMinutes() {
        let health: Set<Int> = [1000, 2000]
        XCTAssertEqual(BodyStore.matchingMinute(1000, in: health), 1000)
        XCTAssertEqual(BodyStore.matchingMinute(1002, in: health), 1000)
        XCTAssertEqual(BodyStore.matchingMinute(1997, in: health), 2000)
        XCTAssertNil(BodyStore.matchingMinute(1500, in: health))
    }

    func testMonitorReadingPicksSystolicDiastolicAndPulse() {
        XCTAssertEqual(BPMonitorScanner.pick([128, 82, 64]), BPMonitorReading(systolic: 128, diastolic: 82, pulse: 64))
        // A stray number before the pair is skipped.
        XCTAssertEqual(BPMonitorScanner.pick([12, 135, 88]), BPMonitorReading(systolic: 135, diastolic: 88, pulse: nil))
        // Unusual order: the larger number is still systolic.
        XCTAssertEqual(BPMonitorScanner.pick([82, 128])?.systolic, 128)
        XCTAssertEqual(BPMonitorScanner.numbers(in: "I28"), [128])
        XCTAssertEqual(BPMonitorScanner.numbers(in: "SYS 120 DIA 80"), [120, 80])
        XCTAssertEqual(BPMonitorScanner.numbers(in: "mmHg"), [])
        XCTAssertNil(BPMonitorScanner.pick([120]))
    }

    func testAIMonitorAnswerIsValidated() {
        XCTAssertEqual(AIBPAnalyzer.parse("{\"systolic\":131,\"diastolic\":79,\"pulse\":70}"),
                       BPMonitorReading(systolic: 131, diastolic: 79, pulse: 70))
        XCTAssertNil(AIBPAnalyzer.parse("{\"systolic\":0,\"diastolic\":0,\"pulse\":0}"))
        XCTAssertEqual(AIBPAnalyzer.parse("```json\n{\"systolic\":120,\"diastolic\":80,\"pulse\":0}\n```")?.pulse, nil)
    }

    func testSevenSegmentRowsToReading() {
        // 117 / 88 / 74 as the reader returns it from the Omron display.
        let r = SevenSegmentReader.reading(from: [[1, 1, 7], [8, 8], [7, 4]])
        XCTAssertEqual(r, BPMonitorReading(systolic: 117, diastolic: 88, pulse: 74))
        // A digit that could not be decoded, or an implausible pair, gives nothing.
        XCTAssertNil(SevenSegmentReader.reading(from: [[1, nil, 7], [8, 8], [7, 4]]))
        XCTAssertNil(SevenSegmentReader.reading(from: [[1, 1], [8, 1], [7, 4]]))
    }
}
