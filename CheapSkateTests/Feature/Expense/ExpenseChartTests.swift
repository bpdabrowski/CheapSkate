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

// Serialized: the expenses listener's cancel ID is shared across stores, so parallel tests would cancel each other's.
@MainActor
@Suite(.serialized)
struct ExpenseRefreshTests {
    let food = ExpenseData(id: UUID(), category: .food, amount: 6.00, date: 1722160922, remoteId: "a")
    let misc = ExpenseData(id: UUID(), category: .misc, amount: 4.00, date: 1722160922, remoteId: "b")

    @Test func observesExpensesWhenAppBecomesActive() async {
        let refreshRequested = LockIsolated(false)
        let store = TestStore(initialState: Expense.State()) {
            Expense()
        } withDependencies: {
            $0.requestManager = StubRequestManager(updates: [[misc, food]])
            $0.plaid.refreshTransactions = { refreshRequested.setValue(true) }
            $0.widget.update = { _ in }
        }

        await store.send(.appBecameActive)
        await store.receive(\.observeExpenses)
        await store.receive(\.expensesUpdated) {
            $0.chartData = [food, misc]
            $0.expenseChart = .init(chartData: [food, misc])
            $0.expenseSummary = .init(chartData: [food, misc])
        }
        await store.finish()
        #expect(refreshRequested.value)
    }

    @Test func showsServerChangesWhileOpen() async {
        let registeredForPush = LockIsolated(false)
        let widgetUpdates = LockIsolated<[[ExpenseData]]>([])
        let store = TestStore(initialState: Expense.State()) {
            Expense()
        } withDependencies: {
            // A Plaid sync writes a new expense after the screen first loads.
            $0.requestManager = StubRequestManager(updates: [[food], [food, misc]])
            $0.push.register = { registeredForPush.setValue(true) }
            $0.widget.update = { expenses in widgetUpdates.withValue { $0.append(expenses) } }
        }

        await store.send(.onAppear)
        await store.receive(\.observeExpenses)
        await store.receive(\.expensesUpdated) {
            $0.chartData = [food]
            $0.expenseChart = .init(chartData: [food])
            $0.expenseSummary = .init(chartData: [food])
        }
        await store.receive(\.expensesUpdated) {
            $0.chartData = [food, misc]
            $0.expenseChart = .init(chartData: [food, misc])
            $0.expenseSummary = .init(chartData: [food, misc])
        }
        await store.finish()
        #expect(registeredForPush.value)
        #expect(widgetUpdates.value == [[food], [food, misc]])
    }

    @Test func logoutStopsObservingAndPushes() async {
        let stopped = LockIsolated(false)
        let unregisteredFromPush = LockIsolated(false)
        let widgetCleared = LockIsolated(false)
        let store = TestStore(initialState: Expense.State()) {
            Expense()
        } withDependencies: {
            $0.requestManager = StubRequestManager(updates: [[food]], staysOpen: true, onStop: { stopped.setValue(true) })
            $0.push.register = {}
            $0.push.unregister = { unregisteredFromPush.setValue(true) }
            $0.widget.update = { _ in }
            $0.widget.clear = { widgetCleared.setValue(true) }
        }

        await store.send(.onAppear)
        await store.receive(\.observeExpenses)
        await store.receive(\.expensesUpdated) {
            $0.chartData = [food]
            $0.expenseChart = .init(chartData: [food])
            $0.expenseSummary = .init(chartData: [food])
        }
        await store.send(.logoutButtonTapped)
        await store.finish()
        #expect(stopped.value)
        #expect(unregisteredFromPush.value)
        #expect(widgetCleared.value)
    }

    @Test func refreshFailureDoesNotAffectExpenses() async {
        let store = TestStore(initialState: Expense.State()) {
            Expense()
        } withDependencies: {
            $0.requestManager = StubRequestManager(updates: [[]])
            $0.plaid.refreshTransactions = { throw NSError(domain: "functions", code: 13) }
            $0.widget.update = { _ in }
        }

        await store.send(.appBecameActive)
        await store.receive(\.observeExpenses)
        await store.receive(\.expensesUpdated)
    }
}

private struct StubRequestManager: RequestManagerProtocol {
    var updates: [[ExpenseData]] = []
    /// Keeps the stream open after `updates`, like a live Firebase listener, until it's cancelled.
    var staysOpen = false
    var onStop: @Sendable () -> Void = {}

    func perform(_ request: RequestProtocol) async throws -> [ExpenseData] { updates.last ?? [] }
    func fireAndForget(_ request: RequestProtocol) async throws {}
    func observe(_ request: RequestProtocol) -> AsyncThrowingStream<[ExpenseData], Error> {
        AsyncThrowingStream { continuation in
            continuation.onTermination = { [onStop] _ in onStop() }
            for update in updates { continuation.yield(update) }
            if !staysOpen { continuation.finish() }
        }
    }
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
