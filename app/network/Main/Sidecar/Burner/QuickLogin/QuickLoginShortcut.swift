//
//  QuickLoginShortcut.swift
//  URnetwork
//
//  The keys that open Find a login over any program, Control+Option+L until the
//  person chooses others or none. macOS calls the app for these keys alone,
//  which takes no right: the app reads no other key that is pressed elsewhere.
//

#if os(macOS)
import AppKit
import Carbon.HIToolbox
import SwiftUI

/// A key with the modifiers held.
struct KeyShortcut: Codable, Equatable {
    /// the key's place on the keyboard
    let keyCode: UInt16
    /// NSEvent.ModifierFlags of `modifiers`
    let modifierFlags: UInt
    /// what is printed on the key, as the person's keyboard has it
    let key: String

    static let modifiers: NSEvent.ModifierFlags = [.control, .option, .shift, .command]

    static let standard = KeyShortcut(
        keyCode: UInt16(kVK_ANSI_L), modifierFlags: NSEvent.ModifierFlags([.control, .option]).rawValue, key: "L"
    )

    init(keyCode: UInt16, modifierFlags: UInt, key: String) {
        self.keyCode = keyCode
        self.modifierFlags = modifierFlags
        self.key = key
    }

    /// Nil for keys that a person types with: one of Control, Option and
    /// Command has to be held.
    init?(_ event: NSEvent) {
        let flags = event.modifierFlags.intersection(Self.modifiers)
        let key = event.charactersIgnoringModifiers?.uppercased() ?? ""
        guard !flags.isDisjoint(with: [.control, .option, .command]), let first = key.unicodeScalars.first,
              !CharacterSet.controlCharacters.contains(first), !CharacterSet.whitespaces.contains(first),
              // the arrows and the function keys have no print of their own
              !(0xF700...0xF8FF).contains(first.value)
        else { return nil }
        self.init(keyCode: event.keyCode, modifierFlags: flags.rawValue, key: key)
    }

    private var flags: NSEvent.ModifierFlags { NSEvent.ModifierFlags(rawValue: modifierFlags) }

    /// "⌃⌥L", in the order that macOS writes them.
    var words: String {
        [
            flags.contains(.control) ? "⌃" : nil, flags.contains(.option) ? "⌥" : nil,
            flags.contains(.shift) ? "⇧" : nil, flags.contains(.command) ? "⌘" : nil, key,
        ].compactMap { $0 }.joined()
    }

    var carbonModifiers: UInt32 {
        var modifiers = 0
        if flags.contains(.control) { modifiers |= controlKey }
        if flags.contains(.option) { modifiers |= optionKey }
        if flags.contains(.shift) { modifiers |= shiftKey }
        if flags.contains(.command) { modifiers |= cmdKey }
        return UInt32(modifiers)
    }
}

/// How the keys are asked for at macOS, so a test can stand in for it.
struct KeyShortcutSystem {
    /// nil where another program has them
    var register: (KeyShortcut) -> EventHotKeyRef?
    var unregister: (EventHotKeyRef) -> Void

    static let system = KeyShortcutSystem(
        register: { shortcut in
            QuickLoginShortcut.listens
            var hotKey: EventHotKeyRef?
            let status = RegisterEventHotKey(
                UInt32(shortcut.keyCode), shortcut.carbonModifiers,
                // "URql", one of the app's own
                EventHotKeyID(signature: 0x5552_716C, id: 1), GetApplicationEventTarget(), 0, &hotKey
            )
            return status == noErr ? hotKey : nil
        },
        unregister: { UnregisterEventHotKey($0) }
    )
}

@MainActor
final class QuickLoginShortcut: ObservableObject {
    static let shared = QuickLoginShortcut()

    /// nil turned off
    @Published private(set) var shortcut: KeyShortcut?
    /// another program has the keys, so they open nothing here
    @Published private(set) var isTaken = false

    var pressed: () -> Void = {}

