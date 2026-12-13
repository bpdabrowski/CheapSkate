//
//  ExpenseSnapshot.swift
//  CheapSkate
//

import Foundation

/// This month's expenses as the app last saw them, shared with the home screen widget through an App Group.
/// Shared with the widget extension, so it can't depend on anything app-only.
enum ExpenseSnapshot {
    static let appGroup = "group.com.bdabrowski.CheapSkate"
    static let widgetKind = "ExpenseChartWidget"
    private static let key = "expenseSnapshot"

    private static var defaults: UserDefaults? { UserDefaults(suiteName: appGroup) }

    static func save(_ expenses: [ExpenseData]) {
        defaults?.set(try? JSONEncoder().encode(expenses), forKey: key)
    }

    static func load() -> [ExpenseData] {
        guard let data = defaults?.data(forKey: key) else { return [] }
        return (try? JSONDecoder().decode([ExpenseData].self, from: data)) ?? []
    }

    static func clear() {
        defaults?.removeObject(forKey: key)
    }
}
