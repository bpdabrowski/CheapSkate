//
//  NetWorthView.swift
//  CheapSkate
//

import ComposableArchitecture
import SwiftUI

/// What the user owns minus what they owe, from the balances of their linked accounts, their home's Zestimate, and
/// loans entered from statements. A Chase mortgage, for example, counts as what's left on it.
struct NetWorthSummary: Equatable {
    /// The cards on the Net Worth tab. Cash & Credit and Home each net what's owned against what's owed.
    enum Group: String, CaseIterable, Identifiable, Hashable {
        case cash
        case investments
        case retirement
        case loans
        case home

        var id: Self { self }
    }

    struct Line: Equatable, Identifiable {
        var id: String
        var name: String
        /// The bank and account number, or where an entered loan's balance comes from.
        var detail: String
        var symbol: String
        var balance: Double
        var group: Group
        /// Credit cards and loans, which count against net worth.
        var isDebt: Bool
        /// Set for a loan entered from a statement, which can be deleted here.
        var loanId: String?
    }

    /// Every account, home, and loan, biggest first.
    var lines: [Line]
    /// Banks Plaid couldn't reach, so their accounts aren't counted.
    var unavailableBanks: [String]

    /// The groups with something in them, in card order.
    var groups: [Group] { Group.allCases.filter { group in lines.contains { $0.group == group } } }

    func owned(in group: Group) -> [Line] { lines.filter { $0.group == group && !$0.isDebt } }
    func owed(in group: Group) -> [Line] { lines.filter { $0.group == group && $0.isDebt } }

    /// What's owned in the group minus what's owed, e.g. home value minus the mortgage.
    func total(of group: Group) -> Double {
        owned(in: group).map(\.balance).reduce(0, +) - owed(in: group).map(\.balance).reduce(0, +)
    }

    var netWorth: Double { Group.allCases.map(total(of:)).reduce(0, +) }

    /// Accounts without a balance, and homes not looked up yet, are left out, since there's nothing to add up.
    init(banks: [Bank], loans: [Loan] = [], homes: [Home] = []) {
        var lines: [Line] = []
        for bank in banks {
            for account in bank.accounts {
                guard let balance = account.balance else { continue }
                lines.append(Line(
                    id: account.accountId,
                    name: account.name,
                    detail: [bank.institutionName, account.mask.map { "••\($0)" }].compactMap { $0 }.joined(separator: " "),
                    symbol: account.symbol,
                    balance: balance,
                    group: Group(account: account),
                    isDebt: account.isDebt
                ))
            }
        }
        for home in homes {
            guard let value = home.value else { continue }
            let updated = home.valueUpdatedDate.map { ", updated \($0.formatted(date: .abbreviated, time: .omitted))" } ?? ""
            lines.append(Line(
                id: home.id,
                name: home.name,
                detail: "Zillow estimate\(updated)",
                symbol: "house",
                balance: value,
                group: .home,
                isDebt: false
            ))
        }
        for loan in loans {
            let date = loan.statementDate?.formatted(date: .abbreviated, time: .omitted) ?? loan.asOf
            lines.append(Line(
                id: loan.id,
                name: loan.name,
                detail: "Estimated from your \(date) statement",
                symbol: "doc.text",
                balance: loan.balance,
                group: .loans,
                isDebt: true,
                loanId: loan.id
            ))
        }
        self.lines = lines.sorted { $0.balance > $1.balance }
        unavailableBanks = banks.filter { $0.errorCode != nil }.map { $0.institutionName ?? "A bank" }
    }
}

extension NetWorthSummary.Group {
    /// Plaid subtypes for accounts locked up until retirement. HSAs count too, since most people save them for later.
    private static let retirementSubtypes: Set<String> = [
        "401a", "401k", "403b", "457b", "ira", "roth", "roth 401k", "sep ira", "simple ira", "sarsep", "keogh",
        "pension", "retirement", "profit sharing plan", "thrift savings plan", "hsa",
        "rrsp", "rrif", "lira", "lif", "lrsp", "lrif", "prif", "rlif", "rdsp",
    ]

