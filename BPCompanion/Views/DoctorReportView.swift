import SwiftUI
import SwiftData
import Charts

/// Settings › Data › Export Health Report (PDF): blood pressure, weight and diet for a chosen
/// period on a few A4 pages, to show at a doctor's visit. Built from the data on this device.
struct DoctorReportView: View {
    @Environment(\.dismiss) private var dismiss
    @Query(sort: \Reading.date) private var readings: [Reading]
    @Query(sort: \MealEntry.date) private var meals: [MealEntry]
    @Query private var dietDays: [DietDay]
    @ObservedObject private var bodyStore = BodyStore.shared
    @ObservedObject private var activity = ActivityStore.shared
    @AppStorage(SettingsKey.ownerName) private var ownerName = SettingsKey.defaultOwnerName
    @AppStorage(SettingsKey.dailyKcalGoal) private var kcalGoal = 0

    @State private var from: Date
    @State private var to: Date
    @State private var shareItem: PDFShare?
    @State private var message: String?

    struct PDFShare: Identifiable {
        let id = UUID()
        let url: URL
    }

    init() {
        let cal = Calendar.current
        let today = cal.startOfDay(for: .now)
        _to = State(initialValue: today)
        _from = State(initialValue: cal.date(byAdding: .day, value: -29, to: today) ?? today)
    }

