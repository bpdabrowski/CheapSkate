//
//  ExpenseChartWidget.swift
//  CheapSkateWidget
//
//  Created by Brendyn Dabrowski on 12/12/26.
//

import Charts
import SwiftUI
import WidgetKit

struct ExpenseEntry: TimelineEntry {
    let date: Date
    let expenses: [ExpenseData]
}

struct ExpenseProvider: TimelineProvider {
    func placeholder(in context: Context) -> ExpenseEntry {
        ExpenseEntry(date: .now, expenses: .sample)
    }

    func getSnapshot(in context: Context, completion: @escaping (ExpenseEntry) -> Void) {
        let expenses = Self.expenses(inMonthOf: .now)
        // The widget gallery shows sample spending until there's real spending to show.
        completion(ExpenseEntry(date: .now, expenses: context.isPreview && expenses.isEmpty ? .sample : expenses))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<ExpenseEntry>) -> Void) {
        let now = Date.now
        let nextMonth = now.endOfMonth.addingTimeInterval(1)
        // The app reloads the widget whenever expenses change, so the only scheduled change is the new month's empty chart.
        completion(Timeline(
            entries: [
                ExpenseEntry(date: now, expenses: Self.expenses(inMonthOf: now)),
                ExpenseEntry(date: nextMonth, expenses: [])
            ],
            policy: .never
        ))
    }

    private static func expenses(inMonthOf date: Date) -> [ExpenseData] {
        let month = date.startOfMonth...date.endOfMonth
        return ExpenseSnapshot.load().filter { month.contains(Date(timeIntervalSince1970: $0.date)) }
    }
}

struct ExpenseChartWidgetView: View {
    let entry: ExpenseEntry
    @Environment(\.widgetFamily) private var family
    @Environment(\.widgetRenderingMode) private var renderingMode

    var body: some View {
        switch family {
        case .systemSmall:
            totalView
        default:
            chartView
        }
    }

    /// Small sizes, including StandBy, only have room for the month's total and category totals.
    private var totalView: some View {
        VStack(alignment: .leading) {
            monthBadge(size: 44)
            Spacer()
            Grid(alignment: .leading, horizontalSpacing: 8, verticalSpacing: 2) {
                GridRow {
                    categoryTotal(.food)
                    categoryTotal(.groceries)
                }
                GridRow {
                    categoryTotal(.transportation)
                    categoryTotal(.misc)
                }
            }
            Text(entry.expenses.sum.currency)
                .font(.system(size: 34, weight: .semibold))
                .foregroundColor(.gray)
                .lineLimit(1)
                .minimumScaleFactor(0.5)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// Uses an icon rather than a colored dot, since StandBy and tinted home screens draw everything in one color.
    private func categoryTotal(_ category: ExpenseCategory) -> some View {
        let total = entry.expenses.filter { $0.category == category }.sum
        return HStack(spacing: 3) {
            Image(systemName: category.symbol)
                .foregroundColor(category.color)
                .frame(width: 14)
            Text(total.currency)
                .foregroundColor(.gray)
                .lineLimit(1)
                .minimumScaleFactor(0.6)
        }
        .font(.system(size: 11))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(category.rawValue.capitalized) \(total.currency)")
    }

    private func monthBadge(size: CGFloat) -> some View {
        let letter = Text(Calendar.current.veryShortMonthSymbols[entry.date.month - 1])
            .font(size < 44 ? .subheadline : .body)
        return Circle()
            .frame(width: size, height: size)
            .foregroundColor(.blue)
            .overlay {
                if renderingMode == .fullColor {
                    letter.foregroundColor(.white)
                } else {
                    // Tinted modes draw the circle and letter in the same color, so cut the letter out instead.
                    letter.blendMode(.destinationOut)
                }
            }
            .compositingGroup()
    }

    private var chartView: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                monthBadge(size: 28)
                Text(entry.expenses.sum.currency)
                    .foregroundColor(.gray)
                    .lineLimit(1)
                Spacer()
            }

            Chart {
                ForEach(entry.expenses, id: \.id) { series in
                    BarMark(
                        x: .value("Date", Date(timeIntervalSince1970: series.date), unit: .day),
                        y: .value("Amount", series.amount)
                    )
                    .foregroundStyle(series.category.color)
                }
            }
            .chartXScale(domain: entry.date.startOfMonth...entry.date.endOfMonth)
            .chartXAxis {
                AxisMarks(values: .stride(by: .day)) { value in
                    if let date = value.as(Date.self), date.day % 7 == 0 || date.day == 1 {
                        AxisValueLabel(format: .dateTime.day())
                        AxisTick()
                        AxisGridLine()
                    }
                }
            }
            .overlay {
                if entry.expenses.isEmpty {
                    Text("No expenses yet this month")
                        .font(.caption)
                        .foregroundColor(.gray)
                }
            }

            // Too narrow for category names; the colors match the app's category picker.
            HStack(spacing: 0) {
                ForEach(Array(ExpenseCategory.allCases.enumerated()), id: \.element) { index, category in
                    if index > 0 {
                        Spacer(minLength: 6)
                    }
                    chartKey(category: category)
                }
            }
        }
    }

    private func chartKey(category: ExpenseCategory) -> some View {
        let total = entry.expenses.filter { $0.category == category }.sum
        return HStack(spacing: 4) {
            Circle()
                .foregroundColor(category.color)
                .frame(width: 8, height: 8)
            Text(total.currency)
                .foregroundColor(.gray)
                .font(.system(size: 12))
                .lineLimit(1)
                .minimumScaleFactor(0.7)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(category.rawValue.capitalized) \(total.currency)")
    }
}

struct ExpenseChartWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: ExpenseSnapshot.widgetKind, provider: ExpenseProvider()) { entry in
            ExpenseChartWidgetView(entry: entry)
                .containerBackground(.background, for: .widget)
        }
        .configurationDisplayName("Monthly Spending")
        .description("What you've spent so far this month.")
        .supportedFamilies([.systemSmall, .systemMedium])
    }
}

private extension ExpenseCategory {
    var symbol: String {
        switch self {
        case .food:
            return "fork.knife"
        case .groceries:
            return "cart.fill"
        case .transportation:
            return "car.fill"
        case .misc:
            return "tag.fill"
        }
    }
}

private extension Array where Element == ExpenseData {
    /// A few expenses spread across the current month, for the widget gallery and placeholder.
    static var sample: [ExpenseData] {
        let start = Date.now.startOfMonth
        func expense(_ category: ExpenseCategory, _ amount: Double, day: Int) -> ExpenseData {
            ExpenseData(category: category, amount: amount, date: start.addingTimeInterval(Double(day - 1) * 86_400 + 43_200).timeIntervalSince1970)
        }
        return [
            expense(.food, 18, day: 1), expense(.groceries, 54, day: 2), expense(.transportation, 40, day: 4),
            expense(.food, 12, day: 6), expense(.misc, 25, day: 9), expense(.groceries, 38, day: 11),
            expense(.food, 22, day: 13), expense(.transportation, 35, day: 16), expense(.misc, 15, day: 18)
        ]
    }
}

#Preview(as: .systemMedium) {
    ExpenseChartWidget()
} timeline: {
    ExpenseEntry(date: .now, expenses: .sample)
    ExpenseEntry(date: .now, expenses: [])
}

#Preview(as: .systemSmall) {
    ExpenseChartWidget()
} timeline: {
    ExpenseEntry(date: .now, expenses: .sample)
}
