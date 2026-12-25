import SwiftUI
import SwiftData
import PhotosUI

/// Diet tab: the paper food diary on the phone. For each day — the meals (time, place,
/// kind of food, amount, hunger), mood, exercise and symptoms/questions. Each meal is
/// added on its own with the Add Meal button right under the date.
struct DietView: View {
    @Environment(\.modelContext) private var context
    @Query(sort: \MealEntry.date) private var allMeals: [MealEntry]
    @Query private var allDays: [DietDay]
    @ObservedObject private var bodyStore = BodyStore.shared
    @ObservedObject private var activity = ActivityStore.shared

    @State private var day = Calendar.current.startOfDay(for: .now)
    @State private var showAdd = false
    @State private var editing: MealEntry?
    @State private var deleting: MealEntry?
    @State private var lastDeleted: MealSnapshot?
    @State private var undoTask: Task<Void, Never>?

    // Local copies of the day's text so typing never fights the database refresh.
    @State private var exerciseTypeText = ""
    @State private var exerciseMinutesText = ""
    @State private var showGallery = false
    @State private var notesText = ""
    @State private var kcalGoalText = ""
    @AppStorage(SettingsKey.dailyKcalGoal) private var kcalGoal = 0

    private var cal: Calendar { .current }
    private var isToday: Bool { cal.isDateInToday(day) }

    private var meals: [MealEntry] {
        allMeals.filter { cal.isDate($0.date, inSameDayAs: day) }
    }

    private var totalKcal: Int { DietMath.totalKcal(meals) }

