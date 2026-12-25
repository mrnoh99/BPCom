import SwiftUI
import SwiftData
import Charts

/// Reports › Diet: what the diet diary says about the period — meals and calories per day,
/// hunger, mood and exercise, when and what you eat, and how weight moved meanwhile.
/// Swipeable pages like the other reports: Diet Summary, Calories, Habits, Analysis.
struct DietReportView: View {
    @Query(sort: \MealEntry.date) private var allMeals: [MealEntry]
    @Query private var allDays: [DietDay]
    @Query(sort: \Reading.date) private var allReadings: [Reading]
    @ObservedObject private var body_ = BodyStore.shared
    @ObservedObject private var activity = ActivityStore.shared
    @AppStorage(SettingsKey.dailyKcalGoal) private var kcalGoal = 0
    @Binding var period: ReportPeriod
    @Binding var page: Int
    /// True when rendered into a shared image: just the current page, no paging or scrolling.
    var snapshot = false

    static let titles = ["Diet Summary", "Calories", "Habits", "Analysis"]

    private var cal: Calendar { .current }

    // MARK: Data for the period

    private var meals: [MealEntry] { allMeals.filter { period.contains($0.date) } }
    private var dayRecords: [DietDay] { allDays.filter { period.contains($0.day) } }

    private struct DayTotal: Identifiable {
        let date: Date
        let kcal: Int
        let hasKcal: Bool
        let meals: Int
        let hunger: Double
        var id: Date { date }
    }

    private var dayTotals: [DayTotal] {
        let groups = Dictionary(grouping: meals) { cal.startOfDay(for: $0.date) }
        return groups.keys.sorted().map { d in
            let list = groups[d]!
            return DayTotal(date: d,
                            kcal: list.reduce(0) { $0 + ($1.kcal ?? 0) },
                            hasKcal: list.contains { $0.kcal != nil },
                            meals: list.count,
                            hunger: Double(list.reduce(0) { $0 + $1.hunger }) / Double(list.count))
        }
    }

    private var kcalDays: [DayTotal] { dayTotals.filter(\.hasKcal) }
    private var avgKcal: Double? {
        kcalDays.isEmpty ? nil : Double(kcalDays.reduce(0) { $0 + $1.kcal }) / Double(kcalDays.count)
    }

    var body: some View {
        Group {
            if meals.isEmpty && dayRecords.allSatisfy(\.isEmpty) {
                VStack(spacing: 8) {
                    Image(systemName: "fork.knife").font(.largeTitle).foregroundStyle(Theme.orange)
                    Text("No diet records in this period.")
                    Text("Add meals in the Diet tab.").font(.footnote).foregroundStyle(Theme.secondaryText)
                }
                .foregroundStyle(Theme.primaryText)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                if snapshot {
                    VStack(spacing: 0) { pageContent(page) }
                } else {
                    TabView(selection: $page) {
                        ForEach(0..<4, id: \.self) { i in
                            pageScroll { pageContent(i) }.tag(i)
                        }
                    }
                    .tabViewStyle(.page(indexDisplayMode: .always))
                    .indexViewStyle(.page(backgroundDisplayMode: .never))
                }
            }
        }
        .task { await activity.refresh() }
    }

    @ViewBuilder
    private func pageContent(_ i: Int) -> some View {
        switch i {
        case 0: summary
        case 1: calories
        case 2: habits
        default: analysis
        }
    }

    private func pageScroll<C: View>(@ViewBuilder _ content: () -> C) -> some View {
        ScrollView {
            VStack(spacing: 0) { content() }
                .readableWidth()
                .padding(.bottom, 36)
        }
    }

    // MARK: Summary

