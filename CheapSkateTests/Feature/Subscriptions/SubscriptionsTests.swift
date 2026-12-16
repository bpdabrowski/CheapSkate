//
//  SubscriptionsTests.swift
//  CheapSkateTests
//

import ComposableArchitecture
import Foundation
import Testing
@testable import CheapSkate

private func subscription(_ name: String, frequency: String = "MONTHLY", amount: Double) -> Subscription {
    Subscription(
        streamId: name, itemId: "item_chase", institutionName: "Chase", accountName: "Sapphire", accountMask: "9012",
        name: name, category: "ENTERTAINMENT", frequency: frequency, averageAmount: amount, lastAmount: amount,
        lastDate: "2026-12-01", predictedNextDate: "2027-01-01", isActive: true, status: "MATURE"
    )
}

// Serialized: the load's cancel ID is shared across stores, so parallel tests would cancel each other's.
@MainActor
@Suite(.serialized)
struct SubscriptionsTests {
    @Test func loadsOnAppear() async {
        let result = SubscriptionsResult(subscriptions: [subscription("Netflix", amount: 15.49)], bills: [], income: [], unavailableBanks: [])
        let store = TestStore(initialState: Subscriptions.State()) {
            Subscriptions()
        } withDependencies: {
            $0.plaid.listSubscriptions = { result }
        }

        await store.send(.onAppear)
        await store.receive(\.response.success) {
            $0.result = result
        }
    }

    @Test func loadFailureThenRetry() async {
        let fails = LockIsolated(true)
        let result = SubscriptionsResult(subscriptions: [], bills: [], income: [], unavailableBanks: [])
        let store = TestStore(initialState: Subscriptions.State()) {
            Subscriptions()
        } withDependencies: {
            $0.plaid.listSubscriptions = {
                if fails.value { throw NSError(domain: "functions", code: 13) }
                return result
            }
        }

        await store.send(.onAppear)
        await store.receive(\.response.failure) {
            $0.loadFailed = true
        }
        fails.setValue(false)
        await store.send(.refresh) {
            $0.loadFailed = false
        }
        await store.receive(\.response.success) {
            $0.result = result
        }
    }

    @Test func monthlyTotalSpreadsEachChargeOverAMonth() {
        let state = Subscriptions.State(result: SubscriptionsResult(
            subscriptions: [
                subscription("Netflix", amount: 15),
                subscription("Domain", frequency: "ANNUALLY", amount: 120),
                subscription("Cleaner", frequency: "WEEKLY", amount: 30),
                subscription("Mystery", frequency: "UNKNOWN", amount: 99),
            ],
            bills: [],
            income: [],
            unavailableBanks: []
        ))

        // 15 + 120/12 + 30 * 52/12; the unknown-frequency charge is left out.
        #expect(abs(state.monthlyTotal(of: .subscriptions) - 155) < 0.001)
    }

    @Test func eachCardTotalsItsOwnGroup() {
        let paycheck = subscription("Acme Payroll", frequency: "BIWEEKLY", amount: 2400)
        let electric = subscription("ConEd", amount: 92)
        let state = Subscriptions.State(result: SubscriptionsResult(
            subscriptions: [subscription("Netflix", amount: 15)],
            bills: [electric],
            income: [paycheck],
            unavailableBanks: []
        ))

        #expect(state.items(in: .bills) == [electric])
        #expect(state.items(in: .income) == [paycheck])
        #expect(state.monthlyTotal(of: .subscriptions) == 15)
        #expect(state.monthlyTotal(of: .bills) == 92)
        // A biweekly 2,400 paycheck is 2,400 * 26 / 12 = 5,200 a month.
        #expect(abs(state.monthlyTotal(of: .income) - 5200) < 0.001)
    }

    @Test func tappingACardOpensItsChargesAndBackClosesThem() async {
        let store = TestStore(initialState: Subscriptions.State()) {
            Subscriptions()
        }

        await store.send(.groupTapped(.bills)) {
            $0.openGroup = .bills
        }
        await store.send(.binding(.set(\.openGroup, nil))) {
            $0.openGroup = nil
        }
    }

