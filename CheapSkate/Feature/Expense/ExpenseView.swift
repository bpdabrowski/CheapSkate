//
//  ExpenseView.swift
//  CheapSkate
//
//  Created by Brendyn Dabrowski on 12/28/22.
//

import ComposableArchitecture
import Foundation
import SwiftUI

@Reducer
struct Expense {
    @Reducer
    enum Destination {
        case expenseHistory(ExpenseHistory)
        case bankLink(BankLink)
    }

    @ObservableState
    struct State: Equatable {
        var chartData: [ExpenseData] = []
        var expenseChart: ExpenseChart.State = .init(chartData: [])
        var expenseSummary: ExpenseSummary.State = .init()
        @Presents var destination: Destination.State?

        /// The month's expenses for the home screen's list, newest first.
        var recentExpenses: [ExpenseData] {
            chartData.sorted { $0.date > $1.date }
        }

        /// The five merchants with the most spending this month, biggest first.
        var topMerchants: [MerchantTotal] {
            Dictionary(grouping: chartData) { $0.merchantName ?? $0.category.rawValue.capitalized }
                .map { name, expenses in
                    MerchantTotal(
                        name: name,
                        // A merchant's biggest expense decides its icon, e.g. a market that's mostly groceries.
                        category: expenses.max { $0.amount < $1.amount }!.category,
                        total: expenses.sum,
                        count: expenses.count,
                        lastDate: Date(timeIntervalSince1970: expenses.map(\.date).max()!)
                    )
                }
                // Ties broken by name so the order doesn't shuffle between updates.
                .sorted { ($0.total, $1.name) > ($1.total, $0.name) }
                .prefix(5)
                .map { $0 }
        }

        /// How much of the month's spending the top merchants make up, from 0 to 1.
        var topMerchantsShare: Double {
            let total = chartData.sum
            return total > 0 ? topMerchants.map(\.total).reduce(0, +) / total : 0
        }

        /// Keeps the chart and summary in step with the expenses.
        mutating func setExpenses(_ expenses: [ExpenseData]) {
            chartData = expenses.sorted(by: { $0.category.rawValue < $1.category.rawValue })
            expenseChart = .init(chartData: chartData)
            expenseSummary = .init(chartData: chartData)
        }
    }

    enum Action {
        case onAppear
        case appBecameActive
        case observeExpenses
        case expensesUpdated([ExpenseData])
        case logoutButtonTapped
        case connectBankButtonTapped
        case expenseChart(ExpenseChart.Action)
        case expenseSummary(ExpenseSummary.Action)
        case destination(PresentationAction<Destination.Action>)
    }
    
    @Dependency(\.mainQueue) var mainQueue
    @Dependency(\.requestManager) var requestManager
    @Dependency(\.plaid) var plaid
    @Dependency(\.push) var push
    @Dependency(\.widget) var widget

    private enum CancelID { case expenses }

    private func updateWidget(_ chartData: [ExpenseData]) -> Effect<Action> {
        .run { _ in widget.update(chartData) }
    }

    var body: some ReducerOf<Self> {
        Reduce { state, action in
            switch action {
            case .onAppear:
                return .merge(
                    .send(.observeExpenses),
                    // Signed in by now, so the device token can be saved for this user.
                    .run { _ in await push.register() }
                )
            case .appBecameActive:
                // Restart the listener so its date range moves to the new month if one started while suspended.
                return .merge(
                    .send(.observeExpenses),
                    // Best effort: a failed refresh just means waiting for Plaid's next scheduled check.
                    .run { _ in try? await plaid.refreshTransactions() }
                )
            case .observeExpenses:
                return .run { send in
                    for try await expenses in requestManager.observe(ExpenseRequest.getByMonth()) {
                        await send(.expensesUpdated(expenses))
                    }
                } catch: { _, _ in
                    // The listener ends with an error when access is revoked (e.g. sign out); keep what's on screen.
                }
                .cancellable(id: CancelID.expenses, cancelInFlight: true)
            case .expensesUpdated(let expenses):
                state.setExpenses(expenses)
                return updateWidget(state.chartData)
            case .logoutButtonTapped:
                return .merge(
                    .cancel(id: CancelID.expenses),
                    .run { _ in await push.unregister() },
                    .run { _ in widget.clear() }
                )
            case .expenseChart(.delegate(.viewHistory)):
                state.destination = .expenseHistory(.init(chartData: state.chartData))
                return .none
            case .expenseChart:
                return .none
            case let .destination(.presented(.expenseHistory(.delegate(.expenseDeleted(expense))))):
                state.setExpenses(state.chartData.filter { $0.remoteId != expense.remoteId })
                return updateWidget(state.chartData)
            case let .destination(.presented(.expenseHistory(.delegate(.expenseUpdated(expense))))):
                guard let index = state.chartData.firstIndex(where: { $0.remoteId == expense.remoteId }) else {
                    return .none
                }
                var expenses = state.chartData
                expenses[index] = expense
                state.setExpenses(expenses)
                return updateWidget(state.chartData)
            case .connectBankButtonTapped:
                state.destination = .bankLink(BankLink.State())
                return .none
            case .destination:
                return .none
            }
        }
        .ifLet(\.$destination, action: \.destination)
    }
}