    init(account: BankAccount) {
        let subtype = account.subtype?.lowercased()
        switch account.type {
        case "credit":
            self = .cash
        case "loan":
            self = subtype == "mortgage" || subtype == "home equity" ? .home : .loans
        case _ where subtype.map(Self.retirementSubtypes.contains) == true:
            self = .retirement
        case "investment", "brokerage":
            self = .investments
        default:
            self = .cash
        }
    }

    var title: String {
        switch self {
        case .cash: "Cash & Credit"
        case .investments: "Investments"
        case .retirement: "Retirement"
        case .loans: "Loans"
        case .home: "Home"
        }
    }

    var symbol: String {
        switch self {
        case .cash: "banknote"
        case .investments: "chart.line.uptrend.xyaxis"
        case .retirement: "beach.umbrella"
        case .loans: "doc.text"
        case .home: "house"
        }
    }

    var color: Color {
        switch self {
        case .cash: .green
        case .investments: .blue
        case .retirement: .purple
        case .loans: .orange
        case .home: .teal
        }
    }

    /// What the owned and owed sides are called, for the groups that net one against the other.
    var sideTitles: (owned: String, owed: String)? {
        switch self {
        case .cash: ("Cash", "Credit cards")
        case .home: ("Property", "Mortgage")
        case .investments, .retirement, .loans: nil
        }
    }

    /// Green when the group adds to net worth, red when it takes away. Loans only ever take away.
    func totalColor(_ total: Double) -> Color {
        self == .loans || total < 0 ? .red : .green
    }

    func countText(_ count: Int) -> String {
        switch self {
        case .loans: count == 1 ? "1 loan" : "\(count) loans"
        default: count == 1 ? "1 account" : "\(count) accounts"
        }
    }
}

/// The Net Worth tab: the total, then a card for each group of accounts. Tapping a card shows its accounts.
@Reducer
struct NetWorth {
    @ObservableState
    struct State: Equatable {
        /// Nil until the first load finishes.
        var summary: NetWorthSummary?
        /// The group whose accounts are showing, if a card was tapped.
        var openGroup: NetWorthSummary.Group?
        var loadFailed = false
        var deleteFailed = false
    }

    /// Everything the tab adds up.
    struct Accounts: Equatable {
        var banks: [Bank]
        var loans: [Loan]
        var homes: [Home]
    }

    enum Action: BindableAction {
        case binding(BindingAction<State>)
        case onAppear
        case refresh
        case accountsResponse(TaskResult<Accounts>)
        case deleteLoanTapped(id: String)
        case deleteLoanResponse(TaskResult<Void>)
    }

    @Dependency(\.plaid) var plaid

    private enum CancelID { case load }

    var body: some ReducerOf<Self> {
        BindingReducer()
        Reduce { state, action in
            switch action {
            case .binding:
                return .none
            case .onAppear, .refresh:
                // Reloads on every visit so a newly linked bank shows up here.
                state.loadFailed = false
                return .run { send in
                    await send(.accountsResponse(TaskResult {
                        async let banks = plaid.listBanks()
                        async let loans = plaid.listLoans()
                        async let homes = plaid.listHomes()
                        return try await Accounts(banks: banks, loans: loans, homes: homes)
                    }))
                }
                .cancellable(id: CancelID.load, cancelInFlight: true)
            case .accountsResponse(.success(let accounts)):
                state.summary = NetWorthSummary(banks: accounts.banks, loans: accounts.loans, homes: accounts.homes)
                return .none
            case .accountsResponse(.failure):
                // Keep any total already on screen; only an empty screen shows the error.
                state.loadFailed = true
                return .none
            case .deleteLoanTapped(let id):
                // Take it off the screen now; the reload puts it back if deleting failed.
                state.summary?.lines.removeAll { $0.loanId == id }
                // Deleting the last loan leaves nothing to show, so go back to the cards.
                if let group = state.openGroup, state.summary?.groups.contains(group) != true {
                    state.openGroup = nil
                }
                state.deleteFailed = false
                return .run { send in
                    await send(.deleteLoanResponse(TaskResult { try await plaid.deleteLoan(id) }))
                }
            case .deleteLoanResponse(.success):
                return .send(.refresh)
            case .deleteLoanResponse(.failure):
                state.deleteFailed = true
                return .send(.refresh)
            }
        }
    }
}

struct NetWorthView: View {
    @Bindable var store: StoreOf<NetWorth>

