//
//  Bank.swift
//  CheapSkate
//

import Foundation

/// A linked bank (one Plaid item, i.e. one bank login) with the accounts the user chose to share.
struct Bank: Equatable, Decodable, Identifiable, Sendable {
    /// What a login was linked for.
    enum Kind: String, Equatable, Codable, Sendable {
        /// Transactions: expenses, Cash Flow, and balances.
        case bank
        /// Plaid's Investments product only, e.g. Fidelity or E*TRADE: balances for Net Worth, no transactions.
        case investments
    }

    var itemId: String
    var institutionName: String?
    /// Epoch milliseconds.
    var createdAt: Double
    var kind: Kind = .bank
    var accounts: [BankAccount]
    /// Plaid's error code when the bank couldn't be reached, e.g. ITEM_LOGIN_REQUIRED. Accounts are empty then.
    var errorCode: String?
    /// The bank's logo from Plaid, a base64 PNG. Nil when Plaid has none for the bank.
    var logo: String?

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
    /// Plaid's latest balance. For bank and investment accounts it's what the account holds; for credit cards and
    /// loans it's what's owed, e.g. what's left on a mortgage. Nil when the bank doesn't report one.
    var balance: Double?
    /// Whether its transactions become expenses. By default only credit cards do.
    var countsAsSpending = false
    /// Whether its recurring charges show in Subs. By default credit cards and bank accounts do.
    var tracksSubscriptions = false

    var id: String { accountId }

    /// Credit cards and loans count against net worth; everything else counts toward it.
    var isDebt: Bool { type == "credit" || type == "loan" }

    var symbol: String {
        switch (type, subtype) {
        case ("credit", _): "creditcard"
        case ("loan", "mortgage"): "house"
        case ("loan", "auto"): "car"
        case ("loan", "student"): "graduationcap"
        case ("loan", _): "doc.text"
        case ("investment", _): "chart.line.uptrend.xyaxis"
        default: "banknote"
        }
    }
}
