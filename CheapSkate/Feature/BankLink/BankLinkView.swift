//
//  BankLinkView.swift
//  CheapSkate
//

import ComposableArchitecture
import LinkKit
import SwiftUI

@Reducer
struct BankLink {
    @ObservableState
    struct State: Equatable {
        var linkToken: String?
        var isLinkPresented = false
        var status: Status = .idle
        /// Presented as a sheet: shows Close, and Done dismisses instead of readying another bank.
        var isSheet = false
        /// Set to update this already-linked bank (pick shared accounts, or sign in again) instead of adding one.
        var itemId: String?
        /// What a new connection is for: a bank, or an investment account like Fidelity or E*TRADE.
        var kind: Bank.Kind = .bank

        enum Status: Equatable {
            case idle
            case loading
            case linking
            case importing
            case linked(PlaidSyncResult)
            case failed(String)
        }
    }

    enum Action {
        case connectButtonTapped
        case linkTokenResponse(TaskResult<String>)
        case linkReady
        case setLinkPresented(Bool)
        case linkSucceeded(publicToken: String, institutionName: String?)
        case linkExited(errorMessage: String?)
        case exchangeResponse(TaskResult<PlaidSyncResult>)
        case doneButtonTapped
        case closeButtonTapped
        case delegate(Delegate)

        @CasePathable
        enum Delegate {
            case bankLinked
        }
    }

    @Dependency(\.plaid) var plaid
    @Dependency(\.dismiss) var dismiss

    var body: some ReducerOf<Self> {
        Reduce { state, action in
            switch action {
            case .connectButtonTapped:
                state.status = .loading
                return .run { [itemId = state.itemId, kind = state.kind] send in
                    await send(.linkTokenResponse(TaskResult { try await plaid.createLinkToken(itemId, kind) }))
                }
            case .linkTokenResponse(.success(let token)):
                // The view creates the Link handler for this token, then sends linkReady.
                state.linkToken = token
                state.status = .linking
                return .none
            case .linkTokenResponse(.failure):
                state.status = .failed(state.kind == .investments
                    ? "Couldn't start connecting your investment account. Please try again."
                    : "Couldn't start connecting your bank. Please try again.")
                return .none
            case .linkReady:
                state.isLinkPresented = true
                return .none
            case .setLinkPresented(let isPresented):
                state.isLinkPresented = isPresented
                return .none
            case let .linkSucceeded(publicToken, institutionName):
                state.isLinkPresented = false
                state.linkToken = nil
                state.status = .importing
                return .run { [itemId = state.itemId, kind = state.kind] send in
                    await send(.exchangeResponse(TaskResult {
                        // Update mode keeps the item's access token, so there's nothing to exchange.
                        if let itemId {
                            return try await plaid.updateBank(itemId)
                        }
                        return try await plaid.exchangePublicToken(publicToken, institutionName, kind)
                    }))
                }
            case .linkExited(let errorMessage):
                // Link tokens are single use, so a retry fetches a new one.
                state.isLinkPresented = false
                state.linkToken = nil
                state.status = errorMessage.map(State.Status.failed) ?? .idle
                return .none
            case .exchangeResponse(.success(let result)):
                state.status = .linked(result)
                return .send(.delegate(.bankLinked))
            case .exchangeResponse(.failure):
                state.status = .failed(state.itemId != nil
                    ? "Your accounts were updated, but importing their transactions failed. Please try again."
                    : state.kind == .investments
                        ? "Couldn't finish connecting your investment account. Please try again."
                        : "Your bank connected, but importing transactions failed. Please try again.")
                return .none
            case .doneButtonTapped:
                guard state.isSheet else {
                    // Back to the connect button, ready to add another bank.
                    state.status = .idle
                    return .none
                }
                return .run { _ in await dismiss() }
            case .closeButtonTapped:
                return .run { _ in await dismiss() }
            case .delegate:
                return .none
            }
        }
    }
}

/// The connect screen in its own navigation stack, with Close when presented as a sheet.
struct BankLinkView: View {
    @Bindable var store: StoreOf<BankLink>

    var body: some View {
        NavigationStack {
            BankLinkContent(store: store)
                .toolbar {
                    if store.isSheet {
                        ToolbarItem(placement: .cancellationAction) {
                            Button("Close") { store.send(.closeButtonTapped) }
                        }
                    }
                }
        }
    }
}

/// The connect screen's content, for embedding in another navigation stack.
struct BankLinkContent: View {
    let store: StoreOf<BankLink>

