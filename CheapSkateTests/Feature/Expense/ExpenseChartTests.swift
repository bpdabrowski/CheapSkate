//
//  ExpenseChartTests.swift
//  CheapSkateTests
//
//  Created by Brendyn Dabrowski on 8/3/24.
//

import ComposableArchitecture
import Foundation
import Testing
@testable import CheapSkate

@MainActor
struct ExpenseChartTests {
    let store = TestStore(initialState: ExpenseChart.State(chartData: [
        ExpenseData(id: UUID(), category: .food, amount: 6.00, date: 1722160922),
        ExpenseData(id: UUID(), category: .transportation, amount: 2.00, date: 1722420122),
        ExpenseData(id: UUID(), category: .groceries, amount: 3.00, date: 1721556122),
        ExpenseData(id: UUID(), category: .misc, amount: 4.00, date: 1720951322),
        ExpenseData(id: UUID(), category: .misc, amount: 4.00, date: 1720346522),
        ExpenseData(id: UUID(), category: .misc, amount: 4.00, date: 1719828122)
    ])) {
        ExpenseChart()
    }

    @Test func xAxisDomain() {
        let date = Date(timeIntervalSince1970: 1722160922)
        #expect(date.startOfMonth...date.endOfMonth == store.state.xAxisDomain)
    }
    
    @Test func totalForCategory_Empty() {
        let store = TestStore(initialState: ExpenseChart.State(chartData: [])) {
            ExpenseChart()
        }
        
        #expect(store.state.total(for: .food) == "Food - $0.00")
        #expect(store.state.total(for: .groceries) == "Groceries - $0.00")
        #expect(store.state.total(for: .transportation) == "Transportation - $0.00")
        #expect(store.state.total(for: .misc) == "Misc - $0.00")
    }
}

@MainActor
struct ExpenseRefreshTests {
    @Test func refetchesWhenAppBecomesActive() async {
        let fetched = [
            ExpenseData(id: UUID(), category: .misc, amount: 4.00, date: 1722160922, remoteId: "b"),
            ExpenseData(id: UUID(), category: .food, amount: 6.00, date: 1722160922, remoteId: "a")
        ]
        let refreshRequested = LockIsolated(false)
        let store = TestStore(initialState: Expense.State()) {
            Expense()
        } withDependencies: {
            $0.requestManager = StubRequestManager(expenses: fetched)
            $0.plaid.refreshTransactions = { refreshRequested.setValue(true) }
        }

        await store.send(.appBecameActive)
        await store.receive(\.getExpenses)
        await store.receive(\.handleGetExpenseResult.success) {
            let sorted = [fetched[1], fetched[0]]
            $0.chartData = sorted
            $0.expenseChart = .init(chartData: sorted)
            $0.expenseSummary = .init(chartData: sorted)
        }
        await store.finish()
        #expect(refreshRequested.value)
    }

    @Test func refreshFailureDoesNotAffectExpenses() async {
        let store = TestStore(initialState: Expense.State()) {
            Expense()
        } withDependencies: {
            $0.requestManager = StubRequestManager(expenses: [])
            $0.plaid.refreshTransactions = { throw NSError(domain: "functions", code: 13) }
        }

        await store.send(.appBecameActive)
        await store.receive(\.getExpenses)
        await store.receive(\.handleGetExpenseResult.success)
    }
}

private struct StubRequestManager: RequestManagerProtocol {
    let expenses: [ExpenseData]
    func perform(_ request: RequestProtocol) async throws -> [ExpenseData] { expenses }
    func fireAndForget(_ request: RequestProtocol) async throws {}
}

struct ExpenseCategoryTests {
    private func decode(_ category: String) throws -> ExpenseCategory {
        try JSONDecoder().decode(ExpenseCategory.self, from: Data("\"\(category)\"".utf8))
    }

    @Test func decodesLegacyGasAsTransportation() throws {
        #expect(try decode("gas") == .transportation)
    }

    @Test func decodesCurrentCategories() throws {
        for category in ExpenseCategory.allCases {
            #expect(try decode(category.rawValue) == category)
        }
    }

    @Test func encodesTransportation() throws {
        let data = try JSONEncoder().encode(ExpenseCategory.transportation)
        #expect(String(decoding: data, as: UTF8.self) == "\"transportation\"")
    }

    @Test func rejectsUnknownCategories() {
        #expect(throws: DecodingError.self) { try decode("travel") }
    }
}
