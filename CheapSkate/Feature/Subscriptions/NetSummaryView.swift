//
//  NetSummaryView.swift
//  CheapSkate
//

import SwiftUI

/// What's left this month: recurring income, minus every bill and subscription up front, minus the rest of
/// this month's spending as it happens. Hidden charges aren't counted.
struct NetSummary: Equatable {
    var income: Double
    var bills: Double
    var subscriptions: Double
    /// This month's expenses that aren't already counted as a bill or subscription, e.g. the coffee but not
    /// the Spotify charge on the same card.
    var otherSpending: Double

    var net: Double {
        income - bills - subscriptions - otherSpending
    }

    init(recurring: SubscriptionsResult, monthExpenses: [ExpenseData]) {
        income = recurring.monthlyTotal(of: \.income)
        bills = recurring.monthlyTotal(of: \.bills)
        subscriptions = recurring.monthlyTotal(of: \.subscriptions)
        otherSpending = NetBasis(recurring: recurring).otherSpending(in: monthExpenses)
    }
}

extension NetBasis {
    /// The widget's copy of Net's recurring part, so its Net matches the app's card.
    init(recurring result: SubscriptionsResult) {
        self.init(
            recurring: result.monthlyTotal(of: \.income) - result.monthlyTotal(of: \.bills) - result.monthlyTotal(of: \.subscriptions),
            alreadyCounted: Set((result.bills + result.subscriptions).filter { !$0.hidden }.flatMap(\.expenseKeys))
        )
    }
}

private extension SubscriptionsResult {
    /// A list's charges spread over a month, hidden ones and unknown frequencies left out.
    func monthlyTotal(of list: KeyPath<SubscriptionsResult, [Subscription]>) -> Double {
        self[keyPath: list].filter { !$0.hidden }.compactMap(\.monthlyAmount).reduce(0, +)
    }
}

/// Net for the month, styled like the home screen's cards, with the numbers that make it up.
struct NetCard: View {
    let summary: NetSummary

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Net this month")
                    .foregroundColor(.gray)
                Text(summary.net.currency)
                    .font(.largeTitle.bold())
                    .foregroundColor(summary.net < 0 ? .red : .green)
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
            }
            VStack(spacing: 6) {
                line("Income", summary.income, sign: "+")
                line("Bills", summary.bills, sign: "−")
                line("Subscriptions", summary.subscriptions, sign: "−")
                line("Other spending so far", summary.otherSpending, sign: "−")
            }
        }
        .padding(20)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 16)
                .foregroundColor(.white)
                .shadow(color: Color(.lightGray), radius: 5, y: 5)
        )
        .accessibilityElement(children: .combine)
    }

    private func line(_ title: String, _ amount: Double, sign: String) -> some View {
        HStack {
            Text(title)
                .foregroundColor(.gray)
            Spacer()
            Text("\(sign)\(amount.currency)")
                .font(.subheadline.monospacedDigit())
                .foregroundColor(.black)
        }
        .font(.subheadline)
    }
}

#Preview {
    NetCard(summary: NetSummary(
        recurring: SubscriptionsResult(
            subscriptions: [
                Subscription(streamId: "a", itemId: "item_1", institutionName: "Chase", accountName: "Sapphire", accountMask: "9012", name: "Spotify", category: "ENTERTAINMENT", frequency: "MONTHLY", averageAmount: 18.99, lastAmount: 18.99, lastDate: "2026-12-07", isActive: true, status: "MATURE"),
            ],
            bills: [
                Subscription(streamId: "b", itemId: "item_1", institutionName: "Chase", accountName: "TOTAL CHECKING", accountMask: "8958", name: "Ford Credit", category: "GENERAL_SERVICES", frequency: "MONTHLY", averageAmount: 506.11, lastAmount: 506.11, lastDate: "2026-11-27", isActive: true, status: "MATURE"),
            ],
            income: [
                Subscription(streamId: "c", itemId: "item_1", institutionName: "Chase", accountName: "TOTAL CHECKING", accountMask: "8958", name: "Ford payroll", category: "INCOME", frequency: "SEMI_MONTHLY", averageAmount: 3940.61, lastAmount: 3940.61, lastDate: "2026-11-30", isActive: true, status: "MATURE"),
            ],
            unavailableBanks: []
        ),
        monthExpenses: [ExpenseData(category: .food, amount: 42.50, date: Date().timeIntervalSince1970)]
    ))
    .padding()
}
