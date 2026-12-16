//
//  BankDetailView.swift
//  CheapSkate
//

import ComposableArchitecture
import SwiftUI

/// One linked bank: its accounts, and Plaid Link's update mode to change which accounts are shared or to sign in again.
@Reducer
struct BankDetail {
    @ObservableState
    struct State: Equatable {
        var bank: Bank
        /// Link in update mode for this bank.
        var bankLink: BankLink.State
        /// Accounts whose Spending switch is saving; it's disabled until saving finishes.
        var savingSpendingIds: Set<String> = []
        /// Accounts whose Subs switch is saving; it's disabled until saving finishes.
        var savingSubscriptionIds: Set<String> = []
        var settingError: String?

        init(bank: Bank) {
            self.bank = bank
            self.bankLink = BankLink.State(itemId: bank.itemId, kind: bank.kind)
        }

        /// Plaid can't reach the bank until the user signs in again.
        var needsReconnect: Bool {
            bank.errorCode == "ITEM_LOGIN_REQUIRED"
        }
    }

    enum Action {
        case manageAccountsButtonTapped
        case spendingToggled(accountId: String, countsAsSpending: Bool)
        case spendingResponse(accountId: String, countsAsSpending: Bool, TaskResult<PlaidSyncResult>)
        case subscriptionsToggled(accountId: String, tracksSubscriptions: Bool)
        case subscriptionsResponse(accountId: String, tracksSubscriptions: Bool, TaskResult<Void>)
        case bankLink(BankLink.Action)
        case delegate(Delegate)

        @CasePathable
        enum Delegate {
            case bankUpdated
        }
    }

    @Dependency(\.plaid) var plaid

    var body: some ReducerOf<Self> {
        Scope(state: \.bankLink, action: \.bankLink) {
            BankLink()
        }
        Reduce { state, action in
            switch action {
            case .manageAccountsButtonTapped:
                // Straight into Link; no intro screen, since the user already knows this bank.
                return .send(.bankLink(.connectButtonTapped))
            case let .spendingToggled(accountId, countsAsSpending):
                guard let index = state.bank.accounts.firstIndex(where: { $0.accountId == accountId }) else {
                    return .none
                }
                // Flip the switch now; it flips back if saving fails.
                state.bank.accounts[index].countsAsSpending = countsAsSpending
                state.savingSpendingIds.insert(accountId)
                state.settingError = nil
                return .run { [itemId = state.bank.itemId] send in
                    await send(.spendingResponse(accountId: accountId, countsAsSpending: countsAsSpending, TaskResult {
                        try await plaid.setAccountSpending(itemId, accountId, countsAsSpending)
                    }))
                }
            case .spendingResponse(let accountId, _, .success):
                state.savingSpendingIds.remove(accountId)
                return .send(.delegate(.bankUpdated))
            case let .spendingResponse(accountId, countsAsSpending, .failure):
                state.savingSpendingIds.remove(accountId)
                if let index = state.bank.accounts.firstIndex(where: { $0.accountId == accountId }) {
                    state.bank.accounts[index].countsAsSpending = !countsAsSpending
                }
                state.settingError = "Couldn't change that account. Please try again."
                return .none
            case let .subscriptionsToggled(accountId, tracksSubscriptions):
                guard let index = state.bank.accounts.firstIndex(where: { $0.accountId == accountId }) else {
                    return .none
                }
                // Flip the switch now; it flips back if saving fails.
                state.bank.accounts[index].tracksSubscriptions = tracksSubscriptions
                state.savingSubscriptionIds.insert(accountId)
                state.settingError = nil
                return .run { [itemId = state.bank.itemId] send in
                    await send(.subscriptionsResponse(accountId: accountId, tracksSubscriptions: tracksSubscriptions, TaskResult {
                        try await plaid.setAccountSubscriptions(itemId, accountId, tracksSubscriptions)
                    }))
                }
            case .subscriptionsResponse(let accountId, _, .success):
                state.savingSubscriptionIds.remove(accountId)
                return .send(.delegate(.bankUpdated))
            case let .subscriptionsResponse(accountId, tracksSubscriptions, .failure):
                state.savingSubscriptionIds.remove(accountId)
                if let index = state.bank.accounts.firstIndex(where: { $0.accountId == accountId }) {
                    state.bank.accounts[index].tracksSubscriptions = !tracksSubscriptions
                }
                state.settingError = "Couldn't change that account. Please try again."
                return .none
            case .bankLink(.delegate(.bankLinked)):
                return .send(.delegate(.bankUpdated))
            case .bankLink, .delegate:
                return .none
            }
        }
    }
}

