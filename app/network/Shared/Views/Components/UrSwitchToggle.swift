//
//  UrSwitchToggle.swift
//  URnetwork
//
//  Created by Stuart Kuentzel on 2024/11/26.
//

import SwiftUI

/// The one switch of iPhone, iPad and Mac, at the end of its row. It is a
/// button, so the keyboard and Full Keyboard Access reach it, and a screen
/// reader hears the system's "switch button, on".
struct UrSwitchToggleStyle: ToggleStyle {
    /// false where the label has a press of its own, such as an info button:
    /// then only the switch is pressed
    var takesLabel = true
    /// a save is on its way, this switch's or one of the whole page: no press
    /// is taken and the look stays
    var isBusy = false

    func makeBody(configuration: Configuration) -> some View {
        UrSwitchBody(configuration: configuration, takesLabel: takesLabel, isBusy: isBusy)
    }
}

private struct UrSwitchBody: View {
    /// this switch was pressed for the save on its way: it alone takes the spinner
    @State private var isPressed = false

    let configuration: ToggleStyleConfiguration
    let takesLabel: Bool
    let isBusy: Bool

    private func turn() {
        if !isBusy {
            isPressed = true
            configuration.isOn.toggle()
        }
    }

    private var mark: some View {
        KitSwitchMark(isOn: configuration.isOn, isBusy: isBusy && isPressed)
    }

    var body: some View {
        Group {
            if takesLabel {
                Button(action: turn) {
                    HStack(spacing: KitSpace.m) {
                        configuration.label
                            .frame(maxWidth: .infinity, alignment: .leading)
                        mark
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(KitControlButtonStyle())
            } else {
                HStack(spacing: KitSpace.m) {
                    configuration.label
                        .frame(maxWidth: .infinity, alignment: .leading)
                    Button(action: turn) {
                        mark
                            .frame(minWidth: KitSpace.target, minHeight: KitSpace.target)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(KitControlButtonStyle())
                }
            }
        }
        .kitOnChange(of: isBusy) { isBusy in
            if !isBusy {
                isPressed = false
            }
        }
        .accessibilityRepresentation {
            Toggle(isOn: Binding(get: { configuration.isOn }, set: { _ in turn() })) {
                configuration.label
            }
            .toggleStyle(.switch)
            .accessibilityHint(isBusy && isPressed ? Text("Loading...") : Text(verbatim: ""))
        }
    }
}

struct UrSwitchToggle<Label: View>: View {
    
    @Binding var isOn: Bool
    var isEnabled: Bool = true
    var takesLabel: Bool = true
    var isBusy: Bool = false
    var label: () -> Label

    var body: some View {
        Toggle(isOn: $isOn) {
            label()
        }
        .toggleStyle(UrSwitchToggleStyle(takesLabel: takesLabel, isBusy: isBusy))
        .disabled(!isEnabled)
    }
}

/// Shared disclosure for the intentional routes that bypass the kill switch.
/// Keeping the copy and interaction in one component makes the exception hard
/// to omit when the setting is presented on another Apple form factor.
struct KillSwitchLabel: View {

    @EnvironmentObject var themeManager: ThemeManager
    @State private var isPresentingException = false

    var body: some View {
        HStack(spacing: KitSpace.s) {
            Text("Kill switch")
                .font(themeManager.currentTheme.bodyFont)
                .foregroundColor(themeManager.currentTheme.textColor)

            Button {
                isPresentingException = true
            } label: {
                Image(systemName: "info.circle")
                    .imageScale(.small)
                    .foregroundColor(themeManager.currentTheme.textMutedColor)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Show kill switch exception")
        }
        .alert("Kill switch exception", isPresented: $isPresentingException) {
            Button("Got it", role: .cancel) {}
        } message: {
            // an alert shows one message Text, so both exceptions share it.
            // the tunnel is dual-stack (::/0 is captured, see TunnelIpv6Routes.swift),
            // so the only exception with the kill switch on is SMTP on port 25
            Text(verbatim: [
                String(localized: "While the VPN is connected, IPv6 is routed through URnetwork like IPv4. Outbound SMTP on TCP port 25 bypasses the VPN, even when the kill switch is on, which may expose your local public IP to those mail servers. SMTP on ports 465 and 587 stays in the VPN and must establish TLS."),
                String(localized: "When the kill switch is off, some traffic that URnetwork safety rules keep off the network, such as SSH, FTP and unrecognized encrypted protocols, bypasses the VPN and uses your local public IP. Other traffic these rules refuse is blocked while you're connected. With the kill switch on, all of it is blocked."),
            ].joined(separator: "\n\n"))
        }
    }
}

#Preview {
    
    UrSwitchToggle(
        isOn: .constant(false)
    ) {
        Text("Hello world")
    }
}