    @Test func hidingAChargeTakesItOutOfTheListAndTotal() async {
        let netflix = subscription("Netflix", amount: 15)
        let inNOut = subscription("In-N-Out Burger", amount: 25.75)
        let store = TestStore(initialState: Subscriptions.State(result: SubscriptionsResult(
            subscriptions: [inNOut, netflix], bills: [], income: [], unavailableBanks: []
        ))) {
            Subscriptions()
        } withDependencies: {
            $0.plaid.setStreamHidden = { itemId, streamId, hidden in
                #expect(itemId == "item_chase")
                #expect(streamId == "In-N-Out Burger")
                #expect(hidden)
            }
        }

        await store.send(.hiddenToggled(inNOut, hidden: true)) {
            $0.result?.subscriptions[0].hidden = true
        }
        await store.receive(\.hiddenResponse)
        #expect(store.state.items(in: .subscriptions) == [netflix])
        #expect(store.state.hiddenItems(in: .subscriptions).map(\.name) == ["In-N-Out Burger"])
        #expect(store.state.monthlyTotal(of: .subscriptions) == 15)
    }

    @Test func failedHideBringsTheChargeBack() async {
        let inNOut = subscription("In-N-Out Burger", amount: 25.75)
        let store = TestStore(initialState: Subscriptions.State(result: SubscriptionsResult(
            subscriptions: [inNOut], bills: [], income: [], unavailableBanks: []
        ))) {
            Subscriptions()
        } withDependencies: {
            $0.plaid.setStreamHidden = { _, _, _ in throw NSError(domain: "functions", code: 13) }
        }

        await store.send(.hiddenToggled(inNOut, hidden: true)) {
            $0.result?.subscriptions[0].hidden = true
        }
        await store.receive(\.hiddenResponse) {
            $0.result?.subscriptions[0].hidden = false
            $0.hideError = "Couldn't hide that charge. Please try again."
        }
    }

    @Test func tappingAChargeOpensItsPayments() async {
        let ford = subscription("Ford Credit", amount: 506.11)
        let store = TestStore(initialState: Subscriptions.State()) {
            Subscriptions()
        }

        await store.send(.streamTapped(ford, isIncome: false)) {
            $0.detail = StreamDetail.State(subscription: ford, isIncome: false)
        }
    }

    // Reloads Subs, so it lives in this serialized suite with the other tests that load.
    @Test func failedDeleteReloadsToBringItBack() async {
        var rent = subscription("Rent", amount: 5470)
        rent.manual = true
        let result = SubscriptionsResult(subscriptions: [], bills: [rent], income: [], unavailableBanks: [])
        let store = TestStore(initialState: Subscriptions.State(result: result)) {
            Subscriptions()
        } withDependencies: {
            $0.plaid.deleteManualItem = { _ in throw NSError(domain: "functions", code: 13) }
            $0.plaid.listSubscriptions = { result }
        }

        await store.send(.deleteTapped(rent)) {
            $0.result?.bills = []
        }
        await store.receive(\.deleteResponse) {
            $0.deleteError = "Couldn't delete that. Please try again."
        }
        await store.receive(\.refresh)
        await store.receive(\.response.success) {
            $0.result = result
        }
    }

    // Loads Subs through MainTabs, so it lives in this serialized suite with the other tests that load.
    @Test func widgetGetsSubsAndSubsGetsHomeExpenses() async {
        let savedBasis = LockIsolated<NetBasis?>(nil)
        let result = SubscriptionsResult(subscriptions: [subscription("Spotify", amount: 18.99)], bills: [], income: [], unavailableBanks: [])
        let coffee = ExpenseData(category: .food, amount: 6.25, date: Date().timeIntervalSince1970, remoteId: "plaid_coffee")
        let store = TestStore(initialState: MainTabs.State()) {
            MainTabs()
        } withDependencies: {
            $0.plaid.listSubscriptions = { result }
            $0.widget.update = { _ in }
            $0.widget.updateNet = { basis in savedBasis.setValue(basis) }
        }
        store.exhaustivity = .off

        await store.send(.onAppear)
        await store.receive(\.subscriptions.response.success)
        // The widget gets Net's recurring part: no income or bills, minus the $18.99 subscription.
        await store.finish()
        #expect(savedBasis.value == NetBasis(recurring: -18.99, alreadyCounted: []))

        await store.send(.expense(.expensesUpdated([coffee])))
        #expect(store.state.subscriptions.monthExpenses == [coffee])
    }

