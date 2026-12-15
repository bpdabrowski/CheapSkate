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
    /// Net this month, matching the app's card. Nil until the app has loaded Cash Flow once.
    var net: Double?
}

struct ExpenseProvider: TimelineProvider {
    func placeholder(in context: Context) -> ExpenseEntry {
        ExpenseEntry(date: .now, expenses: .sample, net: .sampleNet)
    }

    func getSnapshot(in context: Context, completion: @escaping (ExpenseEntry) -> Void) {
        let expenses = Self.expenses(inMonthOf: .now)
        let net = Self.net(of: expenses)
        // The widget gallery shows sample spending until there's real spending to show.
        if context.isPreview && expenses.isEmpty {
            completion(ExpenseEntry(date: .now, expenses: .sample, net: net ?? .sampleNet))
        } else {
            completion(ExpenseEntry(date: .now, expenses: expenses, net: net))
        }
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<ExpenseEntry>) -> Void) {
        let now = Date.now
        let expenses = Self.expenses(inMonthOf: now)
        let net = Self.net(of: expenses)
        let nextMonth = now.endOfMonth.addingTimeInterval(1)
        // The app reloads the widget whenever expenses change, so the scheduled changes are only the chart growing
        // by a day each midnight, then the new month's empty chart, which asks for a fresh timeline for that month.
        var entries = [ExpenseEntry(date: now, expenses: expenses, net: net)]
        var midnight = Calendar.current.date(byAdding: .day, value: 1, to: Calendar.current.startOfDay(for: now))!
        while midnight < nextMonth {
            entries.append(ExpenseEntry(date: midnight, expenses: expenses, net: net))
            midnight = Calendar.current.date(byAdding: .day, value: 1, to: midnight)!
        }
        // A new month starts with nothing spent, so Net is back to just its recurring part.
        entries.append(ExpenseEntry(date: nextMonth, expenses: [], net: Self.net(of: [])))
        completion(Timeline(entries: entries, policy: .atEnd))
    }

    private static func net(of monthExpenses: [ExpenseData]) -> Double? {
        ExpenseSnapshot.loadNetBasis()?.net(monthExpenses: monthExpenses)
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

    /// Small sizes, including StandBy, only have room for the month's total, category totals, and Net. The total
    /// stays the biggest thing on it.
    private var totalView: some View {
        VStack(alignment: .leading) {
            HStack(alignment: .top) {
                monthBadge(size: 44)
                Spacer()
                skateIcon(size: 26)
            }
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
            if let net = entry.net {
                netLabel(net)
                    .font(.system(size: 12, weight: .semibold))
                    .padding(.top, 2)
            }
            Text(entry.expenses.sum.currency)
                .font(.system(size: 34, weight: .semibold))
                .foregroundColor(.gray)
                .lineLimit(1)
                .minimumScaleFactor(0.5)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// "Net $1,234", green when there's money left this month and red when there isn't.
    private func netLabel(_ net: Double) -> some View {
        HStack(spacing: 4) {
            Text("Net")
                .foregroundColor(.gray)
            Text(net.currency)
                .foregroundColor(net < 0 ? .red : .green)
        }
        .lineLimit(1)
        .minimumScaleFactor(0.6)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Net this month \(net.currency)")
    }

    private func skateIcon(size: CGFloat) -> some View {
        Image("roller-skate")
            .resizable()
            .aspectRatio(contentMode: .fit)
            .frame(width: size, height: size)
            .accessibilityHidden(true)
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

    /// Grows a day each midnight, matching the app's chart.
    private var chartDays: ClosedRange<Date> {
        entry.date.monthSoFar(asOf: entry.date)
    }

    private var dailyAverage: Double {
        entry.expenses.dailyAverage(over: chartDays)
    }

    private var chartView: some View {
        VStack(alignment: .leading, spacing: 6) {
            // Net shares the header row, so the chart keeps all of its height.
            HStack {
                monthBadge(size: 28)
                Text(entry.expenses.sum.currency)
                    .foregroundColor(.gray)
                    .lineLimit(1)
                Spacer()
                if let net = entry.net {
                    netLabel(net)
                        .font(.system(size: 13, weight: .semibold))
                }
                skateIcon(size: 24)
            }

            Chart {
                ForEach(entry.expenses, id: \.id) { series in
                    BarMark(
                        x: .value("Date", Date(timeIntervalSince1970: series.date), unit: .day),
                        y: .value("Amount", series.amount)
                    )
                    .foregroundStyle(series.category.color)
                }

                if dailyAverage > 0 {
                    RuleMark(y: .value("Daily Average", dailyAverage))
                        .foregroundStyle(.gray)
                        .lineStyle(StrokeStyle(lineWidth: 1, dash: [4, 3]))
                        .annotation(position: .top, alignment: .leading, spacing: 1) {
                            Text("avg")
                                .font(.system(size: 9))
                                .foregroundColor(.gray)
                        }
                }
            }
            .chartXScale(domain: chartDays)
            .chartYScale(domain: 0...entry.expenses.yAxisTop)
            .chartYAxis {
                AxisMarks(values: entry.expenses.yAxisValues)
            }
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
        let icon = Image(systemName: category.symbol)
            .font(.system(size: 7, weight: .semibold))
        return HStack(spacing: 4) {
            Circle()
                .foregroundColor(category.color)
                .frame(width: 14, height: 14)
                .overlay {
                    if renderingMode == .fullColor {
                        icon.foregroundColor(.white)
                    } else {
                        // Tinted modes draw the circle and icon in the same color, so cut the icon out instead.
                        icon.blendMode(.destinationOut)
                    }
                }
                .compositingGroup()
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

private extension Double {
    /// Net for the widget gallery and placeholder.
    static let sampleNet = 1_250.0
}

private extension Array where Element == ExpenseData {
    /// A few expenses spread across the current month so far, for the widget gallery and placeholder.
    static var sample: [ExpenseData] {
        let start = Date.now.startOfMonth
        func expense(_ category: ExpenseCategory, _ amount: Double, day: Int) -> ExpenseData {
            ExpenseData(category: category, amount: amount, date: start.addingTimeInterval(Double(day - 1) * 86_400 + 43_200).timeIntervalSince1970)
        }
        return [
            expense(.food, 18, day: 1), expense(.groceries, 54, day: 2), expense(.transportation, 40, day: 4),
            expense(.food, 12, day: 6), expense(.misc, 25, day: 9), expense(.groceries, 38, day: 11),
            expense(.food, 22, day: 13), expense(.transportation, 35, day: 16), expense(.misc, 15, day: 18)
        ].filter { $0.date <= Date.now.timeIntervalSince1970 }
    }
}

#Preview(as: .systemMedium) {
    ExpenseChartWidget()
} timeline: {
    ExpenseEntry(date: .now, expenses: .sample, net: .sampleNet)
    ExpenseEntry(date: .now, expenses: [], net: -320)
}

#Preview(as: .systemSmall) {
    ExpenseChartWidget()
} timeline: {
    ExpenseEntry(date: .now, expenses: .sample, net: .sampleNet)
}