struct BankDetailView: View {
    let store: StoreOf<BankDetail>

    private var bankName: String {
        store.bank.institutionName ?? "Bank"
    }

    var body: some View {
        List {
            if store.bank.errorCode != nil {
                Section {
                    Label(
                        store.needsReconnect
                            ? "\(bankName) needs you to sign in again before CheapSkate can import new purchases."
                            : "Couldn't reach \(bankName) right now.",
                        systemImage: "exclamationmark.triangle.fill"
                    )
                    .foregroundStyle(.orange)
                }
            }

            if !store.bank.accounts.isEmpty {
                Section {
                    ForEach(store.bank.accounts) { account in
                        VStack(spacing: 16) {
                            AccountRow(account: account)
                            // Investment logins have no transactions, so there's nothing for these to turn on.
                            if store.bank.kind == .bank {
                                accountToggles(account)
                            }
                        }
                        .font(.subheadline)
                        .tint(.mint)
                        .padding(.vertical, 6)
                    }
                    if let settingError = store.settingError {
                        Text(settingError)
                            .foregroundStyle(.red)
                    }
                } header: {
                    Text("Shared accounts")
                } footer: {
                    Text(store.bank.kind == .investments
                        ? "These balances count toward your net worth."
                        : "Spending: purchases show up as expenses. Turning it off removes them; turning it back on brings them back.\nCash Flow: recurring charges and income show up in the Cash Flow tab.")
                }
            }

            Section {
                Button(store.needsReconnect ? "Reconnect \(bankName)" : "Manage accounts") {
                    store.send(.manageAccountsButtonTapped)
                }
                .disabled(store.bankLink.status.isBusy)
                status
            } footer: {
                Text(store.bank.kind == .investments
                    ? "Choose which \(bankName) accounts CheapSkate can see."
                    : "Choose which \(bankName) accounts CheapSkate can see. Expenses already imported stay.")
            }
        }
        .navigationTitle(bankName)
        .navigationBarTitleDisplayMode(.inline)
        .plaidLink(store: store.scope(state: \.bankLink, action: \.bankLink))
    }

    @ViewBuilder
    private func accountToggles(_ account: BankAccount) -> some View {
        Toggle("Spending", isOn: Binding(
            get: { account.countsAsSpending },
            set: { store.send(.spendingToggled(accountId: account.accountId, countsAsSpending: $0)) }
        ))
        .disabled(store.savingSpendingIds.contains(account.accountId))
        Toggle("Cash Flow", isOn: Binding(
            get: { account.tracksSubscriptions },
            set: { store.send(.subscriptionsToggled(accountId: account.accountId, tracksSubscriptions: $0)) }
        ))
        .disabled(store.savingSubscriptionIds.contains(account.accountId))
    }

    @ViewBuilder
    private var status: some View {
        switch store.bankLink.status {
        case .idle, .linking:
            EmptyView()
        case .loading:
            ProgressView("Opening \(bankName)…")
        case .importing:
            ProgressView("Updating accounts…")
        case .linked:
            Label("Accounts updated", systemImage: "checkmark.circle.fill")
                .foregroundStyle(.green)
        case .failed(let message):
            Text(message)
                .foregroundStyle(.red)
        }
    }
}

#Preview {
    NavigationStack {
        BankDetailView(
            store: Store(initialState: BankDetail.State(bank: Bank(
                itemId: "item_1",
                institutionName: "Chase",
                createdAt: 0,
                accounts: [
                    BankAccount(accountId: "b", name: "Sapphire Preferred", mask: "9012", type: "credit", subtype: "credit card", countsAsSpending: true),
                    BankAccount(accountId: "c", name: "Total Checking", mask: "1234", type: "depository", subtype: "checking"),
                ]
            ))) {
                BankDetail()
            }
        )
    }
}
