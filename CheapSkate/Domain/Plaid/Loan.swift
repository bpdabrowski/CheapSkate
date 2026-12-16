//
//  Loan.swift
//  CheapSkate
//

import Foundation

/// One loan or group of loans on a statement, e.g. Nelnet's "Group AB". `rate` is a percent, e.g. 6.55.
struct LoanGroup: Equatable, Decodable, Sendable {
    var name: String
    var rate: Double
    var principal: Double
    /// Interest owed but not yet paid, as of the statement's date.
    var accruedInterest: Double
    var monthlyPayment: Double
}

/// A loan written to the database from a statement because Plaid can't reach its servicer, e.g. Nelnet student loans.
/// The backend works out what it owes today from the statement, assuming each monthly payment is made on time.
struct Loan: Equatable, Decodable, Identifiable, Sendable {
    var id: String
    var name: String
    /// The statement's date, YYYY-MM-DD.
    var asOf: String
    /// Day of the month the payment comes out.
    var paymentDay: Int
    var groups: [LoanGroup]
    /// What's owed today: principal plus unpaid interest.
    var balance: Double

    /// The statement's date as a date in the user's time zone, for showing it.
    var statementDate: Date? {
        try? Date(asOf, strategy: Date.ISO8601FormatStyle(timeZone: .current).year().month().day())
    }
}