    private var summary: some View {
        let days = dayTotals
        let avgMeals = days.isEmpty ? 0 : Double(meals.count) / Double(days.count)
        let avgHunger = meals.isEmpty ? nil : Double(meals.reduce(0) { $0 + $1.hunger }) / Double(meals.count)
        let exercise = dayRecords.filter { ($0.exerciseMinutes ?? 0) > 0 }
        let minutes = exercise.reduce(0) { $0 + ($1.exerciseMinutes ?? 0) }
        return VStack(alignment: .leading, spacing: 10) {
            SectionTitle("OVERVIEW")
            LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 10) {
                tile("Days logged", "\(days.count)", "of \(period.dayCount)", Theme.orangeLight)
                tile("Meals", "\(meals.count)", String(format: "%.1f / day", avgMeals), Theme.orangeLight)
                tile("Avg calories", avgKcal.map { "\(Int($0.rounded()))" } ?? "–", "kcal / day", Theme.weightLine)
                tile("Avg hunger", avgHunger.map { String(format: "%.1f", $0) } ?? "–", "of 5",
                     avgHunger.map { Hunger.color(Int($0.rounded())) } ?? Theme.secondaryText)
                tile("Exercise", "\(exercise.count)", "days · \(minutes) min", Theme.normal)
                tile("Burned (Health)", avgBurned.map { String($0) } ?? "–", "kcal / day total", Theme.normal)
                tile("Steps (Health)", avgSteps.map { $0.formatted() } ?? "–", "steps / day", Theme.normal)
                tile("Water", avgWater.map { $0.formatted() } ?? "–", "ml / day", .cyan)
                tile("Notes", "\(dayRecords.filter { !$0.notes.isEmpty }.count)", "days with symptoms", Theme.elevated)
            }
            .padding(.horizontal, 12)

            SectionTitle("MOOD")
            moodChart.padding(.horizontal, 12)
        }
        .padding(.bottom, 8)
    }

    private func tile(_ title: String, _ value: String, _ unit: String, _ color: Color) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(.caption).foregroundStyle(Theme.secondaryText)
            Text(value).font(.title2.weight(.semibold)).foregroundStyle(color).monospacedDigit()
            Text(unit).font(.caption).foregroundStyle(Theme.secondaryText)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
        .background(Theme.cell, in: RoundedRectangle(cornerRadius: 10))
    }

    @ViewBuilder
    private var moodChart: some View {
        let counts = Mood.allCases.map { m in (m, dayRecords.filter { $0.mood == m.rawValue }.count) }
        if counts.allSatisfy({ $0.1 == 0 }) {
            Text("No mood recorded in this period.").foregroundStyle(Theme.secondaryText).padding(.vertical, 12)
        } else {
            Chart {
                ForEach(counts, id: \.0) { m, n in
                    BarMark(x: .value("Days", n), y: .value("Mood", m.title))
                        .foregroundStyle(m.color)
                        .annotation(position: .trailing) {
                            Text("\(n)").font(.caption).foregroundStyle(Color.white.opacity(0.85))
                        }
                }
            }
            .chartYScale(domain: Mood.allCases.map(\.title))
            .chartXAxis(.hidden)
            .chartYAxis { AxisMarks { _ in AxisValueLabel().foregroundStyle(Color.white.opacity(0.85)) } }
            .frame(height: 150)
        }
    }

    // MARK: Calories

    private var calories: some View {
        VStack(spacing: 8) {
            SectionTitle("DAILY CALORIES")
            let days = kcalDays
            if days.isEmpty {
                Text("No calories in this period.\nAdd them to your meals (AI fills them in from a photo).")
                    .multilineTextAlignment(.center)
                    .foregroundStyle(Theme.secondaryText)
                    .frame(height: 220)
            } else {
                let avg = avgKcal ?? 0
                Chart {
                    ForEach(days) { d in
                        BarMark(x: .value("Date", d.date, unit: .day), y: .value("kcal", d.kcal))
                            .foregroundStyle(Theme.weightLine)
                    }
                    RuleMark(y: .value("Average", avg))
                        .foregroundStyle(Theme.orangeLight)
                        .lineStyle(StrokeStyle(lineWidth: 1.2, dash: [6, 4]))
                        .annotation(position: .top, alignment: .leading) {
                            Text("avg \(Int(avg.rounded())) kcal").font(.caption2).foregroundStyle(Theme.orangeLight)
                        }
                    if kcalGoal > 0 {
                        RuleMark(y: .value("Goal", kcalGoal))
                            .foregroundStyle(Theme.high)
                            .lineStyle(StrokeStyle(lineWidth: 1.2, dash: [2, 3]))
                            .annotation(position: .top, alignment: .trailing) {
                                Text("goal \(kcalGoal)").font(.caption2).foregroundStyle(Theme.high)
                            }
                    }
                }
                .chartXScale(domain: period.from...period.end)
                .chartXAxis { dateAxis }
                .chartYAxis { valueAxis }
                .frame(height: 240)
                .padding(.horizontal, 10)

                let hi = days.max { $0.kcal < $1.kcal }!
                let lo = days.min { $0.kcal < $1.kcal }!
                VStack(spacing: 1) {
                    statRow("Average", "\(Int(avg.rounded())) kcal")
                    statRow("Highest · \(Fmt.date(hi.date))", "\(hi.kcal) kcal")
                    statRow("Lowest · \(Fmt.date(lo.date))", "\(lo.kcal) kcal")
                    statRow("Total", "\(days.reduce(0) { $0 + $1.kcal }) kcal")
                    if kcalGoal > 0 {
                        let within = days.filter { $0.kcal <= kcalGoal }.count
                        statRow("Days within goal (\(kcalGoal))", "\(within) of \(days.count)")
                    }
                }
                .background(Theme.gridLine)
                .padding(.top, 8)
                let missing = dayTotals.count - days.count
                if missing > 0 {
                    Text("\(missing) logged day(s) have no calories and are left out.")
                        .font(.caption).foregroundStyle(Theme.secondaryText).padding(8)
                }
            }
            SectionTitle("EATEN vs BURNED")
            eatenBurnedChart
            SectionTitle("CALORIES & WEIGHT")
            kcalWeightChart
            SectionTitle("NUTRITION (DAILY AVERAGE)")
            nutritionSection
        }
    }

    private func avg(_ a: [(day: Date, value: Int)]) -> String {
        a.isEmpty ? "–" : String(a.reduce(0) { $0 + $1.value } / a.count)
    }

    private static let sodiumLimit = 2000   // mg per day (WHO advises under 2,000 mg sodium)

    @ViewBuilder
    private var nutritionSection: some View {
        let carbs = DietMath.daily(meals, \.carbsG)
        let protein = DietMath.daily(meals, \.proteinG)
        let fat = DietMath.daily(meals, \.fatG)
        let sodium = DietMath.daily(meals, \.sodiumMg)
        if carbs.isEmpty && protein.isEmpty && fat.isEmpty && sodium.isEmpty {
            Text("No nutrition recorded in this period.\nOpen Nutrition when adding a meal, or let the AI estimate it.")
                .font(.footnote).multilineTextAlignment(.center)
                .foregroundStyle(Theme.secondaryText).frame(maxWidth: .infinity, minHeight: 80)
        } else {
            LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 10) {
                tile("Carbohydrate", avg(carbs), "g / day", Theme.orangeLight)
                tile("Protein", avg(protein), "g / day", Theme.low)
                tile("Fat", avg(fat), "g / day", Theme.elevated)
                tile("Sodium", avg(sodium), "mg / day", Theme.high)
            }
            .padding(.horizontal, 12)
            if !sodium.isEmpty {
                Chart {
                    ForEach(sodium, id: \.day) { d in
                        BarMark(x: .value("Date", d.day, unit: .day), y: .value("mg", d.value))
                            .foregroundStyle(d.value > Self.sodiumLimit ? Theme.high : Theme.low)
                    }
                    RuleMark(y: .value("Limit", Self.sodiumLimit))
                        .foregroundStyle(Theme.elevated)
                        .lineStyle(StrokeStyle(lineWidth: 1.2, dash: [4, 4]))
                        .annotation(position: .top, alignment: .leading) {
                            Text("2,000 mg").font(.caption2).foregroundStyle(Theme.elevated)
                        }
                }
                .chartXScale(domain: period.from...period.end)
                .chartXAxis { dateAxis }
                .chartYAxis { valueAxis }
                .frame(height: 180)
                .padding(.horizontal, 10)
                .padding(.top, 8)
                Text("Daily sodium (red = over 2,000 mg, the usual advice for adults).")
                    .font(.caption).foregroundStyle(Theme.secondaryText).padding(.bottom, 8)
            }
        }
    }

    /// Calories burned per day from Health (resting + active, or active only when resting
    /// energy is not shared), for days with a value.
    private var burnedDays: [(day: Date, kcal: Int)] {
        activity.days
            .filter { period.contains($0.key) && $0.value.totalKcal > 0 }
            .map { ($0.key, Int($0.value.totalKcal.rounded())) }
            .sorted { $0.0 < $1.0 }
    }

    private var stepDays: [(day: Date, steps: Int)] {
        activity.days
            .filter { period.contains($0.key) && $0.value.steps > 0 }
            .map { ($0.key, Int($0.value.steps.rounded())) }
            .sorted { $0.0 < $1.0 }
    }

    private var avgSteps: Int? {
        let d = stepDays
        return d.isEmpty ? nil : d.reduce(0) { $0 + $1.steps } / d.count
    }

    private var waterDays: [(day: Date, ml: Int)] {
        dayRecords.compactMap { r in r.waterMl.map { (r.day, $0) } }.filter { $0.1 > 0 }
    }

    private var avgWater: Int? {
        let d = waterDays
        return d.isEmpty ? nil : d.reduce(0) { $0 + $1.ml } / d.count
    }

    private var avgBurned: Int? {
        let d = burnedDays
        return d.isEmpty ? nil : d.reduce(0) { $0 + $1.kcal } / d.count
    }

    private struct EatBurn: Identifiable {
        let date: Date
        let kind: String
        let kcal: Int
        var id: String { "\(date.timeIntervalSince1970)-\(kind)" }
    }

    /// Per day: calories eaten next to calories burned by exercise (Apple Health).
    @ViewBuilder
    private var eatenBurnedChart: some View {
        let eaten = kcalDays.map { EatBurn(date: $0.date, kind: "Eaten", kcal: $0.kcal) }
        let burned = burnedDays.map { EatBurn(date: $0.day, kind: "Burned", kcal: $0.kcal) }
        if eaten.isEmpty || burned.isEmpty {
            Text(activity.isEnabled
                 ? "Needs calories in your meals and exercise calories from Health."
                 : "Turn on Settings › Apple Health › Read Exercise Calories.")
                .font(.footnote)
                .foregroundStyle(Theme.secondaryText)
                .frame(maxWidth: .infinity, minHeight: 70)
        } else {
            Chart(eaten + burned) { p in
                BarMark(x: .value("Date", p.date, unit: .day), y: .value("kcal", p.kcal))
                    .foregroundStyle(by: .value("Type", p.kind))
                    .position(by: .value("Type", p.kind))
            }
            .chartForegroundStyleScale(["Eaten": Theme.orange, "Burned": Theme.normal])
            .chartXScale(domain: period.from...period.end)
            .chartXAxis { dateAxis }
            .chartYAxis { valueAxis }
            .chartLegend(position: .top, alignment: .leading)
            .frame(height: 220)
            .padding(.horizontal, 10)
            let both = Set(eaten.map(\.date)).intersection(burned.map(\.date))
            if both.count >= 1 {
                let eatenBy = Dictionary(uniqueKeysWithValues: eaten.map { ($0.date, $0.kcal) })
                let burnedBy = Dictionary(uniqueKeysWithValues: burned.map { ($0.date, $0.kcal) })
                let net = both.map { (eatenBy[$0] ?? 0) - (burnedBy[$0] ?? 0) }
                let avgNet = net.reduce(0, +) / net.count
                statRow("Average net (eaten − burned)", "\(avgNet > 0 ? "+" : "")\(avgNet) kcal / day")
                    .padding(.top, 6)
            }
        }
    }

    private struct WeightPoint: Identifiable {
        let date: Date
        let value: Double
        var id: Date { date }
    }

    private var weightPoints: [WeightPoint] {
        let samples = (body_.samples[.weight] ?? []).filter { period.contains($0.date) }
        let groups = Dictionary(grouping: samples) { cal.startOfDay(for: $0.date) }
        return groups.keys.sorted().map { d in
            let v = groups[d]!.map(\.value)
            return WeightPoint(date: d, value: v.reduce(0, +) / Double(v.count))
        }
    }

    /// Calorie bars (left axis) with the weight line on top (right axis, scaled into the same
    /// chart): does weight follow what you eat?
    @ViewBuilder
    private var kcalWeightChart: some View {
        let days = kcalDays
        let weights = weightPoints
        if days.isEmpty || weights.count < 2 {
            Text("Needs calories and at least two weigh-ins in this period.")
                .font(.footnote)
                .foregroundStyle(Theme.secondaryText)
                .frame(maxWidth: .infinity, minHeight: 80)
        } else {
            let kmax = Double(max(days.map(\.kcal).max() ?? 1, 1)) * 1.15
            let values = weights.map(\.value)
            let wmin = values.min()! - 0.5
            let wmax = values.max()! + 0.5
            let unit = BodyStore.Metric.weight.unit
            Chart {
                ForEach(days) { d in
                    BarMark(x: .value("Date", d.date, unit: .day), y: .value("kcal", d.kcal))
                        .foregroundStyle(Theme.orange.opacity(0.55))
                }
                ForEach(weights) { w in
                    LineMark(x: .value("Date", w.date), y: .value("Weight", (w.value - wmin) / (wmax - wmin) * kmax))
                        .foregroundStyle(Theme.weightLine)
                    PointMark(x: .value("Date", w.date), y: .value("Weight", (w.value - wmin) / (wmax - wmin) * kmax))
                        .foregroundStyle(Theme.weightLine)
                        .symbolSize(weights.count > 60 ? 10 : 30)
                }
            }
            .chartXScale(domain: period.from...period.end)
            .chartYScale(domain: 0...kmax)
            .chartXAxis { dateAxis }
            .chartYAxis {
                AxisMarks(position: .leading) { _ in
                    AxisGridLine(stroke: StrokeStyle(lineWidth: 0.6, dash: [4, 4])).foregroundStyle(Color.white.opacity(0.3))
                    AxisValueLabel().foregroundStyle(Theme.orangeLight)
                }
                AxisMarks(position: .trailing, values: [0, kmax * 0.25, kmax * 0.5, kmax * 0.75, kmax]) { v in
                    AxisValueLabel {
                        if let y = v.as(Double.self) {
                            Text(String(format: "%.1f", wmin + y / kmax * (wmax - wmin)))
                                .foregroundStyle(Theme.weightLine)
                        }
                    }
                }
            }
            .frame(height: 240)
            .padding(.horizontal, 10)
            Text("Bars: calories (left) · Line: weight in \(unit) (right)")
                .font(.caption).foregroundStyle(Theme.secondaryText).padding(.top, 4)
        }
    }

    private func statRow(_ title: String, _ value: String) -> some View {
        HStack {
            Text(title).foregroundStyle(Theme.label)
            Spacer()
            Text(value).foregroundStyle(Theme.primaryText).monospacedDigit()
        }
        .font(.subheadline)
        .padding(.horizontal, 12).padding(.vertical, 10)
        .background(Theme.cell)
    }

    // MARK: Habits

    private var habits: some View {
        VStack(spacing: 8) {
            SectionTitle("HUNGER (DAILY AVERAGE)")
            let days = dayTotals
            if days.isEmpty {
                Text("No meals in this period.").foregroundStyle(Theme.secondaryText).frame(height: 160)
            } else {
                Chart {
                    ForEach(days) { d in
                        LineMark(x: .value("Date", d.date), y: .value("Hunger", d.hunger))
                            .foregroundStyle(Theme.elevated)
                        PointMark(x: .value("Date", d.date), y: .value("Hunger", d.hunger))
                            .foregroundStyle(Hunger.color(Int(d.hunger.rounded())))
                            .symbolSize(days.count > 60 ? 10 : 30)
                    }
                }
                .chartXScale(domain: period.from...period.end)
                .chartYScale(domain: 1...5)
                .chartXAxis { dateAxis }
                .chartYAxis {
                    AxisMarks(position: .leading, values: [1, 2, 3, 4, 5]) { _ in
                        AxisGridLine(stroke: StrokeStyle(lineWidth: 0.6, dash: [4, 4])).foregroundStyle(Color.white.opacity(0.3))
                        AxisValueLabel().foregroundStyle(Color.white.opacity(0.85))
                    }
                }
                .frame(height: 200)
                .padding(.horizontal, 10)
            }

            SectionTitle("EXERCISE (MINUTES)")
            let ex = dayRecords.filter { ($0.exerciseMinutes ?? 0) > 0 }
            if ex.isEmpty {
                Text("No exercise recorded in this period.").foregroundStyle(Theme.secondaryText).frame(height: 120)
            } else {
                Chart {
                    ForEach(ex, id: \.id) { r in
                        BarMark(x: .value("Date", r.day, unit: .day), y: .value("Minutes", r.exerciseMinutes ?? 0))
                            .foregroundStyle(Theme.normal)
                    }
                }
                .chartXScale(domain: period.from...period.end)
                .chartXAxis { dateAxis }
                .chartYAxis { valueAxis }
                .frame(height: 180)
                .padding(.horizontal, 10)
            }
        }
    }

    // MARK: Analysis

    private enum Slot: String, CaseIterable {
        case breakfast = "Breakfast", lunch = "Lunch", dinner = "Dinner", late = "Late night"
        var range: String {
            switch self {
            case .breakfast: return "before 10:00"
            case .lunch: return "10:00–15:00"
            case .dinner: return "15:00–21:00"
            case .late: return "21:00 or later"
            }
        }
        static func of(_ date: Date) -> Slot {
            switch Calendar.current.component(.hour, from: date) {
            case ..<10: return .breakfast
            case 10..<15: return .lunch
            case 15..<21: return .dinner
            default: return .late
            }
        }
    }

    private var analysis: some View {
        VStack(alignment: .leading, spacing: 8) {
            SectionTitle("WHEN YOU EAT")
            let slotCounts = Slot.allCases.map { s in (s, meals.filter { Slot.of($0.date) == s }) }
            Chart {
                ForEach(slotCounts, id: \.0) { s, list in
                    BarMark(x: .value("Meals", list.count), y: .value("Time", s.rawValue))
                        .foregroundStyle(s == .late ? Theme.elevated : Theme.orangeLight)
                        .annotation(position: .trailing) {
                            let k = list.reduce(0) { $0 + ($1.kcal ?? 0) }
                            Text(k > 0 ? "\(list.count) · \(k) kcal" : "\(list.count)")
                                .font(.caption2).foregroundStyle(Color.white.opacity(0.85))
                        }
                }
            }
            .chartYScale(domain: Slot.allCases.map(\.rawValue))
            .chartXAxis(.hidden)
            .chartYAxis { AxisMarks { _ in AxisValueLabel().foregroundStyle(Color.white.opacity(0.85)) } }
            .frame(height: 170)
            .padding(.horizontal, 12)

            SectionTitle("WHAT THE DIARY SHOWS")
            VStack(alignment: .leading, spacing: 10) {
                ForEach(Array(insights.enumerated()), id: \.offset) { _, line in
                    HStack(alignment: .top, spacing: 8) {
                        Image(systemName: line.symbol).foregroundStyle(line.color).frame(width: 22)
                        Text(line.text).foregroundStyle(Theme.primaryText)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .font(.subheadline)
                }
                Text("Observations from your own records, not medical advice.")
                    .font(.caption).foregroundStyle(Theme.secondaryText)
            }
            .padding(.horizontal, 12)
        }
    }

    private struct Insight { let symbol: String; let color: Color; let text: String }

    private var insights: [Insight] {
        var out: [Insight] = []
        let days = dayTotals
        guard !days.isEmpty else { return out }

        // Calories and weight
        if let avg = avgKcal {
            out.append(Insight(symbol: "flame", color: Theme.weightLine,
                               text: "You averaged \(Int(avg.rounded())) kcal a day over \(kcalDays.count) day(s) with calories recorded."))
        }
        let weights = (body_.samples[.weight] ?? []).filter { period.contains($0.date) }.sorted { $0.date < $1.date }
        if let first = weights.first, let last = weights.last, weights.count >= 2 {
            let change = last.value - first.value
            let unit = BodyStore.Metric.weight.unit
            let sign = change > 0 ? "+" : ""
            let tail = avgKcal.map { " while eating about \(Int($0.rounded())) kcal a day" } ?? ""
            out.append(Insight(symbol: "scalemass", color: Theme.weightLine,
                               text: "Weight changed \(sign)\(BodyStore.Metric.weight.format(change)) \(unit) (\(BodyStore.Metric.weight.format(first.value)) → \(BodyStore.Metric.weight.format(last.value)))\(tail)."))
        }

        if let burned = avgBurned {
            out.append(Insight(symbol: "flame", color: Theme.normal,
                               text: "Your body burned about \(burned) kcal a day (resting + active energy from Health)."))
        }

        // Late-night eating and skipped breakfast
        let late = meals.filter { Slot.of($0.date) == .late }.count
        if late > 0 {
            out.append(Insight(symbol: "moon.stars", color: Theme.elevated,
                               text: "\(late) of \(meals.count) meals (\(late * 100 / meals.count)%) were at 21:00 or later."))
        }
        let noBreakfast = days.filter { d in
            !meals.contains { cal.isDate($0.date, inSameDayAs: d.date) && Slot.of($0.date) == .breakfast }
        }.count
        if noBreakfast > 0 {
            out.append(Insight(symbol: "sunrise", color: Theme.orangeLight,
                               text: "No breakfast (before 10:00) was recorded on \(noBreakfast) of \(days.count) logged day(s)."))
        }

        // Hunger
        let hungry = meals.filter { $0.hunger >= 4 }.count
        let full = meals.filter { $0.hunger <= 2 }.count
        out.append(Insight(symbol: "face.dashed", color: Theme.high,
                           text: "You were very hungry (4–5) at \(hungry) meal(s) and not hungry (1–2) at \(full) of \(meals.count). Eating when not hungry is worth a look."))

        // Exercise vs calories
        let exerciseDays = Set(dayRecords.filter { ($0.exerciseMinutes ?? 0) > 0 }.map { cal.startOfDay(for: $0.day) })
        let withEx = kcalDays.filter { exerciseDays.contains($0.date) }
        let without = kcalDays.filter { !exerciseDays.contains($0.date) }
        if !withEx.isEmpty, !without.isEmpty {
            let a = withEx.reduce(0) { $0 + $1.kcal } / withEx.count
            let b = without.reduce(0) { $0 + $1.kcal } / without.count
            out.append(Insight(symbol: "figure.run", color: Theme.normal,
                               text: "Exercise days: about \(a) kcal. Other days: about \(b) kcal."))
        }

        out.append(contentsOf: bloodPressureInsights())

        // Most logged foods and places
        let foods = meals.flatMap { $0.food.components(separatedBy: CharacterSet(charactersIn: ",·")) }
            .map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        let topFoods = top(foods, 5)
        if !topFoods.isEmpty {
            out.append(Insight(symbol: "fork.knife", color: Theme.orangeLight,
                               text: "Most logged: " + topFoods.map { "\($0.0) ×\($0.1)" }.joined(separator: ", ") + "."))
        }
        let topPlaces = top(meals.map { $0.place.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }, 3)
        if !topPlaces.isEmpty {
            out.append(Insight(symbol: "mappin.and.ellipse", color: Theme.low,
                               text: "Where you eat: " + topPlaces.map { "\($0.0) ×\($0.1)" }.joined(separator: ", ") + "."))
        }
        return out
    }

    /// Daily average systolic pressure set against the day's sodium and calories. An association
    /// in your own records, not proof of cause.
    private func bloodPressureInsights() -> [Insight] {
        var out: [Insight] = []
        let byDay = Dictionary(grouping: allReadings.filter { period.contains($0.date) }) { cal.startOfDay(for: $0.date) }
        let systolic = byDay.mapValues { Double($0.reduce(0) { $0 + $1.systolic }) / Double($0.count) }
        guard systolic.count >= 3 else { return out }

        func compare(_ daily: [(day: Date, value: Int)], threshold: Int, label: String, unit: String, symbol: String) {
            let pairs = daily.compactMap { d in systolic[d.day].map { (d.value, $0) } }
            let high = pairs.filter { $0.0 > threshold }.map(\.1)
            let other = pairs.filter { $0.0 <= threshold }.map(\.1)
            guard high.count >= 2, other.count >= 2 else { return }
            let a = high.reduce(0, +) / Double(high.count)
            let b = other.reduce(0, +) / Double(other.count)
            out.append(Insight(symbol: symbol, color: Theme.systolicLine,
                               text: "On \(high.count) days with \(label) over \(threshold) \(unit) your systolic pressure averaged \(Int(a.rounded())) mmHg, against \(Int(b.rounded())) mmHg on \(other.count) other days."))
        }
        compare(DietMath.daily(meals, \.sodiumMg), threshold: Self.sodiumLimit, label: "sodium", unit: "mg", symbol: "drop.triangle")
        if let avg = avgKcal {
            compare(kcalDays.map { ($0.date, $0.kcal) }, threshold: Int(avg.rounded()), label: "calories", unit: "kcal", symbol: "heart.text.square")
        }

        compare(stepDays.map { ($0.day, $0.steps) }, threshold: 7000, label: "steps", unit: "steps", symbol: "figure.walk")
        compare(waterDays.map { ($0.day, $0.ml) }, threshold: 1500, label: "water", unit: "ml", symbol: "drop")

        // Correlation between daily sodium and systolic pressure
        let sodiumPairs = DietMath.daily(meals, \.sodiumMg).compactMap { d in systolic[d.day].map { (Double(d.value), $0) } }
        if sodiumPairs.count >= 7, let r = Self.correlation(sodiumPairs) {
            out.append(Insight(symbol: "waveform.path.ecg", color: Theme.systolicLine,
                               text: String(format: "Sodium and systolic pressure move together with a correlation of %.2f over %d days (−1 to 1; near 0 means no clear link).", r, sodiumPairs.count)))
        }
        return out
    }

    private static func correlation(_ pairs: [(Double, Double)]) -> Double? {
        let n = Double(pairs.count)
        let mx = pairs.map(\.0).reduce(0, +) / n, my = pairs.map(\.1).reduce(0, +) / n
        let sxy = pairs.reduce(0) { $0 + ($1.0 - mx) * ($1.1 - my) }
        let sxx = pairs.reduce(0) { $0 + ($1.0 - mx) * ($1.0 - mx) }
        let syy = pairs.reduce(0) { $0 + ($1.1 - my) * ($1.1 - my) }
        guard sxx > 0, syy > 0 else { return nil }
        return sxy / (sxx * syy).squareRoot()
    }

    private func top(_ items: [String], _ n: Int) -> [(String, Int)] {
        let counts = Dictionary(grouping: items, by: { $0 }).mapValues(\.count)
        return counts.sorted { $0.value != $1.value ? $0.value > $1.value : $0.key < $1.key }
            .prefix(n).map { ($0.key, $0.value) }
    }

    // MARK: Chart axes

    private var dateAxis: some AxisContent {
        AxisMarks(values: .automatic(desiredCount: 6)) { _ in
            AxisGridLine(stroke: StrokeStyle(lineWidth: 0.6, dash: [4, 4])).foregroundStyle(Color.white.opacity(0.3))
            AxisValueLabel(format: .dateTime.month(.defaultDigits).day()).foregroundStyle(Color.white.opacity(0.85))
        }
    }

    private var valueAxis: some AxisContent {
        AxisMarks(position: .leading) { _ in
            AxisGridLine(stroke: StrokeStyle(lineWidth: 0.6, dash: [4, 4])).foregroundStyle(Color.white.opacity(0.3))
            AxisValueLabel().foregroundStyle(Color.white.opacity(0.85))
        }
    }
}
