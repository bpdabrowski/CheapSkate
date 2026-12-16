//
//  SubscriptionsView.swift
//  CheapSkate
//

import ComposableArchitecture
import SwiftUI

/// The Subs tab: cards for recurring income, subscriptions, and bills from the last 3 months across every account
/// tracked in Subs. Tapping a card shows its charges.
@Reducer
struct Subscriptions {
    @ObservableState
    struct State: Equatable {
        /// Nil until the first load finishes.
        var result: SubscriptionsResult?
        var loadFailed = false
        /// The group whose charges are showing, if a card was tapped.
        var openGroup: Group?
        var hideError: String?
        /// The charge whose payments are showing, if one was tapped in a group's list.
        @Presents var detail: StreamDetail.State?
        @Presents var addItem: AddManualItem.State?
        var deleteError: String?
        /// This month's Home expenses, for the Net card.
        var monthExpenses: [ExpenseData] = []

        /// The group's charges the user hasn't hidden.
        func items(in group: Group) -> [Subscription] {
            allItems(in: group).filter { !$0.hidden }
        }

        func hiddenItems(in group: Group) -> [Subscription] {
            allItems(in: group).filter(\.hidden)
        }

        private func allItems(in group: Group) -> [Subscription] {
            switch group {
            case .income: result?.income ?? []
            case .subscriptions: result?.subscriptions ?? []
            case .bills: result?.bills ?? []
            }
        }

        /// Takes a manual item out of whichever list it's on.
        mutating func remove(streamId: String) {
            guard var result else { return }
            for keyPath in [\SubscriptionsResult.subscriptions, \.bills, \.income] {
                result[keyPath: keyPath].removeAll { $0.streamId == streamId }
            }
            self.result = result
        }

        /// Marks a charge hidden or shown wherever it's listed.
        mutating func setHidden(_ hidden: Bool, streamId: String) {
            guard var result else { return }
            for keyPath in [\SubscriptionsResult.subscriptions, \.bills, \.income] {
                for index in result[keyPath: keyPath].indices where result[keyPath: keyPath][index].streamId == streamId {
                    result[keyPath: keyPath][index].hidden = hidden
                }
            }
            self.result = result
        }

        /// The group's charges spread over a month, for charges Plaid knows the frequency of.
        func monthlyTotal(of group: Group) -> Double {
            items(in: group).compactMap(\.monthlyAmount).reduce(0, +)
        }
    }

    enum Group: String, CaseIterable, Identifiable, Hashable {
        case income
        case subscriptions
        case bills

        var id: Self { self }
    }

    enum Action: BindableAction {
        case binding(BindingAction<State>)
        case onAppear
        case refresh
        case response(TaskResult<SubscriptionsResult>)
        case groupTapped(Group)
        case streamTapped(Subscription, isIncome: Bool)
        case detail(PresentationAction<StreamDetail.Action>)
        case addButtonTapped(Group)
        case addItem(PresentationAction<AddManualItem.Action>)
        case deleteTapped(Subscription)
        case deleteResponse(TaskResult<Void>)
        case hiddenToggled(Subscription, hidden: Bool)
        case hiddenResponse(streamId: String, hidden: Bool, TaskResult<Void>)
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
            case .groupTapped(let group):
                state.openGroup = group
                return .none
            case let .streamTapped(subscription, isIncome):
                state.detail = StreamDetail.State(subscription: subscription, isIncome: isIncome)
                return .none
            case .detail(.presented(.delegate(.deleteTapped))):
                guard let subscription = state.detail?.subscription else { return .none }
                return .send(.deleteTapped(subscription))
            case .detail:
                return .none
            case .addButtonTapped(let group):
                state.addItem = AddManualItem.State(group: group)
                return .none
            case .addItem(.presented(.delegate(.saved))):
                return .send(.refresh)
            case .addItem:
                return .none
            case .deleteTapped(let subscription):
                // Gone right away; a failed delete reloads the list to bring it back.
                state.remove(streamId: subscription.streamId)
                if state.detail?.subscription.streamId == subscription.streamId {
                    state.detail = nil
                }
                state.deleteError = nil
                return .run { send in
                    await send(.deleteResponse(TaskResult { try await plaid.deleteManualItem(subscription.streamId) }))
                }
            case .deleteResponse(.success):
                return .none
            case .deleteResponse(.failure):
                state.deleteError = "Couldn't delete that. Please try again."
                return .send(.refresh)
            case let .hiddenToggled(subscription, hidden):
                // Hide or show it now; it comes back if saving fails.
                state.setHidden(hidden, streamId: subscription.streamId)
                state.hideError = nil
                return .run { send in
                    await send(.hiddenResponse(streamId: subscription.streamId, hidden: hidden, TaskResult {
                        try await plaid.setStreamHidden(subscription.itemId, subscription.streamId, hidden)
                    }))
                }
            case .hiddenResponse(_, _, .success):
                return .none
            case let .hiddenResponse(streamId, hidden, .failure):
                state.setHidden(!hidden, streamId: streamId)
                state.hideError = hidden ? "Couldn't hide that charge. Please try again." : "Couldn't show that charge. Please try again."
                return .none
            }
        }
        .ifLet(\.$detail, action: \.detail) {
            StreamDetail()
        }
        .ifLet(\.$addItem, action: \.addItem) {
            AddManualItem()
        }
    }
}

