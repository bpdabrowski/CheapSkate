//
//  BanksView.swift
//  CheapSkate
//

import ComposableArchitecture
import SwiftUI

/// Banks, opened full screen from the settings menu: the connect screen until a bank is linked, then a card for each
/// linked bank. Tapping a card shows its accounts.
@Reducer
struct Banks {
    @ObservableState
    struct State: Equatable {
        /// Nil until the first load finishes, so the connect screen doesn't flash for users who have banks.
        var banks: [Bank]?
        var loadFailed = false
        /// The connect screen shown when no banks are linked.
        var bankLink = BankLink.State()
        @Presents var addBank: BankLink.State?
        @Presents var detail: BankDetail.State?
    }

    enum Action {
        case onAppear
        case refresh
        case banksResponse(TaskResult<[Bank]>)
        /// The + menu: a bank, or an investment account.
        case addButtonTapped(Bank.Kind)
        case bankTapped(Bank)
        case bankLink(BankLink.Action)
        case addBank(PresentationAction<BankLink.Action>)
        case detail(PresentationAction<BankDetail.Action>)
    }

    @Dependency(\.plaid) var plaid

    private enum CancelID { case load }

    var body: some ReducerOf<Self> {
        Scope(state: \.bankLink, action: \.bankLink) {
            BankLink()
        }
        Reduce { state, action in
            switch action {
            case .onAppear, .refresh:
                state.loadFailed = false
                return .run { send in
                    await send(.banksResponse(TaskResult { try await plaid.listBanks() }))
                }
                .cancellable(id: CancelID.load, cancelInFlight: true)
            case .banksResponse(.success(let banks)):
                state.banks = banks
                // Keep an open bank's screen current, e.g. showing a newly shared account.
                if let itemId = state.detail?.bank.itemId, let bank = banks.first(where: { $0.itemId == itemId }) {
                    state.detail?.bank = bank
                }
                return .none
            case .banksResponse(.failure):
                // Keep any banks already on screen; only an empty screen shows the error.
                state.loadFailed = true
                return .none
            case .addButtonTapped(let kind):
                state.addBank = BankLink.State(isSheet: true, kind: kind)
                return .none
            case .bankTapped(let bank):
                state.detail = BankDetail.State(bank: bank)
                return .none
            case .bankLink(.delegate(.bankLinked)),
                .addBank(.presented(.delegate(.bankLinked))),
                .detail(.presented(.delegate(.bankUpdated))):
                return .send(.refresh)
            case .bankLink, .addBank, .detail:
                return .none
            }
        }
        .ifLet(\.$addBank, action: \.addBank) {
            BankLink()
        }
        .ifLet(\.$detail, action: \.detail) {
            BankDetail()
        }
    }
}

