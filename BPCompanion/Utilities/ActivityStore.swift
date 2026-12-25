import Foundation
import HealthKit

/// Exercise data from Apple Health, read-only: calories burned by activity ("active energy",
/// from the Apple Watch or iPhone) and exercise minutes, one value per day. Used in the Diet
/// tab, History, Reports › Diet and the exports to set what you eat against what you burn.
@MainActor
final class ActivityStore: ObservableObject {
    static let shared = ActivityStore()

    struct Day {
        /// Calories burned by activity (active energy).
        var activeKcal: Double = 0
        var exerciseMinutes: Double = 0
        var steps: Double = 0
        /// Calories the body burns at rest (basal / resting energy).
        var restingKcal: Double = 0
        /// Average resting heart rate that day (bpm), 0 = none.
        var restingHR: Double = 0
        /// Everything burned that day: resting + active.
        var totalKcal: Double { activeKcal + restingKcal }
    }

    /// Start of day → that day's totals.
    @Published private(set) var days: [Date: Day] = [:]
    @Published private(set) var loaded = false
    @Published private(set) var loading = false

    private let store = HKHealthStore()
    private var lastRead: Date?
    private let readTypes: Set<HKObjectType> = [
        HKQuantityType(.activeEnergyBurned), HKQuantityType(.appleExerciseTime),
        HKQuantityType(.basalEnergyBurned), HKQuantityType(.stepCount), HKQuantityType(.restingHeartRate)]

    var isAvailable: Bool { HKHealthStore.isHealthDataAvailable() }
    var isEnabled: Bool { isAvailable && UserDefaults.standard.bool(forKey: SettingsKey.healthReadActivity) }

    /// Active calories by day, for the CSV export.
    var activeKcalByDay: [Date: Double] { days.mapValues(\.activeKcal) }
    /// All Health activity values by day, for the CSV export.
    var daysForExport: [Date: Day] { days }

    func day(_ date: Date) -> Day? { days[Calendar.current.startOfDay(for: date)] }

    /// Asks for permission the first time (the system shows its sheet once), then reads the
    /// last 13 months.
    func refresh(force: Bool = false) async {
        guard isEnabled, !loading else { return }
        // Several screens ask when they appear: read from Health at most every 30 seconds.
        if !force, let last = lastRead, Date.now.timeIntervalSince(last) < 30 { return }
        lastRead = .now
        loading = true
        defer { loading = false; loaded = true }
        await requestRead()
        let cal = Calendar.current
        let from = cal.startOfDay(for: cal.date(byAdding: .day, value: -400, to: .now) ?? .now)
        async let kcal = dailySums(.activeEnergyBurned, unit: .kilocalorie(), from: from)
        async let minutes = dailySums(.appleExerciseTime, unit: .minute(), from: from)
        async let steps = dailySums(.stepCount, unit: .count(), from: from)
        async let resting = dailySums(.basalEnergyBurned, unit: .kilocalorie(), from: from)
        async let hr = dailyAverages(.restingHeartRate, unit: HKUnit.count().unitDivided(by: .minute()), from: from)
        let (k, m, st, rs, h) = await (kcal, minutes, steps, resting, hr)
        var result: [Date: Day] = [:]
        for (d, v) in k { result[d, default: Day()].activeKcal = v }
        for (d, v) in m { result[d, default: Day()].exerciseMinutes = v }
        for (d, v) in st { result[d, default: Day()].steps = v }
        for (d, v) in rs { result[d, default: Day()].restingKcal = v }
        for (d, v) in h { result[d, default: Day()].restingHR = v }
        days = result
    }

    private func requestRead() async {
        await withCheckedContinuation { (cont: CheckedContinuation<Void, Never>) in
            store.requestAuthorization(toShare: nil, read: readTypes) { _, _ in cont.resume() }
        }
    }

    /// Average per day (resting heart rate).
    private func dailyAverages(_ id: HKQuantityTypeIdentifier, unit: HKUnit, from: Date) async -> [Date: Double] {
        let type = HKQuantityType(id)
        let store = self.store
        return await withCheckedContinuation { cont in
            let query = HKStatisticsCollectionQuery(
                quantityType: type,
                quantitySamplePredicate: HKQuery.predicateForSamples(withStart: from, end: nil),
                options: .discreteAverage,
                anchorDate: from,
                intervalComponents: DateComponents(day: 1))
            query.initialResultsHandler = { _, results, _ in
                var out: [Date: Double] = [:]
                results?.enumerateStatistics(from: from, to: .now) { stats, _ in
                    if let v = stats.averageQuantity()?.doubleValue(for: unit) { out[stats.startDate] = v }
                }
                cont.resume(returning: out)
            }
            store.execute(query)
        }
    }

    /// Cumulative sum per day (Health merges the Watch and iPhone so nothing is counted twice).
    private func dailySums(_ id: HKQuantityTypeIdentifier, unit: HKUnit, from: Date) async -> [Date: Double] {
        let type = HKQuantityType(id)
        let store = self.store
        return await withCheckedContinuation { cont in
            let query = HKStatisticsCollectionQuery(
                quantityType: type,
                quantitySamplePredicate: HKQuery.predicateForSamples(withStart: from, end: nil),
                options: .cumulativeSum,
                anchorDate: from,
                intervalComponents: DateComponents(day: 1))
            query.initialResultsHandler = { _, results, _ in
                var out: [Date: Double] = [:]
                results?.enumerateStatistics(from: from, to: .now) { stats, _ in
                    if let v = stats.sumQuantity()?.doubleValue(for: unit) { out[stats.startDate] = v }
                }
                cont.resume(returning: out)
            }
            store.execute(query)
        }
    }
}
