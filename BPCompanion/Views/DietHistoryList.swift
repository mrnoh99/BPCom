import SwiftUI
import SwiftData

/// History › Diet: one row per day with the calorie intake (sum of the day's meals), number
/// of meals, average hunger, mood and exercise, newest first, grouped by month. Read-only:
/// meals are added and edited in the Diet tab.
struct DietHistoryList: View {
    @Query(sort: \MealEntry.date, order: .reverse) private var meals: [MealEntry]
    @Query private var dayRecords: [DietDay]
    @State private var collapsed: Set<String> = []
    @State private var query = ""
    @ObservedObject private var activity = ActivityStore.shared

    struct DayItem: Identifiable {
        let date: Date
        let kcal: Int
        let hasKcal: Bool
        let meals: [MealEntry]
        let record: DietDay?
        var id: Date { date }
        var avgHunger: Double {
            meals.isEmpty ? 0 : Double(meals.reduce(0) { $0 + $1.hunger }) / Double(meals.count)
        }
    }

    private struct MonthSection: Identifiable {
        let id: String
        let title: String
        let items: [DayItem]
        var kcalDays: [DayItem] { items.filter(\.hasKcal) }
    }

    private var trimmedQuery: String { query.trimmingCharacters(in: .whitespaces) }

    private func matches(_ m: MealEntry) -> Bool {
        let q = trimmedQuery
        guard !q.isEmpty else { return true }
        return [m.food, m.place, m.amount].contains { $0.localizedCaseInsensitiveContains(q) }
    }

    /// Meals matching the search (all meals when the search is empty).
    private var matchedMeals: [MealEntry] { trimmedQuery.isEmpty ? meals : meals.filter(matches) }

    private var days: [DayItem] {
        let cal = Calendar.current
        let byDay = Dictionary(grouping: meals) { cal.startOfDay(for: $0.date) }
        let records = Dictionary(dayRecords.map { (cal.startOfDay(for: $0.day), $0) },
                                 uniquingKeysWith: { a, _ in a })
        let shown = trimmedQuery.isEmpty ? Set(byDay.keys)
            : Set(matchedMeals.map { cal.startOfDay(for: $0.date) })
        return shown.sorted(by: >).map { d in
            let list = (byDay[d] ?? []).sorted { $0.date < $1.date }
            return DayItem(date: d,
                           kcal: list.reduce(0) { $0 + ($1.kcal ?? 0) },
                           hasKcal: list.contains { $0.kcal != nil },
                           meals: list, record: records[d])
        }
    }

    private var sections: [MonthSection] {
        let cal = Calendar.current
        var order: [String] = []
        var groups: [String: [DayItem]] = [:]
        var titles: [String: String] = [:]
        for d in days {
            let c = cal.dateComponents([.year, .month], from: d.date)
            let key = String(format: "%04d-%02d", c.year ?? 0, c.month ?? 0)
            if groups[key] == nil { order.append(key); titles[key] = Fmt.month(d.date) }
            groups[key, default: []].append(d)
        }
        return order.map { MonthSection(id: $0, title: titles[$0] ?? $0, items: groups[$0] ?? []) }
    }

