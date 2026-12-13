//
//  ExpenseData.swift
//  CheapSkate
//

import Foundation
import SwiftUI

// Shared with the widget extension, so it can't depend on anything app-only.
struct ExpenseData: Equatable, Codable {
    var id: UUID? = UUID()
    var category: ExpenseCategory = .food
    var amount: Double = 0.00
    var date: TimeInterval = Date().timeIntervalSince1970
    // Firebase key the expense is stored under. Only set on fetched expenses, never written back.
    var remoteId: String? = nil
    // Written by the Plaid sync; expenses entered in older app builds don't have one.
    var merchantName: String? = nil
}

enum ExpenseCategory: String, CaseIterable, Codable {
    case food
    case groceries
    case misc
    case transportation

    // Expenses saved before the rename, or by older app builds, store "gas".
    init(from decoder: Decoder) throws {
        let rawValue = try decoder.singleValueContainer().decode(String.self)
        guard let category = rawValue == "gas" ? .transportation : ExpenseCategory(rawValue: rawValue) else {
            throw DecodingError.dataCorrupted(
                .init(codingPath: decoder.codingPath, debugDescription: "Unknown expense category \(rawValue)")
            )
        }
        self = category
    }

    var color: Color {
        switch self {
        case .food:
            return .blue
        case .transportation:
            return .green
        case .groceries:
            return .orange
        case .misc:
            return .purple
        }
    }

    var symbol: String {
        switch self {
        case .food:
            return "fork.knife"
        case .groceries:
            return "cart.fill"
        case .transportation:
            return "car.fill"
        case .misc:
            return "tag.fill"
        }
    }
}
