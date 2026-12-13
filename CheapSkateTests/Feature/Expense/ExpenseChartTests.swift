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

    @Test func xAxisDomain_PastMonth() {
        let date = Date(timeIntervalSince1970: 1722160922)
        let domain = withDependencies { $0.date.now = date.addingTimeInterval(60 * 86_400) } operation: {
            store.state.xAxisDomain
        }
        #expect(date.startOfMonth...date.endOfMonth == domain)
    }

    @Test func xAxisDomain_CurrentMonthEndsToday() {
        // July 28, 2024 is the last expense; on that day the chart stops at the 28th.
        let now = Date(timeIntervalSince1970: 1722160922)
        let domain = withDependencies { $0.date.now = now } operation: {
            store.state.xAxisDomain
        }
        #expect(domain.lowerBound == now.startOfMonth)
        #expect(domain.upperBound.day == now.day)
        #expect(domain.upperBound > now)
        #expect(domain.dayCount == now.day)
    }

    @Test func dailyAverageCountsDaysWithoutSpending() {
        let now = Date(timeIntervalSince1970: 1722160922)
        let average = withDependencies { $0.date.now = now } operation: {
            store.state.dailyAverage
        }
        let julyTotal = 6.00 + 2.00 + 3.00 + 4.00 + 4.00 + 4.00
        #expect(average == julyTotal / Double(now.day))
    }

    @Test func yAxisTopRoundsUpBiggestDay() {
        #expect(store.state.yAxisTop == 10)

        let day = 1733227200.0  // December 3, 2024
        let bigDay = ExpenseChart.State(chartData: [
            ExpenseData(id: UUID(), category: .misc, amount: 800.00, date: day),
            ExpenseData(id: UUID(), category: .food, amount: 105.71, date: day)
        ])
        #expect(bigDay.yAxisTop == 1_000)
        #expect(bigDay.chartData.yAxisValues == [0, 500, 1_000])
        #expect(ExpenseChart.State(chartData: []).yAxisTop == 100)
    }

    @Test func yAxisStaysAt500WhenNoDayPasses500() {
        let day = 1733227200.0  // December 3, 2024
        let expenses = [
            ExpenseData(id: UUID(), category: .misc, amount: 300.00, date: day),
            ExpenseData(id: UUID(), category: .food, amount: 200.00, date: day)
        ]
        #expect(expenses.yAxisValues == [0, 250, 500])
    }

    @Test func headerDate() {
        // July 13, 2024, while July is the current month.
        let header = withDependencies { $0.date.now = Date(timeIntervalSince1970: 1720872000) } operation: {
            store.state.headerDate
        }
        #expect(header == "July 13th")

        let pastMonth = withDependencies { $0.date.now = Date(timeIntervalSince1970: 1733227200) } operation: {
            store.state.headerDate
        }
        #expect(pastMonth == "July 31st")
    }

    @Test func totalOnDay() {
        let day = Date(timeIntervalSince1970: 1719828122)
        #expect(store.state.chartData.total(onDayOf: day) == 4.00)
    }
    
    @Test func totalForCategory_Empty() {
        let store = TestStore(initialState: ExpenseChart.State(chartData: [])) {
            ExpenseChart()
        }
        
        for category in ExpenseCategory.allCases {
            #expect(store.state.total(for: category) == 0)
        }
    }

    @Test func totalForCategory() {
        #expect(store.state.total(for: .misc) == 12.00)
        #expect(store.state.total(for: .food) == 6.00)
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

struct ExpenseDataDecodingTests {
    @Test func decodesPlaidSyncedExpenseWithMerchant() throws {
        // Shaped like the records the Plaid sync writes to users/<uid>/expenses.
        let json = """
        {"plaid_abc": {"id": "6F9619FF-8B86-4D01-B42D-00CF4FC964FF", "amount": 54.2, "category": "groceries",
                       "date": 1765627200, "source": "plaid", "merchantName": "Trader Joe's", "plaidTransactionId": "abc"}}
        """
        let decoded: [String: ExpenseData] = try DataParser().parse(data: Data(json.utf8))
        #expect(decoded["plaid_abc"]?.merchantName == "Trader Joe's")
        #expect(decoded["plaid_abc"]?.amount == 54.2)
    }

    @Test func decodesExpenseWithoutMerchant() throws {
        let json = """
        {"-Nabc": {"amount": 6, "category": "food", "date": 1722160922}}
        """
        let decoded: [String: ExpenseData] = try DataParser().parse(data: Data(json.utf8))
        #expect(decoded["-Nabc"]?.merchantName == nil)
    }
}
