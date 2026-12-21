import SwiftUI

/// Reports › Summary: morning (before 12:00) against evening (12:00 and later) averages —
/// home blood pressure is usually judged on the morning and evening averages.
struct MorningEveningCard: View {
    let readings: [Reading]

    private var am: [Reading] { readings.filter { Calendar.current.component(.hour, from: $0.date) < 12 } }
    private var pm: [Reading] { readings.filter { Calendar.current.component(.hour, from: $0.date) >= 12 } }

    var body: some View {
        let a = ReadingStats(am), p = ReadingStats(pm)
        VStack(spacing: 0) {
            SectionTitle("MORNING vs EVENING")
            Grid(horizontalSpacing: 1, verticalSpacing: 1) {
                GridRow {
                    head("")
                    head("AM (\(a.count))")
                    head("PM (\(p.count))")
                    head("PM − AM")
                }
                row("SYSTOLIC", a.systolic?.avg, p.systolic?.avg)
                row("DIASTOLIC", a.diastolic?.avg, p.diastolic?.avg)
                row("HR", a.pulse?.avg, p.pulse?.avg)
            }
            .background(Theme.gridLine)
        }
    }

    private func head(_ s: String) -> some View {
        Text(s).font(.caption).foregroundStyle(Theme.label)
            .frame(maxWidth: .infinity, minHeight: 30).background(Theme.cellHeader)
    }

    @ViewBuilder
    private func row(_ title: String, _ am: Double?, _ pm: Double?) -> some View {
        GridRow {
            Text(title).font(.caption).foregroundStyle(Theme.label)
                .frame(maxWidth: .infinity, minHeight: 34).background(Theme.cellHeader)
            cell(am.map { Fmt.int($0) })
            cell(pm.map { Fmt.int($0) })
            if let am, let pm {
                let d = Int(pm.rounded()) - Int(am.rounded())
                cell(d > 0 ? "+\(d)" : "\(d)", color: d > 0 ? Theme.elevated : Theme.normal)
            } else {
                cell(nil)
            }
        }
    }

    private func cell(_ v: String?, color: Color = Theme.primaryText) -> some View {
        Text(v ?? "–").foregroundStyle(color).monospacedDigit()
            .frame(maxWidth: .infinity, minHeight: 34).background(Theme.cell)
    }
}
