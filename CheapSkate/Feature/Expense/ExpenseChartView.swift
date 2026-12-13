//
//  ExpenseChartView.swift
//  CheapSkate
//
//  Created by Brendyn Dabrowski on 1/1/23.
//

import Foundation
import SwiftUI
import Charts
import ComposableArchitecture

@Reducer
struct ExpenseChart {
    @ObservableState
    struct State: Equatable {
        let chartData: [ExpenseData]
        
        /// The last day the chart covers, like "December 13th": today, or a past month's last day.
        var headerDate: String {
            let day = xAxisDomain.upperBound
            let ordinal = NumberFormatter()
            ordinal.numberStyle = .ordinal
            let month = Calendar.current.monthSymbols[day.month - 1]
            return "\(month) \(ordinal.string(from: day.day as NSNumber)!)"
        }

        /// Grows a day at a time through the current month, so days that haven't happened yet don't take up room.
        var xAxisDomain: ClosedRange<Date> {
            @Dependency(\.date) var date
            let month = chartData.first.map { Date(timeIntervalSince1970: $0.date) } ?? date.now
            return month.monthSoFar(asOf: date.now)
        }

        var dailyAverage: Double {
            chartData.dailyAverage(over: xAxisDomain)
        }

        /// Set explicitly so the selected day's line can run from its bar to the top of the chart.
        var yAxisTop: Double {
            chartData.yAxisTop
        }

        func total(for category: ExpenseCategory) -> Double {
            chartData.filter { $0.category == category }.sum
        }
    }
    
    enum Action {
        case delegate(Delegate)
        
        enum Delegate {
            case viewHistory
        }
    }
}

struct ExpenseChartView: View {
    let store: StoreOf<ExpenseChart>
    /// Cleared automatically when the finger lifts, or when the page's scroll view takes the touch.
    @GestureState private var selectedDay: Date?

    var body: some View {
        VStack {
            // Aligned on the first baseline, so the chevron lines up with the date.
            HStack(alignment: .firstTextBaseline) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(store.state.headerDate)
                        .foregroundColor(.gray)
                    Text(store.state.chartData.sum.currency)
                        .font(.title.bold())
                        .foregroundColor(.black)
                }
                Spacer()
                // Tapping the card opens expense history.
                Image(systemName: "chevron.right")
                    .font(.body.weight(.semibold))
                    .foregroundColor(Color(.tertiaryLabel))
                    .accessibilityHidden(true)
            }.padding(.horizontal, 20)

            Chart {
                ForEach(store.chartData, id: \.id) { series in
                    let date = Date(timeIntervalSince1970: series.date)
                    BarMark(
                        x: .value("Date", date, unit: .day),
                        y: .value("Amount", series.amount)
                    )
                    .foregroundStyle(series.category.color)
                    .foregroundStyle(by: .value("Category", series.category.rawValue))
                    .opacity((selectedDay.map { Calendar.current.isDate(date, inSameDayAs: $0) } ?? true) ? 1 : 0.4)
                }

                if store.state.dailyAverage > 0 {
                    RuleMark(y: .value("Daily Average", store.state.dailyAverage))
                        .foregroundStyle(.gray)
                        .lineStyle(StrokeStyle(lineWidth: 1, dash: [4, 3]))
                        .annotation(position: .top, alignment: .leading, spacing: 2) {
                            Text("avg")
                                .font(.caption2)
                                .foregroundColor(.gray)
                        }
                }

                if let selectedDay {
                    // Drawn last so the callout sits on top of tall bars; the line runs from the selected bar's top to the callout.
                    RuleMark(
                        x: .value("Date", selectedDay, unit: .day),
                        yStart: .value("Amount", store.state.chartData.total(onDayOf: selectedDay)),
                        yEnd: .value("Amount", store.state.yAxisTop)
                    )
                    .foregroundStyle(Color.mint)
                    .lineStyle(StrokeStyle(lineWidth: 1.5))
                    .annotation(position: .top, spacing: 0, overflowResolution: .init(x: .fit(to: .chart), y: .fit(to: .chart))) {
                        dayCallout(for: selectedDay)
                    }
                }
            }
            .chartYScale(domain: 0...store.state.yAxisTop)
            .chartYAxis {
                AxisMarks(values: store.state.chartData.yAxisValues)
            }
            .chartOverlay { proxy in
                GeometryReader { geometry in
                    // Hold briefly, then drag to pick a day, like Stocks; a quick swipe scrolls the page instead.
                    Rectangle()
                        .fill(.clear)
                        .contentShape(Rectangle())
                        .gesture(
                            LongPressGesture(minimumDuration: 0.2)
                                .sequenced(before: DragGesture(minimumDistance: 0))
                                .updating($selectedDay) { value, selectedDay, _ in
                                    guard case .second(true, let drag?) = value else {
                                        return
                                    }
                                    selectedDay = day(at: drag.location, proxy: proxy, geometry: geometry)
                                }
                        )
                }
            }
            .sensoryFeedback(.selection, trigger: selectedDay)
            .padding(.horizontal, 20)
            .frame(height: 175)
            .chartLegend(.hidden)
            .chartXScale(domain: store.state.xAxisDomain)
            .chartXAxis {
                AxisMarks(values: .stride(by: .day)) { value in
                    if let date = value.as(Date.self) {
                        let day = Calendar.current.component(.day, from: date)
                        if ((day % 7) == 0) || day == 1 {
                            AxisValueLabel(format: .dateTime.day())
                            AxisTick()
                            AxisGridLine()
                        }
                    }
                }
            }

