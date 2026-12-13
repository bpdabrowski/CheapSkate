//
//  ExpenseHistoryTests.swift
//  CheapSkateTests
//
//  Created by Brendyn Dabrowski on 7/14/24.
//

import ComposableArchitecture
import Foundation
import Testing
@testable import CheapSkate

@MainActor
struct ExpenseHistoryTests {
    
    @Test func monthlyExpenses() {
        let earlyDate = Date(timeIntervalSinceReferenceDate: 100_000)
        let lateDate = Date(timeIntervalSinceReferenceDate: 5_000_000)
        let id = UUID(uuidString: "1")
        let store = TestStore(
            initialState: ExpenseHistory.State(chartData: [
                ExpenseData(id: id, category: .food, amount: 1.00, date: earlyDate.timeIntervalSince1970),
                ExpenseData(id: id, category: .transportation, amount: 2.00, date: earlyDate.timeIntervalSince1970),
                ExpenseData(id: id, category: .groceries, amount: 3.00, date: lateDate.timeIntervalSince1970),
                ExpenseData(id: id, category: .misc, amount: 4.00, date: lateDate.timeIntervalSince1970)
            ]),
            reducer: { ExpenseHistory() }
        )
        let monthlyExpenses = store.state.monthlyExpenses
        
        #expect(monthlyExpenses.first?.key == DateComponents(year: 2001, month: 2))
        #expect(
            monthlyExpenses.first?.value == [
                ExpenseData(id: id, category: .groceries, amount: 3.00, date: lateDate.timeIntervalSince1970),
                ExpenseData(id: id, category: .misc, amount: 4.00, date: lateDate.timeIntervalSince1970)
            ]
        )
        #expect(monthlyExpenses.last?.key == DateComponents(year: 2001, month: 1))
        #expect(
            monthlyExpenses.last?.value == [
                ExpenseData(id: id, category: .food, amount: 1.00, date: earlyDate.timeIntervalSince1970),
                ExpenseData(id: id, category: .transportation, amount: 2.00, date: earlyDate.timeIntervalSince1970)
            ]
        )
    }
    
    @Test func deleteExpense() async {
        let date = Date(timeIntervalSinceReferenceDate: 100_000).timeIntervalSince1970
        let id = UUID()
        let kept = ExpenseData(id: id, category: .food, amount: 1.00, date: date, remoteId: "kept")
        let deleted = ExpenseData(id: id, category: .transportation, amount: 2.00, date: date, remoteId: "deleted")
        let requestManager = SpyRequestManager()
        let store = TestStore(
            initialState: ExpenseHistory.State(chartData: [kept, deleted]),
            reducer: { ExpenseHistory() },
            withDependencies: { $0.requestManager = requestManager }
        )
        
        await store.send(.deleteExpense(deleted)) {
            $0.chartData = [kept]
        }
        await store.receive(\.delegate)
        
        let paths = await requestManager.paths
        #expect(paths == ["expenses/deleted"])
    }
    
    @Test func editButtonTapped() async {
        let expense = ExpenseData(id: UUID(), category: .food, amount: 1.00, date: 0, remoteId: "edited")
        let store = TestStore(
            initialState: ExpenseHistory.State(chartData: [expense]),
            reducer: { ExpenseHistory() }
        )
        
        await store.send(.editButtonTapped(expense)) {
            $0.editExpense = EditExpense.State(expense: expense)
        }
        await store.send(.editExpense(.presented(.selectCategory(.transportation)))) {
            $0.editExpense?.expense.category = .transportation
        }
        await store.send(.editExpense(.presented(.amountChanged(12.50)))) {
            $0.editExpense?.expense.amount = 12.50
        }
    }
    
    @Test func saveEditedExpense() async {
        let id = UUID()
        let kept = ExpenseData(id: id, category: .food, amount: 1.00, date: 0, remoteId: "kept")
        let original = ExpenseData(id: id, category: .food, amount: 2.00, date: 0, remoteId: "edited")
        var edited = original
        edited.category = .transportation
        edited.amount = 12.50
        let requestManager = SpyRequestManager()
        let store = TestStore(
            initialState: ExpenseHistory.State(
                chartData: [kept, original],
                editExpense: EditExpense.State(expense: edited)
            ),
            reducer: { ExpenseHistory() },
            withDependencies: { $0.requestManager = requestManager }
        )
        
        await store.send(.editExpense(.presented(.delegate(.save(edited))))) {
            $0.chartData = [kept, edited]
        }
        await store.receive(\.delegate.expenseUpdated)
        
        let paths = await requestManager.paths
        #expect(paths == ["expenses/edited"])
    }
}

/// The home screen's carousel of this month's expenses.
struct HomeExpenseListTests {
    @Test func listShowsNewestFirst() {
        let older = ExpenseData(id: UUID(), category: .food, amount: 1.00, date: 100, remoteId: "older")
        let newer = ExpenseData(id: UUID(), category: .misc, amount: 2.00, date: 200, remoteId: "newer")
        var state = Expense.State()
        state.setExpenses([older, newer])
        #expect(state.recentExpenses == [newer, older])
    }

    private func expense(_ merchant: String?, _ amount: Double, _ category: ExpenseCategory = .misc, date: TimeInterval = 100) -> ExpenseData {
        ExpenseData(id: UUID(), category: category, amount: amount, date: date, remoteId: UUID().uuidString, merchantName: merchant)
    }

    @Test func topMerchantsAddUpEachMerchant() {
        var state = Expense.State()
        state.setExpenses([
            expense("Coffee", 5, .food, date: 100),
            expense("Coffee", 6, .food, date: 300),
            expense("Coffee", 4, .food, date: 200),
            expense("Apple", 12),
            // A market that's mostly groceries takes the groceries icon.
            expense("Market", 2, .food),
            expense("Market", 8, .groceries)
        ])

        let top = state.topMerchants
        #expect(top.map(\.name) == ["Coffee", "Apple", "Market"])
        #expect(top[0] == MerchantTotal(name: "Coffee", category: .food, total: 15, count: 3, lastDate: Date(timeIntervalSince1970: 300)))
        #expect(top[2].category == .groceries)
        #expect(state.topMerchantsShare == 1)
    }

    @Test func topMerchantsKeepsFiveAndNamesMissingMerchantsByCategory() {
        var state = Expense.State()
        state.setExpenses([
            expense("A", 60), expense("B", 50), expense("C", 40), expense("D", 30), expense("E", 20),
            expense("F", 10), expense(nil, 90, .transportation)
        ])

        #expect(state.topMerchants.map(\.name) == ["Transportation", "A", "B", "C", "D"])
        #expect(state.topMerchantsShare == 270.0 / 300.0)
    }

    @Test func topMerchantsEmptyWithoutExpenses() {
        let state = Expense.State()
        #expect(state.topMerchants.isEmpty)
        #expect(state.topMerchantsShare == 0)
    }
}

private actor SpyRequestManager: RequestManagerProtocol {
    var paths: [String] = []
    
    func perform(_ request: any RequestProtocol) async throws -> [ExpenseData] { [] }
    
    func fireAndForget(_ request: any RequestProtocol) async throws {
        paths.append(request.path)
    }

    nonisolated func observe(_ request: any RequestProtocol) -> AsyncThrowingStream<[ExpenseData], Error> {
        AsyncThrowingStream { $0.finish() }
    }
}