    var body: some View {
        if meals.isEmpty {
            ContentUnavailableView("No Meals",
                                   systemImage: "fork.knife",
                                   description: Text("Add meals in the Diet tab."))
        } else {
            list
                .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .automatic),
                            prompt: "Search food, place or amount")
                .task { await activity.refresh() }
        }
    }

    /// "12 meals match “pizza” · avg 540 kcal"
    @ViewBuilder
    private var searchSummary: some View {
        if !trimmedQuery.isEmpty {
            let found = matchedMeals
            let kcals = found.compactMap(\.kcal)
            HStack {
                Image(systemName: "magnifyingglass")
                Text(found.isEmpty ? "No meals match “\(trimmedQuery)”."
                     : "\(found.count) meals match “\(trimmedQuery)”"
                        + (kcals.isEmpty ? "" : " · avg \(kcals.reduce(0, +) / kcals.count) kcal"))
            }
            .font(.subheadline)
            .foregroundStyle(Theme.orangeLight)
            .listRowBackground(Theme.background)
        }
    }

    private var list: some View {
        List {
            searchSummary
            ForEach(sections) { section in
                Section {
                    if !collapsed.contains(section.id) {
                        ForEach(section.items) { d in
                            DietDayRow(day: d, health: activity.day(d.date), water: d.record?.waterMl)
                                .listRowBackground(Theme.background)
                                .listRowInsets(EdgeInsets(top: 6, leading: 8, bottom: 6, trailing: 8))
                                .listRowSeparatorTint(Theme.gridLine)
                        }
                    }
                } header: {
                    Button {
                        withAnimation {
                            if collapsed.contains(section.id) { collapsed.remove(section.id) }
                            else { collapsed.insert(section.id) }
                        }
                    } label: {
                        HStack {
                            Text(section.title)
                            Text("· \(section.items.count) days")
                                .foregroundStyle(Theme.secondaryText)
                            Spacer()
                            if !section.kcalDays.isEmpty {
                                let avg = section.kcalDays.reduce(0) { $0 + $1.kcal } / section.kcalDays.count
                                Text("avg \(avg) kcal").foregroundStyle(Theme.orangeLight)
                            }
                            Image(systemName: collapsed.contains(section.id) ? "chevron.right" : "chevron.down")
                        }
                        .font(.subheadline)
                        .foregroundStyle(Theme.primaryText)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 6)
                        .frame(maxWidth: .infinity)
                        .background(Theme.cellHeader)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .listRowInsets(EdgeInsets())
                }
            }
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .noTopScrollBlur()
        .readableWidth(900)
    }
}

private struct DietDayRow: View {
    let day: DietDayListItem
    /// Exercise data from Health that day.
    let health: ActivityStore.Day?
    let water: Int?

    var body: some View {
        HStack(alignment: .center, spacing: 10) {
            CalendarBadge(date: day.date)

            VStack(alignment: .leading, spacing: 4) {
                HStack(alignment: .firstTextBaseline, spacing: 4) {
                    Text(day.hasKcal ? "\(day.kcal)" : "–")
                        .font(.title3)
                        .foregroundStyle(Theme.weightLine)
                    Text("kcal").font(.subheadline).foregroundStyle(Theme.weightLine)
                }
                Text(day.meals.map(\.food).filter { !$0.isEmpty }.joined(separator: " · "))
                    .font(.caption)
                    .foregroundStyle(Theme.secondaryText)
                    .lineLimit(2)
            }
            .foregroundStyle(Theme.primaryText)

            Spacer(minLength: 4)

            VStack(alignment: .trailing, spacing: 4) {
                HStack(spacing: 6) {
                    if let m = day.record?.mood.flatMap(Mood.init(rawValue:)) {
                        Image(systemName: m.symbol).foregroundStyle(m.color)
                    }
                    Text("\(day.meals.count) meals")
                }
                HStack(spacing: 4) {
                    Circle().fill(Hunger.color(Int(day.avgHunger.rounded()))).frame(width: 8, height: 8)
                    Text(String(format: "hunger %.1f", day.avgHunger))
                        .font(.caption2).foregroundStyle(Theme.secondaryText)
                }
                if let h = health, h.activeKcal > 0 {
                    Label("\(Int(h.activeKcal.rounded())) kcal burned", systemImage: "flame")
                        .font(.caption2).foregroundStyle(Theme.normal)
                }
                if let h = health, h.steps > 0 {
                    Label("\(Int(h.steps.rounded()).formatted()) steps", systemImage: "figure.walk")
                        .font(.caption2).foregroundStyle(Theme.normal)
                }
                if let water, water > 0 {
                    Label("\(water.formatted()) ml", systemImage: "drop")
                        .font(.caption2).foregroundStyle(.cyan)
                }
                if let min = day.record?.exerciseMinutes, min > 0 {
                    Label("\(min) min", systemImage: "figure.run")
                        .font(.caption2).foregroundStyle(Theme.normal)
                }
            }
            .font(.subheadline)
            .foregroundStyle(Theme.primaryText)
        }
    }
}

typealias DietDayListItem = DietHistoryList.DayItem
