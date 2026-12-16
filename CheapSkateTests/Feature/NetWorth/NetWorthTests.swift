//
//  NetWorthTests.swift
//  CheapSkateTests
//

import ComposableArchitecture
import Foundation
import Testing
@testable import CheapSkate

// Serialized: the load's cancel ID is shared across stores, so parallel tests would cancel each other's.
@MainActor
@Suite(.serialized)
struct NetWorthTests {
    let checking = BankAccount(accountId: "chk", name: "Total Checking", mask: "1234", type: "depository", subtype: "checking", balance: 4_000)
    let savings = BankAccount(accountId: "sav", name: "Savings", mask: "5678", type: "depository", subtype: "savings", balance: 20_000)
    let card = BankAccount(accountId: "cc", name: "Sapphire", mask: "9012", type: "credit", subtype: "credit card", balance: 500)
    let mortgage = BankAccount(accountId: "mtg", name: "Home Mortgage", mask: "7788", type: "loan", subtype: "mortgage", balance: 300_000)

    @Test func cashNetsAgainstCreditCardsAndTheMortgageGoesWithHome() {
        let summary = NetWorthSummary(banks: [
            Bank(itemId: "item_chase", institutionName: "Chase", createdAt: 1, accounts: [checking, card, mortgage, savings]),
        ])

        #expect(summary.groups == [.cash, .home])
        #expect(summary.owned(in: .cash).map(\.id) == ["sav", "chk"])
        #expect(summary.owed(in: .cash).map(\.id) == ["cc"])
        #expect(summary.total(of: .cash) == 23_500)
        #expect(summary.owed(in: .home).map(\.id) == ["mtg"])
        #expect(summary.owed(in: .home).first?.detail == "Chase ••7788")
        #expect(summary.netWorth == -276_500)
    }

    @Test func groupsInvestmentsRetirementAndLoansByPlaidSubtype() {
        func account(_ id: String, _ type: String, _ subtype: String?) -> BankAccount {
            BankAccount(accountId: id, name: id, type: type, subtype: subtype, balance: 1)
        }
        let summary = NetWorthSummary(banks: [
            Bank(itemId: "item_fidelity", institutionName: "Fidelity", createdAt: 1, accounts: [
                account("brokerage", "investment", "brokerage"),
                account("crypto", "investment", "crypto exchange"),
                account("401k", "investment", "401k"),
                account("403b", "investment", "403B"),
                account("roth", "investment", "roth"),
                account("hsa", "depository", "hsa"),
                account("student", "loan", "student"),
                account("auto", "loan", "auto"),
                account("heloc", "loan", "home equity"),
            ]),
        ])

        #expect(Set(summary.owned(in: .investments).map(\.id)) == ["brokerage", "crypto"])
        #expect(Set(summary.owned(in: .retirement).map(\.id)) == ["401k", "403b", "roth", "hsa"])
        #expect(Set(summary.owed(in: .loans).map(\.id)) == ["student", "auto"])
        #expect(summary.owed(in: .home).map(\.id) == ["heloc"])
        #expect(summary.groups == [.investments, .retirement, .loans, .home])
    }

    @Test func leavesOutAccountsWithoutABalanceAndNamesUnreachableBanks() {
        var noBalance = checking
        noBalance.balance = nil
        let summary = NetWorthSummary(banks: [
            Bank(itemId: "item_chase", institutionName: "Chase", createdAt: 1, accounts: [noBalance, savings]),
            Bank(itemId: "item_amex", institutionName: "Amex", createdAt: 2, accounts: [], errorCode: "ITEM_LOGIN_REQUIRED"),
        ])

        #expect(summary.lines.map(\.id) == ["sav"])
        #expect(summary.netWorth == 20_000)
        #expect(summary.unavailableBanks == ["Amex"])
    }

    @Test func loadsOnAppear() async {
        let banks = [Bank(itemId: "item_chase", institutionName: "Chase", createdAt: 1, accounts: [checking, mortgage])]
        let store = TestStore(initialState: NetWorth.State()) {
            NetWorth()
        } withDependencies: {
            $0.plaid.listBanks = { banks }
            $0.plaid.listLoans = { [] }
            $0.plaid.listHomes = { [] }
        }

        await store.send(.onAppear)
        await store.receive(\.accountsResponse.success) {
            $0.summary = NetWorthSummary(banks: banks)
        }
    }

