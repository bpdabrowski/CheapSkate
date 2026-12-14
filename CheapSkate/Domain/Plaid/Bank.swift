//
//  Bank.swift
//  CheapSkate
//

import Foundation

/// A linked bank (one Plaid item, i.e. one bank login) with the accounts the user chose to share.
struct Bank: Equatable, Decodable, Identifiable, Sendable {
    var itemId: String
    var institutionName: String?
    /// Epoch milliseconds.
    var createdAt: Double
    var accounts: [BankAccount]
    /// Plaid's error code when the bank couldn't be reached, e.g. ITEM_LOGIN_REQUIRED. Accounts are empty then.
    var errorCode: String?

    var id: String { itemId }
}

struct BankAccount: Equatable, Decodable, Identifiable, Sendable {
    var accountId: String
    var name: String
    var officialName: String?
    /// Last 2–4 digits of the account number.
    var mask: String?
    /// Plaid account type: depository, credit, loan, investment, or other.
    var type: String
    var subtype: String?
    /// Whether its transactions become expenses. By default only credit cards do.
    var countsAsSpending = false
    /// Whether its recurring charges show in Subs. By default credit cards and bank accounts do.
    var tracksSubscriptions = false

    var id: String { accountId }
}
