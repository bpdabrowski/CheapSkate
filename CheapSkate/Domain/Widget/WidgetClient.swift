//
//  WidgetClient.swift
//  CheapSkate
//

import Dependencies
import WidgetKit

/// Keeps the home screen widget's chart in step with the expenses shown in the app.
struct WidgetClient: Sendable {
    /// Saves the month's expenses for the widget and asks WidgetKit to redraw it.
    var update: @Sendable ([ExpenseData]) -> Void
    /// Saves Net's recurring part for the widget and asks WidgetKit to redraw it.
    var updateNet: @Sendable (NetBasis?) -> Void
    /// Removes the saved expenses so a signed-out user's spending isn't left on the home screen.
    var clear: @Sendable () -> Void
}

extension WidgetClient: DependencyKey {
    static var liveValue: WidgetClient {
        WidgetClient(
            update: { expenses in
                ExpenseSnapshot.save(expenses)
                WidgetCenter.shared.reloadTimelines(ofKind: ExpenseSnapshot.widgetKind)
            },
            updateNet: { basis in
                ExpenseSnapshot.saveNetBasis(basis)
                WidgetCenter.shared.reloadTimelines(ofKind: ExpenseSnapshot.widgetKind)
            },
            clear: {
                ExpenseSnapshot.clear()
                WidgetCenter.shared.reloadTimelines(ofKind: ExpenseSnapshot.widgetKind)
            }
        )
    }

    static var testValue: WidgetClient {
        WidgetClient(
            update: { _ in unimplemented("\(Self.self).update") },
            updateNet: { _ in unimplemented("\(Self.self).updateNet") },
            clear: { unimplemented("\(Self.self).clear") }
        )
    }
}

extension DependencyValues {
    var widget: WidgetClient {
        get { self[WidgetClient.self] }
        set { self[WidgetClient.self] = newValue }
    }
}
