//
//  SheetDrafts.swift
//  URnetwork
//
//  Text typed into a sheet on the Mac that a stray click closed: the sheet
//  shows it again the next time it opens. Held in memory only, until it is
//  used, the user signs out or the app quits. Never for passwords, codes, keys
//  or card data.
//

import SwiftUI

/// The drafts, each by the sheet that uses it.
enum SheetDraftName {
    static let networkServerHost = "networkServer.host"
    static let networkServerApi = "networkServer.api"
    static let networkServerConnect = "networkServer.connect"
    static let referralCode = "referralNetwork.code"
    static let addSignInEmail = "addSignIn.email"
    static let changeEmail = "changeEmail.email"
    static let hotspotDeviceName = "hotspotDevice.name"
    static let splitRuleHosts = "splitRule.hosts"
    static let splitRuleSelection = "splitRule.selection"
    static let splitRuleMode = "splitRule.mode"
    static let splitRuleTyped = "splitRule.typed"
}

extension View {

    /// Keeps `value` as the sheet's draft `name`, and restores it as the sheet
    /// opens. nil keeps nothing. On iPhone and iPad a no-op.
    func keepsSheetDraft<Value: Equatable>(_ value: Binding<Value>, as name: String?) -> some View {
        #if os(macOS)
        return modifier(SheetDraftKeeping(value: value, name: name))
        #else
        return self
        #endif
    }
}

#if os(macOS)

@MainActor
final class SheetDrafts {

    static let shared = SheetDrafts()

    private var values: [String: Any] = [:]

    func keep<Value>(_ value: Value, as name: String) {
        values[name] = value
    }

    func draft<Value>(_ name: String, of type: Value.Type = Value.self) -> Value? {
        values[name] as? Value
    }

    /// Used: the next opening starts fresh.
    func clear(_ names: String...) {
        for name in names {
            values[name] = nil
        }
    }

    /// Signed out.
    func clearAll() {
        values = [:]
    }
}

private struct SheetDraftKeeping<Value: Equatable>: ViewModifier {

    @Binding var value: Value
    let name: String?

    func body(content: Content) -> some View {
        content
            .onAppear {
                if let name, let draft: Value = SheetDrafts.shared.draft(name), draft != value {
                    value = draft
                }
            }
            .onChange(of: value) { value in
                if let name {
                    SheetDrafts.shared.keep(value, as: name)
                }
            }
    }
}

#endif