    var body: some View {
        VStack(spacing: 16) {
            Image(systemName: isInvestments ? "chart.line.uptrend.xyaxis" : "building.columns")
                .font(.system(size: 48))
                .foregroundStyle(.mint)
                .padding(.top, 40)
            Text(isInvestments ? "Connect an investment account" : "Connect your bank")
                .font(.title2.bold())
            Text(isInvestments
                ? "Add your 401(k), IRAs, brokerage, or company stock, like Fidelity or E*TRADE, so their balances count toward your net worth."
                : "CheapSkate imports your card and bank purchases automatically, so your morning coffee shows up without typing it in.")
                .multilineTextAlignment(.center)
                .foregroundStyle(.secondary)
            statusMessage
            Spacer()
            actionButton
        }
        .padding()
        .plaidLink(store: store)
    }

    private var isInvestments: Bool { store.kind == .investments }

    @ViewBuilder
    private var statusMessage: some View {
        switch store.status {
        case .idle, .linking:
            EmptyView()
        case .loading, .importing:
            ProgressView(store.status == .importing && !isInvestments ? "Importing transactions…" : "Connecting…")
        case .linked(let result):
            Label(isInvestments ? "Connected" : "Imported \(result.upserted) expenses", systemImage: "checkmark.circle.fill")
                .foregroundStyle(.green)
        case .failed(let message):
            Text(message)
                .foregroundStyle(.red)
                .multilineTextAlignment(.center)
        }
    }

    @ViewBuilder
    private var actionButton: some View {
        switch store.status {
        case .linked:
            Button {
                store.send(.doneButtonTapped)
            } label: {
                Text("Done")
                    .frame(maxWidth: .infinity, maxHeight: 20)
            }
            .buttonStyle(FullWidth())
        default:
            Button {
                store.send(.connectButtonTapped)
            } label: {
                Text(isInvestments ? "Connect account" : "Connect bank")
                    .frame(maxWidth: .infinity, maxHeight: 20)
            }
            .buttonStyle(FullWidth())
            .disabled(store.status.isBusy)
        }
    }
}

extension BankLink.State.Status {
    /// Fetching a token, in Link, or importing: the connect button is disabled.
    var isBusy: Bool {
        self == .loading || self == .linking || self == .importing
    }
}

/// Opens Plaid Link whenever the store has a link token, and reports what happens in it back to the store.
private struct PlaidLinkPresenter: ViewModifier {
    @Bindable var store: StoreOf<BankLink>
    @State private var linkHandler: (any Handler)?

    func body(content: Content) -> some View {
        content
            .onChange(of: store.linkToken) { _, token in
                linkHandler = token.flatMap(makeHandler)
            }
            .plaidLinkIfReady(isPresented: $store.isLinkPresented.sending(\.setLinkPresented), handler: linkHandler)
    }

    private func makeHandler(token: String) -> (any Handler)? {
        var configuration = LinkTokenConfiguration(token: token) { success in
            let publicToken = success.publicToken
            let institutionName = success.metadata.institution.name
            Task { @MainActor in store.send(.linkSucceeded(publicToken: publicToken, institutionName: institutionName)) }
        }
        configuration.onExit = { exit in
            let message = exit.error.map { $0.displayMessage ?? "Couldn't connect your bank. Please try again." }
            Task { @MainActor in store.send(.linkExited(errorMessage: message)) }
        }
        switch Plaid.create(configuration) {
        case .success(let handler):
            Task { @MainActor in store.send(.linkReady) }
            return handler
        case .failure:
            Task { @MainActor in store.send(.linkExited(errorMessage: "Couldn't open the bank connection. Please try again.")) }
            return nil
        }
    }
}

extension View {
    /// Presents Plaid Link for the store: after `connectButtonTapped`, Link opens once its token arrives.
    func plaidLink(store: StoreOf<BankLink>) -> some View {
        modifier(PlaidLinkPresenter(store: store))
    }
}

private extension View {
    /// Attaches Plaid Link once a handler exists for the current link token.
    @ViewBuilder
    func plaidLinkIfReady(isPresented: Binding<Bool>, handler: (any Handler)?) -> some View {
        if let handler {
            plaidLink(isPresented: isPresented, handler: handler)
        } else {
            self
        }
    }
}

#Preview {
    BankLinkView(
        store: Store(initialState: BankLink.State()) {
            BankLink()
        }
    )
}