            HStack(spacing: 0) {
                ForEach(Array(ExpenseCategory.allCases.enumerated()), id: \.element) { index, category in
                    if index > 0 {
                        Spacer(minLength: 6)
                    }
                    chartKey(category: category)
                }
            }
            .padding(.horizontal, 20)
        }
        .padding(.vertical, 20)
        .background(
            RoundedRectangle(cornerRadius: 16)
                .foregroundColor(.white)
                .shadow(color: Color(.lightGray), radius: 5, y: 5)
        )
        .onTapGesture {
            store.send(.delegate(.viewHistory))
        }
    }
    
    private func dayCallout(for day: Date) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(day, format: .dateTime.month(.wide).day())
                .font(.subheadline)
                .foregroundColor(.white.opacity(0.85))
            Text(store.state.chartData.total(onDayOf: day).currency)
                .font(.title3.bold())
                .foregroundColor(.white)
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 4)
        .background(RoundedRectangle(cornerRadius: 8).foregroundColor(.mint))
    }

    /// The day under the finger, held to the first or last day when it slides past either end of the chart.
    private func day(at location: CGPoint, proxy: ChartProxy, geometry: GeometryProxy) -> Date? {
        guard let plotFrame = proxy.plotFrame,
              let date = proxy.value(atX: location.x - geometry[plotFrame].origin.x, as: Date.self) else {
            return nil
        }
        let domain = store.state.xAxisDomain
        return Calendar.current.startOfDay(for: min(max(date, domain.lowerBound), domain.upperBound))
    }

    /// Matches the widget's key, with the StandBy icons inside the colored circles.
    private func chartKey(category: ExpenseCategory) -> some View {
        let total = store.state.total(for: category)
        return HStack(spacing: 4) {
            Circle()
                .foregroundColor(category.color)
                .frame(width: 18, height: 18)
                .overlay {
                    Image(systemName: category.symbol)
                        .font(.system(size: 9, weight: .semibold))
                        .foregroundColor(.white)
                }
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

#Preview {
    ExpenseChartView(store: Store(
        initialState: .init(
            chartData: [
                ExpenseData(id: UUID(), category: .food, amount: 6.00, date: 1722160922),
                ExpenseData(id: UUID(), category: .transportation, amount: 2.00, date: 1722420122),
                ExpenseData(id: UUID(), category: .groceries, amount: 3.00, date: 1721556122),
                ExpenseData(id: UUID(), category: .misc, amount: 4.00, date: 1720951322),
                ExpenseData(id: UUID(), category: .misc, amount: 4.00, date: 1720346522),
                ExpenseData(id: UUID(), category: .misc, amount: 4.00, date: 1719828122),
                ExpenseData(id: UUID(), category: .food, amount: 3.00, date: 1719828122),
                ExpenseData(id: UUID(), category: .groceries, amount: 2.00, date: 1719828122),
                ExpenseData(id: UUID(), category: .transportation, amount: 1.00, date: 1719828122)
            ]
        )) {
        ExpenseChart()
    })
}
