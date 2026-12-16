//
//  NetWorthView.swift
//  CheapSkate
//

import ComposableArchitecture
import SwiftUI

/// What the user owns minus what they owe, from the balances of their linked accounts. A Chase mortgage, for
/// example, counts as what's left on it.
struct NetWorthSummary: Equatable {
    struct Line: Equatable, Identifiable {
        var account: BankAccount
        var institutionName: String?
        var balance: Double

        var id: String { account.accountId }
    }

    /// Bank, investment, and other accounts, biggest first.
    var assets: [Line]
    /// Credit cards and loans, biggest first.
    var debts: [Line]
    /// Banks Plaid couldn't reach, so their accounts aren't counted.
    var unavailableBanks: [String]

    var totalAssets: Double { assets.map(\.balance).reduce(0, +) }
    var totalDebts: Double { debts.map(\.balance).reduce(0, +) }
    var netWorth: Double { totalAssets - totalDebts }

    /// Accounts without a balance are left out, since there's nothing to add up.
    init(banks: [Bank]) {
        let lines = banks.flatMap { bank in
            bank.accounts.compactMap { account in
                account.balance.map { Line(account: account, institutionName: bank.institutionName, balance: $0) }
            }
        }
        .sorted { $0.balance > $1.balance }
        assets = lines.filter { !$0.account.isDebt }
        debts = lines.filter(\.account.isDebt)
        unavailableBanks = banks.filter { $0.errorCode != nil }.map { $0.institutionName ?? "A bank" }
    }
}

/// The Net Worth tab: the total, then the accounts that make it up.
@Reducer
struct NetWorth {
    @ObservableState
    struct State: Equatable {
        /// Nil until the first load finishes.
        var summary: NetWorthSummary?
        var loadFailed = false
    }

    enum Action {
        case onAppear
        case refresh
        case banksResponse(TaskResult<[Bank]>)
    }

    @Dependency(\.plaid) var plaid

    private enum CancelID { case load }

    var body: some ReducerOf<Self> {
        Reduce { state, action in
            switch action {
            case .onAppear, .refresh:
                // Reloads on every visit so a bank linked on the Banks tab shows up here.
                state.loadFailed = false
                return .run { send in
                    await send(.banksResponse(TaskResult { try await plaid.listBanks() }))
                }
                .cancellable(id: CancelID.load, cancelInFlight: true)
            case .banksResponse(.success(let banks)):
                state.summary = NetWorthSummary(banks: banks)
                return .none
            case .banksResponse(.failure):
                // Keep any total already on screen; only an empty screen shows the error.
                state.loadFailed = true
                return .none
            }
        }
    }
}

struct NetWorthView: View {
    let store: StoreOf<NetWorth>

    var body: some View {
        NavigationStack {
            content
                .navigationTitle("Net Worth")
                .navigationBarTitleDisplayMode(.inline)
        }
        .onAppear {
            store.send(.onAppear)
        }
    }

    @ViewBuilder
    private var content: some View {
        if let summary = store.summary, !(summary.assets.isEmpty && summary.debts.isEmpty) {
            List {
                Section {
                    total(summary)
                }
                if !summary.assets.isEmpty {
                    Section("What you own") {
                        ForEach(summary.assets) { NetWorthRow(line: $0) }
                    }
                }
                if !summary.debts.isEmpty {
                    Section("What you owe") {
                        ForEach(summary.debts) { NetWorthRow(line: $0) }
                    }
                }
                if !summary.unavailableBanks.isEmpty {
                    Section {
                        Label(
                            "Couldn't reach \(summary.unavailableBanks.formatted(.list(type: .and))), so their accounts aren't counted. Check the Banks tab.",
                            systemImage: "exclamationmark.triangle.fill"
                        )
                        .font(.footnote)
                        .foregroundStyle(.orange)
                    }
                }
            }
            .refreshable {
                await store.send(.refresh).finish()
            }
        } else if store.summary != nil {
            ContentUnavailableView(
                "No balances yet",
                systemImage: "building.columns",
                description: Text("Link a bank on the Banks tab to see your net worth.")
            )
        } else if store.loadFailed {
            VStack(spacing: 12) {
                Text("Couldn't load your accounts.")
                    .foregroundStyle(.secondary)
                Button("Try again") { store.send(.refresh) }
            }
        } else {
            ProgressView()
        }
    }

    private func total(_ summary: NetWorthSummary) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Net worth")
                    .foregroundColor(.gray)
                Text(summary.netWorth.currency)
                    .font(.largeTitle.bold())
                    .foregroundColor(summary.netWorth < 0 ? .red : .green)
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
            }
            VStack(spacing: 6) {
                line("What you own", summary.totalAssets, sign: "+")
                line("What you owe", summary.totalDebts, sign: "−")
            }
        }
        .padding(.vertical, 8)
        .accessibilityElement(children: .combine)
    }

    private func line(_ title: String, _ amount: Double, sign: String) -> some View {
        HStack {
            Text(title)
                .foregroundStyle(.secondary)
            Spacer()
            Text("\(sign)\(amount.currency)")
                .monospacedDigit()
        }
        .font(.subheadline)
    }
}

struct NetWorthRow: View {
    let line: NetWorthSummary.Line

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: line.account.symbol)
                .foregroundStyle(.mint)
                .frame(width: 28)
            VStack(alignment: .leading, spacing: 2) {
                Text(line.account.name)
                Text([line.institutionName, line.account.mask.map { "••\($0)" }].compactMap { $0 }.joined(separator: " "))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            Text(line.balance.currency)
                .monospacedDigit()
        }
        .accessibilityElement(children: .combine)
    }
}

#Preview {
    NetWorthView(
        store: Store(initialState: NetWorth.State(summary: NetWorthSummary(banks: [
            Bank(itemId: "item_1", institutionName: "Chase", createdAt: 0, accounts: [
                BankAccount(accountId: "a", name: "Total Checking", mask: "1234", type: "depository", subtype: "checking", balance: 4_210.55),
                BankAccount(accountId: "b", name: "Sapphire Preferred", mask: "9012", type: "credit", subtype: "credit card", balance: 812.40),
                BankAccount(accountId: "c", name: "Home Mortgage", mask: "7788", type: "loan", subtype: "mortgage", balance: 312_450),
            ]),
            Bank(itemId: "item_2", institutionName: "Amex", createdAt: 1, accounts: [], errorCode: "ITEM_LOGIN_REQUIRED"),
        ]))) {
            NetWorth()
        }
    )
}
