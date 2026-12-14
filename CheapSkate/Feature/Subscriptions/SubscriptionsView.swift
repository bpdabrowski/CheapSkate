//
//  SubscriptionsView.swift
//  CheapSkate
//

import ComposableArchitecture
import SwiftUI

/// The Subs tab: recurring charges and income from the last 3 months across every account tracked in Subs.
@Reducer
struct Subscriptions {
    @ObservableState
    struct State: Equatable {
        /// Nil until the first load finishes.
        var result: SubscriptionsResult?
        var loadFailed = false
        var kind: Kind = .charges

        /// The charges or income being shown.
        var shown: [Subscription] {
            switch kind {
            case .charges: result?.subscriptions ?? []
            case .income: result?.income ?? []
            }
        }

        /// Everything shown, spread over a month, for streams Plaid knows the frequency of.
        var monthlyTotal: Double {
            shown.compactMap(\.monthlyAmount).reduce(0, +)
        }
    }

    enum Kind: String, CaseIterable, Hashable {
        case charges = "Subscriptions"
        case income = "Income"
    }

    enum Action: BindableAction {
        case binding(BindingAction<State>)
        case onAppear
        case refresh
        case response(TaskResult<SubscriptionsResult>)
    }

    @Dependency(\.plaid) var plaid

    private enum CancelID { case load }

    var body: some ReducerOf<Self> {
        BindingReducer()
        Reduce { state, action in
            switch action {
            case .binding:
                return .none
            case .onAppear, .refresh:
                // Reloads every time the tab shows, so changes to an account's Subs switch appear right away.
                state.loadFailed = false
                return .run { send in
                    await send(.response(TaskResult { try await plaid.listSubscriptions() }))
                }
                .cancellable(id: CancelID.load, cancelInFlight: true)
            case .response(.success(let result)):
                state.result = result
                return .none
            case .response(.failure):
                // Keep anything already on screen; only an empty screen shows the error.
                state.loadFailed = true
                return .none
            }
        }
    }
}

struct SubscriptionsView: View {
    @Bindable var store: StoreOf<Subscriptions>

    var body: some View {
        NavigationStack {
            content
                .navigationTitle("Subs")
                .navigationBarTitleDisplayMode(.inline)
        }
        .onAppear {
            store.send(.onAppear)
        }
    }

    @ViewBuilder
    private var content: some View {
        if let result = store.result {
            List {
                Section {
                    Picker("Show", selection: $store.kind) {
                        ForEach(Subscriptions.Kind.allCases, id: \.self) { kind in
                            Text(kind.rawValue)
                        }
                    }
                    .pickerStyle(.segmented)
                    .listRowBackground(Color.clear)
                    .listRowInsets(EdgeInsets())
                }

                Section {
                    MonthlyTotalHeader(kind: store.kind, total: store.monthlyTotal, count: store.shown.count)
                }

                ForEach(result.unavailableBanks, id: \.itemId) { bank in
                    Label(
                        "Couldn't load \(bank.institutionName ?? "a bank"). Check it in the Banks tab.",
                        systemImage: "exclamationmark.triangle.fill"
                    )
                    .foregroundStyle(.orange)
                }

                if store.shown.isEmpty {
                    Text(store.kind == .charges
                        ? "No recurring charges in the last 3 months. Turn on Subs for an account in the Banks tab to track it here."
                        : "No recurring income in the last 3 months. Turn on Subs for the account your pay goes into in the Banks tab.")
                        .foregroundStyle(.secondary)
                } else {
                    Section {
                        ForEach(store.shown) { subscription in
                            SubscriptionRow(subscription: subscription, isIncome: store.kind == .income)
                        }
                    } footer: {
                        Text(store.kind == .charges
                            ? "Recurring charges from the last 3 months, detected by Plaid."
                            : "Recurring deposits from the last 3 months, detected by Plaid.")
                    }
                }
            }
            .refreshable {
                await store.send(.refresh).finish()
            }
        } else if store.loadFailed {
            VStack(spacing: 12) {
                Text("Couldn't load your subscriptions.")
                    .foregroundStyle(.secondary)
                Button("Try again") { store.send(.refresh) }
            }
        } else {
            ProgressView()
        }
    }
}

