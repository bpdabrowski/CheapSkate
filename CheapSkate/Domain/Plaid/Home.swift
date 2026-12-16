//
//  Home.swift
//  CheapSkate
//

import Foundation

/// A home the user owns, valued by its Zestimate. The backend looks it up from APIllow every week.
struct Home: Equatable, Decodable, Identifiable, Sendable {
    var id: String
    var name: String
    /// The latest Zestimate. Nil until the first lookup finds one.
    var value: Double?
    /// Epoch milliseconds of the lookup that set `value`.
    var valueUpdatedAt: Double?

    var valueUpdatedDate: Date? {
        valueUpdatedAt.map { Date(timeIntervalSince1970: $0 / 1000) }
    }
}
