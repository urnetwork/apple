//
//  ConnectButtonView.swift
//  URnetwork
//
//  Created by Stuart Kuentzel on 2024/12/27.
//

import SwiftUI
import URnetworkSdk

struct ConnectButtonView: View {
    
    @EnvironmentObject var themeManager: ThemeManager
    @EnvironmentObject var deviceManager: DeviceManager
    /// The Pro celebration launcher: the connected connector is an easter egg (see `proTapGate`).
    @EnvironmentObject var proCelebration: ProCelebrationState
    
    let gridPoints: [SdkId: SdkProviderGridPoint]
    let gridWidth: Int32
    let connectionStatus: ConnectionStatus?
    let windowCurrentSize: Int32
    let connect: () -> Void
    let disconnect: () -> Void
    let connectTunnel: () -> Void
    let contractStatus: SdkContractStatus?
    let openUpgradeSheet: () -> Void
    let currentPlan: Plan
    let isPollingSubscriptionBalance: Bool
    // a paying account refused at a data limit (DataLimitGate)
    var dataLimitReached: Bool = false
    // opens the provider-locations detail view from the connected status label
    var showProviderLocations: (() -> Void)? = nil
    // the selected location has no post-quantum exits right now (the sdk's
    // notice): the canvas shows its warning, not the connecting grid
    var postQuantumUnavailable: PostQuantumUnavailableNotice? = nil
    // what the status line says of the connection: the sdk's display state
    var displayState: ConnectDisplayState? = nil

    @Binding var tunnelConnected: Bool

    /// The canvas's side on screen. The canvas draws at its full 256 pt and
    /// scales to this, so a short window or a large pane resizes it without
    /// restarting its animations; the gaps around the status scale with it.
    var canvasSide: CGFloat = SplitLayout.canvasFullSide
    
    let canvasWidth: CGFloat = SplitLayout.canvasFullSide
    
    @State var displayReconnectTunnel: Bool = false

    /// The easter egg (Android parity): five taps on the connected connector,
    /// each within 2 s of the last, replay the Pro celebration. Silent: no
    /// counter, no haptic, no ripple change; a longer gap or leaving the
    /// connected state starts the count over.
    @State private var proTapGate = TapSequenceGate(count: 5, window: 2)
    // the pointer over the connect shape (a Mac, an iPad's pointer): the
    // shape a step lighter under the light appearance
    @State private var shapeHovered = false

    /// The connector counts taps only while it shows the plain connected state.
    private var countsConnectedTaps: Bool {
        connectionStatus == .connected && !displayReconnectTunnel && !isPollingSubscriptionBalance
    }
    
    @StateObject private var viewModel: ViewModel = ViewModel()
    
    var body: some View {
        
        VStack {
        
            ZStack {
                
                if (isPollingSubscriptionBalance) {
                    
                    ConnectProcessingSubscriptionView()
                    
                } else if connectCanvasShowsWarning(
                    connectionStatus: connectionStatus,
                    displayReconnectTunnel: displayReconnectTunnel,
                    insufficientBalance: contractStatus?.insufficientBalance == true,
                    currentPlan: currentPlan,
                    dataLimitReached: dataLimitReached,
                    postQuantumUnavailable: postQuantumUnavailable != nil
                ) {
                    
                    ConnectErrorStateView()
                    
                } else {
                 
                    /**
                     * Disconnected. Mounted only while actually disconnected so
                     * its repeatForever pulse animation stops running (and stops
                     * burning CPU) underneath the connecting/connected states —
                     * the macOS Connect tab keeps this view tree alive.
                     */
                    ZStack {
                        if connectionStatus == .disconnected {
                            ConnectCanvasDisconnectedStateView()
                                .transition(.opacity)
                        }
                    }
                    .animation(.easeInOut(duration: 0.5), value: connectionStatus)
                    
                    /**
                     * Connecting grid. Mounted only while connecting so its
                     * 60fps grid-animation timer is torn down (onDisappear ->
                     * stopAnimations) once connected/disconnected, its animation
                     * state doesn't accumulate across reconnects, and it stops
                     * reacting to grid churn when it isn't visible. On macOS this
                     * view is otherwise never removed from the tree.
                     */
                    ZStack {
                        if connectionStatus == .connecting || connectionStatus == .destinationSet || connectionStatus == .connected {
                            // Stays mounted through the connected state so its globe
                            // lines + grid dots persist as the background layer beneath
                            // the connected connector circles (globe -> dots -> circles).
                            // Once connected the grid freezes (isConnecting == false) so
                            // the 60fps timer still tears down; the view fully unmounts
                            // (and stops) only on disconnect.
                            ConnectCanvasConnectingStateView(
                                gridPoints: gridPoints,
                                gridWidth: gridWidth,
                                isConnecting: connectionStatus == .connecting || connectionStatus == .destinationSet
                            )
                            .transition(.opacity)
                        }
                    }
                    .animation(.easeInOut(duration: 0.5), value: connectionStatus)
                    
                    /**
                     * Connected
                     */
                    ConnectCanvasConnectedStateView(
                        canvasWidth: canvasWidth,
                        isActive: connectionStatus == .connected
                        // displayReconnectTunnel: displayReconnectTunnel
                    )
                    
                }
            
                // captures taps: connects when disconnected, and counts the
                // hidden tap sequence while connected
                Circle()
                    .fill(.clear)
                    .frame(width: canvasWidth, height: canvasWidth)
                    .contentShape(Circle())
                    .onTapGesture {
                        
                        if (connectionStatus == .disconnected &&
                            (contractStatus?.insufficientBalance != true || currentPlan == .supporter) &&
                            !isPollingSubscriptionBalance
                        ) {
                            connect()
                            
#if canImport(UIKit)
                            let impact = UIImpactFeedbackGenerator(style: .soft)
                            impact.impactOccurred()
#endif
                            
                        } else if countsConnectedTaps {
                            if proTapGate.register() {
                                proCelebration.launch()
                            }
                        }
                        
                    }
                    .onHover { hovering in
                        shapeHovered = hovering
                    }
                
            }
            .background(shapeHovered ? ThemePalette.connectShapeHoverColor : ThemePalette.connectShapeColor)
            .mask {
                Image("ur.symbols.globe")
                    .resizable()
                    .aspectRatio(contentMode: .fit)
            }
            // the shape's outer edge, the mask's own path: a 1 pt hairline
            // under the light appearance, none under the dark one; 1 pt once
            // the canvas is scaled
            .overlay {
                ConnectShapeOutline()
                    .stroke(ThemePalette.connectShapeOutlineColor, lineWidth: 1 / max(canvasScale, 0.01))
            }
            .scaleEffect(canvasScale)
            .frame(width: canvasSide, height: canvasSide)

            
            Spacer().frame(height: SplitLayout.canvasStatusGap * canvasScale)
            
            TunnelStartFailingReader(vpnManager: deviceManager.vpnManager) { tunnelStartFailing in
                let status = ConnectStatusIndicator(
                    connectionStatus: connectionStatus,
                    displayReconnectTunnel: displayReconnectTunnel,
                    contractStatus: contractStatus,
                    windowCurrentSize: windowCurrentSize,
                    isPollingSubscriptionBalance: isPollingSubscriptionBalance,
                    currentPlan: currentPlan,
                    dataLimitReached: dataLimitReached,
                    showProviderLocations: showProviderLocations,
                    postQuantumUnavailable: postQuantumUnavailable,
                    displayState: displayState,
                    tunnelStartFailing: tunnelStartFailing
                )
                VStack(spacing: 0) {
                    status
                    // its place is always kept, so the canvas never moves
                    OptimizeLineHost(covered: !status.isProviderStatus)
                }
            }
            // the connect screen sizes the canvas to the room this leaves
            .background(
                GeometryReader { statusGeometry in
                    Color.clear.preference(
                        key: ConnectStatusHeightPreferenceKey.self,
                        value: statusGeometry.size.height
                    )
                }
            )

        }
        .padding(SplitLayout.canvasBlockPadding)
        .onChange(of: connectionStatus) { status in
            checkTunnelStatus()
            if status != .connected {
                proTapGate.reset()
            }
        }
        .onChange(of: tunnelConnected) { _ in
            checkTunnelStatus()
        }
        
    }
    