    private static let key = "quick_login_shortcut"
    private let defaults: UserDefaults
    private let system: KeyShortcutSystem
    private var hotKey: EventHotKeyRef?
    /// somebody is signed in whose logins it opens
    private var isOn = false

    init(defaults: UserDefaults = .standard, system: KeyShortcutSystem = .system) {
        self.defaults = defaults
        self.system = system
        if let data = defaults.data(forKey: Self.key) {
            shortcut = try? JSONDecoder().decode(KeyShortcut?.self, from: data)
        } else {
            shortcut = .standard
        }
    }

    func setOn(_ isOn: Bool) {
        guard isOn != self.isOn else { return }
        self.isOn = isOn
        register()
    }

    /// The person's choice, nil for none.
    func choose(_ next: KeyShortcut?) {
        guard next != shortcut else { return }
        shortcut = next
        if let data = try? JSONEncoder().encode(next) {
            defaults.set(data, forKey: Self.key)
        }
        register()
    }

    /// The keys rest while the person presses new ones.
    func setRecording(_ isRecording: Bool) {
        if isRecording {
            unregister()
        } else {
            register()
        }
    }

    private func register() {
        unregister()
        guard isOn, let shortcut else {
            isTaken = false
            return
        }
        hotKey = system.register(shortcut)
        isTaken = hotKey == nil
    }

    private func unregister() {
        hotKey.map(system.unregister)
        hotKey = nil
    }

    /// macOS's call for the keys, asked for once.
    nonisolated static let listens: Void = {
        var pressed = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(), { _, _, _ in
            DispatchQueue.main.async {
                MainActor.assumeIsolated { QuickLoginShortcut.shared.pressed() }
            }
            return noErr
        }, 1, &pressed, nil, nil)
    }()
}

/// The row that shows the keys. A click on it takes the next ones that are
/// pressed; Escape leaves them as they are, and Clear takes them away.
struct QuickLoginShortcutRow: View {
    @ObservedObject private var keys = QuickLoginShortcut.shared

    @State private var isRecording = false

    var body: some View {
        KitRow(
            title: sidecarText("quick_login_shortcut"),
            supporting: supporting,
            end: keys.shortcut == nil ? .none : .act(KitAction(label: String(localized: "Clear")) {
                isRecording = false
                keys.choose(nil)
            }),
            isSelected: isRecording,
            isWhole: true,
            action: { isRecording.toggle() }
        )
        .background(KeyRecorder(isRecording: $isRecording) { keys.choose($0) })
        .kitOnChange(of: isRecording) { keys.setRecording($0) }
        .onDisappear { isRecording = false }
    }

    private var supporting: String? {
        if isRecording {
            return "…"
        }
        guard let words = keys.shortcut.map({ sidecarAddress($0.words) }) else { return nil }
        return keys.isTaken ? sidecarText("quick_login_shortcut_taken", words) : words
    }
}

/// Takes one combination of keys from the app's own window.
private struct KeyRecorder: NSViewRepresentable {
    @Binding var isRecording: Bool
    let onKeys: (KeyShortcut) -> Void

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeNSView(context: Context) -> NSView { NSView() }

    func updateNSView(_ view: NSView, context: Context) {
        context.coordinator.take = { event in
            if event.keyCode == UInt16(kVK_Escape) {
                isRecording = false
            } else if let shortcut = KeyShortcut(event) {
                onKeys(shortcut)
                isRecording = false
            }
        }
        context.coordinator.setOn(isRecording)
    }

    static func dismantleNSView(_ view: NSView, coordinator: Coordinator) {
        coordinator.setOn(false)
    }

    @MainActor
    final class Coordinator {
        var take: (NSEvent) -> Void = { _ in }
        private var monitor: Any?

        func setOn(_ isOn: Bool) {
            if isOn, monitor == nil {
                monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
                    MainActor.assumeIsolated { self?.take(event) }
                    // none of them does what it does otherwise
                    return nil
                }
            } else if !isOn, let monitor {
                NSEvent.removeMonitor(monitor)
                self.monitor = nil
            }
        }
    }
}
#endif