extension Subscriptions.Group {
    var title: String {
        switch self {
        case .income: "Income"
        case .subscriptions: "Subscriptions"
        case .bills: "Bills"
        }
    }

    var symbol: String {
        switch self {
        case .income: "dollarsign"
        case .subscriptions: "play.tv"
        case .bills: "house"
        }
    }

    var color: Color {
        switch self {
        case .income: .green
        case .subscriptions: .purple
        case .bills: .orange
        }
    }

    func countText(_ count: Int) -> String {
        switch self {
        case .income: count == 1 ? "1 source" : "\(count) sources"
        case .subscriptions: count == 1 ? "1 subscription" : "\(count) subscriptions"
        case .bills: count == 1 ? "1 bill" : "\(count) bills"
        }
    }

    var emptyText: String {
        switch self {
        case .income:
            "No recurring income in the last 3 months. Turn on Cash Flow for the account your pay goes into in Settings > Banks."
        case .subscriptions:
            "No subscriptions in the last 3 months. Turn on Cash Flow for an account in Settings > Banks to track it here."
        case .bills:
            "No bills in the last 3 months. Turn on Cash Flow for the account you pay bills from in Settings > Banks."
        }
    }

    var footerText: String {
        switch self {
        case .income: "Recurring deposits from the last 3 months, detected by Plaid."
        case .subscriptions: "Streaming, software, gyms, and other recurring charges from the last 3 months, detected by Plaid."
        case .bills: "Rent, utilities, phone, internet, loans, and insurance from the last 3 months, detected by Plaid."
        }
    }
}

struct SubscriptionsView: View {
    @Bindable var store: StoreOf<Subscriptions>

    var body: some View {
        NavigationStack {
            content
                .navigationTitle("Cash Flow")
                .navigationBarTitleDisplayMode(.inline)
                .navigationDestination(item: $store.openGroup) { group in
                    SubscriptionGroupView(store: store, group: group)
                }
                .settingsMenu()
                .toolbar {
                    ToolbarItem(placement: .primaryAction) {
                        Button {
                            store.send(.addButtonTapped(.subscriptions))
                        } label: {
                            Image(systemName: "plus")
                        }
                        .accessibilityLabel("Add an item")
                    }
                }
        }
        .sheet(item: $store.scope(state: \.addItem, action: \.addItem)) { store in
            AddManualItemView(store: store)
        }
        .onAppear {
            store.send(.onAppear)
        }
    }

    @ViewBuilder
    private var content: some View {
        if let result = store.result {
            ScrollView {
                VStack(spacing: 16) {
                    NetCard(summary: NetSummary(recurring: result, monthExpenses: store.monthExpenses))
                    ForEach(result.unavailableBanks, id: \.itemId) { bank in
                        Label(
                            "Couldn't load \(bank.institutionName ?? "a bank"). Check it in Settings > Banks.",
                            systemImage: "exclamationmark.triangle.fill"
                        )
                        .foregroundStyle(.orange)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    ForEach(Subscriptions.Group.allCases) { group in
                        Button {
                            store.send(.groupTapped(group))
                        } label: {
                            SubscriptionGroupCard(
                                group: group,
                                total: store.state.monthlyTotal(of: group),
                                count: store.state.items(in: group).count
                            )
                        }
                        .buttonStyle(.plain)
                    }
                    Text("Recurring charges and income from the last 3 months on accounts with Cash Flow turned on, plus anything you add with +.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .padding(20)
            }
            .refreshable {
                await store.send(.refresh).finish()
            }
        } else if store.loadFailed {
            VStack(spacing: 12) {
                Text("Couldn't load your cash flow.")
                    .foregroundStyle(.secondary)
                Button("Try again") { store.send(.refresh) }
            }
        } else {
            ProgressView()
        }
    }
}

/// A group's monthly total and count, styled like the home screen's cards.
private struct SubscriptionGroupCard: View {
    let group: Subscriptions.Group
    let total: Double
    let count: Int

    var body: some View {
        HStack(spacing: 14) {
            Circle()
                .foregroundColor(group.color)
                .frame(width: 44, height: 44)
                .overlay {
                    Image(systemName: group.symbol)
                        .font(.system(size: 18, weight: .semibold))
                        .foregroundColor(.white)
                }
            VStack(alignment: .leading, spacing: 2) {
                Text(group.title)
                    .foregroundColor(.gray)
                HStack(alignment: .firstTextBaseline, spacing: 4) {
                    Text(total.currency)
                        .font(.title.bold())
                        .foregroundColor(group == .income ? .green : .black)
                        .lineLimit(1)
                        .minimumScaleFactor(0.6)
                    Text("a month")
                        .font(.subheadline)
                        .foregroundColor(.gray)
                }
                Text(group.countText(count))
                    .font(.caption)
                    .foregroundColor(.gray)
            }
            Spacer(minLength: 8)
            Image(systemName: "chevron.right")
                .font(.footnote.weight(.semibold))
                .foregroundColor(Color(.lightGray))
        }
        .padding(20)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 16)
                .foregroundColor(.white)
                .shadow(color: Color(.lightGray), radius: 5, y: 5)
        )
        .contentShape(Rectangle())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(group.title), \(total.currency) a month, \(group.countText(count))")
        .accessibilityAddTraits(.isButton)
    }
}

/// One group's charges, biggest first. Reads from the store, so a refresh updates it while open.
/// Swipe a charge to hide it, e.g. a regular restaurant that isn't a subscription.
private struct SubscriptionGroupView: View {
    @Bindable var store: StoreOf<Subscriptions>
    let group: Subscriptions.Group
    @State private var showsHidden = false

