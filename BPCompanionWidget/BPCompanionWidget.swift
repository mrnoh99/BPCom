import WidgetKit
import SwiftUI

// Home Screen widget: the latest blood pressure and today's calories / water.
// Data comes from the app through the App Group (WidgetSnapshot). Setup: BPCompanionWidget/README.md

struct SnapshotEntry: TimelineEntry {
    let date: Date
    let snapshot: WidgetSnapshot?
}

struct Provider: TimelineProvider {
    func placeholder(in context: Context) -> SnapshotEntry {
        SnapshotEntry(date: .now, snapshot: WidgetSnapshot(systolic: 120, diastolic: 80, pulse: 65, readingDate: .now,
                                                          todayKcal: 1200, kcalGoal: 1800, todayWaterMl: 1000, todayMeals: 2))
    }

    func getSnapshot(in context: Context, completion: @escaping (SnapshotEntry) -> Void) {
        completion(SnapshotEntry(date: .now, snapshot: WidgetSnapshot.load()))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<SnapshotEntry>) -> Void) {
        let entry = SnapshotEntry(date: .now, snapshot: WidgetSnapshot.load())
        // The app also asks for a reload whenever it goes to the background.
        completion(Timeline(entries: [entry], policy: .after(.now.addingTimeInterval(30 * 60))))
    }
}

struct BPCompanionWidgetView: View {
    let entry: SnapshotEntry
    @Environment(\.widgetFamily) private var family

    private let orange = Color(red: 0.88, green: 0.45, blue: 0.16)

    var body: some View {
        Group {
            if let s = entry.snapshot {
                content(s)
            } else {
                VStack(spacing: 4) {
                    Image(systemName: "heart.text.square").font(.title)
                    Text("Open BP Companion once").font(.caption)
                }
                .foregroundStyle(.white)
            }
        }
        .containerBackground(Color(white: 0.12), for: .widget)
    }

    @ViewBuilder
    private func content(_ s: WidgetSnapshot) -> some View {
        switch family {
        case .systemMedium:
            HStack(alignment: .top, spacing: 16) {
                bp(s)
                Divider().overlay(Color.white.opacity(0.3))
                diet(s)
            }
        default:
            bp(s)
        }
    }

    private func bp(_ s: WidgetSnapshot) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Label("Blood pressure", systemImage: "heart.fill")
                .font(.caption).foregroundStyle(.red)
            if let sys = s.systolic, let dia = s.diastolic {
                Text("\(sys)/\(dia)")
                    .font(.system(size: 34, weight: .bold, design: .rounded))
                    .foregroundStyle(.white)
                    .minimumScaleFactor(0.6)
                Text("mmHg" + (s.pulse.map { " · \($0) bpm" } ?? ""))
                    .font(.caption).foregroundStyle(.white.opacity(0.7))
                if let d = s.readingDate {
                    Text(d, format: .dateTime.month().day().hour().minute())
                        .font(.caption2).foregroundStyle(.white.opacity(0.5))
                }
            } else {
                Text("No readings").foregroundStyle(.white.opacity(0.7))
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func diet(_ s: WidgetSnapshot) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Label("Today", systemImage: "fork.knife")
                .font(.caption).foregroundStyle(orange)
            Text(s.kcalGoal > 0 ? "\(s.todayKcal) / \(s.kcalGoal) kcal" : "\(s.todayKcal) kcal")
                .font(.headline).foregroundStyle(.white)
            if s.kcalGoal > 0 {
                ProgressView(value: min(Double(s.todayKcal) / Double(s.kcalGoal), 1)).tint(orange)
            }
            Label("\(s.todayWaterMl) ml", systemImage: "drop")
                .font(.caption).foregroundStyle(.cyan)
            Text("\(s.todayMeals) meals").font(.caption2).foregroundStyle(.white.opacity(0.6))
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

struct BPCompanionWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "BPCompanionWidget", provider: Provider()) { entry in
            BPCompanionWidgetView(entry: entry)
        }
        .configurationDisplayName("BP Companion")
        .description("Latest blood pressure and today's calories and water.")
        .supportedFamilies([.systemSmall, .systemMedium])
    }
}

@main
struct BPCompanionWidgetBundle: WidgetBundle {
    var body: some Widget { BPCompanionWidget() }
}
