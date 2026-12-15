//
//  StreamDetailView.swift
//  CheapSkate
//

import ComposableArchitecture
import SwiftUI

/// One recurring charge or income: its summary and every payment (or deposit) Plaid has for it.
@Reducer
struct StreamDetail {
    @ObservableState
    struct State: Equatable {
        var subscription: Subscription
        var isIncome: Bool
        /// Nil until the first load finishes.
        var transactions: [StreamTransaction]?
        var loadFailed = false

        var total: Double {
            (transactions ?? []).map(\.amount).reduce(0, +)
        }

        /// The typical amount: the median of the loaded payments, so a one-off (like an $80 adjustment among
        /// $3,940 paychecks) doesn't drag it down the way Plaid's average does. Plaid's average until they load.
        var usualAmount: Double {
            let amounts = (transactions ?? []).map(\.amount).sorted()
            guard !amounts.isEmpty else { return subscription.averageAmount }
            let middle = amounts.count / 2
            return amounts.count.isMultiple(of: 2) ? (amounts[middle - 1] + amounts[middle]) / 2 : amounts[middle]
        }
    }

    enum Action {
        case onAppear
        case refresh
        case response(TaskResult<[StreamTransaction]>)
        case deleteButtonTapped
        case delegate(Delegate)

        @CasePathable
        enum Delegate {
            /// Delete this manual item; Subs removes it and closes this screen.
            case deleteTapped
        }
    }

    @Dependency(\.plaid) var plaid

    var body: some ReducerOf<Self> {
        Reduce { state, action in
            switch action {
            case .onAppear:
                // Coming back from another screen keeps what's loaded; pull to refresh fetches again.
                // A manual item has no Plaid payments to load.
                guard state.transactions == nil, !state.subscription.manual else { return .none }
                return .send(.refresh)
            case .refresh:
                guard !state.subscription.manual else { return .none }
                state.loadFailed = false
                return .run { [itemId = state.subscription.itemId, streamId = state.subscription.streamId] send in
                    await send(.response(TaskResult { try await plaid.listStreamTransactions(itemId, streamId) }))
                }
            case .response(.success(let transactions)):
                state.transactions = transactions
                return .none
            case .response(.failure):
                state.loadFailed = true
                return .none
            case .deleteButtonTapped:
                return .send(.delegate(.deleteTapped))
            case .delegate:
                return .none
            }
        }
    }
}

struct StreamDetailView: View {
    let store: StoreOf<StreamDetail>

    private var subscription: Subscription { store.subscription }

    private var name: String {
        subscription.name.isEmpty ? "Recurring charge" : subscription.name
    }

    private var accountText: String {
        if let mask = subscription.accountMask {
            return "\(subscription.accountName) ••\(mask)"
        }
        return subscription.accountName
    }

    private var paymentsTitle: String {
        store.isIncome ? "Deposits" : "Payments"
    }

    var body: some View {
        List {
            Section {
                VStack(alignment: .leading, spacing: 4) {
                    Text(name)
                        .font(.title2.bold())
                    Text("\(subscription.frequencyText) · \(accountText)")
                        .foregroundStyle(.secondary)
                }
                .padding(.vertical, 4)
                .accessibilityElement(children: .combine)
                LabeledContent("Usually", value: store.usualAmount.currency)
                LabeledContent("Last", value: subscription.lastAmount.currency)
                if let next = subscription.nextDate {
                    LabeledContent("Next", value: next.formatted(.dateTime.month(.abbreviated).day().year()))
                }
                if let transactions = store.transactions, !transactions.isEmpty {
                    LabeledContent(store.isIncome ? "Total received" : "Total paid", value: store.total.currency)
                }
            }

            if subscription.manual {
                manualSections
            } else {
                Section {
                    payments
                } header: {
                    Text(paymentsTitle)
                } footer: {
                    if let footer = footerText {
                        Text(footer)
                    }
                }
            }
        }
        .navigationTitle(name)
        .navigationBarTitleDisplayMode(.inline)
        .refreshable {
            await store.send(.refresh).finish()
        }
        .onAppear {
            store.send(.onAppear)
        }
    }

    @ViewBuilder
    private var manualSections: some View {
        Section {
            Button("Delete", role: .destructive) {
                store.send(.deleteButtonTapped)
            }
        } footer: {
            Text("You added this by hand, so there are no bank \(paymentsTitle.lowercased()) to list.")
        }
    }

    @ViewBuilder
    private var payments: some View {
        if let transactions = store.transactions {
            if transactions.isEmpty {
                Text("Plaid doesn't have the individual \(paymentsTitle.lowercased()) for this one.")
                    .foregroundStyle(.secondary)
            }
            ForEach(transactions) { transaction in
                TransactionRow(transaction: transaction, isIncome: store.isIncome)
            }
        } else if store.loadFailed {
            VStack(alignment: .leading, spacing: 8) {
                Text("Couldn't load the \(paymentsTitle.lowercased()).")
                    .foregroundStyle(.secondary)
                Button("Try again") { store.send(.refresh) }
            }
        } else {
            HStack {
                Spacer()
                ProgressView()
                Spacer()
            }
        }
    }

    private var footerText: String? {
        guard let transactions = store.transactions, !transactions.isEmpty else { return nil }
        let count = transactions.count == 1
            ? "1 \(store.isIncome ? "deposit" : "payment")"
            : "\(transactions.count) \(paymentsTitle.lowercased())"
        guard let since = subscription.since else { return "\(count) that Plaid has." }
        return "\(count) since \(since.formatted(.dateTime.month(.abbreviated).day().year())), everything Plaid has."
    }
}

private struct TransactionRow: View {
    let transaction: StreamTransaction
    let isIncome: Bool

    private var dateText: String {
        transaction.day?.formatted(.dateTime.month(.abbreviated).day().year()) ?? transaction.date
    }

    var body: some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text(dateText)
                Text(transaction.pending ? "Pending · \(transaction.name)" : transaction.name)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Spacer()
            Text(isIncome ? "+\(transaction.amount.currency)" : transaction.amount.currency)
                .font(.body.monospacedDigit())
                .foregroundStyle(isIncome ? .green : .primary)
        }
        .accessibilityElement(children: .combine)
    }
}

#Preview {
    NavigationStack {
        StreamDetailView(
            store: Store(initialState: StreamDetail.State(
                subscription: Subscription(streamId: "a", itemId: "item_1", institutionName: "Chase", accountName: "TOTAL CHECKING", accountMask: "8958", name: "Ford Credit", category: "GENERAL_SERVICES", frequency: "MONTHLY", averageAmount: 506.11, lastAmount: 506.11, firstDate: "2026-09-27", lastDate: "2026-11-27", predictedNextDate: "2026-12-27", isActive: true, status: "MATURE"),
                isIncome: false,
                transactions: [
                    StreamTransaction(transactionId: "3", date: "2026-11-27", amount: 506.11, name: "Ford Credit", pending: false),
                    StreamTransaction(transactionId: "2", date: "2026-10-27", amount: 506.11, name: "Ford Credit", pending: false),
                    StreamTransaction(transactionId: "1", date: "2026-09-27", amount: 506.11, name: "Ford Credit", pending: false),
                ]
            )) {
                StreamDetail()
            }
        )
    }
}