    var body: some View {
        let items = store.state.items(in: group)
        let hiddenItems = store.state.hiddenItems(in: group)
        List {
            Section {
                VStack(alignment: .leading, spacing: 4) {
                    Text("About \(store.state.monthlyTotal(of: group).currency) a month")
                        .font(.title2.bold())
                    Text(group.countText(items.count))
                        .foregroundStyle(.secondary)
                }
                .padding(.vertical, 4)
                .accessibilityElement(children: .combine)
            }
            if items.isEmpty {
                Text(group.emptyText)
                    .foregroundStyle(.secondary)
            } else {
                Section {
                    ForEach(items) { subscription in
                        detailButton(subscription)
                            .swipeActions {
                                if subscription.manual {
                                    Button("Delete", systemImage: "trash", role: .destructive) {
                                        store.send(.deleteTapped(subscription))
                                    }
                                } else {
                                    Button("Hide", systemImage: "eye.slash") {
                                        store.send(.hiddenToggled(subscription, hidden: true))
                                    }
                                    .tint(.gray)
                                }
                            }
                    }
                } footer: {
                    Text("\(group.footerText) Tap one to see every payment; swipe left to hide it, or to delete one you added.")
                }
            }
            if let error = store.hideError ?? store.deleteError {
                Text(error)
                    .foregroundStyle(.red)
            }
            if !hiddenItems.isEmpty {
                Section {
                    Button(showsHidden ? "Don't show hidden" : "Show hidden (\(hiddenItems.count))") {
                        showsHidden.toggle()
                    }
                    if showsHidden {
                        ForEach(hiddenItems) { subscription in
                            detailButton(subscription)
                                .opacity(0.5)
                                .swipeActions {
                                    Button("Show", systemImage: "eye") {
                                        store.send(.hiddenToggled(subscription, hidden: false))
                                    }
                                    .tint(.mint)
                                }
                        }
                    }
                } footer: {
                    if showsHidden {
                        Text("Hidden charges aren't in the totals. Swipe left on one to show it again.")
                    }
                }
            }
        }
        .navigationTitle(group.title)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button {
                    store.send(.addButtonTapped(group))
                } label: {
                    Image(systemName: "plus")
                }
                .accessibilityLabel("Add to \(group.title)")
            }
        }
        .navigationDestination(item: $store.scope(state: \.detail, action: \.detail)) { store in
            StreamDetailView(store: store)
        }
    }

    private func detailButton(_ subscription: Subscription) -> some View {
        Button {
            store.send(.streamTapped(subscription, isIncome: group == .income))
        } label: {
            HStack(spacing: 8) {
                SubscriptionRow(subscription: subscription, isIncome: group == .income)
                Image(systemName: "chevron.right")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(.tertiary)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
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
        if subscription.manual { return "pencil" }
        return switch subscription.category {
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
            bills: [
                Subscription(streamId: "d", itemId: "item_1", institutionName: "Chase", accountName: "Total Checking", accountMask: "1234", name: "ConEd", category: "RENT_AND_UTILITIES", frequency: "MONTHLY", averageAmount: 92, lastAmount: 92, lastDate: "2026-12-03", predictedNextDate: "2027-01-03", isActive: true, status: "MATURE"),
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