    var body: some View {
        NavigationStack {
            content
                .navigationTitle("Net Worth")
                .navigationBarTitleDisplayMode(.inline)
                .settingsMenu()
                .navigationDestination(item: $store.openGroup) { group in
                    NetWorthGroupView(store: store, group: group)
                }
        }
        .onAppear {
            store.send(.onAppear)
        }
    }

    @ViewBuilder
    private var content: some View {
        if let summary = store.summary, !summary.lines.isEmpty {
            ScrollView {
                VStack(spacing: 16) {
                    NetWorthCard(summary: summary)
                    if !summary.unavailableBanks.isEmpty {
                        Label(
                            "Couldn't reach \(summary.unavailableBanks.formatted(.list(type: .and))), so their accounts aren't counted. Check Settings > Banks.",
                            systemImage: "exclamationmark.triangle.fill"
                        )
                        .foregroundStyle(.orange)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    ForEach(summary.groups) { group in
                        Button {
                            store.openGroup = group
                        } label: {
                            NetWorthGroupCard(summary: summary, group: group)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(20)
            }
            .refreshable {
                await store.send(.refresh).finish()
            }
        } else if store.summary != nil {
            ContentUnavailableView(
                "No balances yet",
                systemImage: "building.columns",
                description: Text("Link a bank in Settings > Banks to see your net worth.")
            )
        } else if store.loadFailed {
            VStack(spacing: 12) {
                Text("Couldn't load your accounts.")
                    .foregroundStyle(.secondary)
                Button("Try again") { store.send(.refresh) }
            }
        } else {
            ProgressView()
        }
    }
}

/// The total, then what each group adds or takes away, styled like Cash Flow's Net card.
private struct NetWorthCard: View {
    let summary: NetWorthSummary

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Net worth")
                    .foregroundColor(.gray)
                Text(summary.netWorth.currency)
                    .font(.largeTitle.bold())
                    .foregroundColor(summary.netWorth < 0 ? .red : .green)
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
            }
            VStack(spacing: 6) {
                ForEach(summary.groups) { group in
                    let total = summary.total(of: group)
                    HStack {
                        Text(group.title)
                            .foregroundColor(.gray)
                        Spacer()
                        Text("\(total < 0 ? "−" : "+")\(abs(total).currency)")
                            .font(.subheadline.monospacedDigit())
                            .foregroundColor(.black)
                    }
                    .font(.subheadline)
                }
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
}

/// A group's total, with what's owned and owed for the groups that net them, or else how many accounts it has.
private struct NetWorthGroupCard: View {
    let summary: NetWorthSummary
    let group: NetWorthSummary.Group

    private var total: Double {
        // Loans only count against net worth, so show what's owed rather than a negative number.
        group == .loans ? -summary.total(of: group) : summary.total(of: group)
    }

    private var caption: String {
        guard let titles = group.sideTitles else {
            return group.countText(summary.owned(in: group).count + summary.owed(in: group).count)
        }
        let owned = summary.owned(in: group).map(\.balance).reduce(0, +)
        let owed = summary.owed(in: group).map(\.balance).reduce(0, +)
        return "+\(owned.currency) \(titles.owned.lowercased()) · −\(owed.currency) \(titles.owed.lowercased())"
    }

    var body: some View {
        HStack(spacing: 14) {
            Circle()
                .foregroundColor(group.color)
                .frame(width: 44, height: 44)
                .overlay {
                    Image(systemName: group.symbol)
                        .font(.system(size: 18, weight: .semibold))
                        .foregroundColor(.white)
                }
            VStack(alignment: .leading, spacing: 2) {
                Text(group.title)
                    .foregroundColor(.gray)
                Text(total.currency)
                    .font(.title.bold())
                    .foregroundColor(group.totalColor(total))
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                Text(caption)
                    .font(.caption)
                    .foregroundColor(.gray)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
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
        .accessibilityLabel("\(group.title), \(total.currency), \(caption)")
        .accessibilityAddTraits(.isButton)
    }
}

/// One group's accounts, biggest first, split into what's owned and owed for the groups that net them.
/// Reads from the store, so a refresh updates it while open. Swipe an entered loan to delete it.
private struct NetWorthGroupView: View {
    let store: StoreOf<NetWorth>
    let group: NetWorthSummary.Group

    var body: some View {
        let summary = store.summary
        List {
            if let summary {
                Section {
                    VStack(alignment: .leading, spacing: 4) {
                        let total = group == .loans ? -summary.total(of: group) : summary.total(of: group)
                        Text(total.currency)
                            .font(.title2.bold())
                            .foregroundColor(group.totalColor(total))
                        Text(group == .home ? "Equity: what it's worth minus what's left on the mortgage" : group.title)
                            .foregroundStyle(.secondary)
                    }
                    .padding(.vertical, 4)
                    .accessibilityElement(children: .combine)
                }
                if let titles = group.sideTitles {
                    side(titles.owned, summary.owned(in: group), sign: "+")
                    side(titles.owed, summary.owed(in: group), sign: "−")
                } else {
                    side(nil, summary.owned(in: group) + summary.owed(in: group), sign: nil)
                }
            }
        }
        .navigationTitle(group.title)
        .refreshable {
            await store.send(.refresh).finish()
        }
    }

    @ViewBuilder
    private func side(_ title: String?, _ lines: [NetWorthSummary.Line], sign: String?) -> some View {
        if !lines.isEmpty {
            Section {
                ForEach(lines) { line in
                    NetWorthRow(line: line)
                        .swipeActions(allowsFullSwipe: false) {
                            if let loanId = line.loanId {
                                Button("Delete", role: .destructive) {
                                    store.send(.deleteLoanTapped(id: loanId))
                                }
                            }
                        }
                }
            } header: {
                if let title, let sign {
                    HStack {
                        Text(title)
                        Spacer()
                        Text("\(sign)\(lines.map(\.balance).reduce(0, +).currency)")
                            .monospacedDigit()
                    }
                }
            } footer: {
                if lines.contains(where: { $0.loanId != nil }) {
                    if store.deleteFailed {
                        Text("Couldn't delete that loan. Please try again.")
                            .foregroundStyle(.red)
                    } else {
                        Text("Swipe left on a loan you entered to delete it, e.g. once it's paid off.")
                    }
                }
            }
        }
    }
}

struct NetWorthRow: View {
    let line: NetWorthSummary.Line

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: line.symbol)
                .foregroundStyle(.mint)
                .frame(width: 28)
            VStack(alignment: .leading, spacing: 2) {
                Text(line.name)
                Text(line.detail)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            Text(line.balance.currency)
                .monospacedDigit()
        }
        .accessibilityElement(children: .combine)
    }
}

#Preview {
    NetWorthView(
        store: Store(initialState: NetWorth.State(summary: NetWorthSummary(
            banks: [
                Bank(itemId: "item_1", institutionName: "Chase", createdAt: 0, accounts: [
                    BankAccount(accountId: "a", name: "Total Checking", mask: "1234", type: "depository", subtype: "checking", balance: 4_210.55),
                    BankAccount(accountId: "b", name: "Sapphire Preferred", mask: "9012", type: "credit", subtype: "credit card", balance: 812.40),
                    BankAccount(accountId: "c", name: "Home Mortgage", mask: "7788", type: "loan", subtype: "mortgage", balance: 312_450),
                ]),
                Bank(itemId: "item_3", institutionName: "Fidelity", createdAt: 2, kind: .investments, accounts: [
                    BankAccount(accountId: "d", name: "Brokerage", mask: "3344", type: "investment", subtype: "brokerage", balance: 58_200),
                    BankAccount(accountId: "e", name: "401(k)", mask: "5566", type: "investment", subtype: "401k", balance: 142_900),
                    BankAccount(accountId: "f", name: "Roth IRA", mask: "7788", type: "investment", subtype: "roth", balance: 36_400),
                ]),
                Bank(itemId: "item_2", institutionName: "Amex", createdAt: 1, accounts: [], errorCode: "ITEM_LOGIN_REQUIRED"),
            ],
            loans: [
                Loan(id: "loan_1", name: "Student loans", asOf: "2026-11-18", paymentDay: 10, groups: [], balance: 24_310.18),
            ],
            homes: [
                Home(id: "home_1", name: "Home", value: 845_000, valueUpdatedAt: 1_765_800_000_000),
            ]
        ))) {
            NetWorth()
        }
    )
}
