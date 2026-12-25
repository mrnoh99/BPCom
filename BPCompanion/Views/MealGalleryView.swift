import SwiftUI
import SwiftData

/// All meal photos in one grid, newest first, grouped by month. Tap a photo for the meal.
struct MealGalleryView: View {
    @Query(sort: \MealEntry.date, order: .reverse) private var meals: [MealEntry]
    @Environment(\.dismiss) private var dismiss
    @State private var selected: MealEntry?

    private struct Month: Identifiable {
        let id: String
        let title: String
        let meals: [MealEntry]
    }

    private var months: [Month] {
        let cal = Calendar.current
        var order: [String] = []
        var groups: [String: [MealEntry]] = [:]
        var titles: [String: String] = [:]
        for m in meals where m.photo != nil {
            let c = cal.dateComponents([.year, .month], from: m.date)
            let key = String(format: "%04d-%02d", c.year ?? 0, c.month ?? 0)
            if groups[key] == nil { order.append(key); titles[key] = Fmt.month(m.date) }
            groups[key, default: []].append(m)
        }
        return order.map { Month(id: $0, title: titles[$0] ?? $0, meals: groups[$0] ?? []) }
    }

    private let columns = [GridItem(.adaptive(minimum: 100), spacing: 4)]

    var body: some View {
        NavigationStack {
            ScrollView {
                if months.isEmpty {
                    ContentUnavailableView("No Photos",
                                           systemImage: "photo.on.rectangle",
                                           description: Text("Meals saved with a photo appear here."))
                        .padding(.top, 60)
                } else {
                    LazyVStack(alignment: .leading, spacing: 14, pinnedViews: .sectionHeaders) {
                        ForEach(months) { month in
                            Section {
                                LazyVGrid(columns: columns, spacing: 4) {
                                    ForEach(month.meals) { m in
                                        Button { selected = m } label: { thumbnail(m) }
                                            .buttonStyle(.plain)
                                    }
                                }
                                .padding(.horizontal, 4)
                            } header: {
                                Text("\(month.title) · \(month.meals.count)")
                                    .font(.subheadline)
                                    .foregroundStyle(Theme.primaryText)
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 6)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .background(Theme.cellHeader)
                            }
                        }
                    }
                    .readableWidth(900)
                }
            }
            .background(Theme.background)
            .navigationTitle("Meal Photos")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
            }
            .orangeNavigationBar()
            .sheet(item: $selected) { m in
                MealEntryView(day: Calendar.current.startOfDay(for: m.date), editing: m, previous: nil, onDelete: nil)
            }
        }
    }

    private func thumbnail(_ m: MealEntry) -> some View {
        ZStack(alignment: .bottomLeading) {
            if let data = m.photo, let ui = UIImage(data: data) {
                Image(uiImage: ui)
                    .resizable()
                    .scaledToFill()
                    .frame(minWidth: 0, maxWidth: .infinity)
                    .aspectRatio(1, contentMode: .fit)
                    .clipped()
            }
            LinearGradient(colors: [.clear, .black.opacity(0.7)], startPoint: .center, endPoint: .bottom)
            VStack(alignment: .leading, spacing: 1) {
                Text(m.food).font(.caption2.weight(.semibold)).lineLimit(1)
                Text(Fmt.dateTime(m.date) + (m.kcal.map { " · \($0) kcal" } ?? ""))
                    .font(.system(size: 9)).lineLimit(1)
            }
            .foregroundStyle(.white)
            .padding(4)
        }
        .aspectRatio(1, contentMode: .fit)
        .clipShape(RoundedRectangle(cornerRadius: 6))
    }
}
