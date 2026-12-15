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
    private static let netKey = "netBasis"

    private static var defaults: UserDefaults? { UserDefaults(suiteName: appGroup) }

    static func save(_ expenses: [ExpenseData]) {
        defaults?.set(try? JSONEncoder().encode(expenses), forKey: key)
    }

    static func load() -> [ExpenseData] {
        guard let data = defaults?.data(forKey: key) else { return [] }
        return (try? JSONDecoder().decode([ExpenseData].self, from: data)) ?? []
    }

    static func saveNetBasis(_ basis: NetBasis?) {
        defaults?.set(basis.flatMap { try? JSONEncoder().encode($0) }, forKey: netKey)
    }

    static func loadNetBasis() -> NetBasis? {
        guard let data = defaults?.data(forKey: netKey) else { return nil }
        return try? JSONDecoder().decode(NetBasis.self, from: data)
    }

    static func clear() {
        defaults?.removeObject(forKey: key)
        defaults?.removeObject(forKey: netKey)
    }
}

/// The recurring part of Net this month, saved for the widget so it can work out Net from whatever expenses it
/// has, including ones a push added while the app was closed.
struct NetBasis: Codable, Equatable, Sendable {
    /// Monthly income minus monthly bills and subscriptions, hidden charges left out.
    var recurring: Double
    /// Expenses that are a bill's or subscription's own payments, already counted in `recurring`.
    var alreadyCounted: Set<String>

    /// Net for the month: the recurring part minus the rest of the month's spending.
    func net(monthExpenses: [ExpenseData]) -> Double {
        recurring - otherSpending(in: monthExpenses)
    }

    func otherSpending(in monthExpenses: [ExpenseData]) -> Double {
        monthExpenses.filter { !alreadyCounted.contains($0.remoteId ?? "") }.sum
    }
}