struct BanksView: View {
    @Bindable var store: StoreOf<Banks>
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            content
                .navigationTitle("Banks")
                .navigationBarTitleDisplayMode(.inline)
                .navigationDestination(item: $store.scope(state: \.detail, action: \.detail)) { store in
                    BankDetailView(store: store)
                }
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Done") { dismiss() }
                    }
                    if store.banks?.isEmpty == false {
                        ToolbarItem(placement: .primaryAction) {
                            Menu {
                                Button("Bank or card", systemImage: "building.columns") {
                                    store.send(.addButtonTapped(.bank))
                                }
                                Button("Investment account", systemImage: "chart.line.uptrend.xyaxis") {
                                    store.send(.addButtonTapped(.investments))
                                }
                            } label: {
                                Image(systemName: "plus")
                            }
                            .accessibilityLabel("Add account")
                        }
                    }
                }
        }
        .sheet(item: $store.scope(state: \.addBank, action: \.addBank)) { store in
            BankLinkView(store: store)
        }
        .onAppear {
            store.send(.onAppear)
        }
    }

    @ViewBuilder
    private var content: some View {
        if let banks = store.banks, !banks.isEmpty {
            ScrollView {
                VStack(spacing: 16) {
                    ForEach(banks) { bank in
                        Button {
                            store.send(.bankTapped(bank))
                        } label: {
                            BankCard(bank: bank)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(20)
            }
            .refreshable {
                await store.send(.refresh).finish()
            }
        } else if store.banks != nil {
            BankLinkContent(store: store.scope(state: \.bankLink, action: \.bankLink))
        } else if store.loadFailed {
            VStack(spacing: 12) {
                Text("Couldn't load your banks.")
                    .foregroundStyle(.secondary)
                Button("Try again") { store.send(.refresh) }
            }
        } else {
            ProgressView()
        }
    }

}

/// A linked bank's logo, name, and how many accounts it shares, styled like the other tabs' cards.
private struct BankCard: View {
    let bank: Bank

    private var name: String { bank.institutionName ?? "Bank" }

    private var caption: String {
        switch bank.errorCode {
        case "ITEM_LOGIN_REQUIRED": "Needs you to sign in again"
        case .some: "Couldn't reach this bank right now"
        case nil: bank.accounts.count == 1 ? "1 account" : "\(bank.accounts.count) accounts"
        }
    }

    private var logo: UIImage? {
        bank.logo.flatMap { Data(base64Encoded: $0) }.flatMap(UIImage.init(data:))
    }

    var body: some View {
        HStack(spacing: 14) {
            icon
            VStack(alignment: .leading, spacing: 2) {
                Text(name)
                    .font(.title3.bold())
                    .foregroundColor(.black)
                    .lineLimit(1)
                if bank.errorCode != nil {
                    Label(caption, systemImage: "exclamationmark.triangle.fill")
                        .font(.caption)
                        .foregroundStyle(.orange)
                } else {
                    Text(caption)
                        .font(.caption)
                        .foregroundColor(.gray)
                }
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
        .accessibilityLabel("\(name), \(caption)")
        .accessibilityAddTraits(.isButton)
    }

    /// The bank's logo when Plaid has one, or else a bank symbol.
    @ViewBuilder
    private var icon: some View {
        if let logo {
            Image(uiImage: logo)
                .resizable()
                .scaledToFit()
                .padding(6)
                .frame(width: 44, height: 44)
                .background(Circle().foregroundColor(.white))
                .clipShape(Circle())
                .overlay(Circle().stroke(Color(.systemGray5)))
        } else {
            Circle()
                .foregroundColor(.mint)
                .frame(width: 44, height: 44)
                .overlay {
                    Image(systemName: bank.kind == .investments ? "chart.line.uptrend.xyaxis" : "building.columns")
                        .font(.system(size: 18, weight: .semibold))
                        .foregroundColor(.white)
                }
        }
    }
}

struct AccountRow: View {
    let account: BankAccount

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: account.symbol)
                .foregroundStyle(.mint)
                .frame(width: 28)
            VStack(alignment: .leading, spacing: 2) {
                Text(account.name)
                if let subtype = account.subtype {
                    Text(subtype.capitalized)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            Spacer()
            if let mask = account.mask {
                Text("••\(mask)")
                    .font(.subheadline.monospacedDigit())
                    .foregroundStyle(.secondary)
            }
        }
        .accessibilityElement(children: .combine)
    }
}

#Preview {
    BanksView(
        store: Store(initialState: Banks.State(banks: [
            Bank(itemId: "item_1", institutionName: "Chase", createdAt: 0, accounts: [
                BankAccount(accountId: "a", name: "Total Checking", mask: "1234", type: "depository", subtype: "checking"),
                BankAccount(accountId: "b", name: "Sapphire Preferred", mask: "9012", type: "credit", subtype: "credit card"),
            ]),
            Bank(itemId: "item_2", institutionName: "Amex", createdAt: 1, accounts: [], errorCode: "ITEM_LOGIN_REQUIRED"),
        ])) {
            Banks()
        }
    )
}
