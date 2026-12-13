//
//  ExpenseView.swift
//  CheapSkate
//
//  Created by Brendyn Dabrowski on 12/28/22.
//

import ComposableArchitecture
import Foundation
import SwiftUI
import ComposableArchitecture

enum ExpenseViewState {
    case idle
    case submitInProgress
    case submitSuccessful
    case submitError
}

struct ExpenseData: Equatable, Codable {
    var id: UUID? = UUID()
    var category: ExpenseCategory = .food
    var amount: Double = 0.00
    var date: TimeInterval = Date().timeIntervalSince1970
    // Firebase key the expense is stored under. Only set on fetched expenses, never written back.
    var remoteId: String? = nil
}

enum ExpenseCategory: String, CaseIterable, Codable {
    case food
    case groceries
    case misc
    case transportation

    // Expenses saved before the rename, or by older app builds, store "gas".
    init(from decoder: Decoder) throws {
        let rawValue = try decoder.singleValueContainer().decode(String.self)
        guard let category = rawValue == "gas" ? .transportation : ExpenseCategory(rawValue: rawValue) else {
            throw DecodingError.dataCorrupted(
                .init(codingPath: decoder.codingPath, debugDescription: "Unknown expense category \(rawValue)")
            )
        }
        self = category
    }

    var color: Color {
        switch self {
        case .food:
            return .blue
        case .transportation:
            return .green
        case .groceries:
            return .orange
        case .misc:
            return .purple
        }
    }
}

@Reducer
struct Expense {
    @Reducer
    enum Destination {
        case expenseHistory(ExpenseHistory)
        case bankLink(BankLink)
    }
    
    @ObservableState
    struct State: Equatable {
        var data: ExpenseData = ExpenseData()
        var viewState: ExpenseViewState = .idle
        var chartData: [ExpenseData] = []
        var expenseChart: ExpenseChart.State = .init(chartData: [])
        var expenseSummary: ExpenseSummary.State = .init()
        @Presents var destination: Destination.State?
    }
    
    enum Action {
        case onAppear
        case appBecameActive
        case selectCategory(ExpenseCategory)
        case amountChanged(Double)
        case submitExpense
        case handleSubmitResult(TaskResult<Void>)
        case resetState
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

    private enum CancelID { case expenses }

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
            case .selectCategory(let category):
                state.data.category = category
                return .none
            case .amountChanged(let amount):
                state.data.amount = amount
                return .none
            case .submitExpense:
                state.data.date = Date().timeIntervalSince1970
                state.viewState = .submitInProgress
                return .run { [data = state.data] send in
                    await send(.handleSubmitResult(
                        TaskResult {
                            try await requestManager.fireAndForget(ExpenseRequest.save(data))
                        }
                    )
                )
            }
            case .handleSubmitResult(let result):
                switch result {
                case .success:
                    state.viewState = .submitSuccessful
                case .failure:
                    state.viewState = .submitError
                }
                return .none
            case .resetState:
                state.data.category = .food
                state.data.amount = 0.00
                state.viewState = .idle
                // The expenses listener already picked up the saved expense.
                return .none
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
                state.chartData = expenses.sorted(by: { $0.category.rawValue < $1.category.rawValue })
                state.expenseChart = .init(chartData: state.chartData)
                state.expenseSummary = .init(chartData: state.chartData)
                return .none
            case .logoutButtonTapped:
                return .merge(
                    .cancel(id: CancelID.expenses),
                    .run { _ in await push.unregister() }
                )
            case .expenseChart(.delegate(.viewHistory)):
                state.destination = .expenseHistory(.init(chartData: state.chartData))
                return .none
            case .expenseChart:
                return .none
            case let .destination(.presented(.expenseHistory(.delegate(.expenseDeleted(expense))))):
                state.chartData.removeAll { $0.remoteId == expense.remoteId }
                state.expenseChart = .init(chartData: state.chartData)
                state.expenseSummary = .init(chartData: state.chartData)
                return .none
            case let .destination(.presented(.expenseHistory(.delegate(.expenseUpdated(expense))))):
                guard let index = state.chartData.firstIndex(where: { $0.remoteId == expense.remoteId }) else {
                    return .none
                }
                state.chartData[index] = expense
                state.chartData.sort(by: { $0.category.rawValue < $1.category.rawValue })
                state.expenseChart = .init(chartData: state.chartData)
                state.expenseSummary = .init(chartData: state.chartData)
                return .none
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

                    ExpenseChartView(store: store.scope(state: \.expenseChart, action: \.expenseChart))
                        .padding()
                    
                    Spacer()
                    VStack {
                        ExpenseSummaryView(store: store.scope(state: \.expenseSummary, action: \.expenseSummary))
                        CategoryPicker(selected: store.data.category) { category in
                            store.send(.selectCategory(category))
                        }
                        HStack {
                            CurrencyTextField(value: $store.data.amount.sending(\.amountChanged))
                            .frame(maxHeight: 50)
                            .truncationMode(.tail)
                            
                            submitButton(store: store)
                        }
                        .padding()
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
    
    
    private func submitButton(store: StoreOf<Expense>) -> some View {
        Button(action: {
            store.send(.submitExpense)
        }, label: {
            switch store.viewState {
            case .idle:
                Image(systemName: "arrow.up")
                    .foregroundColor(.white)
            case .submitSuccessful:
                Image(systemName: "checkmark.circle")
                    .foregroundColor(.white)
                    .task {
                        try? await Task.sleep(nanoseconds: 1_000_000_000)
                        store.send(.resetState)
                    }
            case .submitInProgress:
                ProgressView()
                    .tint(.white)
            case .submitError:
                Image(systemName: "xmark.circle")
                    .foregroundColor(.white)
                    .task {
                        try? await Task.sleep(nanoseconds: 1_000_000_000)
                        store.send(.resetState)
                    }
            }
        })
        .padding()
        .background(submitButtonColor)
        .disabled(store.viewState != .idle)
        .clipShape(Capsule())
    }
}

extension ExpenseView {
    var submitButtonColor: Color {
        var color = Color.mint
        
        switch store.viewState {
        case .idle,
            .submitSuccessful:
            break
        case .submitInProgress:
            color = .gray
        case .submitError:
            color = .red
        }
        
        return color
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
