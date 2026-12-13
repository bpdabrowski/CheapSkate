//
//  APIManager.swift
//  CheapSkate
//
//  Created by Dabrowski, Brendyn (B.) on 2/2/24.
//

import Dependencies
@preconcurrency import Firebase
import Foundation

protocol APIManagerProtocol: Sendable {
  func perform(_ request: RequestProtocol, userId: String) async throws -> Data
  func observe(_ request: RequestProtocol, userId: String) -> AsyncThrowingStream<Data, Error>
}

actor APIManager: APIManagerProtocol {
      private let urlSession: URLSession

      init(urlSession: URLSession = URLSession.shared) {
        self.urlSession = urlSession
      }

    @discardableResult
    func perform(_ request: RequestProtocol, userId: String) async throws -> Data {
        let databaseRef = createFirebaseRequest(userId: userId).child(request.path)
        let expenseRequest = request as? ExpenseRequest
        do {
            // TODO: See if we can make this cleaner.
            switch expenseRequest {
            case .save:
                try await databaseRef.childByAutoId().setValue(request.params)
            case .update:
                try await databaseRef.updateChildValues(request.params as? [AnyHashable: Any] ?? [:])
            case .delete:
                try await databaseRef.removeValue()
            case .getByMonth:
                let snapshot = try await currentMonth(databaseRef).getData()

                // No expenses yet this month: return an empty list so last month's data doesn't linger on screen.
                let json = snapshot.value as? [String: Any] ?? [:]

                return try! JSONSerialization.data(withJSONObject: json)
            case .all:
                let snapshot = try await databaseRef
                    .queryOrdered(byChild: "date")
                    .getData()
                
                guard let json = snapshot.value as? [String: Any] else {
                    throw NSError()
                }

                return try! JSONSerialization.data(withJSONObject: json)
            case .none:
                break
            }
            
        } catch {
            
        }
        return Data()
    }

    /// Emits the request's data now and again whenever it changes on the server, e.g. when a Plaid sync writes
    /// new expenses. The Firebase listener is removed when the stream's consumer stops iterating.
    nonisolated func observe(_ request: RequestProtocol, userId: String) -> AsyncThrowingStream<Data, Error> {
        AsyncThrowingStream { continuation in
            let databaseRef = createFirebaseRequest(userId: userId).child(request.path)
            let query: DatabaseQuery
            if case .getByMonth = request as? ExpenseRequest {
                query = currentMonth(databaseRef)
            } else {
                query = databaseRef
            }

            let handle = query.observe(.value) { snapshot in
                let json = snapshot.value as? [String: Any] ?? [:]
                do {
                    continuation.yield(try JSONSerialization.data(withJSONObject: json))
                } catch {
                    continuation.finish(throwing: error)
                }
            } withCancel: { error in
                // e.g. permission denied after the user signs out.
                continuation.finish(throwing: error)
            }
            continuation.onTermination = { _ in
                query.removeObserver(withHandle: handle)
            }
        }
    }

    /// Expenses dated within the current calendar month.
    nonisolated private func currentMonth(_ databaseRef: DatabaseReference) -> DatabaseQuery {
        databaseRef
            .queryOrdered(byChild: "date")
            .queryStarting(
                atValue: Date().startOfMonth.timeIntervalSince1970,
                childKey: "date"
            )
            .queryEnding(
                atValue: Date().endOfMonth.timeIntervalSince1970,
                childKey: "date"
            )
    }

    nonisolated func createFirebaseRequest(userId: String) -> DatabaseReference {
        return Database.database()
          .reference()
          .child("users")
          .child(userId)
    }
}
