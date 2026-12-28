//
//  UrSwitchToggle.swift
//  URnetwork
//
//  Created by Stuart Kuentzel on 2024/11/26.
//

import SwiftUI

struct UrSwitchToggleStyle: ToggleStyle {
    
    @EnvironmentObject var themeManager: ThemeManager
    
    func makeBody(configuration: Configuration) -> some View {
        HStack {
            configuration.label
            Spacer()
            ZStack {
                // track
                RoundedRectangle(cornerRadius: KitRadius.group)
                    .fill(configuration.isOn ? ThemePalette.accentMarkColor : Color.clear)
                    .frame(width: 40, height: 22)
                    .overlay(
                        // track border
                        RoundedRectangle(cornerRadius: KitRadius.group)
                            .stroke(ThemePalette.accentMarkColor, lineWidth: 3)
                    )
                    .animation(.easeInOut(duration: 0.2), value: configuration.isOn)
                
                // circle
                Circle()
                    .fill(themeManager.currentTheme.backgroundColor)
                    .frame(width: 10, height: 10)
                    .overlay(
                        // circle border
                        Circle()
                            .stroke(
                                configuration.isOn ? themeManager.currentTheme.backgroundColor : ThemePalette.accentMarkColor,
                                lineWidth: 3
                            )
                            .animation(.easeInOut(duration: 0.2), value: configuration.isOn)
                    )
                    .offset(x: configuration.isOn ? 11 : -9)
                    .animation(.easeInOut(duration: 0.2), value: configuration.isOn)
            }
            .onTapGesture {
                withAnimation {
                    configuration.isOn.toggle()
                }
            }
        }
    }
    
}

struct UrSwitchToggle<Label: View>: View {
    
    @Binding var isOn: Bool
    var isEnabled: Bool = true
    var label: () -> Label

    var body: some View {
        Toggle(isOn: $isOn) {
            label()
        }
        .toggleStyle(UrSwitchToggleStyle())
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
