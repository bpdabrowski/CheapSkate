//
//  Array+Extensions.swift
//  CheapSkate
//
//  Created by Brendyn Dabrowski on 9/1/24.
//

import Foundation

extension Array where Element == ExpenseData {
    var sum: Double {
        self.map(\.amount).reduce(0, +)
    }

    /// Spending per day across `days`, counting the days with nothing spent.
    func dailyAverage(over days: ClosedRange<Date>) -> Double {
        sum / Double(days.dayCount)
    }

    /// The biggest day rounded up to 1, 2 or 5 times a power of ten, so the axis's three labels
    /// (0, half, top) are all round numbers: 0, 250, 500 or 0, 500, 1,000.
    var yAxisTop: Double {
        let biggestDay = Dictionary(grouping: self) { Calendar.current.startOfDay(for: Date(timeIntervalSince1970: $0.date)) }
            .values.map(\.sum).max() ?? 0
        guard biggestDay > 0 else {
            return 100
        }
        let magnitude = pow(10, floor(log10(biggestDay)))
        return [1, 2, 5, 10].map { $0 * magnitude }.first { $0 >= biggestDay }!
    }

    var yAxisValues: [Double] {
        [0, yAxisTop / 2, yAxisTop]
    }

    func total(onDayOf day: Date) -> Double {
        filter { Calendar.current.isDate(Date(timeIntervalSince1970: $0.date), inSameDayAs: day) }.sum
    }
}
