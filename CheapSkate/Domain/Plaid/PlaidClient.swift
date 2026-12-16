//
//  PlaidClient.swift
//  CheapSkate
//

import Dependencies
import FirebaseFunctions
import Foundation

struct PlaidSyncResult: Equatable, Decodable, Sendable {
    var upserted: Int
    var removed: Int
}

/// Calls the Plaid Cloud Functions in cheapskate-backend. The Plaid secret and
/// access tokens stay on the server; the app only ever sees link and public tokens.
struct PlaidClient: Sendable {
    /// A token for opening Link. With an item id, Link opens in update mode for that bank: straight to choosing
    /// which accounts are shared (or signing in again) instead of connecting a new one of `kind`.
    var createLinkToken: @Sendable (_ itemId: String?, _ kind: Bank.Kind) async throws -> String
    var exchangePublicToken: @Sendable (_ publicToken: String, _ institutionName: String?, _ kind: Bank.Kind) async throws -> PlaidSyncResult
    var syncNow: @Sendable () async throws -> PlaidSyncResult
    /// Asks Plaid to check the user's banks now. New transactions arrive later through the backend's webhook.
    var refreshTransactions: @Sendable () async throws -> Void
    /// Every linked bank with its shared accounts, oldest first.
    var listBanks: @Sendable () async throws -> [Bank]
    /// Call after Link's update mode succeeds; syncs the bank so newly shared accounts' transactions come in.
    var updateBank: @Sendable (_ itemId: String) async throws -> PlaidSyncResult
    /// Sets whether an account's transactions become expenses; the backend imports or deletes its past ones to match.
    var setAccountSpending: @Sendable (_ itemId: String, _ accountId: String, _ countsAsSpending: Bool) async throws -> PlaidSyncResult
    /// Recurring subscriptions, bills, and income from the last 3 months on every account tracked in Subs, biggest first.
    var listSubscriptions: @Sendable () async throws -> SubscriptionsResult
    /// Sets whether an account's recurring charges show in Subs.
    var setAccountSubscriptions: @Sendable (_ itemId: String, _ accountId: String, _ tracksSubscriptions: Bool) async throws -> Void
    /// Hides a recurring charge from Subs, or shows it again.
    var setStreamHidden: @Sendable (_ itemId: String, _ streamId: String, _ hidden: Bool) async throws -> Void
    /// Every payment or deposit Plaid has in a recurring charge, newest first.
    var listStreamTransactions: @Sendable (_ itemId: String, _ streamId: String) async throws -> [StreamTransaction]
    /// Adds a recurring item to Subs by hand. `group` is income, subscription, or bill; `frequency` is MONTHLY etc.
    var addManualItem: @Sendable (_ group: String, _ name: String, _ amount: Double, _ frequency: String) async throws -> Void
    /// Deletes a manual item from Subs.
    var deleteManualItem: @Sendable (_ id: String) async throws -> Void
    /// Loans entered from statements, each with what it owes today, biggest first.
    var listLoans: @Sendable () async throws -> [Loan]
    /// Deletes a loan, e.g. one that's paid off.
    var deleteLoan: @Sendable (_ id: String) async throws -> Void
    /// Homes the user owns, with their latest Zestimates.
    var listHomes: @Sendable () async throws -> [Home]
}

private struct EmptyRequest: Encodable {}

private struct RefreshResponse: Decodable {
    var refreshed: Int
    var failed: Int
}

private struct ListBanksResponse: Decodable {
    var banks: [Bank]
}

private struct LinkTokenRequest: Encodable {
    var itemId: String?
    var kind: Bank.Kind
}

private struct ItemRequest: Encodable {
    var itemId: String
}

private struct AccountSpendingRequest: Encodable {
    var itemId: String
    var accountId: String
    var countsAsSpending: Bool
}

private struct AccountSubscriptionsRequest: Encodable {
    var itemId: String
    var accountId: String
    var tracksSubscriptions: Bool
}

private struct StreamHiddenRequest: Encodable {
    var itemId: String
    var streamId: String
    var hidden: Bool
}

private struct StreamRequest: Encodable {
    var itemId: String
    var streamId: String
}

private struct StreamTransactionsResponse: Decodable {
    var transactions: [StreamTransaction]
}

private struct ManualItemRequest: Encodable {
    var group: String
    var name: String
    var amount: Double
    var frequency: String
}

private struct ManualItemIdRequest: Encodable {
    var id: String
}

private struct ManualItemIdResponse: Decodable {
    var id: String
}

private struct ListLoansResponse: Decodable {
    var loans: [Loan]
}

private struct ListHomesResponse: Decodable {
    var homes: [Home]
}

private struct LoanIdRequest: Encodable {
    var id: String
}

private struct EmptyResponse: Decodable {}

private struct LinkTokenResponse: Decodable {
    var linkToken: String
}

private struct ExchangePublicTokenRequest: Encodable {
    var publicToken: String
    var institutionName: String?
    var kind: Bank.Kind
}

