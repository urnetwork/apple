//
//  SidecarHeldSheet.swift
//  URnetwork
//
//  A sheet over what a Go controller holds, such as the plan of ending a
//  connection: it opens with it and closes with it.
//

import SwiftUI

extension View {
    /// Shows `content` over the page while there is an `item`. `onClose` runs
    /// when the person puts it away; the sheet is gone at once, and the
    /// controller lets go of the item after.
    func sidecarSheet<Item, Content: View>(
        _ item: Item?,
        id: (Item) -> String,
        onClose: @escaping () -> Void,
        @ViewBuilder content: @escaping (Item) -> Content
    ) -> some View {
        modifier(SidecarHeldSheet(item: item, itemId: item.map(id), onClose: onClose, sheet: content))
    }
}

private struct SidecarHeldSheet<Item, Sheet: View>: ViewModifier {
    let item: Item?
    let itemId: String?
    let onClose: () -> Void
    @ViewBuilder let sheet: (Item) -> Sheet

    @Environment(\.sidecarPresence) private var presence
    @StateObject private var last = SidecarLast<Item>()
    @StateObject private var closing = SidecarSheetClosing()
    @State private var leftId: String?
    @State private var viewId = UUID()

    func body(content: Content) -> some View {
        content
            .signedInSheet(isPresented: Binding(
                get: { itemId != nil && itemId != leftId },
                set: { isPresented in
                    guard !isPresented, let itemId, itemId != leftId else { return }
                    leftId = itemId
                    closing.ask(onClose)
                }
            )) {
                // while it slides away it keeps what it showed
                let _ = last.keep(item)
                if let shown = item ?? last.value {
                    // the page goes on under it, and through a resize that
                    // takes the page away with the sheet still open
                    sheet(shown)
                        .onAppear { presence?.enter(viewId) }
                        .onDisappear { presence?.leave(viewId) }
                }
            }
            .kitOnChange(of: itemId) { _ in
                leftId = nil
            }
            .onAppear { closing.set(isOnScreen: true) }
            .onDisappear { closing.set(isOnScreen: false) }
    }
}

/// Tells a sheet the person put away from one that went with the page under
/// it, as when a resize builds the page anew: the new page opens it again, so
/// the controller must not let go of the item.
@MainActor
final class SidecarSheetClosing: ObservableObject {
    private var isOnScreen = false
    private var asked: (() -> Void)?

    func set(isOnScreen: Bool) {
        self.isOnScreen = isOnScreen
        if isOnScreen {
            settle()
        }
    }

    /// Runs `close` a turn of the main loop later, if the page is still there,
    /// else once it is back from under the sheet.
    func ask(_ close: @escaping () -> Void) {
        asked = close
        DispatchQueue.main.async { [weak self] in
            self?.settle()
        }
    }

    private func settle() {
        guard isOnScreen, let close = asked else { return }
        asked = nil
        close()
    }
}

/// A question whose answer waits on a read or takes its time: what an alert
/// can't show. Cancel is first, as in kitConfirmation, and always works;
/// `confirm` waits until the end of the message was on the screen.
struct SidecarQuestion: View {
    let title: String
    let message: String
    let confirm: KitAction
    var isBusy = false
    let onCancel: () -> Void

    private var answer: KitAction {
        var answer = confirm
        answer.needsAll = true
        return answer
    }

    var body: some View {
        KitSheet(heading: title, request: AnyHashable([title, message])) {
            KitSection {
                KitPlainText(text: message)
            }
        } foot: {
            KitButtonPair(
                secondary: KitAction(label: String(localized: "Cancel"), run: onCancel),
                primary: answer,
                isBusy: isBusy
            )
        }
        .presentationDetents([.medium, .large])
    }
}