extension Expense.Destination.State: Equatable {}

struct ExpenseView: View {
    @Bindable var store: StoreOf<Expense>
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        NavigationStack {
            ZStack {
                VStack(alignment: .center, spacing: 4.0) {
                    HStack {
                        ZStack {
                            Image("roller-skate")
                                .resizable()
                                .aspectRatio(contentMode: .fill)
                                .frame(width: 34, height: 34)
                                .frame(maxWidth: .infinity)
                            Button(action: { store.send(.connectBankButtonTapped) }) {
                              Image(systemName: "building.columns")
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .accessibilityLabel("Connect bank")
                            Button(action: { store.send(.logoutButtonTapped) }) {
                              Image(systemName: "rectangle.portrait.and.arrow.right")
                            }.frame(maxWidth: .infinity, alignment: .trailing)
                        }
                    }
                    .padding(.bottom, 10)
                    .padding(.horizontal, 20)

                    // The top bar stays put while everything below it scrolls.
                    ScrollView {
                        VStack(alignment: .center, spacing: 4.0) {
                            ExpenseChartView(store: store.scope(state: \.expenseChart, action: \.expenseChart))
                                .padding()

                            ExpenseSummaryView(store: store.scope(state: \.expenseSummary, action: \.expenseSummary))
                            ExpenseCardCarousel(expenses: store.recentExpenses)

                            if !store.topMerchants.isEmpty {
                                TopMerchantsCard(merchants: store.topMerchants, shareOfMonth: store.topMerchantsShare)
                                    .padding()
                            }
                        }
                    }
                }
            }
            .navigationDestination(item: $store.scope(state: \.destination?.expenseHistory, action: \.destination.expenseHistory)) { store in
                ExpenseHistoryView(store: store)
            }
            .sheet(item: $store.scope(state: \.destination?.bankLink, action: \.destination.bankLink)) { store in
                BankLinkView(store: store)
            }
        }.onAppear {
            store.send(.onAppear)
        }
        .onChange(of: scenePhase) { _, newPhase in
            if newPhase == .active {
                store.send(.appBecameActive)
            }
        }
    }
}

/// The month's expenses as a sideways-scrolling row of cards.
struct ExpenseCardCarousel: View {
    let expenses: [ExpenseData]

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            LazyHStack(spacing: 12) {
                ForEach(expenses, id: \.id) { expense in
                    ExpenseCard(expense: expense)
                }
            }
            .padding(.horizontal, 20)
            // Room for the cards' shadows, which the scroll view would otherwise clip.
            .padding(.vertical, 10)
        }
        // A horizontal scroll view otherwise fills the height it's offered and centers the cards in it.
        .fixedSize(horizontal: false, vertical: true)
    }
}

/// Styled like the chart card: the amount stands out, with the merchant above it and the day below.
struct ExpenseCard: View {
    let expense: ExpenseData

    private var date: Date {
        Date(timeIntervalSince1970: expense.date)
    }

    private var title: String {
        expense.merchantName ?? expense.category.rawValue.capitalized
    }

    /// "Today", "Yesterday", or a date like "Sat, Dec 13". Plaid gives no time of day, so none is shown.
    private var dayText: String {
        if Calendar.current.isDateInToday(date) {
            return "Today"
        }
        if Calendar.current.isDateInYesterday(date) {
            return "Yesterday"
        }
        return date.formatted(.dateTime.weekday(.abbreviated).month(.abbreviated).day())
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Circle()
                .foregroundColor(expense.category.color)
                .frame(width: 32, height: 32)
                .overlay {
                    Image(systemName: expense.category.symbol)
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundColor(.white)
                }
            Spacer(minLength: 12)
            Text(title)
                .font(.subheadline.weight(.medium))
                .foregroundColor(.gray)
                .lineLimit(2)
            Text(expense.amount.currency)
                .font(.title.bold())
                .foregroundColor(.black)
                .lineLimit(1)
                .minimumScaleFactor(0.6)
            Text(dayText)
                .font(.caption)
                .foregroundColor(.gray)
        }
        .padding(16)
        .frame(width: 160, height: 170, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 16)
                .foregroundColor(.white)
                .shadow(color: Color(.lightGray), radius: 5, y: 5)
        )
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(title), \(expense.amount.currency), \(dayText)")
    }
}

