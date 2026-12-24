//
//  SidecarUse.swift
//  URnetwork
//
//  Each touch or click and each typed key in the app, without taking any of them. The
//  core closes this device's keychain once nobody used it for a while, and the
//  sdk's host opens it again at the next use (DESIGN.md 5.9). It spaces the
//  calls itself.
//

#if os(iOS)
import UIKit
import UIKit.UIGestureRecognizerSubclass

/// For the app's life, as the host is.
@MainActor
final class SidecarUse {
    private let used: () -> Void

    init(_ used: @escaping () -> Void) {
        self.used = used
        for scene in UIApplication.shared.connectedScenes {
            (scene as? UIWindowScene)?.windows.forEach(follow)
        }
        NotificationCenter.default.addObserver(
            forName: UIWindow.didBecomeVisibleNotification, object: nil, queue: .main
        ) { [weak self] notification in
            guard let window = notification.object as? UIWindow else { return }
            MainActor.assumeIsolated {
                self?.follow(window)
            }
        }
        // a key of the keyboard is a touch in no window of the app's
        for name in [UITextField.textDidChangeNotification, UITextView.textDidChangeNotification] {
            NotificationCenter.default.addObserver(forName: name, object: nil, queue: nil) { _ in
                used()
            }
        }
    }

    private func follow(_ window: UIWindow) {
        // the keyboard's windows and the system's lie over the app's
        guard window.windowLevel == .normal,
              window.gestureRecognizers?.contains(where: { $0 is SidecarTouchRecognizer }) != true
        else { return }
        window.addGestureRecognizer(SidecarTouchRecognizer(used))
    }
}

/// Hears a touch as it goes down and fails at once, so whatever the touch is
/// for goes on as without it.
private final class SidecarTouchRecognizer: UIGestureRecognizer {
    private let touched: () -> Void

    init(_ touched: @escaping () -> Void) {
        self.touched = touched
        super.init(target: nil, action: nil)
        cancelsTouchesInView = false
        delaysTouchesBegan = false
        delaysTouchesEnded = false
    }

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) {
        touched()
        state = .failed
    }

    override func pressesBegan(_ presses: Set<UIPress>, with event: UIPressesEvent) {
        touched()
        state = .failed
    }
}
#else
import AppKit

/// For the app's life, as the host is.
@MainActor
final class SidecarUse {
    private let monitor: Any?

    init(_ used: @escaping () -> Void) {
        monitor = NSEvent.addLocalMonitorForEvents(
            matching: [.leftMouseDown, .rightMouseDown, .otherMouseDown, .scrollWheel, .keyDown]
        ) { event in
            used()
            return event
        }
    }
}
#endif
