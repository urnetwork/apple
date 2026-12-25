//
//  KitOnChange.swift
//  URnetwork
//
//  What a view does once a value of it changed. The system's own modifier, in
//  the form that iOS 16 has, runs the closure of the body before the change: a
//  screen or a controller that it reads from the view is still the one from
//  before. This one runs the closure of the body that has the change.
//

import SwiftUI

extension View {
    /// Runs `action` with the new value once `value` changed, and everything
    /// that `action` reads from the view is new too.
    func kitOnChange<Value: Equatable>(
        of value: Value, perform action: @escaping (Value) -> Void
    ) -> some View {
        modifier(KitOnChange(value: value, action: action))
    }
}

private struct KitOnChange<Value: Equatable>: ViewModifier {
    let value: Value
    let action: (Value) -> Void

    @State private var latest = KitLatestAction<Value>()

    func body(content: Content) -> some View {
        // before the change is told: that waits for the end of the update
        let _ = latest.take(action)
        content.onChange(of: value) { [latest] in latest.run($0) }
    }
}

/// The closure of the last body. Nothing draws it, so it publishes nothing.
final class KitLatestAction<Value> {
    private var action: ((Value) -> Void)?

    func take(_ action: @escaping (Value) -> Void) {
        self.action = action
    }

    func run(_ value: Value) {
        action?(value)
    }
}
