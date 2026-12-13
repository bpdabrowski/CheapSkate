//
//  Date+Extensions.swift
//  CheapSkate
//
//  Created by Brendyn Dabrowski on 9/1/24.
//

import Foundation

extension Date {
    var daysInMonth: Int {
        Calendar.current.range(of: .day, in: .month, for: self)!.count
    }

    var monthAndYear: DateComponents {
        Calendar.current.dateComponents([.month, .year], from: self)
    }
    
    var day: Int {
        Calendar.current.component(.day, from: self)
    }
    
    var month: Int {
        Calendar.current.component(.month, from: self)
    }
    
    var startOfMonth: Date {
        Calendar.current.date(from: monthAndYear)!
    }
    
    var endOfMonth: Date {
        var components = DateComponents()
        components.month = 1
        components.second = -1
        return Calendar.current.date(byAdding: components, to: startOfMonth)!
    }

    /// This date's month up to the end of `now`'s day, or the whole month if it's already over.
    func monthSoFar(asOf now: Date) -> ClosedRange<Date> {
        guard Calendar.current.isDate(self, equalTo: now, toGranularity: .month) else {
            return startOfMonth...endOfMonth
        }
        let endOfToday = Calendar.current.date(byAdding: DateComponents(day: 1, second: -1), to: Calendar.current.startOfDay(for: now))!
        return startOfMonth...endOfToday
    }
}

extension ClosedRange where Bound == Date {
    /// How many calendar days the range touches.
    var dayCount: Int {
        let calendar = Calendar.current
        return calendar.dateComponents([.day], from: calendar.startOfDay(for: lowerBound), to: calendar.startOfDay(for: upperBound)).day! + 1
    }
}
