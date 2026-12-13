//
//  CheapSkateApp.swift
//  CheapSkate
//
//  Created by Brendyn Dabrowski on 12/28/22.
//

import SwiftUI
import ComposableArchitecture
import Firebase
import FirebaseFunctions
import FirebaseMessaging
import UserNotifications

@main
struct CheapSkateApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate

    init() {
        // Unit tests build their own stores, so skip app setup when running as the test host.
        guard !_XCTIsTesting else { return }
        FirebaseApp.configure()
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("-useFirebaseEmulators") {
            connectToFirebaseEmulators()
        }
        #endif
    }

    #if DEBUG
    /// Points Auth, Realtime Database and Functions at the emulators started from cheapskate-backend.
    /// On a physical device, set the FIREBASE_EMULATOR_HOST environment variable to the Mac's LAN IP.
    private func connectToFirebaseEmulators() {
        let host = ProcessInfo.processInfo.environment["FIREBASE_EMULATOR_HOST"] ?? "localhost"
        Auth.auth().useEmulator(withHost: host, port: 9099)
        Database.database().useEmulator(withHost: host, port: 9000)
        Functions.functions().useEmulator(withHost: host, port: 5001)
    }
    #endif

    var body: some Scene {
        WindowGroup {
            if _XCTIsTesting {
                EmptyView()
            } else {
                AppView(
                    store: Store(
                        initialState: AppReducer.State(),
                        reducer: {
                            AppReducer()
                        }
                    )
                )
            }
        }
    }
}

/// Hands the APNs token to FCM, saves FCM token updates for the signed-in user, and shows pushes in the foreground.
final class AppDelegate: NSObject, UIApplicationDelegate, UNUserNotificationCenterDelegate, MessagingDelegate {
    func application(
        _ application: UIApplication,
        didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil
    ) -> Bool {
        guard !_XCTIsTesting else { return true }
        UNUserNotificationCenter.current().delegate = self
        Messaging.messaging().delegate = self
        return true
    }

    func application(_ application: UIApplication, didRegisterForRemoteNotificationsWithDeviceToken deviceToken: Data) {
        Messaging.messaging().apnsToken = deviceToken
    }

    /// New-expense pushes are content-available, so iOS wakes the app in the background to bring the widget up to date.
    func application(
        _ application: UIApplication,
        didReceiveRemoteNotification userInfo: [AnyHashable: Any]
    ) async -> UIBackgroundFetchResult {
        @Dependency(\.requestManager) var requestManager
        @Dependency(\.widget) var widget
        // Fails when signed out or offline; keep the widget's last snapshot rather than blanking it.
        guard let expenses = try? await requestManager.perform(ExpenseRequest.getByMonth()) else {
            return .failed
        }
        widget.update(expenses)
        return .newData
    }

    nonisolated func messaging(_ messaging: Messaging, didReceiveRegistrationToken fcmToken: String?) {
        guard let fcmToken else { return }
        Task { await DeviceTokens.save(fcmToken) }
    }

    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification
    ) async -> UNNotificationPresentationOptions {
        [.banner, .list, .sound]
    }
}
