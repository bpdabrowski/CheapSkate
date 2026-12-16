//
//  BanksTests.swift
//  CheapSkateTests
//

import ComposableArchitecture
import Foundation
import Testing
@testable import CheapSkate

// Serialized: the load's cancel ID is shared across stores, so parallel tests would cancel each other's.
@MainActor
@Suite(.serialized)
struct BanksTests {
    let chase = Bank(itemId: "item_chase", institutionName: "Chase", createdAt: 1, accounts: [
        BankAccount(accountId: "chk", name: "Total Checking", mask: "1234", type: "depository", subtype: "checking"),
    ])
    let amex = Bank(itemId: "item_amex", institutionName: "Amex", createdAt: 2, accounts: [], errorCode: "ITEM_LOGIN_REQUIRED")

    @Test func loadsBanksOnAppear() async {
        let store = TestStore(initialState: Banks.State()) {
            Banks()
        } withDependencies: { [chase, amex] in
            $0.plaid.listBanks = { [chase, amex] }
        }

        await store.send(.onAppear)
        await store.receive(\.banksResponse.success) {
            $0.banks = [self.chase, self.amex]
        }
    }

    @Test func noBanksLoadsEmpty() async {
        let store = TestStore(initialState: Banks.State()) {
            Banks()
        } withDependencies: {
            $0.plaid.listBanks = { [] }
        }

        await store.send(.onAppear)
        await store.receive(\.banksResponse.success) {
            $0.banks = []
        }
    }

    @Test func loadFailureThenRetry() async {
        let fails = LockIsolated(true)
        let store = TestStore(initialState: Banks.State()) {
            Banks()
        } withDependencies: { [chase] in
            $0.plaid.listBanks = {
                if fails.value { throw NSError(domain: "functions", code: 13) }
                return [chase]
            }
        }

        await store.send(.onAppear)
        await store.receive(\.banksResponse.failure) {
            $0.loadFailed = true
        }
        fails.setValue(false)
        await store.send(.refresh) {
            $0.loadFailed = false
        }
        await store.receive(\.banksResponse.success) {
            $0.banks = [self.chase]
        }
    }

    @Test func addingABankReloadsTheList() async {
        let store = TestStore(initialState: Banks.State(banks: [chase])) {
            Banks()
        } withDependencies: { [chase, amex] in
            $0.plaid.listBanks = { [chase, amex] }
        }

        await store.send(.addButtonTapped(.bank)) {
            $0.addBank = BankLink.State(isSheet: true)
        }
        await store.send(.addBank(.presented(.delegate(.bankLinked))))
        await store.receive(\.refresh)
        await store.receive(\.banksResponse.success) {
            $0.banks = [self.chase, self.amex]
        }
    }

    @Test func addingAnInvestmentAccountOpensLinkForInvestments() async {
        let store = TestStore(initialState: Banks.State(banks: [chase])) {
            Banks()
        }

        await store.send(.addButtonTapped(.investments)) {
            $0.addBank = BankLink.State(isSheet: true, kind: .investments)
        }
    }

    @Test func linkingFirstBankShowsTheList() async {
        let store = TestStore(initialState: Banks.State(banks: [])) {
            Banks()
        } withDependencies: { [chase] in
            $0.plaid.listBanks = { [chase] }
        }

        await store.send(.bankLink(.delegate(.bankLinked)))
        await store.receive(\.refresh)
        await store.receive(\.banksResponse.success) {
            $0.banks = [self.chase]
        }
    }

    @Test func tappingABankOpensItsDetail() async {
        let store = TestStore(initialState: Banks.State(banks: [chase])) {
            Banks()
        }

        await store.send(.bankTapped(chase)) {
            $0.detail = BankDetail.State(bank: self.chase)
            #expect($0.detail?.bankLink.itemId == "item_chase")
        }
    }

    @Test func updatingABankRefreshesItsDetail() async {
        let checking = BankAccount(accountId: "sav", name: "Savings", mask: "5678", type: "depository", subtype: "savings")
        var updatedChase = chase
        updatedChase.accounts.append(checking)
        let store = TestStore(initialState: Banks.State(banks: [chase], detail: BankDetail.State(bank: chase))) {
            Banks()
        } withDependencies: { [updatedChase] in
            $0.plaid.listBanks = { [updatedChase] }
        }

        await store.send(.detail(.presented(.delegate(.bankUpdated))))
        await store.receive(\.refresh)
        await store.receive(\.banksResponse.success) {
            $0.banks = [updatedChase]
            $0.detail?.bank = updatedChase
        }
    }