    @Test func loadFailureThenRetry() async {
        let fails = LockIsolated(true)
        let banks = [Bank(itemId: "item_chase", institutionName: "Chase", createdAt: 1, accounts: [mortgage])]
        let store = TestStore(initialState: NetWorth.State()) {
            NetWorth()
        } withDependencies: {
            $0.plaid.listBanks = {
                if fails.value { throw NSError(domain: "functions", code: 13) }
                return banks
            }
            $0.plaid.listLoans = { [] }
            $0.plaid.listHomes = { [] }
        }

        await store.send(.onAppear)
        await store.receive(\.accountsResponse.failure) {
            $0.loadFailed = true
        }
        fails.setValue(false)
        await store.send(.refresh) {
            $0.loadFailed = false
        }
        await store.receive(\.accountsResponse.success) {
            $0.summary = NetWorthSummary(banks: banks)
        }
    }

    // MARK: Loans entered from statements

    let studentLoans = Loan(
        id: "loan_1",
        name: "Nelnet",
        asOf: "2026-11-18",
        paymentDay: 10,
        groups: [LoanGroup(name: "AA", rate: 4.25, principal: 969.57, accruedInterest: 1.02, monthlyPayment: 5.56)],
        balance: 967.51
    )

    @Test func enteredLoansCountAgainstNetWorth() {
        let summary = NetWorthSummary(
            banks: [Bank(itemId: "item_chase", institutionName: "Chase", createdAt: 1, accounts: [checking])],
            loans: [studentLoans]
        )

        #expect(summary.owed(in: .loans).map(\.id) == ["loan_1"])
        #expect(summary.owed(in: .loans).first?.loanId == "loan_1")
        #expect(summary.netWorth == 4_000 - 967.51)
    }

    @Test func homeValueNetsAgainstTheMortgageOnceLookedUp() {
        let summary = NetWorthSummary(
            banks: [Bank(itemId: "item_chase", institutionName: "Chase", createdAt: 1, accounts: [checking, mortgage])],
            homes: [
                Home(id: "home_1", name: "Home", value: 845_000, valueUpdatedAt: 1_765_800_000_000),
                Home(id: "home_2", name: "Cabin", value: nil, valueUpdatedAt: nil),
            ]
        )

        #expect(summary.owned(in: .home).map(\.id) == ["home_1"])
        #expect(summary.owned(in: .home).first?.detail.hasPrefix("Zillow estimate, updated") == true)
        #expect(summary.total(of: .home) == 545_000)
        #expect(summary.netWorth == 845_000 + 4_000 - 300_000)
    }

    @Test func tappingACardOpensItsGroup() async {
        let store = TestStore(initialState: NetWorth.State()) {
            NetWorth()
        }

        await store.send(.binding(.set(\.openGroup, .home))) {
            $0.openGroup = .home
        }
    }

    @Test func deletingTheLastLoanClosesLoansAndReloads() async {
        let banks = [Bank(itemId: "item_chase", institutionName: "Chase", createdAt: 1, accounts: [checking])]
        let deleted = LockIsolated<String?>(nil)
        let store = TestStore(initialState: NetWorth.State(
            summary: NetWorthSummary(banks: banks, loans: [studentLoans]),
            openGroup: .loans
        )) {
            NetWorth()
        } withDependencies: {
            $0.plaid.deleteLoan = { id in deleted.setValue(id) }
            $0.plaid.listBanks = { banks }
            $0.plaid.listLoans = { [] }
            $0.plaid.listHomes = { [] }
        }

        await store.send(.deleteLoanTapped(id: "loan_1")) {
            $0.summary = NetWorthSummary(banks: banks)
            $0.openGroup = nil
        }
        await store.receive(\.deleteLoanResponse.success)
        await store.receive(\.refresh)
        await store.receive(\.accountsResponse.success)
        #expect(deleted.value == "loan_1")
    }
}