extension PlaidClient: DependencyKey {
    static var liveValue: PlaidClient {
        PlaidClient(
            createLinkToken: { itemId, kind in
                let callable: Callable<LinkTokenRequest, LinkTokenResponse> = Functions.functions().httpsCallable("createLinkToken")
                return try await callable.call(LinkTokenRequest(itemId: itemId, kind: kind)).linkToken
            },
            exchangePublicToken: { publicToken, institutionName, kind in
                let callable: Callable<ExchangePublicTokenRequest, PlaidSyncResult> = Functions.functions().httpsCallable("exchangePublicToken")
                return try await callable.call(ExchangePublicTokenRequest(publicToken: publicToken, institutionName: institutionName, kind: kind))
            },
            syncNow: {
                let callable: Callable<EmptyRequest, PlaidSyncResult> = Functions.functions().httpsCallable("syncNow")
                return try await callable.call(EmptyRequest())
            },
            refreshTransactions: {
                let callable: Callable<EmptyRequest, RefreshResponse> = Functions.functions().httpsCallable("refreshTransactions")
                _ = try await callable.call(EmptyRequest())
            },
            listBanks: {
                let callable: Callable<EmptyRequest, ListBanksResponse> = Functions.functions().httpsCallable("listBanks")
                return try await callable.call(EmptyRequest()).banks
            },
            updateBank: { itemId in
                let callable: Callable<ItemRequest, PlaidSyncResult> = Functions.functions().httpsCallable("updateBank")
                return try await callable.call(ItemRequest(itemId: itemId))
            },
            setAccountSpending: { itemId, accountId, countsAsSpending in
                let callable: Callable<AccountSpendingRequest, PlaidSyncResult> = Functions.functions().httpsCallable("setAccountSpending")
                return try await callable.call(AccountSpendingRequest(itemId: itemId, accountId: accountId, countsAsSpending: countsAsSpending))
            },
            listSubscriptions: {
                let callable: Callable<EmptyRequest, SubscriptionsResult> = Functions.functions().httpsCallable("listSubscriptions")
                return try await callable.call(EmptyRequest())
            },
            setAccountSubscriptions: { itemId, accountId, tracksSubscriptions in
                let callable: Callable<AccountSubscriptionsRequest, EmptyResponse> = Functions.functions().httpsCallable("setAccountSubscriptions")
                _ = try await callable.call(AccountSubscriptionsRequest(itemId: itemId, accountId: accountId, tracksSubscriptions: tracksSubscriptions))
            },
            setStreamHidden: { itemId, streamId, hidden in
                let callable: Callable<StreamHiddenRequest, EmptyResponse> = Functions.functions().httpsCallable("setStreamHidden")
                _ = try await callable.call(StreamHiddenRequest(itemId: itemId, streamId: streamId, hidden: hidden))
            },
            listStreamTransactions: { itemId, streamId in
                let callable: Callable<StreamRequest, StreamTransactionsResponse> = Functions.functions().httpsCallable("listStreamTransactions")
                return try await callable.call(StreamRequest(itemId: itemId, streamId: streamId)).transactions
            },
            addManualItem: { group, name, amount, frequency in
                let callable: Callable<ManualItemRequest, ManualItemIdResponse> = Functions.functions().httpsCallable("addManualItem")
                _ = try await callable.call(ManualItemRequest(group: group, name: name, amount: amount, frequency: frequency))
            },
            deleteManualItem: { id in
                let callable: Callable<ManualItemIdRequest, EmptyResponse> = Functions.functions().httpsCallable("deleteManualItem")
                _ = try await callable.call(ManualItemIdRequest(id: id))
            },
            listLoans: {
                let callable: Callable<EmptyRequest, ListLoansResponse> = Functions.functions().httpsCallable("listLoans")
                return try await callable.call(EmptyRequest()).loans
            },
            deleteLoan: { id in
                let callable: Callable<LoanIdRequest, EmptyResponse> = Functions.functions().httpsCallable("deleteLoan")
                _ = try await callable.call(LoanIdRequest(id: id))
            },
            listHomes: {
                let callable: Callable<EmptyRequest, ListHomesResponse> = Functions.functions().httpsCallable("listHomes")
                return try await callable.call(EmptyRequest()).homes
            }
        )
    }

    static var testValue: PlaidClient {
        PlaidClient(
            createLinkToken: { _, _ in unimplemented("\(Self.self).createLinkToken", placeholder: "") },
            exchangePublicToken: { _, _, _ in unimplemented("\(Self.self).exchangePublicToken", placeholder: PlaidSyncResult(upserted: 0, removed: 0)) },
            syncNow: { unimplemented("\(Self.self).syncNow", placeholder: PlaidSyncResult(upserted: 0, removed: 0)) },
            refreshTransactions: { unimplemented("\(Self.self).refreshTransactions") },
            listBanks: { unimplemented("\(Self.self).listBanks", placeholder: []) },
            updateBank: { _ in unimplemented("\(Self.self).updateBank", placeholder: PlaidSyncResult(upserted: 0, removed: 0)) },
            setAccountSpending: { _, _, _ in unimplemented("\(Self.self).setAccountSpending", placeholder: PlaidSyncResult(upserted: 0, removed: 0)) },
            listSubscriptions: { unimplemented("\(Self.self).listSubscriptions", placeholder: SubscriptionsResult(subscriptions: [], bills: [], income: [], unavailableBanks: [])) },
            setAccountSubscriptions: { _, _, _ in unimplemented("\(Self.self).setAccountSubscriptions") },
            setStreamHidden: { _, _, _ in unimplemented("\(Self.self).setStreamHidden") },
            listStreamTransactions: { _, _ in unimplemented("\(Self.self).listStreamTransactions", placeholder: []) },
            addManualItem: { _, _, _, _ in unimplemented("\(Self.self).addManualItem") },
            deleteManualItem: { _ in unimplemented("\(Self.self).deleteManualItem") },
            listLoans: { unimplemented("\(Self.self).listLoans", placeholder: []) },
            deleteLoan: { _ in unimplemented("\(Self.self).deleteLoan") },
            listHomes: { unimplemented("\(Self.self).listHomes", placeholder: []) }
        )
    }
}

extension DependencyValues {
    var plaid: PlaidClient {
        get { self[PlaidClient.self] }
        set { self[PlaidClient.self] = newValue }
    }
}