    private var record: DietDay? {
        allDays.first { cal.isDate($0.day, inSameDayAs: day) }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 0) {
                    dateHeader
                    Theme.separator.frame(height: 4)

                    mealsSection
                    Theme.separator.frame(height: 4)

                    moodSection
                    Theme.separator.frame(height: 4)

                    exerciseSection
                    Theme.separator.frame(height: 4)

                    waterSection
                    Theme.separator.frame(height: 4)

                    notesSection

                    kcalGoalSection

                    goalSection
                }
                .readableWidth()
                .padding(.bottom, 24)
            }
            .scrollDismissesKeyboard(.interactively)
            .safeAreaInset(edge: .bottom) { if lastDeleted != nil { undoBanner } }
            .background(Theme.background)
            .navigationTitle("Diet")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button { showGallery = true } label: {
                        Image(systemName: "photo.on.rectangle").font(.title3)
                    }
                    .accessibilityLabel("Meal photos")
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button { showAdd = true } label: {
                        Image(systemName: "plus.circle").font(.title2)
                    }
                    .accessibilityLabel("Add Meal")
                }
            }
            .orangeNavigationBar()
            .sheet(isPresented: $showGallery) { MealGalleryView() }
            .sheet(isPresented: $showAdd) {
                MealEntryView(day: day, editing: nil, previous: meals.last, onDelete: nil)
            }
            .sheet(item: $editing) { m in
                MealEntryView(day: day, editing: m, previous: nil, onDelete: deleteMeal)
            }
            .confirmationDialog("Delete this meal?", isPresented: Binding(
                get: { deleting != nil }, set: { if !$0 { deleting = nil } }), titleVisibility: .visible) {
                Button("Delete", role: .destructive) {
                    if let m = deleting { deleteMeal(m) }
                    deleting = nil
                }
            }
            .task { await bodyStore.refresh(); await activity.refresh() }
            .onAppear { loadDrafts() }
            .onChange(of: day) { _, _ in loadDrafts() }
            .onChange(of: allDays.count) { _, _ in loadDrafts() }
            .onChange(of: exerciseTypeText) { _, v in
                if (record?.exerciseType ?? "") != v { ensureRecord().exerciseType = v }
            }
            .onChange(of: exerciseMinutesText) { _, v in
                let minutes = Int(v.filter(\.isNumber))
                if record?.exerciseMinutes != minutes { ensureRecord().exerciseMinutes = minutes }
            }
            .onChange(of: notesText) { _, v in
                if (record?.notes ?? "") != v { ensureRecord().notes = v }
            }
        }
    }

    // MARK: Date

    private var dateHeader: some View {
        VStack(spacing: 4) {
            HStack {
                arrow("chevron.left", enabled: true) { shift(-1) }
                Spacer()
                VStack(spacing: 2) {
                    Text(day.formatted(.dateTime.year().month().day()))
                        .font(.title3)
                        .foregroundStyle(.white)
                    Text(day.formatted(.dateTime.weekday(.wide)))
                        .font(.subheadline)
                        .foregroundStyle(Theme.label)
                }
                Spacer()
                arrow("chevron.right", enabled: !isToday) { shift(1) }
            }
            if !isToday {
                Button {
                    withAnimation { day = cal.startOfDay(for: .now) }
                } label: {
                    Label("Today", systemImage: "arrow.uturn.forward")
                        .font(.caption.weight(.semibold))
                        .padding(.horizontal, 12)
                        .padding(.vertical, 4)
                        .background(Capsule().fill(Theme.orange))
                        .foregroundStyle(.white)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.vertical, 8)
        .background(Theme.background)
    }

    private func arrow(_ name: String, enabled: Bool, _ action: @escaping () -> Void) -> some View {
        Button { withAnimation { action() } } label: {
            Image(systemName: name).font(.title2).frame(width: 44, height: 44)
        }
        .foregroundStyle(enabled ? Color.white.opacity(0.85) : Color.white.opacity(0.25))
        .disabled(!enabled)
    }

    private func shift(_ days: Int) {
        guard let d = cal.date(byAdding: .day, value: days, to: day) else { return }
        day = min(d, cal.startOfDay(for: .now))
    }

    // MARK: Meals

    private var mealsSection: some View {
        VStack(spacing: 0) {
            Button { showAdd = true } label: {
                Label("Add Meal", systemImage: "plus.circle.fill")
                    .font(.headline)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 12)
                    .background(Theme.orange, in: RoundedRectangle(cornerRadius: 10))
                    .foregroundStyle(.white)
            }
            .buttonStyle(.plain)
            .padding(12)

            if meals.isEmpty {
                Text("No meals recorded for this day.")
                    .foregroundStyle(Theme.secondaryText)
                    .padding(.bottom, 16)
            } else {
                VStack(spacing: 1) {
                    if totalKcal > 0 || kcalGoal > 0 {
                        totalRow
                    }
                    ForEach(meals) { m in
                        HStack(spacing: 0) {
                            Button { editing = m } label: { mealRow(m) }
                                .buttonStyle(.plain)
                                .contextMenu {
                                    Button { copyMeal(m, toToday: true) } label: {
                                        Label("Copy to Today", systemImage: "doc.on.doc")
                                    }
                                    if !isToday {
                                        Button { copyMeal(m, toToday: false) } label: {
                                            Label("Copy to This Day", systemImage: "doc.on.doc.fill")
                                        }
                                    }
                                    Button { addFavorite(m) } label: {
                                        Label("Add to Favorites", systemImage: "star")
                                    }
                                    Button(role: .destructive) { deleting = m } label: {
                                        Label("Delete", systemImage: "trash")
                                    }
                                }
                            Button { deleting = m } label: {
                                Image(systemName: "trash")
                                    .foregroundStyle(Theme.high)
                                    .frame(width: 44)
                                    .frame(maxHeight: .infinity)
                            }
                            .buttonStyle(.plain)
                            .background(Theme.cell)
                            .accessibilityLabel("Delete Meal")
                        }
                    }
                }
                .background(Theme.gridLine)
            }
        }
    }

    private var totalRow: some View {
        HStack {
            Text("Total").foregroundStyle(Theme.label)
            Spacer()
            if kcalGoal > 0 {
                let left = kcalGoal - totalKcal
                Text("\(totalKcal) / \(kcalGoal) kcal").fontWeight(.semibold).foregroundStyle(Theme.orangeLight)
                Text(left >= 0 ? "· \(left) left" : "· \(-left) over")
                    .foregroundStyle(left >= 0 ? Theme.normal : Theme.high)
            } else {
                Text("\(totalKcal) kcal").fontWeight(.semibold).foregroundStyle(Theme.orangeLight)
            }
        }
        .font(.subheadline)
        .padding(.horizontal, 12).padding(.vertical, 8)
        .background(Theme.cellHeader)
    }

    private func copyMeal(_ m: MealEntry, toToday: Bool) {
        let target = toToday ? Date.now : (cal.date(bySettingHour: cal.component(.hour, from: m.date),
                                                    minute: cal.component(.minute, from: m.date),
                                                    second: 0, of: day) ?? day)
        context.insert(MealEntry(date: target, place: m.place, food: m.food, amount: m.amount,
                                 hunger: m.hunger, kcal: m.kcal, carbsG: m.carbsG, proteinG: m.proteinG,
                                 fatG: m.fatG, sodiumMg: m.sodiumMg, portionPercent: m.portionPercent,
                                 count: m.count, photo: m.photo))
        try? context.save()
    }

    private func addFavorite(_ m: MealEntry) {
        let key = m.food.trimmingCharacters(in: .whitespaces).lowercased()
        guard !key.isEmpty else { return }
        let existing = (try? context.fetch(FetchDescriptor<FavoriteMeal>())) ?? []
        guard !existing.contains(where: { $0.food.lowercased() == key }) else { return }
        context.insert(FavoriteMeal(food: m.food, amount: m.amount, place: m.place, kcal: m.whole(m.kcal),
                                    carbsG: m.whole(m.carbsG), proteinG: m.whole(m.proteinG),
                                    fatG: m.whole(m.fatG), sodiumMg: m.whole(m.sodiumMg)))
        try? context.save()
    }

    /// Everything needed to bring a deleted meal back.
    struct MealSnapshot {
        let date: Date
        let place, food, amount: String
        let hunger: Int
        let kcal, carbsG, proteinG, fatG, sodiumMg, portionPercent, count: Int?
        let photo: Data?
        let id: UUID

        init(_ m: MealEntry) {
            date = m.date; place = m.place; food = m.food; amount = m.amount; hunger = m.hunger
            kcal = m.kcal; carbsG = m.carbsG; proteinG = m.proteinG; fatG = m.fatG; sodiumMg = m.sodiumMg
            portionPercent = m.portionPercent; count = m.count
            photo = m.photo; id = m.id
        }

        func makeMeal() -> MealEntry {
            let m = MealEntry(date: date, place: place, food: food, amount: amount, hunger: hunger, kcal: kcal,
                              carbsG: carbsG, proteinG: proteinG, fatG: fatG, sodiumMg: sodiumMg,
                              portionPercent: portionPercent, count: count, photo: photo)
            m.id = id
            return m
        }
    }

    /// Deletes a meal and offers Undo for a few seconds.
    private func deleteMeal(_ m: MealEntry) {
        let snapshot = MealSnapshot(m)
        context.delete(m)
        try? context.save()
        withAnimation { lastDeleted = snapshot }
        undoTask?.cancel()
        undoTask = Task {
            try? await Task.sleep(for: .seconds(8))
            if !Task.isCancelled { withAnimation { lastDeleted = nil } }
        }
    }

    private func undoDelete() {
        guard let snapshot = lastDeleted else { return }
        context.insert(snapshot.makeMeal())
        try? context.save()
        undoTask?.cancel()
        withAnimation { lastDeleted = nil }
    }

    private var undoBanner: some View {
        HStack {
            Text("Meal deleted").foregroundStyle(.white)
            Spacer()
            Button("Undo") { undoDelete() }.fontWeight(.semibold).foregroundStyle(Theme.orangeLight)
        }
        .padding(.horizontal, 16).padding(.vertical, 12)
        .background(Color.black.opacity(0.9), in: RoundedRectangle(cornerRadius: 12))
        .padding(.horizontal, 16).padding(.bottom, 8)
        .transition(.move(edge: .bottom).combined(with: .opacity))
    }

    private func mealRow(_ m: MealEntry) -> some View {
        HStack(alignment: .top, spacing: 10) {
            if let data = m.photo, let ui = UIImage(data: data) {
                Image(uiImage: ui)
                    .resizable()
                    .scaledToFill()
                    .frame(width: 56, height: 56)
                    .clipShape(RoundedRectangle(cornerRadius: 8))
            }
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text(Fmt.time(m.date)).fontWeight(.semibold).foregroundStyle(Theme.orangeLight)
                    if !m.place.isEmpty {
                        Text("· \(m.place)").foregroundStyle(Theme.secondaryText)
                    }
                }
                .font(.caption)
                Text(m.food)
                    .font(.subheadline.weight(.medium))
                    .frame(maxWidth: .infinity, alignment: .leading)
                let detail = [m.amount, m.count.map { "× \($0)" } ?? "", m.portionPercent.map { "\($0)% eaten" } ?? "", m.kcal.map { "\($0) kcal" } ?? "", m.sodiumMg.map { "Na \($0) mg" } ?? ""].filter { !$0.isEmpty }.joined(separator: " · ")
                if !detail.isEmpty {
                    Text(detail).font(.caption).foregroundStyle(Theme.secondaryText)
                }
            }
            Text("\(m.hunger)")
                .font(.caption.weight(.bold))
                .foregroundStyle(.white)
                .frame(width: 26, height: 26)
                .background(Circle().fill(Hunger.color(m.hunger)))
        }
        .foregroundStyle(Theme.primaryText)
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.cell)
        .contentShape(Rectangle())
    }

    // MARK: Mood

    private var moodSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            SectionTitle("MOOD")
            HStack(spacing: 8) {
                ForEach(Mood.allCases, id: \.self) { m in
                    let selected = record?.mood == m.rawValue
                    Button {
                        ensureRecord().mood = selected ? nil : m.rawValue
                    } label: {
                        VStack(spacing: 4) {
                            Image(systemName: m.symbol).font(.title3)
                            Text(m.title).font(.caption)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 10)
                        .background(selected ? m.color : Theme.cell, in: RoundedRectangle(cornerRadius: 8))
                        .foregroundStyle(selected ? Color.white : Theme.primaryText)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 12)
            .padding(.bottom, 12)
        }
    }

    // MARK: Exercise

    private var exerciseSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            SectionTitle("EXERCISE")
            HStack(spacing: 10) {
                TextField("Type (walking, cycling …)", text: $exerciseTypeText)
                    .textFieldStyle(.roundedBorder)
                TextField("Min", text: $exerciseMinutesText)
                    .keyboardType(.numberPad)
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 80)
                Text("min").foregroundStyle(Theme.secondaryText)
            }
            .padding(.horizontal, 12)
            .padding(.bottom, activity.isEnabled ? 0 : 12)
            healthActivityLines
        }
    }

    /// Exercise calories, minutes, steps and resting energy recorded in Apple Health that day.
    @ViewBuilder
    private var healthActivityLines: some View {
        if activity.isEnabled {
            VStack(alignment: .leading, spacing: 6) {
                if let a = activity.day(day), a.totalKcal > 0 || a.exerciseMinutes > 0 || a.steps > 0 {
                    let active = Int(a.activeKcal.rounded())
                    let resting = Int(a.restingKcal.rounded())
                    let total = active + resting
                    let minutes = Int(a.exerciseMinutes.rounded())
                    HStack(spacing: 6) {
                        Image(systemName: "flame.fill").foregroundStyle(Theme.normal)
                        Text("\(active) kcal burned").fontWeight(.semibold)
                        Text("· \(minutes) min exercise · Health").foregroundStyle(Theme.secondaryText)
                    }
                    .font(.subheadline)
                    HStack(spacing: 14) {
                        if a.steps > 0 { Label("\(Int(a.steps.rounded()).formatted()) steps", systemImage: "figure.walk") }
                        if a.restingHR > 0 { Label("resting \(Int(a.restingHR.rounded())) bpm", systemImage: "heart") }
                    }
                    .font(.footnote)
                    .foregroundStyle(Theme.secondaryText)
                    if resting > 0 {
                        Text("Resting \(resting) + active \(active) = \(total) kcal burned in total")
                            .font(.footnote).foregroundStyle(Theme.secondaryText)
                    }
                    if totalKcal > 0 {
                        let net = totalKcal - (resting > 0 ? total : active)
                        Text("Eaten \(totalKcal) − burned \(resting > 0 ? total : active) = \(net) kcal net")
                            .font(.footnote)
                            .foregroundStyle(net > 0 ? Theme.elevated : Theme.normal)
                    }
                    if minutes > 0, exerciseMinutesText.isEmpty {
                        Button("Use \(minutes) min from Health") { exerciseMinutesText = String(minutes) }
                            .font(.footnote)
                            .buttonStyle(.borderless)
                    }
                } else if activity.loaded {
                    Text("No exercise data from Health for this day. Allow Active Energy, Steps and the other items under Health › Sharing › BP Companion.")
                        .font(.caption)
                        .foregroundStyle(Theme.secondaryText)
                }
            }
            .padding(.horizontal, 12)
            .padding(.bottom, 12)
        }
    }

    // MARK: Water

    private static let cupMl = 250

    /// Water counter: one tap = one cup (250 ml). Goal from Settings-free default 2,000 ml.
    private var waterSection: some View {
        let ml = record?.waterMl ?? 0
        return VStack(alignment: .leading, spacing: 8) {
            SectionTitle("WATER")
            HStack(spacing: 12) {
                Button {
                    let r = ensureRecord()
                    let v = max((r.waterMl ?? 0) - Self.cupMl, 0)
                    r.waterMl = v == 0 ? nil : v
                } label: { Image(systemName: "minus.circle").font(.title2) }
                .buttonStyle(.borderless)
                .disabled(ml == 0)
                VStack(alignment: .leading, spacing: 2) {
                    Text("\(ml.formatted()) ml")
                        .font(.title3.weight(.semibold))
                        .monospacedDigit()
                    Text("\(String(format: "%.1f", Double(ml) / Double(Self.cupMl))) cups · goal \(Self.waterGoalMl.formatted()) ml")
                        .font(.caption).foregroundStyle(Theme.secondaryText)
                }
                Spacer()
                Button {
                    let r = ensureRecord()
                    r.waterMl = (r.waterMl ?? 0) + Self.cupMl
                } label: { Label("1 cup", systemImage: "plus.circle.fill") }
                .buttonStyle(.borderedProminent)
                .tint(Theme.orange)
            }
            ProgressView(value: min(Double(ml) / Double(Self.waterGoalMl), 1))
                .tint(ml >= Self.waterGoalMl ? Theme.normal : Theme.orange)
        }
        .padding(.horizontal, 12)
        .padding(.bottom, 12)
    }

    private static let waterGoalMl = 2000

    // MARK: Symptoms / questions

    private var notesSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            SectionTitle("SYMPTOMS / QUESTIONS")
            TextEditor(text: $notesText)
                .scrollContentBackground(.hidden)
                .frame(minHeight: 100)
                .padding(8)
                .background(Theme.cell, in: RoundedRectangle(cornerRadius: 8))
                .padding(.horizontal, 12)
                .padding(.bottom, 12)
        }
    }

    // MARK: Calorie goal

    private var kcalGoalSection: some View {
        VStack(alignment: .leading, spacing: 0) {
            Theme.separator.frame(height: 4)
            SectionTitle("DAILY CALORIE GOAL")
            HStack {
                TextField("Off", text: $kcalGoalText)
                    .keyboardType(.numberPad)
                    .multilineTextAlignment(.trailing)
                Text("kcal / day").foregroundStyle(Theme.secondaryText)
            }
            .padding(12)
            .background(Theme.cell)
            .onChange(of: kcalGoalText) { _, v in
                let n = Int(v.filter(\.isNumber)) ?? 0
                if n != kcalGoal { kcalGoal = n }
            }
        }
    }

    // MARK: Weight goal

    /// Standard weight = (height cm − 100) × 0.9. If that is more than 10 % below the current
    /// weight, the first goal is just 10 % off the current weight (a gentler first step).
    @ViewBuilder
    private var goalSection: some View {
        if let h = bodyStore.latestHeight()?.value, h > 110,
           let w = bodyStore.latest(.weight)?.value, w > 0 {
            let standard = (h - 100) * 0.9
            let excess = w - standard
            let firstGoal = excess > w * 0.1 ? w * 0.9 : standard
            VStack(alignment: .leading, spacing: 0) {
                Theme.separator.frame(height: 4)
                SectionTitle("WEIGHT GOAL")
                VStack(spacing: 1) {
                    goalRow("STANDARD WEIGHT", String(format: "%.1f kg", standard))
                    goalRow("CURRENT", String(format: "%.1f kg", w))
                    if excess > 0 {
                        goalRow("FIRST GOAL", String(format: "%.1f kg", firstGoal))
                        goalRow("TO LOSE", String(format: "%.1f kg", w - firstGoal))
                    } else {
                        goalRow("STATUS", "At or below standard")
                    }
                }
                .background(Theme.gridLine)
            }
        }
    }

    private func goalRow(_ label: String, _ value: String) -> some View {
        HStack(spacing: 6) {
            Text(label)
                .foregroundStyle(Theme.label)
                .frame(maxWidth: .infinity, alignment: .trailing)
            Text(value)
                .foregroundStyle(Theme.primaryText)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .font(.body)
        .lineLimit(1)
        .minimumScaleFactor(0.7)
        .padding(.vertical, 14)
        .padding(.horizontal, 8)
        .background(Theme.cell)
    }

    // MARK: Data

    /// The day's record, created on the first edit.
    private func ensureRecord() -> DietDay {
        let start = cal.startOfDay(for: day)
        var descriptor = FetchDescriptor<DietDay>(predicate: #Predicate { $0.day == start })
        descriptor.fetchLimit = 1
        if let found = try? context.fetch(descriptor).first { return found }
        let r = DietDay(day: start)
        context.insert(r)
        return r
    }

    private func loadDrafts() {
        exerciseTypeText = record?.exerciseType ?? ""
        exerciseMinutesText = record?.exerciseMinutes.map(String.init) ?? ""
        notesText = record?.notes ?? ""
        kcalGoalText = kcalGoal > 0 ? String(kcalGoal) : ""
    }
}

// MARK: - Add / edit one meal

struct MealEntryView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context

    private let editing: MealEntry?

    @State private var date: Date
    @State private var place: String
    @State private var food: String
    @State private var amount: String
    @State private var hunger: Int
    @State private var kcalText: String
    @State private var carbsText: String
    @State private var proteinText: String
    @State private var fatText: String
    @State private var sodiumText: String
    /// Percent of the food eaten; the calorie / nutrition fields hold the whole amount.
    @State private var portion: Int
    @State private var count: Int
    @Query(sort: \MealEntry.date, order: .reverse) private var history: [MealEntry]
    @Query(sort: \FavoriteMeal.created) private var favorites: [FavoriteMeal]
    @StateObject private var voice = VoiceDictation()
    @State private var foodBeforeVoice = ""
    @State private var aiFromText = false
    private let onDelete: ((MealEntry) -> Void)?
    @State private var confirmDelete = false

    // Photo: take or choose one, then read it (food kind, label text, barcode).
    @State private var photoData: Data?
    @State private var pickerItem: PhotosPickerItem?
    @State private var showCamera = false
    @State private var scanning = false
    @State private var scan: FoodScanResult?

    // Claude (AI) reading of the photo, started with the Analyze with AI button.
    @State private var aiJPEG: Data?
    @State private var aiBusy = false
    @State private var aiResult: AIFood?
    @State private var aiError: String?
    @State private var aiNote: String?
    @State private var confirmAI = false

    /// - Parameters:
    ///   - day: the diary day the meal belongs to.
    ///   - editing: meal to edit, or nil to add one.
    ///   - previous: the day's last meal, used to pre-fill the place for the next one.
    init(day: Date, editing: MealEntry?, previous: MealEntry?, onDelete: ((MealEntry) -> Void)? = nil) {
        self.editing = editing
        self.onDelete = onDelete
        let cal = Calendar.current
        let start: Date
        if let editing {
            start = editing.date
        } else if cal.isDateInToday(day) {
            start = .now
        } else {
            start = cal.date(bySettingHour: 12, minute: 0, second: 0, of: day) ?? day
        }
        _date = State(initialValue: start)
        _place = State(initialValue: editing?.place ?? previous?.place ?? "")
        _food = State(initialValue: editing?.food ?? "")
        _amount = State(initialValue: editing?.amount ?? "")
        _hunger = State(initialValue: editing?.hunger ?? 3)
        _portion = State(initialValue: editing?.portion ?? 100)
        _count = State(initialValue: editing?.quantity ?? 1)
        _kcalText = State(initialValue: editing.flatMap { $0.whole($0.kcal) }.map(String.init) ?? "")
        _carbsText = State(initialValue: editing.flatMap { $0.whole($0.carbsG) }.map(String.init) ?? "")
        _proteinText = State(initialValue: editing.flatMap { $0.whole($0.proteinG) }.map(String.init) ?? "")
        _fatText = State(initialValue: editing.flatMap { $0.whole($0.fatG) }.map(String.init) ?? "")
        _sodiumText = State(initialValue: editing.flatMap { $0.whole($0.sodiumMg) }.map(String.init) ?? "")
        _photoData = State(initialValue: editing?.photo)
    }

    var body: some View {
        NavigationStack {
            Form {
                photoSection
                if let aiResult { aiSuggestionSection(aiResult) }
                if let scan, !scanning { suggestionSection(scan) }
                Section {
                    DatePicker("Time", selection: $date, displayedComponents: [.date, .hourAndMinute])
                    placePicker
                    HStack {
                        TextField("Food (what you ate)", text: $food)
                        Button { toggleVoice() } label: {
                            Image(systemName: voice.isListening ? "mic.fill" : "mic")
                                .foregroundStyle(voice.isListening ? Theme.high : Theme.orange)
                                .symbolEffect(.pulse, isActive: voice.isListening)
                        }
                        .buttonStyle(.borderless)
                        .accessibilityLabel(voice.isListening ? "Stop dictation" : "Dictate meal")
                    }
                    if voice.isListening {
                        Text("Listening… say what you ate, e.g. “비빔밥 한 그릇”").font(.footnote).foregroundStyle(Theme.high)
                    }
                    if let e = voice.error { Text(e).font(.footnote).foregroundStyle(Theme.high) }
                    TextField("Amount (1 bowl, half …)", text: $amount)
                    countRow
                    portionRow
                    HStack {
                        TextField(portion == 100 && count == 1 ? "Calories" : (count > 1 ? "Calories (one item)" : "Calories (whole amount)"), text: $kcalText).keyboardType(.numberPad)
                        Text("kcal").foregroundStyle(.secondary)
                    }
                    if kcalText.isEmpty, let k = DietMath.lastKcal(for: food, in: history.filter { $0.id != editing?.id }) {
                        Button { kcalText = String(k) } label: {
                            Label("Same as last time: \(k) kcal", systemImage: "clock.arrow.circlepath")
                                .font(.subheadline)
                        }
                        .buttonStyle(.borderless)
                    }
                    DisclosureGroup("Nutrition (optional)") {
                        nutrientField("Carbohydrate", $carbsText, "g")
                        nutrientField("Protein", $proteinText, "g")
                        nutrientField("Fat", $fatText, "g")
                        nutrientField("Sodium", $sodiumText, "mg")
                    }
                    if !food.trimmingCharacters(in: .whitespaces).isEmpty {
                        Button { startAI(fromText: true) } label: {
                            Label(aiBusy ? "Asking AI…" : "Estimate calories & nutrition from the description",
                                  systemImage: "sparkles")
                                .font(.subheadline)
                        }
                        .buttonStyle(.borderless)
                        .disabled(aiBusy)
                        Button { saveFavorite() } label: {
                            Label(isFavorite ? "Saved in Favorites" : "Save as Favorite",
                                  systemImage: isFavorite ? "star.fill" : "star")
                                .font(.subheadline)
                        }
                        .buttonStyle(.borderless)
                        .disabled(isFavorite)
                    }
                    if aiFromText {
                        if aiBusy { HStack(spacing: 8) { ProgressView(); Text("The AI is working it out…").foregroundStyle(.secondary) } }
                        if let aiNote { Text(aiNote).font(.footnote).foregroundStyle(.secondary) }
                        if let aiError { Text(aiError).font(.footnote).foregroundStyle(Theme.high) }
                    }
                }
                if editing == nil { favoritesSection; recentSection }
                Section("Hunger") {
                    Picker("Hunger", selection: $hunger) {
                        ForEach(1...5, id: \.self) { Text("\($0)").tag($0) }
                    }
                    .pickerStyle(.segmented)
                    Text("\(hunger) · \(Hunger.label(hunger))")
                        .font(.subheadline)
                        .foregroundStyle(Hunger.color(hunger))
                }
                if editing != nil {
                    Section {
                        Button("Delete Meal", role: .destructive) { confirmDelete = true }
                    }
                }
            }
            .navigationTitle(editing == nil ? "Add Meal" : "Edit Meal")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save", action: save)
                        .fontWeight(.semibold)
                        .disabled(food.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
            .confirmationDialog("Send this to an AI service?", isPresented: $confirmAI, titleVisibility: .visible) {
                Button("Send") {
                    UserDefaults.standard.set(true, forKey: AIFoodAnalyzer.consentKey)
                    Task { await runAI() }
                }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text(aiFromText
                     ? "The food description you typed is sent over the internet to the AI service(s) you set up in Settings. Nothing else is sent."
                     : "The photo is sent over the internet to the AI service(s) you set up in Settings (Claude, ChatGPT, Gemini or Gateway) to identify the food. Nothing else is sent.")
            }
            .onChange(of: voice.transcript) { _, text in
                guard voice.isListening || !text.isEmpty, !text.isEmpty else { return }
                food = foodBeforeVoice.isEmpty ? text : foodBeforeVoice + ", " + text
            }
            .onDisappear { voice.stop() }
            .confirmationDialog("Delete this meal?", isPresented: $confirmDelete, titleVisibility: .visible) {
                Button("Delete", role: .destructive) {
                    if let editing {
                        if let onDelete { onDelete(editing) } else { context.delete(editing) }
                    }
                    dismiss()
                }
            }
        }
        .presentationDetents([.large])
        .fullScreenCover(isPresented: $showCamera) {
            CameraPicker { image in Task { await use(image) } }
                .ignoresSafeArea()
        }
        .onChange(of: pickerItem) { _, item in
            guard let item else { return }
            Task {
                if let data = try? await item.loadTransferable(type: Data.self),
                   let image = UIImage(data: data) {
                    await use(image)
                }
                pickerItem = nil
            }
        }
    }

    // MARK: Portion eaten

    private static func portionLabel(_ p: Int) -> String {
        switch p {
        case 25: return "¼"
        case 50: return "½"
        case 75: return "¾"
        case 100: return "All"
        default: return "\(p)%"
        }
    }

    /// How much of the photographed / listed food was eaten. Calories and nutrition are
    /// typed (or estimated by the AI) for the whole amount and saved for the eaten share.
    private var portionRow: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("Portion eaten")
                Spacer()
                Text("\(portion)%").foregroundStyle(Theme.orangeLight).monospacedDigit()
            }
            HStack(spacing: 8) {
                ForEach([25, 50, 75, 100], id: \.self) { p in
                    Button(Self.portionLabel(p)) { portion = p }
                        .buttonStyle(.bordered)
                        .tint(portion == p ? Theme.orange : .gray)
                }
                Spacer(minLength: 0)
                Stepper("Portion", value: $portion, in: 5...300, step: 5).labelsHidden()
            }
            if portion != 100 || count > 1, let line = eatenSummary {
                Text(line).font(.footnote).foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, 2)
    }

    /// Number of items: calories and nutrition typed for ONE item are multiplied by this.
    private var countRow: some View {
        VStack(alignment: .leading, spacing: 4) {
            Stepper(value: $count, in: 1...99) {
                HStack {
                    Text("Count")
                    Spacer()
                    Text("× \(count)").foregroundStyle(Theme.orangeLight).monospacedDigit()
                }
            }
            if count > 1 {
                Text("Enter calories and nutrition for one item; they are multiplied by \(count).")
                    .font(.footnote).foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, 2)
    }

    private var eatenSummary: String? {
        func part(_ text: String, _ unit: String, _ label: String) -> String? {
            guard let whole = Int(text.filter(\.isNumber)), let eaten = DietMath.eaten(whole, percent: portion * count) else { return nil }
            return count > 1 ? "\(label) \(eaten) \(unit) (\(whole) × \(count)\(portion == 100 ? "" : " × \(portion)%"))" : "\(label) \(eaten) of \(whole) \(unit)"
        }
        let parts = [part(kcalText, "kcal", "Eaten:"), part(sodiumText, "mg", "Na")].compactMap { $0 }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    // MARK: Recent foods

    /// Foods eaten before, newest first: one tap fills food, amount and calories.
    @ViewBuilder
    private var recentSection: some View {
        let recent = DietMath.recentFoods(history, limit: 10)
        if !recent.isEmpty {
            Section("Recent — tap to fill") {
                FlowLayout(spacing: 8) {
                    ForEach(recent, id: \.id) { m in
                        chip(m.food, "clock.arrow.circlepath") {
                            food = m.food
                            amount = m.amount
                            portion = 100
                            count = 1
                            kcalText = m.whole(m.kcal).map(String.init) ?? ""
                            carbsText = m.whole(m.carbsG).map(String.init) ?? ""
                            proteinText = m.whole(m.proteinG).map(String.init) ?? ""
                            fatText = m.whole(m.fatG).map(String.init) ?? ""
                            sodiumText = m.whole(m.sodiumMg).map(String.init) ?? ""
                        }
                    }
                }
                .padding(.vertical, 4)
            }
        }
    }

    // MARK: Photo

    private var photoSection: some View {
        Section("Photo") {
            if let data = photoData, let ui = UIImage(data: data) {
                Image(uiImage: ui)
                    .resizable()
                    .scaledToFit()
                    .frame(maxHeight: 180)
                    .frame(maxWidth: .infinity)
                    .clipShape(RoundedRectangle(cornerRadius: 8))
            }
            HStack {
                Button { showCamera = true } label: { Label("Take Photo", systemImage: "camera") }
                    .buttonStyle(.borderless)
                    .disabled(!CameraPicker.isAvailable)
                Spacer()
                PhotosPicker(selection: $pickerItem, matching: .images) {
                    Label("Choose Photo", systemImage: "photo")
                }
                .buttonStyle(.borderless)
            }
            if photoData != nil {
                Button { startAI(fromText: false) } label: {
                    Label(aiBusy && !aiFromText ? "Asking AI…" : "Analyze with AI", systemImage: "sparkles")
                }
                .buttonStyle(.borderless)
                .disabled(aiBusy)
                if !aiFromText {
                    if aiBusy { HStack(spacing: 8) { ProgressView(); Text("The AI is looking at the photo…").foregroundStyle(.secondary) } }
                    if let aiNote { Text(aiNote).font(.footnote).foregroundStyle(.secondary) }
                    if let aiError { Text(aiError).font(.footnote).foregroundStyle(Theme.high) }
                }

                Button("Remove Photo", role: .destructive) {
                    photoData = nil; aiJPEG = nil; scan = nil; aiResult = nil; aiError = nil; aiNote = nil
                }
                .buttonStyle(.borderless)
            }
            if scanning {
                HStack(spacing: 8) {
                    ProgressView()
                    Text("Reading the photo…").foregroundStyle(.secondary)
                }
            }
        }
    }

    /// What the AI recognised, as chips to tap.
    @ViewBuilder
    private func aiSuggestionSection(_ r: AIFood) -> some View {
        Section("AI result — tap to add") {
            if r.isEmpty {
                Text("The AI found no food.").foregroundStyle(.secondary)
            } else {
                FlowLayout(spacing: 8) {
                    if !r.food.isEmpty { chip(r.food, "sparkles") { addFood(r.food) } }
                    if !r.brand.isEmpty { chip(r.brand, "tag") { addFood(r.brand) } }
                    if !r.amount.isEmpty { chip(r.amount, "scalemass") { amount = r.amount } }
                    if r.kcal > 0 {
                        chip("≈ \(r.kcal) kcal", "flame") { kcalText = String(r.kcal) }
                    }
                    if r.hasNutrition {
                        chip(nutritionSummary(r), "chart.pie") {
                            carbsText = r.carbs > 0 ? String(r.carbs) : carbsText
                            proteinText = r.protein > 0 ? String(r.protein) : proteinText
                            fatText = r.fat > 0 ? String(r.fat) : fatText
                            sodiumText = r.sodium > 0 ? String(r.sodium) : sodiumText
                        }
                    }
                }
                .padding(.vertical, 4)
            }
        }
    }

    private func startAI(fromText: Bool) {
        aiError = nil
        aiFromText = fromText
        guard AIProviderChain.hasAnyConfiguredProvider() else {
            aiError = AIError.noKey.localizedDescription
            return
        }
        if UserDefaults.standard.bool(forKey: AIFoodAnalyzer.consentKey) {
            Task { await runAI() }
        } else {
            confirmAI = true
        }
    }

    /// Sends the photo (or the typed description) to the AI chain and fills the empty fields
    /// with what it found.
    private func runAI() async {
        let description = food.trimmingCharacters(in: .whitespaces)
        let photo = aiJPEG ?? photoData
        if aiFromText { guard !description.isEmpty else { return } } else { guard photo != nil else { return } }
        aiBusy = true
        aiError = nil
        defer { aiBusy = false }
        do {
            let (r, provider, isFallback) = aiFromText
                ? try await AIFoodAnalyzer.analyze(description: description)
                : try await AIFoodAnalyzer.analyze(jpeg: photo!, hint: description)
            if r.isEmpty {
                aiResult = nil
                aiNote = nil
                aiError = aiFromText
                    ? "The AI could not make out a meal from this description. Add more detail (dish names, amounts) and try again."
                    : "The AI could not recognise any food in this photo. Retake it closer and brighter, or type what it is in Food (the AI then uses it as a hint) and tap Analyze with AI again — or just fill in the fields yourself."
                return
            }
            aiResult = r
            aiNote = isFallback ? "Answered by \(provider.shortName) (backup)" : "Read by \(provider.shortName)"
            if !aiFromText, food.trimmingCharacters(in: .whitespaces).isEmpty {
                addFood([r.brand, r.food].filter { !$0.isEmpty }.joined(separator: " · "))
            }
            if amount.trimmingCharacters(in: .whitespaces).isEmpty { amount = r.amount }
            if kcalText.isEmpty, r.kcal > 0 { kcalText = String(r.kcal) }
            if carbsText.isEmpty, r.carbs > 0 { carbsText = String(r.carbs) }
            if proteinText.isEmpty, r.protein > 0 { proteinText = String(r.protein) }
            if fatText.isEmpty, r.fat > 0 { fatText = String(r.fat) }
            if sodiumText.isEmpty, r.sodium > 0 { sodiumText = String(r.sodium) }
        } catch {
            aiError = error.localizedDescription
        }
    }

    private func nutritionSummary(_ r: AIFood) -> String {
        [r.carbs > 0 ? "C \(r.carbs)g" : nil, r.protein > 0 ? "P \(r.protein)g" : nil,
         r.fat > 0 ? "F \(r.fat)g" : nil, r.sodium > 0 ? "Na \(r.sodium)mg" : nil]
            .compactMap { $0 }.joined(separator: " · ")
    }

    private func nutrientField(_ title: String, _ text: Binding<String>, _ unit: String) -> some View {
        HStack {
            Text(title)
            TextField("–", text: text).keyboardType(.numberPad).multilineTextAlignment(.trailing)
            Text(unit).foregroundStyle(.secondary)
        }
    }

    private func toggleVoice() {
        if voice.isListening {
            voice.stop()
        } else {
            foodBeforeVoice = food.trimmingCharacters(in: .whitespaces)
            voice.toggle()
        }
    }

    // MARK: Favorites

    private var isFavorite: Bool {
        let key = food.trimmingCharacters(in: .whitespaces).lowercased()
        return favorites.contains { $0.food.lowercased() == key }
    }

    private func saveFavorite() {
        let f = food.trimmingCharacters(in: .whitespaces)
        guard !f.isEmpty, !isFavorite else { return }
        context.insert(FavoriteMeal(food: f, amount: amount.trimmingCharacters(in: .whitespaces),
                                    place: place.trimmingCharacters(in: .whitespaces),
                                    kcal: Int(kcalText.filter(\.isNumber)),
                                    carbsG: Int(carbsText.filter(\.isNumber)),
                                    proteinG: Int(proteinText.filter(\.isNumber)),
                                    fatG: Int(fatText.filter(\.isNumber)),
                                    sodiumMg: Int(sodiumText.filter(\.isNumber))))
        try? context.save()
    }

    private func apply(_ f: FavoriteMeal) {
        food = f.food
        amount = f.amount
        if !f.place.isEmpty, place.trimmingCharacters(in: .whitespaces).isEmpty { place = f.place }
        portion = 100
        count = 1
        kcalText = f.kcal.map(String.init) ?? ""
        carbsText = f.carbsG.map(String.init) ?? ""
        proteinText = f.proteinG.map(String.init) ?? ""
        fatText = f.fatG.map(String.init) ?? ""
        sodiumText = f.sodiumMg.map(String.init) ?? ""
    }

    @ViewBuilder
    private var favoritesSection: some View {
        if !favorites.isEmpty {
            Section("Favorites — tap to fill, hold to remove") {
                FlowLayout(spacing: 8) {
                    ForEach(favorites, id: \.id) { f in
                        chip(f.food, "star.fill") { apply(f) }
                            .contextMenu {
                                Button(role: .destructive) {
                                    context.delete(f)
                                    try? context.save()
                                } label: { Label("Remove from Favorites", systemImage: "star.slash") }
                            }
                    }
                }
                .padding(.vertical, 4)
            }
        }
    }

    /// Chips to tap: product from the barcode, food kinds, text read from the label.
    @ViewBuilder
    private func suggestionSection(_ s: FoodScanResult) -> some View {
        Section("Tap to add") {
            if s.isEmpty {
                Text("Nothing recognised. Type it in, or try a closer photo of the label.")
                    .foregroundStyle(.secondary)
            } else {
                FlowLayout(spacing: 8) {
                    if let p = s.product {
                        chip([p.brand, p.name].filter { !$0.isEmpty }.joined(separator: " "), "barcode.viewfinder") {
                            addFood([p.brand, p.name].filter { !$0.isEmpty }.joined(separator: " "))
                        }
                        if !p.quantity.isEmpty {
                            chip(p.quantity, "scalemass") { amount = p.quantity }
                        }
                    }
                    ForEach(s.foods, id: \.self) { f in chip(f, "fork.knife") { addFood(f) } }
                    ForEach(s.texts, id: \.self) { t in chip(t, "text.viewfinder") { addFood(t) } }
                }
                .padding(.vertical, 4)
            }
        }
    }

    private static let presetPlaces: [(name: String, symbol: String)] = [
        ("Home", "house"), ("Office", "building.2"), ("Restaurant", "fork.knife")]

    /// Home / Office / Restaurant in one tap, places typed before, and a free-text field.
    private var placePicker: some View {
        let current = place.trimmingCharacters(in: .whitespaces)
        let presetNames = Set(Self.presetPlaces.map { $0.name.lowercased() })
        var seen = Set<String>()
        let custom = history.map { $0.place.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty && !presetNames.contains($0.lowercased()) && seen.insert($0.lowercased()).inserted }
            .prefix(4)
        return VStack(alignment: .leading, spacing: 8) {
            FlowLayout(spacing: 8) {
                ForEach(Self.presetPlaces, id: \.name) { p in
                    placeChip(p.name, p.symbol, selected: current.lowercased() == p.name.lowercased())
                }
                ForEach(Array(custom), id: \.self) { name in
                    placeChip(name, "mappin", selected: current.lowercased() == name.lowercased())
                }
            }
            TextField("Place — or type your own", text: $place)
        }
    }

    private func placeChip(_ title: String, _ symbol: String, selected: Bool) -> some View {
        Button { place = selected ? "" : title } label: {
            Label(title, systemImage: symbol)
                .font(.subheadline)
                .lineLimit(1)
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .background(Capsule().fill(selected ? Theme.orange : Theme.orange.opacity(0.2)))
                .foregroundStyle(selected ? Color.white : Theme.orangeLight)
        }
        .buttonStyle(.borderless)
    }

    private func chip(_ title: String, _ symbol: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label(title, systemImage: symbol)
                .font(.subheadline)
                .lineLimit(1)
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .background(Capsule().fill(Theme.orange.opacity(0.25)))
                .foregroundStyle(Theme.orangeLight)
        }
        .buttonStyle(.borderless)
    }

    private func addFood(_ text: String) {
        let t = text.trimmingCharacters(in: .whitespaces)
        guard !t.isEmpty, !food.localizedCaseInsensitiveContains(t) else { return }
        food = food.trimmingCharacters(in: .whitespaces).isEmpty ? t : food + ", " + t
    }

    /// Keeps a small copy of the photo with the meal and reads it.
    private func use(_ image: UIImage) async {
        photoData = image.resized(maxSide: 800).jpegData(compressionQuality: 0.6)
        aiJPEG = image.resized(maxSide: 1280).jpegData(compressionQuality: 0.7)
        aiResult = nil
        aiError = nil
        aiNote = nil
        aiFromText = false
        scanning = true
        scan = nil
        let result = await FoodScanner.scan(image.resized(maxSide: 1600))
        scan = result
        scanning = false
        // A barcode match is reliable: fill the empty fields right away.
        if let p = result.product {
            if food.trimmingCharacters(in: .whitespaces).isEmpty {
                addFood([p.brand, p.name].filter { !$0.isEmpty }.joined(separator: " "))
            }
            if amount.trimmingCharacters(in: .whitespaces).isEmpty { amount = p.quantity }
        }
    }

    private func save() {
        let place = place.trimmingCharacters(in: .whitespaces)
        let food = food.trimmingCharacters(in: .whitespaces)
        let amount = amount.trimmingCharacters(in: .whitespaces)
        func eaten(_ text: String) -> Int? { DietMath.eaten(Int(text.filter(\.isNumber)), percent: portion * count) }
        let kcal = eaten(kcalText)
        let carbs = eaten(carbsText)
        let protein = eaten(proteinText)
        let fat = eaten(fatText)
        let sodium = eaten(sodiumText)
        let portionPercent: Int? = portion == 100 ? nil : portion
        let countValue: Int? = count == 1 ? nil : count
        if let m = editing {
            m.date = date; m.place = place; m.food = food; m.amount = amount; m.hunger = hunger; m.kcal = kcal
            m.carbsG = carbs; m.proteinG = protein; m.fatG = fat; m.sodiumMg = sodium
            m.portionPercent = portionPercent
            m.count = countValue
            m.photo = photoData
        } else {
            context.insert(MealEntry(date: date, place: place, food: food, amount: amount,
                                     hunger: hunger, kcal: kcal, carbsG: carbs, proteinG: protein,
                                     fatG: fat, sodiumMg: sodium, portionPercent: portionPercent,
                                     count: countValue, photo: photoData))
        }
        try? context.save()
        dismiss()
    }
}


