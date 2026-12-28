//
//  ConnectStatusIndicator.swift
//  URnetwork
//
//  Created by Stuart Kuentzel on 9/20/25.
//

import SwiftUI
import URnetworkSdk

struct ConnectStatusIndicator: View {
    
    let connectionStatus: ConnectionStatus?
    let displayReconnectTunnel: Bool
    let contractStatus: SdkContractStatus?
    let windowCurrentSize: Int32
    let isPollingSubscriptionBalance: Bool
    let currentPlan: Plan
    // a paying account refused at a data limit (DataLimitGate)
    var dataLimitReached: Bool = false
    // opens the provider-locations detail view; the label is the tap target
    // while it reads "Connected to N providers" or "Connecting to providers"
    var showProviderLocations: (() -> Void)? = nil
    // the selected location has no post-quantum exits right now (the sdk's
    // notice): the line says so in place of connecting
    var postQuantumUnavailable: PostQuantumUnavailableNotice? = nil
    // what the line says of the connection: the sdk's display state (owner,
    // 2026-12-08: "Extras for all apps"), drawn here with this app's words;
    // the controller's status above is the post-quantum notice's own rule
    var displayState: ConnectDisplayState? = nil
    // the VPN is on and its tunnel keeps stopping as it starts (the sdk's
    // TunnelStartBackoff.Failing, VPNManager.tunnelStartFailing): the line
    // says the app keeps trying, less often, beside Reconnect
    var tunnelStartFailing: Bool = false

    @EnvironmentObject var themeManager: ThemeManager

    /**
     * The sdk's notice shows while a connection is requested and not
     * connected: the line names it instead of "Connecting to providers", with
     * no ellipsis, since nothing connects until the user picks another
     * location or turns post-quantum off (the drawer's actions).
     */
    var showsPostQuantumUnavailable: Bool {
        postQuantumUnavailable != nil
            && (connectionStatus == .connecting || connectionStatus == .destinationSet || connectionStatus == .connectFailed)
    }

    /**
     * Whether the status line is a provider status: the live "Connected to N
     * providers" label, "Connecting to providers", "Finding providers…" or
     * the degraded line (the detail then shows the providers known so far).
     * Reconnecting the tunnel, polling a subscription balance and insufficient
     * balance have no window to show, so the row is not tappable there.
     */
    var canShowProviderLocations: Bool {
        showProviderLocations != nil && isProviderStatus
    }

    /// Whether the line tells of the providers, and not one of this app's own
    /// notices: the provider details open from it, and the sdk's Optimize
    /// line under it (OptimizeLineHost) belongs to it.
    var isProviderStatus: Bool {
        (displayState == .connected || displayState == .connecting
            || displayState == .findingProviders || displayState == .degraded)
            && !displayReconnectTunnel
            && !tunnelStartFailing
            && statusNotice != SdkConnectStatusNoticeProcessing
            && !(contractStatus?.insufficientBalance == true && currentPlan == .none)
            && !dataLimitReached
            && !showsPostQuantumUnavailable
    }

    /// The status row's notice, the sdk's (owner, 2026-12-08): the
    /// processing line every app shows while a purchase is confirmed.
    var statusNotice: String {
        SdkConnectStatusNoticeFor(isPollingSubscriptionBalance)
    }

    /// The dot's tone, the sdk's, for the state the line shows: degraded and
    /// failed in the failure colour on every app.
    var dotTone: String {
        SdkConnectDotToneFor(displayState?.rawValue ?? "", statusNotice)
    }

    /// The status icon's color: the sdk's tone (a failure is the failed
    /// provider dots' role and connected the added ones', so the line and the
    /// grid cannot drift; connecting is its own, light #9C7000), under this
    /// app's own notices.
    var statusMsgIconColor: Color {
        
        // the processing line, in its tone, over everything
        if statusNotice == SdkConnectStatusNoticeProcessing {
            return toneColor
        } else if (contractStatus?.insufficientBalance == true && currentPlan == .none) || dataLimitReached {
            return ThemePalette.connectFailedColor
        } else if showsPostQuantumUnavailable || tunnelStartFailing {
            return ThemePalette.connectFailedColor
        } else if displayState == .connected && displayReconnectTunnel {
            return ThemePalette.connectFailedColor
        } else {
            return toneColor
        }
    }

    /// This app's colour for each of the sdk's dot tones.
    private var toneColor: Color {
        switch dotTone {
        case SdkConnectDotToneConnected: return ThemePalette.connectAddedColor
        case SdkConnectDotToneConnecting: return ThemePalette.connectingStatusColor
        case SdkConnectDotToneFailure: return ThemePalette.connectFailedColor
        default: return ThemePalette.accentDotColor
        }
    }
    