private struct MonthlyTotalHeader: View {
    let kind: Subscriptions.Kind
    let total: Double
    let count: Int

    private var countText: String {
        switch kind {
        case .charges: count == 1 ? "1 recurring charge" : "\(count) recurring charges"
        case .income: count == 1 ? "1 recurring deposit" : "\(count) recurring deposits"
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(kind == .charges ? "About \(total.currency) a month" : "About \(total.currency) a month coming in")
                .font(.title2.bold())
            Text(countText)
                .foregroundStyle(.secondary)
        }
        .padding(.vertical, 4)
        .accessibilityElement(children: .combine)
    }
}

private struct SubscriptionRow: View {
    let subscription: Subscription
    let isIncome: Bool

    private var accountText: String {
        if let mask = subscription.accountMask {
            return "\(subscription.accountName) ••\(mask)"
        }
        return subscription.accountName
    }

    private var nextText: String? {
        subscription.nextDate.map { "Next \($0.formatted(.dateTime.month(.abbreviated).day()))" }
    }

    private var symbol: String {
        switch subscription.category {
        case "ENTERTAINMENT": "play.tv"
        case "FOOD_AND_DRINK": "fork.knife"
        case "RENT_AND_UTILITIES": "house"
        case "TRANSPORTATION": "car"
        case "MEDICAL": "cross.case"
        case "PERSONAL_CARE": "figure.run"
        case "LOAN_PAYMENTS": "doc.text"
        case "INCOME": "dollarsign.circle"
        case "TRANSFER_IN": "arrow.down.circle"
        default: "repeat"
        }
    }

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: symbol)
                .foregroundStyle(.mint)
                .frame(width: 28)
            VStack(alignment: .leading, spacing: 2) {
                Text(subscription.name.isEmpty ? "Recurring charge" : subscription.name)
                    .lineLimit(1)
                Text("\(subscription.frequencyText) · \(accountText)")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Spacer()
            VStack(alignment: .trailing, spacing: 2) {
                Text(isIncome ? "+\(subscription.lastAmount.currency)" : subscription.lastAmount.currency)
                    .font(.headline.monospacedDigit())
                    .foregroundStyle(isIncome ? .green : .primary)
                if let nextText {
                    Text(nextText)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
        }
        .accessibilityElement(children: .combine)
    }
}

#Preview {
    SubscriptionsView(
        store: Store(initialState: Subscriptions.State(result: SubscriptionsResult(
            subscriptions: [
                Subscription(streamId: "a", itemId: "item_1", institutionName: "Chase", accountName: "Sapphire", accountMask: "9012", name: "Netflix", category: "ENTERTAINMENT", frequency: "MONTHLY", averageAmount: 15.49, lastAmount: 15.49, lastDate: "2026-12-01", predictedNextDate: "2027-01-01", isActive: true, status: "MATURE"),
                Subscription(streamId: "b", itemId: "item_1", institutionName: "Chase", accountName: "Total Checking", accountMask: "1234", name: "Gym", category: "PERSONAL_CARE", frequency: "MONTHLY", averageAmount: 40, lastAmount: 40, lastDate: "2026-12-05", predictedNextDate: "2027-01-05", isActive: true, status: "MATURE"),
            ],
            income: [
                Subscription(streamId: "c", itemId: "item_1", institutionName: "Chase", accountName: "Total Checking", accountMask: "1234", name: "Acme Payroll", category: "INCOME", frequency: "BIWEEKLY", averageAmount: 2500, lastAmount: 2500, lastDate: "2026-12-05", predictedNextDate: "2026-12-19", isActive: true, status: "MATURE"),
            ],
            unavailableBanks: []
        ))) {
            Subscriptions()
        }
    )
}