    @Test func closingBanksReloadsCashFlowAndNetWorth() async {
        let loads = LockIsolated<[String]>([])
        let store = TestStore(initialState: MainTabs.State()) {
            MainTabs()
        } withDependencies: {
            $0.plaid.listSubscriptions = {
                loads.withValue { $0.append("cash flow") }
                return SubscriptionsResult(subscriptions: [], bills: [], income: [], unavailableBanks: [])
            }
            $0.plaid.listBanks = {
                loads.withValue { $0.append("net worth") }
                return []
            }
            $0.plaid.listLoans = { [] }
            $0.plaid.listHomes = { [] }
            $0.widget.updateNet = { _ in }
        }
        store.exhaustivity = .off

        await store.send(.banksButtonTapped) {
            $0.showsBanks = true
        }
        await store.send(.binding(.set(\.showsBanks, false)))
        await store.finish()
        #expect(Set(loads.value) == ["cash flow", "net worth"])
    }

    @Test func signingOutStopsExpenses() async {
        let widgetCleared = LockIsolated(false)
        let store = TestStore(initialState: MainTabs.State()) {
            MainTabs()
        } withDependencies: {
            $0.push.unregister = {}
            $0.widget.clear = { widgetCleared.setValue(true) }
        }
        store.exhaustivity = .off

        await store.send(.signOutTapped)
        await store.receive(\.expense.signedOut)
        await store.finish()
        #expect(widgetCleared.value)
    }
}

@MainActor
struct StreamDetailTests {
    let ford = subscription("Ford Credit", amount: 506.11)
    let payments = [
        StreamTransaction(transactionId: "nov", date: "2026-11-27", amount: 506.11, name: "Ford Credit", pending: false),
        StreamTransaction(transactionId: "oct", date: "2026-10-27", amount: 506.11, name: "Ford Credit", pending: false),
    ]

    @Test func loadsPaymentsOnAppearAndTotalsThem() async {
        let store = TestStore(initialState: StreamDetail.State(subscription: ford, isIncome: false)) {
            StreamDetail()
        } withDependencies: { [payments] in
            $0.plaid.listStreamTransactions = { itemId, streamId in
                #expect(itemId == "item_chase")
                #expect(streamId == "Ford Credit")
                return payments
            }
        }

        await store.send(.onAppear)
        await store.receive(\.refresh)
        await store.receive(\.response.success) {
            $0.transactions = self.payments
        }
        #expect(abs(store.state.total - 1012.22) < 0.001)

        // Coming back to the screen keeps what's loaded.
        await store.send(.onAppear)
    }

    @Test func loadFailureThenRetry() async {
        let fails = LockIsolated(true)
        let store = TestStore(initialState: StreamDetail.State(subscription: ford, isIncome: false)) {
            StreamDetail()
        } withDependencies: { [payments] in
            $0.plaid.listStreamTransactions = { _, _ in
                if fails.value { throw NSError(domain: "functions", code: 13) }
                return payments
            }
        }

        await store.send(.refresh)
        await store.receive(\.response.failure) {
            $0.loadFailed = true
        }
        fails.setValue(false)
        await store.send(.refresh) {
            $0.loadFailed = false
        }
        await store.receive(\.response.success) {
            $0.transactions = self.payments
        }
    }

    @Test func usualAmountIgnoresAOneOff() {
        let paycheck = { (id: String, amount: Double) in
            StreamTransaction(transactionId: id, date: "2026-11-30", amount: amount, name: "FORD MOTOR COMPA PAYROLLDD", pending: false)
        }
        var state = StreamDetail.State(subscription: subscription("Ford payroll", amount: 3940.61), isIncome: true)
        state.subscription.averageAmount = 3168.48

        // Before the deposits load, Plaid's average is all there is.
        #expect(state.usualAmount == 3168.48)

        state.transactions = [paycheck("a", 3940.61), paycheck("b", 3940.60), paycheck("c", 80.01), paycheck("d", 3940.61)]
        #expect(abs(state.usualAmount - 3940.605) < 0.001)

        state.transactions = [paycheck("a", 3940.61), paycheck("b", 80.01), paycheck("c", 3940.60)]
        #expect(state.usualAmount == 3940.60)
    }

    @Test func manualItemDoesNotLoadPlaidPayments() async {
        var rent = subscription("Rent", amount: 5470)
        rent.manual = true
        let store = TestStore(initialState: StreamDetail.State(subscription: rent, isIncome: false)) {
            StreamDetail()
        }

        await store.send(.onAppear)
        await store.send(.refresh)
        await store.send(.deleteButtonTapped)
        await store.receive(\.delegate.deleteTapped)
    }
}

