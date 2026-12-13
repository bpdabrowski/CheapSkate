//
//  RequestManager.swift
//  CheapSkate
//
//  Created by Dabrowski, Brendyn (B.) on 2/2/24.
//

import Dependencies
import Foundation
import Firebase

protocol RequestManagerProtocol: Sendable {
    func perform(_ request: RequestProtocol) async throws -> [ExpenseData]
    func fireAndForget(_ request: RequestProtocol) async throws
    /// Emits the expenses now and again every time they change on the server.
    func observe(_ request: RequestProtocol) -> AsyncThrowingStream<[ExpenseData], Error>
}

final class RequestManager: RequestManagerProtocol {
    let apiManager: APIManagerProtocol
    let parser: DataParserProtocol
    
    private var userId: String? {
        @Dependency(\.auth) var auth
        return auth.currentUser()?.uid
    }

    init(
        apiManager: APIManagerProtocol = APIManager(), // TODO: Use Dependencies for injection instead of this style.
        parser: DataParserProtocol = DataParser()
    ) {
        self.apiManager = apiManager
        self.parser = parser
    }
    
    func fireAndForget(_ request: RequestProtocol) async throws {
        _ = try await apiManager.perform(request, userId: userId!)
    }

    func perform(_ request: RequestProtocol) async throws -> [ExpenseData] {
        guard let userId else {
            throw NSError()
        }
        let data = try await apiManager.perform(request, userId: userId)
        return try decodeExpenses(data)
    }

    func observe(_ request: RequestProtocol) -> AsyncThrowingStream<[ExpenseData], Error> {
        guard let userId else {
            return AsyncThrowingStream { $0.finish(throwing: NSError()) }
        }
        let updates = apiManager.observe(request, userId: userId)
        return AsyncThrowingStream { continuation in
            let task = Task {
                do {
                    for try await data in updates {
                        continuation.yield(try decodeExpenses(data))
                    }
                    continuation.finish()
                } catch {
                    continuation.finish(throwing: error)
                }
            }
            // Cancelling the task ends `updates`, which removes the Firebase listener.
            continuation.onTermination = { _ in task.cancel() }
        }
    }

    private func decodeExpenses(_ data: Data) throws -> [ExpenseData] {
        let decoded: [String: ExpenseData] = try parser.parse(data: data)
        return decoded.map { key, value in
            ExpenseData(category: value.category, amount: value.amount, date: value.date, remoteId: key, merchantName: value.merchantName)
        }
    }
}

private enum RequestManagerKey: DependencyKey {
    static let liveValue: RequestManagerProtocol = RequestManager()
    nonisolated(unsafe) static var testValue: RequestManagerProtocol = unimplemented("\(Self.self).RequestManagerProtocol", placeholder: FakeRequestManager())
}

extension DependencyValues {
    var requestManager: RequestManagerProtocol {
        get { self[RequestManagerKey.self] }
        set { self[RequestManagerKey.self] = newValue }
    }
}

private struct FakeRequestManager: RequestManagerProtocol {
    func perform(_ request: any RequestProtocol) async throws -> [ExpenseData] { [ExpenseData]() }
    func fireAndForget(_ request: any RequestProtocol) async throws { }
    func observe(_ request: any RequestProtocol) -> AsyncThrowingStream<[ExpenseData], Error> { AsyncThrowingStream { $0.finish() } }
}