    private var canvasScale: CGFloat {
        canvasSide / canvasWidth
    }
    
    private func checkTunnelStatus() {
        
        if connectionStatus == .connected && !tunnelConnected {
            self.displayReconnectTunnel = true
        } else {
            self.displayReconnectTunnel = false
        }
        
    }
    
}

/// The vpn manager's tunnel start notice (VPNManager.tunnelStartFailing, the
/// sdk's TunnelStartBackoff.Failing), observed so the status line redraws when
/// it changes; false while there is no vpn manager.
struct TunnelStartFailingReader<Content: View>: View {
    let vpnManager: VPNManager?
    @ViewBuilder let content: (Bool) -> Content

    var body: some View {
        if let vpnManager {
            Observed(vpnManager: vpnManager, content: content)
        } else {
            content(false)
        }
    }

    private struct Observed: View {
        @ObservedObject var vpnManager: VPNManager
        let content: (Bool) -> Content

        var body: some View {
            content(vpnManager.tunnelStartFailing)
        }
    }
}

/// The measured height of the status under the canvas: the status line and
/// the Optimize line's place.
struct ConnectStatusHeightPreferenceKey: PreferenceKey {
    static var defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) {
        value = max(value, nextValue())
    }
}

/// The connector shows the warning in place of the provider grid while the
/// tunnel needs reconnecting, while out of balance (not a supporter), while
/// the connect failed (the sdk's CONNECT_FAILED: no provider could be
/// reached), and while a requested connection's location has no post-quantum
/// exits (the sdk's notice), as the desktop apps' connect canvas does in its
/// error state. A provider that lands later, or a retry, brings the grid back.
func connectCanvasShowsWarning(
    connectionStatus: ConnectionStatus?,
    displayReconnectTunnel: Bool,
    insufficientBalance: Bool,
    currentPlan: Plan,
    dataLimitReached: Bool,
    postQuantumUnavailable: Bool = false
) -> Bool {
    displayReconnectTunnel
        || (insufficientBalance && currentPlan == .none)
        || dataLimitReached
        || connectionStatus == .connectFailed
        || (postQuantumUnavailable && (connectionStatus == .connecting || connectionStatus == .destinationSet))
}

#Preview {
    ConnectButtonView(
        gridPoints: [:],
        gridWidth: 16,
        connectionStatus: .disconnected,
        windowCurrentSize: 12,
        connect: {},
        disconnect: {},
        connectTunnel: {},
        contractStatus: .none,
        openUpgradeSheet: {},
        currentPlan: .supporter,
        isPollingSubscriptionBalance: false,
        tunnelConnected: .constant(true)
    )
    .environmentObject(ProCelebrationState())
    .environmentObject(OptimizeStore())
}