    var statusMsg: String {
        
        if statusNotice == SdkConnectStatusNoticeProcessing {
            return String(localized: "Processing subscription balance...")
        } else if (contractStatus?.insufficientBalance == true && currentPlan == .none) {
            // the free plan's out-of-data title (out_of_data_free_title, SPEC P17)
            return String(localized: "You've used today's free data")
        } else if dataLimitReached {
            return String(localized: "Data limit reached")
        } else if let postQuantumUnavailable, showsPostQuantumUnavailable {
            return String(localized: "No post-quantum exits in \(postQuantumUnavailable.locationName) right now")
        } else if tunnelStartFailing {
            return String(localized: "The VPN keeps stopping as it starts. URnetwork will keep trying, less often.")
        } else {
            switch displayState {
            case .disconnected: return String(localized: "Ready to connect")
            case .connecting: return String(localized: "Connecting to providers")
            // providers are active and the window is short of its minimum
            case .findingProviders: return String(localized: "Finding providers…")
                case .connected: do {
                    if displayReconnectTunnel {
                        return String(localized: "VPN tunnel disconnected 😓")
                    } else if windowCurrentSize == 0 {
                        // the sdk holds connected for a few seconds after the
                        // window drops below its minimum, when no provider may
                        // be active for the count
                        return String(localized: "Connected")
                    } else {
                        // real plural rules live in Localizable.xcstrings
                        // ("Connected to %d providers")
                        return String(localized: "Connected to \(windowCurrentSize) providers")
                    }
                }
            // it was connected, and the sdk's hold has run out; the sdk
            // reconnects by itself
            case .degraded: return String(localized: "Connection degraded — reconnecting")
                case .failed: return String(localized: "Couldn't connect")
                case .none: return ""
            }
        }
        
    }
    
    var body: some View {
        HStack {
            
            if connectionStatus != nil {
                // the Pro celebration easter egg lives on the big connector in
                // ConnectButtonView (Android parity), not on this icon
                ZStack {
                    Image("GlobeMask")
                        .renderingMode(.template)
                        .resizable()
                        .aspectRatio(contentMode: .fit)
                        .frame(width: 16, height: 16)
                        .foregroundColor(.urBlack)
                }
                .background(statusMsgIconColor)
            }
            
            Spacer().frame(width: KitSpace.s)
            
            Text(statusMsg)
                .font(themeManager.currentTheme.bodyFont)
                .foregroundColor(themeManager.currentTheme.textColor)
            
            if displayState == .connecting && !showsPostQuantumUnavailable && !tunnelStartFailing {
                AnimatedEllipsis()
            }

            if canShowProviderLocations {
                Image(systemName: "chevron.right")
                    .font(themeManager.currentTheme.kitCaptionFont)
                    .foregroundColor(themeManager.currentTheme.textMutedColor)
            }
        }
        .contentShape(Rectangle())
        .onTapGesture {
            if canShowProviderLocations {
                showProviderLocations?()
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(statusMsg))
        .accessibilityAddTraits(canShowProviderLocations ? .isButton : [])
        .accessibilityIdentifier("acceptance.connect.status")
    }
}

struct AnimatedEllipsis: View {
    @Environment(\.presentationActive) private var presentationActive
    @State private var dotCount = 0
    @State private var timer: Timer?

    var body: some View {
        ZStack(alignment: .leading) {
            Text("...")
                .opacity(0)
            Text(String(repeating: ".", count: dotCount))
        }
        .frame(width: 20, alignment: .leading)
        .onAppear {
            startTimer()
        }
        .onChange(of: presentationActive) { active in
            if active {
                startTimer()
            } else {
                stopTimer()
            }
        }
        .onDisappear {
            stopTimer()
        }
    }

    private func startTimer() {
        stopTimer()
        guard PresentationWorkState.shouldRun(
            presentationActive: presentationActive
        ) else {
            return
        }
        timer = Timer.scheduledTimer(withTimeInterval: 0.4, repeats: true) { _ in
            dotCount = (dotCount + 1) % 4
        }
    }

    private func stopTimer() {
        timer?.invalidate()
        timer = nil
    }
}

#Preview {
    ConnectStatusIndicator(
        connectionStatus: .connected,
        displayReconnectTunnel: false,
        contractStatus: .none,
        windowCurrentSize: 8,
        isPollingSubscriptionBalance: false,
        currentPlan: .none,
        displayState: .connected
    )
    .environmentObject(ThemeManager.shared)
}
