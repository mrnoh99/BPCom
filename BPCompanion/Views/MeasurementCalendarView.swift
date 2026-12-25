import SwiftUI

/// A month calendar of blood-pressure measurements: for each day a morning dot (before noon) and
/// an evening dot (noon or later). Green = measured, empty = missed. Shows how many days were
/// fully measured and the current streak, so missed days are easy to spot.
struct MeasurementCalendarView: View {
    let readings: [Reading]
    @Environment(\.dismiss) private var dismiss
    @State private var month = Calendar.current.date(
        from: Calendar.current.dateComponents([.year, .month], from: .now)) ?? .now

    private var cal: Calendar { Calendar.current }

    private struct DayInfo { var morning = false; var evening = false }

    private var byDay: [Date: DayInfo] {
        var out: [Date: DayInfo] = [:]
        for r in readings {
            let d = cal.startOfDay(for: r.date)
            if cal.component(.hour, from: r.date) < 12 { out[d, default: DayInfo()].morning = true }
            else { out[d, default: DayInfo()].evening = true }
        }
        return out
    }

    /// First day with a reading: earlier days are not "missed".
    private var firstDay: Date? { readings.map(\.date).min().map { cal.startOfDay(for: $0) } }

    private var days: [Date?] {
        guard let range = cal.range(of: .day, in: .month, for: month),
              let first = cal.date(from: cal.dateComponents([.year, .month], from: month)) else { return [] }
        let lead = (cal.component(.weekday, from: first) - cal.firstWeekday + 7) % 7
        return Array(repeating: nil, count: lead)
            + range.compactMap { cal.date(byAdding: .day, value: $0 - 1, to: first) }
    }

    private var weekdaySymbols: [String] {
        let s = cal.veryShortStandaloneWeekdaySymbols
        let f = cal.firstWeekday - 1
        return Array(s[f...] + s[..<f])
    }

    /// Days of this month (up to today, from the first reading) with both / one / no measurement.
    private var monthSummary: (full: Int, partial: Int, missed: Int) {
        let info = byDay
        let today = cal.startOfDay(for: .now)
        var full = 0, partial = 0, missed = 0
        for case let d? in days {
            guard d <= today, let start = firstDay, d >= start else { continue }
            let i = info[d] ?? DayInfo()
            if i.morning && i.evening { full += 1 } else if i.morning || i.evening { partial += 1 } else { missed += 1 }
        }
        return (full, partial, missed)
    }

    /// Consecutive days up to today (or yesterday) with at least one measurement.
    private var streak: Int {
        let info = byDay
        var d = cal.startOfDay(for: .now)
        if info[d] == nil { d = cal.date(byAdding: .day, value: -1, to: d) ?? d }
        var n = 0
        while info[d] != nil {
            n += 1
            d = cal.date(byAdding: .day, value: -1, to: d) ?? d
        }
        return n
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 12) {
                    HStack {
                        Button { shift(-1) } label: { Image(systemName: "chevron.left") }
                        Spacer()
                        Text(Fmt.month(month)).font(.headline)
                        Spacer()
                        Button { shift(1) } label: { Image(systemName: "chevron.right") }
                            .disabled(isCurrentMonth)
                    }
                    .padding(.horizontal, 16)
                    .foregroundStyle(Theme.primaryText)

                    let columns = Array(repeating: GridItem(.flexible(), spacing: 4), count: 7)
                    LazyVGrid(columns: columns, spacing: 6) {
                        ForEach(Array(weekdaySymbols.enumerated()), id: \.offset) { _, s in
                            Text(s).font(.caption).foregroundStyle(Theme.secondaryText)
                        }
                        ForEach(Array(days.enumerated()), id: \.offset) { _, d in
                            if let d { dayCell(d) } else { Color.clear.frame(height: 44) }
                        }
                    }
                    .padding(.horizontal, 10)

                    legend
                    summary
                }
                .padding(.vertical, 12)
                .readableWidth(700)
            }
            .background(Theme.background)
            .navigationTitle("Measurement Calendar")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
            .orangeNavigationBar()
        }
    }

    private var isCurrentMonth: Bool {
        cal.isDate(month, equalTo: .now, toGranularity: .month)
    }

    private func shift(_ delta: Int) {
        month = cal.date(byAdding: .month, value: delta, to: month) ?? month
    }

    private func dayCell(_ d: Date) -> some View {
        let i = byDay[d] ?? DayInfo()
        let today = cal.startOfDay(for: .now)
        let tracked = (firstDay.map { d >= $0 } ?? false) && d <= today
        let isToday = d == today
        return VStack(spacing: 3) {
            Text("\(cal.component(.day, from: d))")
                .font(.subheadline)
                .foregroundStyle(d > today ? Theme.secondaryText.opacity(0.4) : Theme.primaryText)
            HStack(spacing: 4) {
                dot(i.morning, tracked: tracked)
                dot(i.evening, tracked: tracked)
            }
        }
        .frame(maxWidth: .infinity, minHeight: 44)
        .background(RoundedRectangle(cornerRadius: 8).fill(Theme.cell))
        .overlay(RoundedRectangle(cornerRadius: 8).stroke(isToday ? Theme.orange : .clear, lineWidth: 2))
    }

    private func dot(_ on: Bool, tracked: Bool) -> some View {
        Circle()
            .fill(on ? Theme.normal : (tracked ? Theme.high.opacity(0.35) : Theme.gridLine.opacity(0.4)))
            .frame(width: 9, height: 9)
    }

    private var legend: some View {
        HStack(spacing: 14) {
            Label("measured", systemImage: "circle.fill").foregroundStyle(Theme.normal)
            Label("missed", systemImage: "circle.fill").foregroundStyle(Theme.high.opacity(0.5))
            Text("left dot = morning · right dot = evening").foregroundStyle(Theme.secondaryText)
        }
        .font(.caption)
        .labelStyle(.titleAndIcon)
    }

    private var summary: some View {
        let s = monthSummary
        return VStack(spacing: 1) {
            row("Both morning & evening", "\(s.full) days")
            row("Only one of them", "\(s.partial) days")
            row("Missed completely", "\(s.missed) days")
            row("Current streak", "\(streak) days")
        }
        .background(Theme.gridLine)
        .padding(.horizontal, 10)
    }

    private func row(_ label: String, _ value: String) -> some View {
        HStack {
            Text(label).foregroundStyle(Theme.label)
            Spacer()
            Text(value).foregroundStyle(Theme.primaryText).fontWeight(.semibold)
        }
        .font(.body)
        .padding(.vertical, 12)
        .padding(.horizontal, 12)
        .background(Theme.cell)
    }
}
