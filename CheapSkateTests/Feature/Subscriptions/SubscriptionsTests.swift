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
        let result = SubscriptionsResult(subscriptions: [subscription("Netflix", amount: 15.49)], income: [], unavailableBanks: [])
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
        let result = SubscriptionsResult(subscriptions: [], income: [], unavailableBanks: [])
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
            income: [],
            unavailableBanks: []
        ))

        // 15 + 120/12 + 30 * 52/12; the unknown-frequency charge is left out.
        #expect(abs(state.monthlyTotal - 155) < 0.001)
    }

    @Test func switchingToIncomeShowsIncomeAndItsTotal() async {
        let paycheck = subscription("Acme Payroll", frequency: "BIWEEKLY", amount: 2400)
        let store = TestStore(initialState: Subscriptions.State(result: SubscriptionsResult(
            subscriptions: [subscription("Netflix", amount: 15)],
            income: [paycheck],
            unavailableBanks: []
        ))) {
            Subscriptions()
        }

        #expect(store.state.monthlyTotal == 15)
        await store.send(.binding(.set(\.kind, .income))) {
            $0.kind = .income
        }
        #expect(store.state.shown == [paycheck])
        // A biweekly 2,400 paycheck is 2,400 * 26 / 12 = 5,200 a month.
        #expect(abs(store.state.monthlyTotal - 5200) < 0.001)
    }
}
