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
        /// Accounts whose spending switch is saving; their switches are disabled until it finishes.
        var savingAccountIds: Set<String> = []
        var spendingError: String?

        init(bank: Bank) {
            self.bank = bank
            self.bankLink = BankLink.State(itemId: bank.itemId)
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
                state.savingAccountIds.insert(accountId)
                state.spendingError = nil
                return .run { [itemId = state.bank.itemId] send in
                    await send(.spendingResponse(accountId: accountId, countsAsSpending: countsAsSpending, TaskResult {
                        try await plaid.setAccountSpending(itemId, accountId, countsAsSpending)
                    }))
                }
            case .spendingResponse(let accountId, _, .success):
                state.savingAccountIds.remove(accountId)
                return .send(.delegate(.bankUpdated))
            case let .spendingResponse(accountId, countsAsSpending, .failure):
                state.savingAccountIds.remove(accountId)
                if let index = state.bank.accounts.firstIndex(where: { $0.accountId == accountId }) {
                    state.bank.accounts[index].countsAsSpending = !countsAsSpending
                }
                state.spendingError = "Couldn't change that account. Please try again."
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
                        Toggle(isOn: Binding(
                            get: { account.countsAsSpending },
                            set: { store.send(.spendingToggled(accountId: account.accountId, countsAsSpending: $0)) }
                        )) {
                            AccountRow(account: account)
                        }
                        .tint(.mint)
                        .disabled(store.savingAccountIds.contains(account.accountId))
                        .accessibilityHint("Counts as spending")
                    }
                    if let spendingError = store.spendingError {
                        Text(spendingError)
                            .foregroundStyle(.red)
                    }
                } header: {
                    Text("Shared accounts")
                } footer: {
                    Text("Switched-on accounts count as spending: their purchases show up as expenses. Turning one off removes its expenses; turning it back on brings them back.")
                }
            }

            Section {
                Button(store.needsReconnect ? "Reconnect \(bankName)" : "Manage accounts") {
                    store.send(.manageAccountsButtonTapped)
                }
                .disabled(store.bankLink.status.isBusy)
                status
            } footer: {
                Text("Choose which \(bankName) accounts CheapSkate can see. Expenses already imported stay.")
            }
        }
        .navigationTitle(bankName)
        .navigationBarTitleDisplayMode(.inline)
        .plaidLink(store: store.scope(state: \.bankLink, action: \.bankLink))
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
