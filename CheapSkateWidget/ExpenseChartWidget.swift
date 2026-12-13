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

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Circle()
                    .frame(width: 28, height: 28)
                    .foregroundColor(.blue)
                    .overlay {
                        Text(Calendar.current.veryShortMonthSymbols[entry.date.month - 1])
                            .font(.subheadline)
                            .foregroundColor(.white)
                    }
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
        .description("This month's expenses by day and category.")
        .supportedFamilies([.systemMedium])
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
