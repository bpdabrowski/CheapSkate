//
//  AppView.swift
//  CheapSkate
//
//  Created by Brendyn Dabrowski on 4/15/23.
//

import ComposableArchitecture
import Dependencies
import SwiftUI

@Reducer
struct AppReducer {
    @ObservableState
    struct State {
        var main: MainTabs.State?
        var login: Login.State?
        var onboarding: Onboarding.State?
        @Shared(.appStorage("onboardingComplete")) var onboardingComplete = false
        
        init(
            main: MainTabs.State? = nil,
            login: Login.State? = nil,
            onboarding: Onboarding.State? = nil
        ) {
            self.main = main
            self.login = login
            self.onboarding = onboarding
        }
    }
    
    enum Action {
        case onAppear
        case main(MainTabs.Action)
        case login(Login.Action)
        case onboarding(Onboarding.Action)
    }
    
    @Dependency(\.auth) var auth
    
    var body: some Reducer<State, Action> {
        self.core
          .ifLet(\.login, action: \.login) {
            Login()
          }
          .ifLet(\.main, action: \.main) {
            MainTabs()
          }
          .ifLet(\.onboarding, action: \.onboarding) {
              Onboarding()
          }
    }
    
    @ReducerBuilder<State, Action>
    var core: some Reducer<State, Action> {
        Reduce { state, action in
            switch action {
            case .onAppear:
                guard state.onboardingComplete else {
                    state.onboarding = .init(signUpData: Shared(SignUpData()))
                    return .none
                }
                
                guard auth.currentUser() != nil else {
                    state.login = .init()
                    return .none
                }
                
                state.main = .init()
                return .none
            case .main(.expense(.logoutButtonTapped)):
                auth.signOut()
                state.login = .init()
                return .none
            case .login(.handleLoginResult):
                guard auth.currentUser() != nil else {
                    return .none
                }
                
                state.login = nil
                state.main = .init()
                return .none
            case .onboarding(.delegate(.skipTapped)),
                .onboarding(.delegate(.completeTapped)):
                state.onboardingComplete = true
                return .send(.onAppear)
            case .main,
                .login,
                .onboarding:
                return .none
            }
        }
    }
}

struct AppView: View {
    let store: StoreOf<AppReducer>
    
    var body: some View {
        Group {
            if store.login == nil, let mainStore = store.scope(state: \.main, action: \.main) {
                MainTabsView(store: mainStore)
            } else if let loginStore = store.scope(state: \.login, action: \.login) {
                LoginView.init(store: loginStore)
            } else if let onboardingStore = store.scope(state: \.onboarding, action: \.onboarding) {
                OnboardingFlow.init(store: onboardingStore)
            } else {
                // Keeps the Group non-empty so onAppear fires and routes to a screen.
                ProgressView()
            }
        }.onAppear {
            store.send(.onAppear)
        }
    }
}

/// The signed-in app: spending on Expenses, recurring income and charges on Cash Flow, balances on Net Worth,
/// connected banks on Banks.
@Reducer
struct MainTabs {
    @ObservableState
    struct State: Equatable {
        var selectedTab: Tab = .expenses
        /// What the widget last got for Net, so it's only redrawn when Net's recurring part changes.
        var widgetNetBasis: NetBasis?
        var expense = Expense.State()
        var subscriptions = Subscriptions.State()
        var netWorth = NetWorth.State()
        var banks = Banks.State()
    }

    enum Tab: Hashable {
        case expenses
        case cashFlow
        case netWorth
        case banks
    }

    enum Action: BindableAction {
        case binding(BindingAction<State>)
        case onAppear
        case expense(Expense.Action)
        case subscriptions(Subscriptions.Action)
        case netWorth(NetWorth.Action)
        case banks(Banks.Action)
    }

    @Dependency(\.widget) var widget

    var body: some ReducerOf<Self> {
        BindingReducer()
        Scope(state: \.expense, action: \.expense) {
            Expense()
        }
        Scope(state: \.subscriptions, action: \.subscriptions) {
            Subscriptions()
        }
        Scope(state: \.netWorth, action: \.netWorth) {
            NetWorth()
        }
        Scope(state: \.banks, action: \.banks) {
            Banks()
        }
        // The Expenses tab's Net card needs Cash Flow's recurring list, and Cash Flow's needs the expenses, so each gets a copy.
        Reduce { state, action in
            switch action {
            case .onAppear:
                // Load Cash Flow now so the Expenses tab's Net card fills in without visiting Cash Flow first.
                return .send(.subscriptions(.refresh))
            case .subscriptions:
                state.expense.recurring = state.subscriptions.result
                let basis = state.subscriptions.result.map(NetBasis.init(recurring:))
                guard basis != state.widgetNetBasis else { return .none }
                state.widgetNetBasis = basis
                return .run { _ in widget.updateNet(basis) }
            case .expense:
                state.subscriptions.monthExpenses = state.expense.chartData
                return .none
            case .binding, .netWorth, .banks:
                return .none
            }
        }
    }
}

struct MainTabsView: View {
    @Bindable var store: StoreOf<MainTabs>

    var body: some View {
        TabView(selection: $store.selectedTab) {
            ExpenseView(store: store.scope(state: \.expense, action: \.expense))
                .tabItem { Label("Expenses", systemImage: "creditcard") }
                .tag(MainTabs.Tab.expenses)
            SubscriptionsView(store: store.scope(state: \.subscriptions, action: \.subscriptions))
                .tabItem { Label("Cash Flow", systemImage: "arrow.left.arrow.right") }
                .tag(MainTabs.Tab.cashFlow)
            NetWorthView(store: store.scope(state: \.netWorth, action: \.netWorth))
                .tabItem { Label("Net Worth", systemImage: "dollarsign.circle") }
                .tag(MainTabs.Tab.netWorth)
            BanksView(store: store.scope(state: \.banks, action: \.banks))
                .tabItem { Label("Banks", systemImage: "building.columns") }
                .tag(MainTabs.Tab.banks)
        }
        .onAppear {
            store.send(.onAppear)
        }
    }
}