    private var period: ReportPeriod {
        var p = ReportPeriod()
        p.setCustom(from: from, to: to)
        return p
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("Period") {
                    DatePicker("Start date", selection: $from, in: ...to, displayedComponents: .date)
                    DatePicker("End date", selection: $to, in: from..., displayedComponents: .date)
                }
                Section {
                    let p = period
                    Text("\(readings.filter { p.contains($0.date) }.count) blood pressure readings · \(meals.filter { p.contains($0.date) }.count) meals")
                        .foregroundStyle(.secondary)
                    Button {
                        makePDF()
                    } label: {
                        Label("Create PDF", systemImage: "doc.richtext")
                    }
                    if let message { Text(message).font(.footnote).foregroundStyle(.secondary) }
                } footer: {
                    Text("Blood pressure, weight and diet summaries with charts and daily tables. Share it, save it to Files or print it.")
                }
            }
            .navigationTitle("Health Report")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Close") { dismiss() } } }
            .sheet(item: $shareItem) { item in ActivityView(items: [item.url]) }
            .task { await bodyStore.refresh(); await activity.refresh() }
        }
        .presentationDetents([.medium, .large])
    }

    // MARK: PDF

    private static let pageSize = CGSize(width: 595, height: 842)   // A4 in points

    @MainActor
    private func makePDF() {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyyMMdd"
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("HealthReport_\(f.string(from: from))-\(f.string(from: to)).pdf")
        var box = CGRect(origin: .zero, size: Self.pageSize)
        guard let ctx = CGContext(url as CFURL, mediaBox: &box, nil) else {
            message = "Could not create the PDF."
            return
        }
        for page in pages() {
            let renderer = ImageRenderer(content: page)
            renderer.proposedSize = ProposedViewSize(Self.pageSize)
            renderer.render { _, draw in
                ctx.beginPDFPage(nil)
                draw(ctx)
                ctx.endPDFPage()
            }
        }
        ctx.closePDF()
        message = nil
        shareItem = PDFShare(url: url)
    }

    // MARK: Pages

    private let ink = Color.black
    private let muted = Color(white: 0.4)
    private let accent = Color(red: 0.93, green: 0.42, blue: 0.05)

    private func pages() -> [AnyView] {
        let p = period
        let rs = readings.filter { p.contains($0.date) }
        let ms = meals.filter { p.contains($0.date) }
        let ds = dietDays.filter { p.contains($0.day) }
        var result: [AnyView] = [AnyView(summaryPage(rs, ms, ds, p))]

        let rowsPerPage = 40
        let readingRows = Array(rs.reversed())
        for chunk in stride(from: 0, to: readingRows.count, by: rowsPerPage) {
            let part = Array(readingRows[chunk..<min(chunk + rowsPerPage, readingRows.count)])
            result.append(AnyView(page(title: "Blood pressure readings") { readingsTable(part) }))
        }
        let days = dayRows(ms, ds)
        for chunk in stride(from: 0, to: days.count, by: rowsPerPage) {
            let part = Array(days[chunk..<min(chunk + rowsPerPage, days.count)])
            result.append(AnyView(page(title: "Diet diary by day") { dietTable(part) }))
        }
        return result
    }

    private func page<C: View>(title: String, @ViewBuilder _ content: () -> C) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(title).font(.system(size: 15, weight: .semibold)).foregroundStyle(accent)
                Spacer()
                Text("\(ownerName) · \(Fmt.date(from)) – \(Fmt.date(to))")
                    .font(.system(size: 9)).foregroundStyle(muted)
            }
            Rectangle().fill(accent).frame(height: 1.5)
            // One compact stack: the page's 10 pt spacing would push a full summary off the page.
            VStack(alignment: .leading, spacing: 3) { content() }
            Spacer(minLength: 0)
            Text(AppInfo.credit).font(.system(size: 8)).foregroundStyle(muted)
        }
        .padding(36)
        .frame(width: Self.pageSize.width, height: Self.pageSize.height, alignment: .topLeading)
        .background(Color.white)
        .foregroundStyle(ink)
        .environment(\.colorScheme, .light)
    }

    private func heading(_ text: String) -> some View {
        Text(text).font(.system(size: 12, weight: .semibold)).foregroundStyle(accent).padding(.top, 6)
    }

    private func line(_ label: String, _ value: String) -> some View {
        HStack {
            Text(label).foregroundStyle(muted)
            Spacer()
            Text(value).monospacedDigit()
        }
        .font(.system(size: 10))
    }

    @ViewBuilder
    private func summaryPage(_ rs: [Reading], _ ms: [MealEntry], _ ds: [DietDay], _ p: ReportPeriod) -> some View {
        page(title: "Health Report") {
            Text("Period: \(Fmt.date(from)) – \(Fmt.date(to)) · created \(Fmt.date(.now))")
                .font(.system(size: 10)).foregroundStyle(muted)

            // Blood pressure
            heading("Blood pressure")
            if rs.isEmpty {
                Text("No readings in this period.").font(.system(size: 10)).foregroundStyle(muted)
            } else {
                let st = ReadingStats(rs)
                bpStatsTable(st)
                Chart {
                    ForEach(rs, id: \.id) { r in
                        LineMark(x: .value("Date", r.date), y: .value("mmHg", r.systolic), series: .value("S", "Systolic"))
                            .foregroundStyle(Color.blue)
                        LineMark(x: .value("Date", r.date), y: .value("mmHg", r.diastolic), series: .value("S", "Diastolic"))
                            .foregroundStyle(Color.purple)
                    }
                }
                .chartXScale(domain: p.from...p.end)
                .chartYScale(domain: 40...200)
                .frame(height: 110)
                Text("Blue: systolic · Purple: diastolic (mmHg)").font(.system(size: 8)).foregroundStyle(muted)
            }

            // Weight
            heading("Weight")
            let weights = (bodyStore.samples[.weight] ?? []).filter { p.contains($0.date) }.sorted { $0.date < $1.date }
            if weights.count < 1 {
                Text("No weigh-ins in this period.").font(.system(size: 10)).foregroundStyle(muted)
            } else {
                let w = BodyStore.Metric.weight
                let first = weights.first!, last = weights.last!
                line("First", "\(w.format(first.value)) \(w.unit) · \(Fmt.date(first.date))")
                line("Last", "\(w.format(last.value)) \(w.unit) · \(Fmt.date(last.date))")
                if weights.count >= 2 {
                    let c = last.value - first.value
                    line("Change", "\(c > 0 ? "+" : "")\(w.format(c)) \(w.unit)")
                }
                if let fat = (bodyStore.samples[.bodyFat] ?? []).filter({ p.contains($0.date) }).last {
                    line("Body fat (latest)", "\(BodyStore.Metric.bodyFat.format(fat.value)) %")
                }
                if let bmi = (bodyStore.samples[.bmi] ?? []).filter({ p.contains($0.date) }).last {
                    line("BMI (latest)", BodyStore.Metric.bmi.format(bmi.value))
                }
                if weights.count >= 2 {
                    Chart {
                        ForEach(weights, id: \.date) { s in
                            LineMark(x: .value("Date", s.date), y: .value("Weight", s.value))
                                .foregroundStyle(Color.teal)
                            PointMark(x: .value("Date", s.date), y: .value("Weight", s.value))
                                .foregroundStyle(Color.teal)
                        }
                    }
                    .chartXScale(domain: p.from...p.end)
                    .chartYScale(domain: (weights.map(\.value).min()! - 1)...(weights.map(\.value).max()! + 1))
                    .frame(height: 90)
                }
            }

            // Diet
            heading("Diet")
            if ms.isEmpty {
                Text("No meals in this period.").font(.system(size: 10)).foregroundStyle(muted)
            } else {
                let daily = DietMath.dailyKcal(ms)
                let loggedDays = Set(ms.map { Calendar.current.startOfDay(for: $0.date) }).count
                line("Days logged", "\(loggedDays) of \(p.dayCount)")
                line("Meals", "\(ms.count)")
                if !daily.isEmpty {
                    let avg = daily.reduce(0) { $0 + $1.kcal } / daily.count
                    line("Average calories", "\(avg) kcal / day (\(daily.count) days with calories)")
                    if kcalGoal > 0 {
                        line("Calorie goal", "\(kcalGoal) kcal · within goal on \(daily.filter { $0.kcal <= kcalGoal }.count) of \(daily.count) days")
                    }
                }
                let sodium = DietMath.daily(ms, \.sodiumMg)
                if !sodium.isEmpty {
                    line("Average sodium", "\(sodium.reduce(0) { $0 + $1.value } / sodium.count) mg / day · over 2,000 mg on \(sodium.filter { $0.value > 2000 }.count) of \(sodium.count) days")
                }
                line("Average hunger", String(format: "%.1f of 5", Double(ms.reduce(0) { $0 + $1.hunger }) / Double(ms.count)))
                let burned = activity.days.filter { p.contains($0.key) && $0.value.activeKcal > 0 }.map(\.value.activeKcal)
                if !burned.isEmpty {
                    line("Exercise calories (Health)", "\(Int(burned.reduce(0, +) / Double(burned.count))) kcal / day active · \(burned.count) days")
                }
                let ex = ds.filter { ($0.exerciseMinutes ?? 0) > 0 }
                if !ex.isEmpty {
                    line("Exercise", "\(ex.count) days · \(ex.reduce(0) { $0 + ($1.exerciseMinutes ?? 0) }) min")
                }
                let notes = ds.filter { !$0.notes.isEmpty }.sorted { $0.day < $1.day }
                if !notes.isEmpty {
                    heading("Symptoms / questions")
                    ForEach(notes.prefix(4), id: \.id) { n in
                        Text("\(Fmt.date(n.day)): \(n.notes)").font(.system(size: 9)).lineLimit(2)
                    }
                }
            }
        }
    }

    private func bpStatsTable(_ st: ReadingStats) -> some View {
        func row(_ name: String, _ a: Aggregate?, _ unit: String) -> some View {
            HStack {
                Text(name).frame(width: 90, alignment: .leading)
                Text(a.map { Fmt.int($0.max) } ?? "–").frame(maxWidth: .infinity)
                Text(a.map { Fmt.int($0.min) } ?? "–").frame(maxWidth: .infinity)
                Text(a.map { Fmt.int($0.avg) } ?? "–").frame(maxWidth: .infinity)
                Text(unit).frame(width: 40, alignment: .trailing).foregroundStyle(muted)
            }
            .font(.system(size: 10)).monospacedDigit()
        }
        return VStack(spacing: 3) {
            HStack {
                Text("\(st.count) readings").frame(width: 90, alignment: .leading)
                Text("MAX").frame(maxWidth: .infinity)
                Text("MIN").frame(maxWidth: .infinity)
                Text("AVG").frame(maxWidth: .infinity)
                Spacer().frame(width: 40)
            }
            .font(.system(size: 9, weight: .semibold)).foregroundStyle(muted)
            row("Systolic", st.systolic, "mmHg")
            row("Diastolic", st.diastolic, "mmHg")
            row("Pulse", st.pulse, "bpm")
        }
    }

    private func readingsTable(_ rows: [Reading]) -> some View {
        VStack(spacing: 0) {
            tableRow(["Date", "Time", "SYS", "DIA", "Pulse", "Med", "Note"], header: true)
            ForEach(rows, id: \.id) { r in
                tableRow([Fmt.date(r.date), Fmt.time(r.date), "\(r.systolic)", "\(r.diastolic)",
                          "\(r.pulse)", r.drug ? "✓" : "", r.note])
            }
        }
    }

    private struct DayRow {
        let day: Date
        let kcal: Int?
        let meals: Int
        let hunger: Double
        let mood: String
        let exercise: String
        let foods: String
    }

    private func dayRows(_ ms: [MealEntry], _ ds: [DietDay]) -> [DayRow] {
        let cal = Calendar.current
        let groups = Dictionary(grouping: ms) { cal.startOfDay(for: $0.date) }
        let records = Dictionary(ds.map { (cal.startOfDay(for: $0.day), $0) }, uniquingKeysWith: { a, _ in a })
        return groups.keys.sorted(by: >).map { d in
            let list = groups[d]!.sorted { $0.date < $1.date }
            let rec = records[d]
            return DayRow(day: d,
                          kcal: list.contains { $0.kcal != nil } ? DietMath.totalKcal(list) : nil,
                          meals: list.count,
                          hunger: Double(list.reduce(0) { $0 + $1.hunger }) / Double(list.count),
                          mood: rec?.mood.flatMap(Mood.init(rawValue:))?.title ?? "",
                          exercise: (rec?.exerciseMinutes).map { "\($0) min" } ?? "",
                          foods: list.map(\.food).filter { !$0.isEmpty }.joined(separator: ", "))
        }
    }

    private func dietTable(_ rows: [DayRow]) -> some View {
        VStack(spacing: 0) {
            tableRow(["Date", "kcal", "Meals", "Hunger", "Mood", "Exercise", "Foods"], header: true)
            ForEach(rows, id: \.day) { r in
                tableRow([Fmt.date(r.day), r.kcal.map(String.init) ?? "–", "\(r.meals)",
                          String(format: "%.1f", r.hunger), r.mood, r.exercise, r.foods])
            }
        }
    }

    /// 7 columns: the last one takes the remaining width.
    private func tableRow(_ cells: [String], header: Bool = false) -> some View {
        let widths: [CGFloat] = [58, 38, 38, 38, 44, 46]
        return HStack(spacing: 4) {
            ForEach(0..<cells.count, id: \.self) { i in
                Text(cells[i])
                    .lineLimit(1)
                    .frame(width: i < widths.count ? widths[i] : nil, alignment: .leading)
                    .frame(maxWidth: i < widths.count ? nil : .infinity, alignment: .leading)
            }
        }
        .font(.system(size: 9, weight: header ? .semibold : .regular))
        .foregroundStyle(header ? muted : ink)
        .padding(.vertical, 3)
        .overlay(alignment: .bottom) { Rectangle().fill(Color(white: 0.85)).frame(height: 0.5) }
    }
}
