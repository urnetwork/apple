//
//  HumanInputCover.swift
//  URnetwork
//
//  The window that T42 is in, over the app's own and whatever that shows
//  (HumanInputPrompts). It is there only while it shows.
//

import SwiftUI

#if os(iOS)
import UIKit

typealias HumanInputUnder = HostingWindow

extension HostingWindow {
    typealias Window = UIWindow
}

struct HumanInputUnderReader: ViewModifier {
    let under: HumanInputUnder

    func body(content: Content) -> some View {
        content.readsHostingWindow(under)
    }
}

@MainActor
final class HumanInputCover {
    private var window: UIWindow?
    private weak var under: UIWindow?
    private var page: UIHostingController<AnyView>?

    /// False where none shows.
    func update(_ view: AnyView) -> Bool {
        page?.rootView = view
        return page != nil
    }

    func show(_ view: AnyView, over under: UIWindow?) {
        guard let scene = under?.windowScene else { return }
        let window = self.window ?? UIWindow(windowScene: scene)
        window.windowLevel = .alert
        window.backgroundColor = .clear
        window.overrideUserInterfaceStyle = under?.overrideUserInterfaceStyle ?? .unspecified
        // a screen reader stays in it
        window.accessibilityViewIsModal = true
        let page = UIHostingController(rootView: view)
        page.view.backgroundColor = .clear
        window.rootViewController = page
        self.page = page
        self.window = window
        self.under = under
        window.makeKeyAndVisible()
        UIAccessibility.post(notification: .screenChanged, argument: nil)
    }

    func hide() {
        page = nil
        guard let window else { return }
        window.endEditing(true)
        window.isHidden = true
        window.rootViewController = nil
        self.window = nil
        under?.makeKey()
    }
}
#else
import AppKit

/// The window a view is in.
final class HumanInputUnder {
    typealias Window = NSWindow
    weak var window: NSWindow?
}

struct HumanInputUnderReader: ViewModifier {
    let under: HumanInputUnder

    func body(content: Content) -> some View {
        content.background(Reader(under: under))
    }

    private struct Reader: NSViewRepresentable {
        let under: HumanInputUnder

        func makeNSView(context: Context) -> ReaderView {
            let view = ReaderView()
            view.under = under
            return view
        }

        func updateNSView(_ view: ReaderView, context: Context) {
            view.under = under
            under.window = view.window
        }
    }

    private final class ReaderView: NSView {
        var under: HumanInputUnder?

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            under?.window = window
        }

        override func hitTest(_ point: NSPoint) -> NSView? { nil }
    }
}

@MainActor
final class HumanInputCover {
    private var panel: Panel?
    private weak var under: NSWindow?
    private var page: NSHostingView<AnyView>?
    private var resizing: NSObjectProtocol?

    /// Takes the keys, although it has no title bar.
    private final class Panel: NSPanel {
        override var canBecomeKey: Bool { true }
        /// Escape answers nothing for the person.
        override func cancelOperation(_ sender: Any?) {}
    }

    /// False where none shows.
    func update(_ view: AnyView) -> Bool {
        page?.rootView = view
        return page != nil
    }

    func show(_ view: AnyView, over under: NSWindow?) {
        // asked again once the app has a window
        guard let under, under.isVisible else { return }
        let panel = self.panel ?? Panel(
            contentRect: under.frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false
        )
        panel.isReleasedWhenClosed = false
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.hidesOnDeactivate = false
        // over a sheet of the window's, which would hold the keys
        panel.level = .modalPanel
        panel.worksWhenModal = true
        // in no recording and on no shared screen
        panel.sharingType = .none
        panel.appearance = under.effectiveAppearance
        panel.setAccessibilityModal(true)
        let page = NSHostingView(rootView: view)
        panel.contentView = page
        panel.setFrame(under.frame, display: true)
        self.page = page
        self.panel = panel
        self.under = under
        if panel.parent !== under {
            panel.parent?.removeChildWindow(panel)
            // it moves with the window, and is resized with it below
            under.addChildWindow(panel, ordered: .above)
        }
        follow(under)
        panel.makeKeyAndOrderFront(nil)
        NSAccessibility.post(element: panel, notification: .focusedWindowChanged)
    }

    func hide() {
        page = nil
        if let resizing {
            NotificationCenter.default.removeObserver(resizing)
        }
        resizing = nil
        guard let panel else { return }
        self.panel = nil
        panel.makeFirstResponder(nil)
        panel.parent?.removeChildWindow(panel)
        panel.orderOut(nil)
        panel.contentView = nil
        if under?.isVisible == true, NSApp.isActive {
            under?.makeKey()
        }
    }

    private func follow(_ under: NSWindow) {
        if let resizing {
            NotificationCenter.default.removeObserver(resizing)
        }
        resizing = NotificationCenter.default.addObserver(
            forName: NSWindow.didResizeNotification, object: under, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, let under = self.under else { return }
                self.panel?.setFrame(under.frame, display: true)
            }
        }
    }
}
#endif
