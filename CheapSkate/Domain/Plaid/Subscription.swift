//
//  Subscription.swift
//  CheapSkate
//

import Foundation

/// A recurring charge or income Plaid detected on one of the user's tracked accounts, e.g. a monthly Netflix
/// charge or a paycheck. Amounts are positive either way.
struct Subscription: Equatable, Decodable, Identifiable, Sendable {
    var streamId: String
    var itemId: String
    var institutionName: String?
    var accountName: String
    var accountMask: String?
    /// Merchant name, or the transaction description when Plaid has no merchant.
    var name: String
    /// Plaid personal finance category, e.g. ENTERTAINMENT.
    var category: String?
    /// WEEKLY, BIWEEKLY, SEMI_MONTHLY, MONTHLY, ANNUALLY, or UNKNOWN.
    var frequency: String
    var averageAmount: Double
    var lastAmount: Double
    /// YYYY-MM-DD.
    var lastDate: String
    /// YYYY-MM-DD, when Plaid can predict it.
    var predictedNextDate: String?
    var isActive: Bool
    var status: String
    /// The user hid it, e.g. a regular restaurant that isn't a subscription. Left out of lists and totals.
    var hidden = false

    var id: String { streamId }

    /// The charge spread over a month, e.g. a $120 yearly charge is $10. Nil when Plaid doesn't know how often it repeats.
    var monthlyAmount: Double? {
        switch frequency {
        case "WEEKLY": lastAmount * 52 / 12
        case "BIWEEKLY": lastAmount * 26 / 12
        case "SEMI_MONTHLY": lastAmount * 2
        case "MONTHLY": lastAmount
        case "ANNUALLY": lastAmount / 12
        default: nil
        }
    }

    var frequencyText: String {
        switch frequency {
        case "WEEKLY": "Weekly"
        case "BIWEEKLY": "Every 2 weeks"
        case "SEMI_MONTHLY": "Twice a month"
        case "MONTHLY": "Monthly"
        case "ANNUALLY": "Yearly"
        default: "Recurring"
        }
    }

    var nextDate: Date? {
        predictedNextDate.flatMap(Self.dayFormatter.date)
    }

    private static let dayFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter
    }()
}

/// A bank whose recurring charges couldn't be loaded, e.g. because its login expired.
struct UnavailableBank: Equatable, Decodable, Sendable {
    var itemId: String
    var institutionName: String?
    var errorCode: String
}

struct SubscriptionsResult: Equatable, Decodable, Sendable {
    /// Money going out that isn't a bill: streaming, software, gyms, and so on.
    var subscriptions: [Subscription]
    /// Money going out for rent, utilities, phone, internet, loans, and insurance.
    var bills: [Subscription]
    /// Money coming in: paychecks, interest, and other deposits.
    var income: [Subscription]
    var unavailableBanks: [UnavailableBank]
}