/// Pick a start and end date and save the diet diary between them (inclusive) as a CSV file.
struct DietExportView: View {
    @Query private var meals: [MealEntry]
    @Query private var days: [DietDay]

    @Environment(\.dismiss) private var dismiss
    @State private var from: Date
    @State private var to: Date
    @State private var showExporter = false
    @State private var document = CSVDocument(text: "")
    @State private var message: String?

    init() {
        let cal = Calendar.current
        let today = cal.startOfDay(for: .now)
        _to = State(initialValue: today)
        _from = State(initialValue: cal.date(byAdding: .day, value: -6, to: today) ?? today)
    }

    private var inRange: Int {
        CSV.exportDiet(meals: meals, days: days, from: from, to: to, health: ActivityStore.shared.daysForExport).count
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("Period") {
                    DatePicker("Start date", selection: $from, in: ...to, displayedComponents: .date)
                    DatePicker("End date", selection: $to, in: from..., displayedComponents: .date)
                }
                Section {
                    Text("\(inRange) rows in this period")
                        .foregroundStyle(.secondary)
                    Button {
                        let result = CSV.exportDiet(meals: meals, days: days, from: from, to: to, health: ActivityStore.shared.daysForExport)
                        document = CSVDocument(text: result.text)
                        showExporter = true
                    } label: {
                        Label("Export CSV", systemImage: "square.and.arrow.up")
                    }
                    .disabled(inRange == 0)
                    if let message { Text(message).font(.footnote).foregroundStyle(.secondary) }
                }
            }
            .navigationTitle("Export Diet")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Close") { dismiss() } } }
            .fileExporter(isPresented: $showExporter, document: document,
                          contentType: .commaSeparatedText, defaultFilename: fileName) { result in
                switch result {
                case .success: message = "Saved."
                case .failure(let e): message = "Export failed: \(e.localizedDescription)"
                }
            }
        }
        .presentationDetents([.medium])
    }

    private var fileName: String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyyMMdd"
        return "Diet_\(f.string(from: from))-\(f.string(from: to))"
    }
}