@MainActor
struct ManualItemTests {
    @Test func addsAnItemAndReloadsSubs() async {
        let store = TestStore(initialState: AddManualItem.State(group: .bills)) {
            AddManualItem()
        } withDependencies: {
            $0.plaid.addManualItem = { group, name, amount, frequency in
                #expect(group == "bill")
                #expect(name == "Rent")
                #expect(amount == 5470)
                #expect(frequency == "MONTHLY")
            }
            $0.dismiss = DismissEffect {}
        }

        await store.send(.binding(.set(\.name, " Rent "))) { $0.name = " Rent " }
        #expect(!store.state.canSave)
        await store.send(.binding(.set(\.amountText, "$5,470"))) { $0.amountText = "$5,470" }
        #expect(store.state.amount == 5470)
        await store.send(.saveButtonTapped) { $0.isSaving = true }
        await store.receive(\.saveResponse) { $0.isSaving = false }
        await store.receive(\.delegate.saved)
    }

    @Test func saveFailureShowsAnError() async {
        let store = TestStore(initialState: AddManualItem.State(group: .bills, name: "Rent", amountText: "5470")) {
            AddManualItem()
        } withDependencies: {
            $0.plaid.addManualItem = { _, _, _, _ in throw NSError(domain: "functions", code: 13) }
        }

        await store.send(.saveButtonTapped) { $0.isSaving = true }
        await store.receive(\.saveResponse) {
            $0.isSaving = false
            $0.error = "Couldn't add that. Please try again."
        }
    }

    @Test func plusOnACardStartsAnItemForThatCard() async {
        let store = TestStore(initialState: Subscriptions.State()) {
            Subscriptions()
        }

        await store.send(.addButtonTapped(.bills)) {
            $0.addItem = AddManualItem.State(group: .bills)
        }
    }

    @Test func deletingFromTheDetailScreenRemovesItAndClosesIt() async {
        var rent = subscription("Rent", amount: 5470)
        rent.manual = true
        let netflix = subscription("Netflix", amount: 15)
        let store = TestStore(initialState: Subscriptions.State(
            result: SubscriptionsResult(subscriptions: [netflix], bills: [rent], income: [], unavailableBanks: []),
            detail: StreamDetail.State(subscription: rent, isIncome: false)
        )) {
            Subscriptions()
        } withDependencies: {
            $0.plaid.deleteManualItem = { id in #expect(id == "Rent") }
        }

        await store.send(.detail(.presented(.deleteButtonTapped)))
        await store.receive(\.detail.presented.delegate.deleteTapped)
        await store.receive(\.deleteTapped) {
            $0.result?.bills = []
            $0.detail = nil
        }
        await store.receive(\.deleteResponse)
        #expect(store.state.items(in: .subscriptions) == [netflix])
    }
}

struct NetSummaryTests {
    @Test func subtractsEverythingUpFrontAndOnlyOtherSpendingAsItHappens() {
        var paycheck = subscription("Ford payroll", frequency: "BIWEEKLY", amount: 2400)
        paycheck.expenseKeys = []
        var spotify = subscription("Spotify", amount: 18.99)
        spotify.expenseKeys = ["plaid_sp_1"]
        var inNOut = subscription("In-N-Out", amount: 25.75)
        inNOut.hidden = true
        inNOut.expenseKeys = ["plaid_inn_1"]
        let mortgage = subscription("Mortgage", amount: 1283.77)
        var rent = subscription("Rent", amount: 5470)
        rent.manual = true

        let summary = NetSummary(
            recurring: SubscriptionsResult(
                subscriptions: [spotify, inNOut],
                bills: [mortgage, rent],
                income: [paycheck],
                unavailableBanks: []
            ),
            monthExpenses: [
                // Spotify's charge is already in Subscriptions, so it isn't counted again.
                ExpenseData(category: .misc, amount: 18.99, remoteId: "plaid_sp_1"),
                // In-N-Out is hidden, so it's ordinary spending.
                ExpenseData(category: .food, amount: 25.75, remoteId: "plaid_inn_1"),
                ExpenseData(category: .food, amount: 6.25, remoteId: "plaid_coffee"),
            ]
        )

        #expect(abs(summary.income - 5200) < 0.001)
        #expect(abs(summary.bills - 6753.77) < 0.001)
        #expect(abs(summary.subscriptions - 18.99) < 0.001)
        #expect(abs(summary.otherSpending - 32.00) < 0.001)
        #expect(abs(summary.net - (5200 - 6753.77 - 18.99 - 32.00)) < 0.001)
    }
}