/// A merchant's spending for the month, adding up all of its expenses.
struct MerchantTotal: Equatable {
    let name: String
    let category: ExpenseCategory
    let total: Double
    let count: Int
    let lastDate: Date
}

/// The month's top merchants, each with a bar sized against the biggest so they compare at a glance.
struct TopMerchantsCard: View {
    let merchants: [MerchantTotal]
    let shareOfMonth: Double

    private var footer: String {
        let percent = shareOfMonth.formatted(.percent.precision(.fractionLength(0)))
        return merchants.count == 1
            ? "This merchant is \(percent) of this month's spending"
            : "These \(merchants.count) are \(percent) of this month's spending"
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Top Merchants")
                .foregroundColor(.gray)
            ForEach(merchants, id: \.name) { merchant in
                row(merchant, fraction: merchant.total / merchants[0].total)
            }
            Text(footer)
                .font(.caption)
                .foregroundColor(.gray)
        }
        .padding(20)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 16)
                .foregroundColor(.white)
                .shadow(color: Color(.lightGray), radius: 5, y: 5)
        )
    }

    private func row(_ merchant: MerchantTotal, fraction: Double) -> some View {
        let lastDate = merchant.lastDate.formatted(.dateTime.month(.abbreviated).day())
        let detail = merchant.count == 1 ? lastDate : "\(merchant.count) purchases · last \(lastDate)"
        return VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 10) {
                Circle()
                    .foregroundColor(merchant.category.color)
                    .frame(width: 30, height: 30)
                    .overlay {
                        Image(systemName: merchant.category.symbol)
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundColor(.white)
                    }
                VStack(alignment: .leading, spacing: 1) {
                    Text(merchant.name)
                        .font(.subheadline.weight(.semibold))
                        .foregroundColor(.black)
                        .lineLimit(1)
                    Text(detail)
                        .font(.caption)
                        .foregroundColor(.gray)
                }
                Spacer(minLength: 8)
                Text(merchant.total.currency)
                    .font(.headline.bold())
                    .foregroundColor(.black)
            }
            // Lined up under the merchant name, so the icons stay in their own column.
            GeometryReader { geometry in
                Capsule()
                    .foregroundColor(merchant.category.color)
                    .frame(width: max(6, geometry.size.width * fraction))
            }
            .frame(height: 6)
            .padding(.leading, 40)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(merchant.name), \(merchant.total.currency), \(detail)")
    }
}

struct CategoryPicker: View {
    let selected: ExpenseCategory
    let onSelect: (ExpenseCategory) -> Void
    
    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 10) {
                ForEach(ExpenseCategory.allCases, id: \.rawValue) { category in
                    ZStack {
                        Capsule()
                            .frame(width: 105, height: 35)
                            .foregroundColor(category.color)
                        Button(action: {
                            onSelect(category)
                        }, label: {
                            Text(category.rawValue.capitalized)
                                .foregroundColor(category == selected ? .white : .black)
                                .font(.caption)
                        })
                        .frame(width: 100, height: 30)
                        .background(category == selected ? category.color : .white)
                        .clipShape(Capsule())
                    }
                }
            }
            .padding(.horizontal, 20)
            .padding(.bottom, 10)
        }
    }
}

#Preview {
    ExpenseView(store: Store(
        initialState: .init(
            chartData: [
                ExpenseData(id: UUID(), category: .food, amount: 6.00, date: 1722160922),
                ExpenseData(id: UUID(), category: .transportation, amount: 2.00, date: 1722420122),
                ExpenseData(id: UUID(), category: .groceries, amount: 3.00, date: 1721556122),
                ExpenseData(id: UUID(), category: .misc, amount: 4.00, date: 1720951322),
                ExpenseData(id: UUID(), category: .misc, amount: 4.00, date: 1720346522),
                ExpenseData(id: UUID(), category: .misc, amount: 4.00, date: 1719828122),
                ExpenseData(id: UUID(), category: .food, amount: 3.00, date: 1719828122),
                ExpenseData(id: UUID(), category: .groceries, amount: 2.00, date: 1719828122),
                ExpenseData(id: UUID(), category: .transportation, amount: 1.00, date: 1719828122)
            ]
        )) {
        Expense()
    })
}
