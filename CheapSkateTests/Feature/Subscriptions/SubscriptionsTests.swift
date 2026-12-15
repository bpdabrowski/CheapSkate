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
}