    @Test func manageAccountsOpensLinkInUpdateMode() async {
        let store = TestStore(initialState: BankDetail.State(bank: chase)) {
            BankDetail()
        } withDependencies: {
            $0.plaid.createLinkToken = { itemId, _ in
                #expect(itemId == "item_chase")
                return "link-sandbox-update-token"
            }
        }

        await store.send(.manageAccountsButtonTapped)
        await store.receive(\.bankLink.connectButtonTapped) {
            $0.bankLink.status = .loading
        }
        await store.receive(\.bankLink.linkTokenResponse.success) {
            $0.bankLink.linkToken = "link-sandbox-update-token"
            $0.bankLink.status = .linking
        }
    }

    @Test func reconnectNeededWhenLoginExpired() {
        #expect(BankDetail.State(bank: amex).needsReconnect)
        #expect(!BankDetail.State(bank: chase).needsReconnect)
    }

    @Test func turningOnSpendingSavesAndRefreshes() async {
        let store = TestStore(initialState: BankDetail.State(bank: chase)) {
            BankDetail()
        } withDependencies: {
            $0.plaid.setAccountSpending = { itemId, accountId, countsAsSpending in
                #expect(itemId == "item_chase")
                #expect(accountId == "chk")
                #expect(countsAsSpending)
                return PlaidSyncResult(upserted: 43, removed: 0)
            }
        }

        await store.send(.spendingToggled(accountId: "chk", countsAsSpending: true)) {
            $0.bank.accounts[0].countsAsSpending = true
            $0.savingSpendingIds = ["chk"]
        }
        await store.receive(\.spendingResponse) {
            $0.savingSpendingIds = []
        }
        await store.receive(\.delegate.bankUpdated)
    }

    @Test func failedSpendingChangeFlipsTheSwitchBack() async {
        let store = TestStore(initialState: BankDetail.State(bank: chase)) {
            BankDetail()
        } withDependencies: {
            $0.plaid.setAccountSpending = { _, _, _ in throw NSError(domain: "functions", code: 13) }
        }

        await store.send(.spendingToggled(accountId: "chk", countsAsSpending: true)) {
            $0.bank.accounts[0].countsAsSpending = true
            $0.savingSpendingIds = ["chk"]
        }
        await store.receive(\.spendingResponse) {
            $0.savingSpendingIds = []
            $0.bank.accounts[0].countsAsSpending = false
            $0.settingError = "Couldn't change that account. Please try again."
        }
    }

    @Test func turningOffSubsSavesAndRefreshes() async {
        var bank = chase
        bank.accounts[0].tracksSubscriptions = true
        let store = TestStore(initialState: BankDetail.State(bank: bank)) {
            BankDetail()
        } withDependencies: {
            $0.plaid.setAccountSubscriptions = { itemId, accountId, tracksSubscriptions in
                #expect(itemId == "item_chase")
                #expect(accountId == "chk")
                #expect(!tracksSubscriptions)
            }
        }

        await store.send(.subscriptionsToggled(accountId: "chk", tracksSubscriptions: false)) {
            $0.bank.accounts[0].tracksSubscriptions = false
            $0.savingSubscriptionIds = ["chk"]
        }
        await store.receive(\.subscriptionsResponse) {
            $0.savingSubscriptionIds = []
        }
        await store.receive(\.delegate.bankUpdated)
    }

    @Test func failedSubsChangeFlipsTheSwitchBack() async {
        let store = TestStore(initialState: BankDetail.State(bank: chase)) {
            BankDetail()
        } withDependencies: {
            $0.plaid.setAccountSubscriptions = { _, _, _ in throw NSError(domain: "functions", code: 13) }
        }

        await store.send(.subscriptionsToggled(accountId: "chk", tracksSubscriptions: true)) {
            $0.bank.accounts[0].tracksSubscriptions = true
            $0.savingSubscriptionIds = ["chk"]
        }
        await store.receive(\.subscriptionsResponse) {
            $0.savingSubscriptionIds = []
            $0.bank.accounts[0].tracksSubscriptions = false
            $0.settingError = "Couldn't change that account. Please try again."
        }
    }
}
