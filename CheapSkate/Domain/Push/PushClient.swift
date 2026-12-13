//
//  PushClient.swift
//  CheapSkate
//

import Dependencies
@preconcurrency import FirebaseAuth
@preconcurrency import FirebaseDatabase
@preconcurrency import FirebaseMessaging
import UIKit
import UserNotifications

/// Registers the device for push notifications about new bank expenses. The backend sends them from the
/// Plaid webhook to every FCM token saved under users/<uid>/deviceTokens.
struct PushClient: Sendable {
    /// Asks for notification permission (the system only prompts once) and saves this device's token.
    var register: @Sendable () async -> Void
    /// Deletes this device's token so the signed-out user stops getting pushes here.
    var unregister: @Sendable () async -> Void
}

enum DeviceTokens {
    /// Saves the token for the signed-in user; does nothing when signed out.
    static func save(_ token: String) async {
        guard let uid = Auth.auth().currentUser?.uid else { return }
        _ = try? await Database.database().reference()
            .child("users").child(uid).child("deviceTokens").child(token)
            .setValue(true)
    }
}

extension PushClient: DependencyKey {
    static var liveValue: PushClient {
        PushClient(
            register: {
                let granted = (try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound, .badge])) ?? false
                guard granted else { return }
                await UIApplication.shared.registerForRemoteNotifications()
                // On first launch the APNs token isn't back yet; AppDelegate saves the FCM token once it is.
                guard Messaging.messaging().apnsToken != nil, let token = try? await Messaging.messaging().token() else { return }
                await DeviceTokens.save(token)
            },
            unregister: {
                // Signing out has already happened, so the database entry can't be removed here. Deleting the token
                // makes FCM reject it, and the backend forgets rejected tokens the next time it sends.
                try? await Messaging.messaging().deleteToken()
            }
        )
    }

    static var testValue: PushClient {
        PushClient(
            register: { unimplemented("\(Self.self).register") },
            unregister: { unimplemented("\(Self.self).unregister") }
        )
    }
}

extension DependencyValues {
    var push: PushClient {
        get { self[PushClient.self] }
        set { self[PushClient.self] = newValue }
    }
}
