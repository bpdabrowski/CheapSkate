//
//  SubscriptionsView.swift
//  CheapSkate
//

import ComposableArchitecture
import SwiftUI

/// The Subs tab: recurring charges from the last 3 months across every account tracked in Subs.
@Reducer
struct Subscriptions {
    @ObservableState
    struct State: Equatable {
        /// Nil until the first load finishes.
        var result: SubscriptionsResult?
        var loadFailed = false

        /// Every charge spread over a month, for charges Plaid knows the frequency of.
        var monthlyTotal: Double {
            (result?.subscriptions ?? []).compactMap(\.monthlyAmount).reduce(0, +)
        }
    }

    enum Action {
        case onAppear
        case refresh
        case response(TaskResult<SubscriptionsResult>)
    }

    @Dependency(\.plaid) var plaid

    private enum CancelID { case load }

    var body: some ReducerOf<Self> {
        Reduce { state, action in
            switch action {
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
    let store: StoreOf<Subscriptions>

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
                    MonthlyTotalHeader(total: store.monthlyTotal, count: result.subscriptions.count)
                }

                ForEach(result.unavailableBanks, id: \.itemId) { bank in
                    Label(
                        "Couldn't load charges from \(bank.institutionName ?? "a bank"). Check it in the Banks tab.",
                        systemImage: "exclamationmark.triangle.fill"
                    )
                    .foregroundStyle(.orange)
                }

                if result.subscriptions.isEmpty {
                    Text("No recurring charges in the last 3 months. Turn on Subs for an account in the Banks tab to track it here.")
                        .foregroundStyle(.secondary)
                } else {
                    Section {
                        ForEach(result.subscriptions) { subscription in
                            SubscriptionRow(subscription: subscription)
                        }
                    } footer: {
                        Text("Recurring charges from the last 3 months, detected by Plaid.")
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
    let total: Double
    let count: Int

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("About \(total.currency) a month")
                .font(.title2.bold())
            Text(count == 1 ? "1 recurring charge" : "\(count) recurring charges")
                .foregroundStyle(.secondary)
        }
        .padding(.vertical, 4)
        .accessibilityElement(children: .combine)
    }
}

private struct SubscriptionRow: View {
    let subscription: Subscription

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
                Text(subscription.lastAmount.currency)
                    .font(.headline.monospacedDigit())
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
            unavailableBanks: []
        ))) {
            Subscriptions()
        }
    )
}
