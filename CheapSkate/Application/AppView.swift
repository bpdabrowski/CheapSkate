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

/// The signed-in app: spending on Home, recurring charges on Subs, connected banks on Banks.
@Reducer
struct MainTabs {
    @ObservableState
    struct State: Equatable {
        var selectedTab: Tab = .home
        var expense = Expense.State()
        var subscriptions = Subscriptions.State()
        var banks = Banks.State()
    }

    enum Tab: Hashable {
        case home
        case subscriptions
        case banks
    }

    enum Action: BindableAction {
        case binding(BindingAction<State>)
        case onAppear
        case expense(Expense.Action)
        case subscriptions(Subscriptions.Action)
        case banks(Banks.Action)
    }

    var body: some ReducerOf<Self> {
        BindingReducer()
        Scope(state: \.expense, action: \.expense) {
            Expense()
        }
        Scope(state: \.subscriptions, action: \.subscriptions) {
            Subscriptions()
        }
        Scope(state: \.banks, action: \.banks) {
            Banks()
        }
        // Home's Net card needs Subs' recurring list, and Subs' needs Home's expenses, so each gets a copy.
        Reduce { state, action in
            switch action {
            case .onAppear:
                // Load Subs now so Home's Net card fills in without visiting the Subs tab first.
                return .send(.subscriptions(.refresh))
            case .subscriptions:
                state.expense.recurring = state.subscriptions.result
                return .none
            case .expense:
                state.subscriptions.monthExpenses = state.expense.chartData
                return .none
            case .binding, .banks:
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
                .tabItem { Label("Home", systemImage: "house") }
                .tag(MainTabs.Tab.home)
            SubscriptionsView(store: store.scope(state: \.subscriptions, action: \.subscriptions))
                .tabItem { Label("Subs", systemImage: "repeat") }
                .tag(MainTabs.Tab.subscriptions)
            BanksView(store: store.scope(state: \.banks, action: \.banks))
                .tabItem { Label("Banks", systemImage: "building.columns") }
                .tag(MainTabs.Tab.banks)
        }
        .onAppear {
            store.send(.onAppear)
        }
    }
}
