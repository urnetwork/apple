//
//  BurnerSheet.swift
//  URnetwork
//
//  A sheet over one of Burner's pages, open for as long as there is something
//  for it to show. Mostly the controller says so, and closing it is told to
//  the controller.
//

import SwiftUI

extension View {
    /// Shows `sheet` of `value` while there is one, and the last of it while
    /// the sheet goes away, so that it never goes away empty. `onClose` is
    /// called when the person closes it, and `onGone` once it is off the
    /// screen: another sheet can open only then.
    func burnerSheet<Value, Sheet: View>(
        _ value: Value?,
        onClose: @escaping () -> Void,
        onGone: @escaping () -> Void = {},
        @ViewBuilder _ sheet: @escaping (Value) -> Sheet
    ) -> some View {
        modifier(BurnerSheet(value: value, onClose: onClose, onGone: onGone, sheet: sheet))
    }
}

/// The last value a sheet had. It publishes nothing: the page draws again with
/// each new one anyway.
private final class BurnerSheetLast<Value> {
    var value: Value?
}

private struct BurnerSheet<Value, Sheet: View>: ViewModifier {
    @Environment(\.presentationActive) private var presentationActive

    let value: Value?
    let onClose: () -> Void
    let onGone: () -> Void
    let sheet: (Value) -> Sheet

    @State private var last = BurnerSheetLast<Value>()

    func body(content: Content) -> some View {
        let shown = latest()
        content
            .signedInSheet(
                isPresented: Binding(
                    get: { value != nil },
                    set: { isPresented in
                        if !isPresented {
                            onClose()
                        }
                    }
                ),
                onDismiss: {
                    last.value = nil
                    onGone()
                }
            ) {
                if let shown {
                    sheet(shown)
                        // a SidecarScreen in it runs while the app shows
                        .environment(\.presentationActive, presentationActive)
                }
            }
    }

    private func latest() -> Value? {
        if let value {
            last.value = value
        }
        return last.value
    }
}
