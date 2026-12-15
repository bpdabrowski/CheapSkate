//
//  AddManualItemView.swift
//  CheapSkate
//

import ComposableArchitecture
import SwiftUI

/// A form for adding a recurring item to Subs by hand, e.g. a new rent wire Plaid hasn't seen repeat yet.
@Reducer
struct AddManualItem {
    @ObservableState
    struct State: Equatable {
        var group: Subscriptions.Group = .subscriptions
        var name = ""
        var amountText = ""
        var frequency: Frequency = .monthly
        var isSaving = false
        var error: String?

        /// The amount typed, ignoring a dollar sign and thousands separators. Nil until it's a positive number.
        var amount: Double? {
            let digits = amountText.replacingOccurrences(of: "$", with: "").replacingOccurrences(of: ",", with: "")
            guard let amount = Double(digits.trimmingCharacters(in: .whitespaces)), amount > 0 else { return nil }
            return amount
        }

        var canSave: Bool {
            !name.trimmingCharacters(in: .whitespaces).isEmpty && amount != nil && !isSaving
        }
    }

    enum Frequency: String, CaseIterable, Hashable {
        case weekly = "WEEKLY"
        case biweekly = "BIWEEKLY"
        case semiMonthly = "SEMI_MONTHLY"
        case monthly = "MONTHLY"
        case annually = "ANNUALLY"

        var title: String {
            switch self {
            case .weekly: "Weekly"
            case .biweekly: "Every 2 weeks"
            case .semiMonthly: "Twice a month"
            case .monthly: "Monthly"
            case .annually: "Yearly"
            }
        }
    }

    enum Action: BindableAction {
        case binding(BindingAction<State>)
        case saveButtonTapped
        case saveResponse(TaskResult<Void>)
        case cancelButtonTapped
        case delegate(Delegate)

        @CasePathable
        enum Delegate {
            case saved
        }
    }

    @Dependency(\.plaid) var plaid
    @Dependency(\.dismiss) var dismiss

    var body: some ReducerOf<Self> {
        BindingReducer()
        Reduce { state, action in
            switch action {
            case .binding:
                return .none
            case .saveButtonTapped:
                guard state.canSave, let amount = state.amount else { return .none }
                state.isSaving = true
                state.error = nil
                let name = state.name.trimmingCharacters(in: .whitespaces)
                return .run { [group = state.group.manualGroup, frequency = state.frequency.rawValue] send in
                    await send(.saveResponse(TaskResult { try await plaid.addManualItem(group, name, amount, frequency) }))
                }
            case .saveResponse(.success):
                state.isSaving = false
                return .merge(
                    .send(.delegate(.saved)),
                    .run { _ in await dismiss() }
                )
            case .saveResponse(.failure):
                state.isSaving = false
                state.error = "Couldn't add that. Please try again."
                return .none
            case .cancelButtonTapped:
                return .run { _ in await dismiss() }
            case .delegate:
                return .none
            }
        }
    }
}

extension Subscriptions.Group {
    /// The backend's name for the card a manual item goes on.
    var manualGroup: String {
        switch self {
        case .income: "income"
        case .subscriptions: "subscription"
        case .bills: "bill"
        }
    }
}

struct AddManualItemView: View {
    @Bindable var store: StoreOf<AddManualItem>

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Picker("Card", selection: $store.group) {
                        ForEach(Subscriptions.Group.allCases) { group in
                            Text(group.title).tag(group)
                        }
                    }
                    .pickerStyle(.segmented)
                    .listRowBackground(Color.clear)
                    .listRowInsets(EdgeInsets())
                }

                Section {
                    TextField("Name, e.g. Rent", text: $store.name)
                        .textInputAutocapitalization(.words)
                    TextField("Amount", text: $store.amountText)
                        .keyboardType(.decimalPad)
                    Picker("Repeats", selection: $store.frequency) {
                        ForEach(AddManualItem.Frequency.allCases, id: \.self) { frequency in
                            Text(frequency.title).tag(frequency)
                        }
                    }
                } footer: {
                    Text("Shows on the \(store.group.title) card until you delete it. Once Plaid starts reporting the real one, delete yours so it isn't counted twice.")
                }

                if let error = store.error {
                    Text(error)
                        .foregroundStyle(.red)
                }
            }
            .navigationTitle("Add to Cash Flow")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { store.send(.cancelButtonTapped) }
                }
                ToolbarItem(placement: .confirmationAction) {
                    if store.isSaving {
                        ProgressView()
                    } else {
                        Button("Add") { store.send(.saveButtonTapped) }
                            .disabled(!store.canSave)
                    }
                }
            }
        }
    }
}

#Preview {
    AddManualItemView(
        store: Store(initialState: AddManualItem.State(group: .bills, name: "Rent", amountText: "5470")) {
            AddManualItem()
        }
    )
}
