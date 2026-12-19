//
//  VPNReconciliationSupportTests.swift
//  networkTests
//

import Foundation
import Testing
@testable import URnetwork

struct VPNReconciliationSupportTests {

    @Test func desiredStateRunsForProviding() {
        let state = VPNDesiredState(provideEnabled: true)
        #if os(macOS)
        // the app provides while the VPN is off (AppProviderHost)
        #expect(!state.shouldRun)
        #else
        #expect(state.shouldRun)
        #endif
    }

    @Test func desiredStateRunsForConnecting() {
        let state = VPNDesiredState(connectEnabled: true)
        #expect(state.shouldRun)
    }

    @Test func desiredStateRunsForRemoteRouting() {
        let state = VPNDesiredState(routeLocal: false)
        #expect(state.shouldRun)
    }

    @Test func desiredStateStopsWhenNoPacketRoutingIsNeeded() {
        let state = VPNDesiredState()
        #expect(!state.shouldRun)
    }

    // The profile's recovery, which stops and starts the tunnel, is now only
    // for a tunnel that does not hold the traffic (vpnUnhealthyTunnelAction,
    // owner rule 2026-12-16): one that does is reconnected inside the running
    // extension (HoldTrafficWhileConnectedTests).
    @Test func firstHealthFailureRestartsCurrentProfileInPlace() {
        #expect(
            vpnTunnelRecoveryAction(index: 0, reset: false, managerCount: 1)
                == .restartCurrentProfileInPlace
        )
    }

    @Test func resetHealthFailureAdvancesToNextProfile() {
        #expect(
            vpnTunnelRecoveryAction(index: 0, reset: true, managerCount: 2)
                == .tryNextProfile(1)
        )
    }

    @Test func finalResetHealthFailureIsReported() {
        #expect(
            vpnTunnelRecoveryAction(index: 0, reset: true, managerCount: 1)
                == .reportFailure
        )
    }

    @Test func newProfileFinalResetHealthFailureIsReported() {
        #expect(
            vpnTunnelRecoveryAction(index: 0, reset: true, managerCount: 0)
                == .reportFailure
        )
    }

    @Test func profileRemovalHasAFiniteAttemptBudget() {
        let limit = VPNManagerSettings().maximumProfilesToRemove
        #expect(vpnProfileRemovalMayContinue(attempt: limit - 1, limit: limit))
        #expect(!vpnProfileRemovalMayContinue(attempt: limit, limit: limit))
        #expect(!vpnProfileRemovalMayContinue(attempt: 2, limit: 2))
    }

    @Test func theSignOutNoticeGoesOnlyToARunningTunnel() {
        #expect(vpnLogoutNoticeReaches(.connected))
        #expect(vpnLogoutNoticeReaches(.connecting))
        #expect(vpnLogoutNoticeReaches(.reasserting))
        // a stopped or disabled profile's session refuses the message; the
        // sign-out used to message every installed profile, so a stopped
        // tunnel's refusal reached its admission fence
        #expect(!vpnLogoutNoticeReaches(.disconnected))
        #expect(!vpnLogoutNoticeReaches(.disconnecting))
        #expect(!vpnLogoutNoticeReaches(.invalid))
    }

    @Test func activeExistingProfileStopsBeforeConfigurationReplacement() {
        #expect(vpnTunnelNeedsStopBeforeConfiguration(
            profileExists: true,
            connectionState: .connected
        ))
    }

    // A restart of a running profile stops it first; since 2026-12-16 the start
    // never restarts one that holds the traffic (vpnRunningTunnelDecision,
    // HoldTrafficWhileConnectedTests), so this is a reasserting tunnel that
    // does not (up only to provide).
    @Test func activeExistingProfileStopsBeforeRecoveryRestart() {
        #expect(vpnTunnelNeedsStopBeforeConfiguration(
            profileExists: true,
            connectionState: .reasserting
        ))
    }

    @Test func disconnectedExistingProfileConfiguresWithoutRedundantStop() {
        #expect(!vpnTunnelNeedsStopBeforeConfiguration(
            profileExists: true,
            connectionState: .disconnected
        ))
    }

    @Test func newProfileConfiguresWithoutStop() {
        #expect(!vpnTunnelNeedsStopBeforeConfiguration(
            profileExists: false,
            connectionState: .connected
        ))
    }

    @Test func timedOutSystemOperationDoesNotRetryConcurrently() {
        let error = VPNOperationTimeoutError(operation: "test", timeout: 1)
        #expect(!vpnOperationMayRetryImmediately(after: error))
    }

    @Test func completedSystemErrorMayUseBoundedRetry() {
        let error = NSError(
            domain: "VPNReconciliationSupportTests",
            code: 1
        )
        #expect(vpnOperationMayRetryImmediately(after: error))
    }

    @Test func successfulLatePreferenceWriteReconcilesCurrentState() {
        #expect(vpnLatePreferenceWriteNeedsReconcile(
            isClosed: false,
            error: nil
        ))
    }

    @Test func failedLatePreferenceWriteDoesNotLoopReconciliation() {
        #expect(!vpnLatePreferenceWriteNeedsReconcile(
            isClosed: false,
            error: NSError(
                domain: "VPNReconciliationSupportTests",
                code: 2
            )
        ))
    }

    @Test func latePreferenceWriteDoesNothingAfterManagerClose() {
        #expect(!vpnLatePreferenceWriteNeedsReconcile(
            isClosed: true,
            error: nil
        ))
    }

    @Test func foregroundDoesNothingAfterManagerClose() {
        #expect(
            vpnForegroundRetryAction(
                isClosed: true,
                reconcileInFlight: false,
                hasError: true
            ) == .none
        )
    }

    @Test func foregroundForcesLiveHealthInspection() {
        #expect(
            vpnForegroundRetryAction(
                isClosed: false,
                reconcileInFlight: false,
                hasError: false
            ) == .forceReconcile
        )
    }

    @Test func foregroundDoesNotDuplicateHealthyInFlightReconcile() {
        #expect(
            vpnForegroundRetryAction(
                isClosed: false,
                reconcileInFlight: true,
                hasError: false
            ) == .none
        )
    }

    @Test func foregroundForcesFailedIdleReconcile() {
        #expect(
            vpnForegroundRetryAction(
                isClosed: false,
                reconcileInFlight: false,
                hasError: true
            ) == .forceReconcile
        )
    }

    @Test func foregroundQueuesFailureWhilePriorReconcileFinishes() {
        #expect(
            vpnForegroundRetryAction(
                isClosed: false,
                reconcileInFlight: true,
                hasError: true
            ) == .forceReconcile
        )
    }

    @Test func matchingConnectedTunnelIsAdoptedWithoutRestart() {
        let identity = testTunnelIdentity()
        #expect(vpnShouldAdoptRunningTunnel(
            reset: false,
            connectionState: .connected,
            installedIdentity: identity,
            desiredIdentity: identity
        ))
    }

    @Test func matchingConnectingTunnelIsAdoptedForBoundedHealthCheck() {
        let identity = testTunnelIdentity()
        #expect(vpnShouldAdoptRunningTunnel(
            reset: false,
            connectionState: .connecting,
            installedIdentity: identity,
            desiredIdentity: identity
        ))
    }

    @Test func matchingReassertingTunnelIsAdoptedForBoundedHealthCheck() {
        let identity = testTunnelIdentity()
        #expect(vpnShouldAdoptRunningTunnel(
            reset: false,
            connectionState: .reasserting,
            installedIdentity: identity,
            desiredIdentity: identity
        ))
    }

    @Test func disconnectedTunnelIsNotAdopted() {
        let identity = testTunnelIdentity()
        #expect(!vpnShouldAdoptRunningTunnel(
            reset: false,
            connectionState: .disconnected,
            installedIdentity: identity,
            desiredIdentity: identity
        ))
    }

    @Test func connectedTunnelRequiresLiveRpcAndStartedState() {
        #expect(vpnTunnelHealthIsSatisfied(
            expectedStarted: true,
            connectionState: .connected,
            rpcConnected: true,
            sdkTunnelStarted: true,
            requiresProvider: false,
            providerCount: 0
        ))
        #expect(!vpnTunnelHealthIsSatisfied(
            expectedStarted: true,
            connectionState: .connected,
            rpcConnected: false,
            sdkTunnelStarted: true,
            requiresProvider: false,
            providerCount: 0
        ))
        #expect(!vpnTunnelHealthIsSatisfied(
            expectedStarted: true,
            connectionState: .connected,
            rpcConnected: true,
            sdkTunnelStarted: false,
            requiresProvider: false,
            providerCount: 0
        ))
    }

    @Test func remoteTunnelRequiresAReadyProviderWindow() {
        #expect(!vpnTunnelHealthIsSatisfied(
            expectedStarted: true,
            connectionState: .connected,
            rpcConnected: true,
            sdkTunnelStarted: true,
            requiresProvider: true,
            providerCount: 0
        ))
        #expect(vpnTunnelHealthIsSatisfied(
            expectedStarted: true,
            connectionState: .connected,
            rpcConnected: true,
            sdkTunnelStarted: true,
            requiresProvider: true,
            providerCount: 1
        ))
    }

    // The session the app must not restart: an account out of balance, whose
    // extension answers and holds the traffic with no provider behind it. An
    // extension with no provider reports reasserting, and the window latches
    // failed after its two outcome deadlines, which is what used to hand it to a
    // restart in place: a stop of the tunnel, with the traffic in the clear until
    // it came back. A restart cannot bring the balance back.
    @Test func anAccountOutOfBalanceIsNotRestartedForItsEmptyWindow() {
        let settings = VPNManagerSettings()
        for state in [VPNTunnelConnectionState.connected, .reasserting] {
            let held = vpnTunnelHealthIsSatisfied(
                expectedStarted: true,
                connectionState: state,
                rpcConnected: true,
                sdkTunnelStarted: true,
                requiresProvider: true,
                providerCount: 0,
                outOfBalanceHeld: true
            )
            #expect(held)
            // no audit is scheduled for it, so nothing reconciles it
            #expect(vpnTunnelHealthAuditDelay(
                shouldRun: true,
                reconcileInFlight: false,
                connectionState: state,
                isHealthy: held,
                settings: settings
            ) == nil)
        }
    }

    // The same session in balance goes to the app's recovery as before, once its
    // window has given up: the rule took nothing away from a tunnel the balance
    // has no part in. Since 2026-12-16 that recovery is an in-place reconnect,
    // not a restart, while the tunnel holds the traffic
    // (vpnUnhealthyTunnelAction, HoldTrafficWhileConnectedTests).
    @Test func theSameSessionInBalanceStillGoesToARestart() {
        for state in [VPNTunnelConnectionState.connected, .reasserting] {
            #expect(!vpnTunnelHealthIsSatisfied(
                expectedStarted: true,
                connectionState: state,
                rpcConnected: true,
                sdkTunnelStarted: true,
                requiresProvider: true,
                providerCount: 0,
                outOfBalanceHeld: false
            ))
            #expect(!vpnTunnelRecoveryInProgress(
                connectionState: state,
                rpcConnected: true,
                sdkTunnelStarted: true,
                requiresProvider: true,
                windowTargetSize: 4,
                windowFailed: true
            ))
        }
    }

    // The hold only speaks for the empty window. An extension that stopped
    // answering, or is not up at all, is restarted whatever the balance, like a
    // hung SDK on the desktop apps.
    @Test func theHoldDoesNotCoverADeadExtension() {
        for state in [VPNTunnelConnectionState.invalid, .disconnected, .connecting, .disconnecting] {
            #expect(!vpnTunnelHealthIsSatisfied(
                expectedStarted: true,
                connectionState: state,
                rpcConnected: true,
                sdkTunnelStarted: true,
                requiresProvider: true,
                providerCount: 0,
                outOfBalanceHeld: true
            ))
        }
        #expect(!vpnTunnelHealthIsSatisfied(
            expectedStarted: true,
            connectionState: .connected,
            rpcConnected: false,
            sdkTunnelStarted: true,
            requiresProvider: true,
            providerCount: 0,
            outOfBalanceHeld: true
        ))
        #expect(!vpnTunnelHealthIsSatisfied(
            expectedStarted: true,
            connectionState: .connected,
            rpcConnected: true,
            sdkTunnelStarted: false,
            requiresProvider: true,
            providerCount: 0,
            outOfBalanceHeld: true
        ))
        // and a stop the user asked for stays a stop
        #expect(!vpnTunnelHealthIsSatisfied(
            expectedStarted: false,
            connectionState: .connected,
            rpcConnected: true,
            sdkTunnelStarted: true,
            requiresProvider: true,
            providerCount: 0,
            outOfBalanceHeld: true
        ))
    }

    @Test func theOutOfBalanceHoldsTable() {
        var hold = VPNOutOfBalanceHold()
        func observe(_ insufficient: Bool, _ generation: Int64, _ providers: Int, noPermission: Bool = false) {
            hold.observe(
                insufficientBalance: insufficient,
                noPermission: noPermission,
                connectionGeneration: generation,
                providerCount: providers
            )
        }
        // not told: a status that never rose holds nothing
        observe(false, 1, 0)
        observe(false, 1, 3)
        #expect(!hold.held)
        // told, with providers from before the refusal still counted
        observe(true, 1, 3)
        #expect(hold.held)
        // a grant on the destination that was refused
        observe(false, 1, 0)
        #expect(!hold.held)
        // a new destination's reset is not a grant
        observe(true, 1, 0)
        observe(false, 2, 0)
        #expect(hold.held)
        // nor is a refusal of another kind, even with a provider admitted
        observe(false, 2, 1, noPermission: true)
        #expect(hold.held)
        // a provider admitted past the reset is
        observe(false, 2, 1)
        #expect(!hold.held)
        // a refusal on the newer destination moves the bar with it
        observe(true, 2, 1)
        observe(false, 3, 0)
        #expect(hold.held)
        observe(true, 3, 0)
        observe(false, 3, 0)
        #expect(!hold.held)
    }

    // The session as the app reads it, every health check for ten minutes: the
    // notice once, no disconnect, no restart; then the balance back and a restart
    // allowed again if the tunnel is still dead. ("restarts" counts the app's
    // recovery; since 2026-12-16 a tunnel that holds the traffic is recovered in
    // place, never stopped: vpnUnhealthyTunnelAction.)
    @Test func theNoticeStaysAndNothingRestartsForTheWholeHold() {
        var notices: [InsufficientBalanceNoticeAction] = []
        var disconnects = 0
        let reaction = InsufficientBalanceContractReaction(
            disconnect: { disconnects += 1 },
            notice: { notices.append($0) },
            quietTime: FakeNoticeQuietTime()
        )
        var hold = VPNOutOfBalanceHold()
        var restarts = 0
        func healthCheck(insufficient: Bool, windowFailed: Bool) {
            reaction.update(
                insufficientBalance: insufficient,
                isSupporter: false,
                isPolling: false,
                dataLimit: false,
                traffic: .held,
                connectionStatus: .connecting
            )
            hold.observe(
                insufficientBalance: insufficient,
                noPermission: false,
                connectionGeneration: 1,
                providerCount: 0
            )
            let satisfied = vpnTunnelHealthIsSatisfied(
                expectedStarted: true,
                connectionState: .reasserting,
                rpcConnected: true,
                sdkTunnelStarted: true,
                requiresProvider: true,
                providerCount: 0,
                outOfBalanceHeld: hold.held
            )
            let recovering = vpnTunnelRecoveryInProgress(
                connectionState: .reasserting,
                rpcConnected: true,
                sdkTunnelStarted: true,
                requiresProvider: true,
                windowTargetSize: 4,
                windowFailed: windowFailed
            )
            if !satisfied && !recovering {
                restarts += 1
            }
        }
        for second in 0..<600 {
            // the window latches failed after its two 45 s outcome deadlines
            healthCheck(insufficient: true, windowFailed: 90 <= second)
        }
        #expect(notices == [.post(dataLimit: false, traffic: .held)])
        #expect(disconnects == 0)
        #expect(restarts == 0)

        // a contract went through: the notice goes, and this tunnel, still with no
        // provider and a failed window, is the app's to recover again
        healthCheck(insufficient: false, windowFailed: true)
        #expect(notices == [.post(dataLimit: false, traffic: .held), .remove])
        #expect(disconnects == 0)
        #expect(restarts == 1)
    }

    // The health reading is what every restart decision reads, so the hold has to
    // reach it. VPNManager needs NetworkExtension, so its source is read: the
    // status from the device the alert reads it from, ahead of the window status,
    // and reset by the user's disconnect.
    @Test func theHealthReadingFeedsTheHold() throws {
        let appRoot = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
        let source = try String(
            contentsOf: appRoot.appendingPathComponent("network/Shared/ViewModels/VPNManager.swift"),
            encoding: .utf8
        )
        var from = source.startIndex
        for needle in [
            "let contractStatus = requiresProvider ? device.getContractStatus() : nil",
            "let windowStatus = requiresProvider ? device.getWindowStatus() : nil",
            "outOfBalanceHold = VPNOutOfBalanceHold()",
            "outOfBalanceHold.observe(",
            "insufficientBalance: contractStatus.insufficientBalance,",
            "noPermission: contractStatus.noPermission,",
            "connectionGeneration: windowStatus.connectionGeneration,",
            "outOfBalanceHeld: outOfBalanceHold.held",
        ] {
            let range = source.range(of: needle, range: from..<source.endIndex)
            #expect(range != nil, "VPNManager.swift is missing, or misorders: \(needle)")
            if let range { from = range.upperBound }
        }
        #expect(source.contains("outOfBalanceHeld: outOfBalanceHeld"))
    }

    @Test func connectingAndReassertingAreNeverHealthy() {
        for state in [VPNTunnelConnectionState.connecting, .reasserting] {
            #expect(!vpnTunnelHealthIsSatisfied(
                expectedStarted: true,
                connectionState: state,
                rpcConnected: true,
                sdkTunnelStarted: true,
                requiresProvider: false,
                providerCount: 1
            ))
        }
    }

    @Test func stoppedHealthUsesNetworkExtensionStatusNotCachedSdkState() {
        #expect(vpnTunnelHealthIsSatisfied(
            expectedStarted: false,
            connectionState: .disconnected,
            rpcConnected: true,
            sdkTunnelStarted: true,
            requiresProvider: true,
            providerCount: 1
        ))
        #expect(!vpnTunnelHealthIsSatisfied(
            expectedStarted: false,
            connectionState: .disconnecting,
            rpcConnected: false,
            sdkTunnelStarted: false,
            requiresProvider: false,
            providerCount: 0
        ))
    }

    @Test func statusAuditTimingRepairsDisconnectsAndGracesTransitions() {
        let settings = VPNManagerSettings()
        #expect(vpnTunnelHealthAuditDelay(
            shouldRun: true,
            reconcileInFlight: false,
            connectionState: .disconnected,
            isHealthy: false,
            settings: settings
        ) == 0)
        #expect(vpnTunnelHealthAuditDelay(
            shouldRun: true,
            reconcileInFlight: false,
            connectionState: .reasserting,
            isHealthy: false,
            settings: settings
        ) == settings.transitionalAuditDelay)
        #expect(vpnTunnelHealthAuditDelay(
            shouldRun: true,
            reconcileInFlight: false,
            connectionState: .connected,
            isHealthy: true,
            settings: settings
        ) == nil)
        #expect(vpnTunnelHealthAuditDelay(
            shouldRun: true,
            reconcileInFlight: true,
            connectionState: .disconnected,
            isHealthy: false,
            settings: settings
        ) == nil)
        #expect(vpnTunnelHealthAuditDelay(
            shouldRun: false,
            reconcileInFlight: false,
            connectionState: .connected,
            isHealthy: false,
            settings: settings
        ) == settings.disconnectedAuditDelay)
        #expect(vpnTunnelHealthAuditDelay(
            shouldRun: false,
            reconcileInFlight: false,
            connectionState: .disconnected,
            isHealthy: true,
            settings: settings
        ) == nil)
    }

    @Test func statusAuditTimingComesFromTheSettings() {
        var settings = VPNManagerSettings()
        settings.transitionalAuditDelay = 42
        settings.connectedBackendAuditDelay = 7
        #expect(vpnTunnelHealthAuditDelay(
            shouldRun: true,
            reconcileInFlight: false,
            connectionState: .reasserting,
            isHealthy: false,
            settings: settings
        ) == 42)
        #expect(vpnTunnelHealthAuditDelay(
            shouldRun: true,
            reconcileInFlight: false,
            connectionState: .connected,
            isHealthy: false,
            settings: settings
        ) == 7)
    }

    @Test func aFormingWindowIsRecoveringOnItsOwn() {
        #expect(vpnTunnelRecoveryInProgress(
            connectionState: .reasserting, rpcConnected: true, sdkTunnelStarted: true,
            requiresProvider: true, windowTargetSize: 4, windowFailed: false
        ))
        #expect(vpnTunnelRecoveryInProgress(
            connectionState: .connected, rpcConnected: true, sdkTunnelStarted: true,
            requiresProvider: true, windowTargetSize: 4, windowFailed: false
        ))
    }

    @Test func onlyAnAnsweringStartedFormingWindowDefersARestart() {
        // the window gave up
        #expect(!vpnTunnelRecoveryInProgress(
            connectionState: .reasserting, rpcConnected: true, sdkTunnelStarted: true,
            requiresProvider: true, windowTargetSize: 4, windowFailed: true
        ))
        // the extension does not answer
        #expect(!vpnTunnelRecoveryInProgress(
            connectionState: .reasserting, rpcConnected: false, sdkTunnelStarted: true,
            requiresProvider: true, windowTargetSize: 4, windowFailed: false
        ))
        // its SDK tunnel is not running
        #expect(!vpnTunnelRecoveryInProgress(
            connectionState: .reasserting, rpcConnected: true, sdkTunnelStarted: false,
            requiresProvider: true, windowTargetSize: 4, windowFailed: false
        ))
        // no window wants exits
        #expect(!vpnTunnelRecoveryInProgress(
            connectionState: .reasserting, rpcConnected: true, sdkTunnelStarted: true,
            requiresProvider: true, windowTargetSize: 0, windowFailed: false
        ))
        // a local-only tunnel has no window to wait for
        #expect(!vpnTunnelRecoveryInProgress(
            connectionState: .reasserting, rpcConnected: true, sdkTunnelStarted: true,
            requiresProvider: false, windowTargetSize: 4, windowFailed: false
        ))
        // the profile is not running at all
        for state in [VPNTunnelConnectionState.invalid, .disconnected, .connecting, .disconnecting] {
            #expect(!vpnTunnelRecoveryInProgress(
                connectionState: state, rpcConnected: true, sdkTunnelStarted: true,
                requiresProvider: true, windowTargetSize: 4, windowFailed: false
            ))
        }
    }

    @Test func mismatchedTunnelConfigurationIsNotAdopted() {
        let identity = testTunnelIdentity()
        let otherIdentity = VPNTunnelConfigurationIdentity(
            rpcListenHostPort: identity.rpcListenHostPort,
            rpcServerPemSha256: identity.rpcServerPemSha256,
            rpcClientPem: identity.rpcClientPem,
            networkSpaceJson: "{\"env\":\"other\"}",
            instanceId: identity.instanceId
        )
        #expect(!vpnShouldAdoptRunningTunnel(
            reset: false,
            connectionState: .connected,
            installedIdentity: identity,
            desiredIdentity: otherIdentity
        ))
    }

    @Test func instanceMismatchCannotBeAdoptedByDeviceRemote() {
        let identity = testTunnelIdentity()
        let relaunchedAppIdentity = VPNTunnelConfigurationIdentity(
            rpcListenHostPort: identity.rpcListenHostPort,
            rpcServerPemSha256: identity.rpcServerPemSha256,
            rpcClientPem: identity.rpcClientPem,
            networkSpaceJson: identity.networkSpaceJson,
            instanceId: "new-app-process-instance"
        )
        #expect(!vpnShouldAdoptRunningTunnel(
            reset: false,
            connectionState: .connected,
            installedIdentity: identity,
            desiredIdentity: relaunchedAppIdentity
        ))
    }

    @Test func bootstrapCanRecoverInstanceFromAuthenticatedRunningTunnel() {
        let identity = testTunnelIdentity()
        let bootstrapIdentity = VPNTunnelConfigurationIdentity(
            rpcListenHostPort: identity.rpcListenHostPort,
            rpcServerPemSha256: identity.rpcServerPemSha256,
            rpcClientPem: identity.rpcClientPem,
            networkSpaceJson: identity.networkSpaceJson,
            instanceId: ""
        )
        let recovered = vpnRunningTunnelBootstrapIdentity(
            candidates: [
                (
                    connectionState: VPNTunnelConnectionState.connected,
                    identity: Optional(identity)
                ),
            ],
            desiredIdentity: bootstrapIdentity
        )
        #expect(recovered?.instanceId == identity.instanceId)
    }

    @Test func coldProcessRelaunchRecoversDriftedInstanceWithoutRestart() throws {
        let runningIdentity = testTunnelIdentity()
        let driftedLocalIdentity = VPNTunnelConfigurationIdentity(
            rpcListenHostPort: runningIdentity.rpcListenHostPort,
            rpcServerPemSha256: runningIdentity.rpcServerPemSha256,
            rpcClientPem: runningIdentity.rpcClientPem,
            networkSpaceJson: runningIdentity.networkSpaceJson,
            instanceId: "instance-created-by-old-jwt-refresh"
        )

        #expect(!vpnShouldAdoptRunningTunnel(
            reset: false,
            connectionState: .connected,
            installedIdentity: runningIdentity,
            desiredIdentity: driftedLocalIdentity
        ))

        let recoveredIdentity = try #require(
            vpnRunningTunnelBootstrapIdentity(
                candidates: [
                    (
                        connectionState: VPNTunnelConnectionState.connected,
                        identity: Optional(runningIdentity)
                    ),
                ],
                desiredIdentity: driftedLocalIdentity
            )
        )
        let relaunchedIdentity = VPNTunnelConfigurationIdentity(
            rpcListenHostPort: driftedLocalIdentity.rpcListenHostPort,
            rpcServerPemSha256: driftedLocalIdentity.rpcServerPemSha256,
            rpcClientPem: driftedLocalIdentity.rpcClientPem,
            networkSpaceJson: driftedLocalIdentity.networkSpaceJson,
            instanceId: recoveredIdentity.instanceId
        )

        #expect(vpnShouldAdoptRunningTunnel(
            reset: false,
            connectionState: .connected,
            installedIdentity: runningIdentity,
            desiredIdentity: relaunchedIdentity
        ))
    }

    @Test func bootstrapRejectsRunningTunnelWithDifferentRpcSession() {
        let identity = testTunnelIdentity()
        let bootstrapIdentity = VPNTunnelConfigurationIdentity(
            rpcListenHostPort: "127.0.0.1:12099",
            rpcServerPemSha256: identity.rpcServerPemSha256,
            rpcClientPem: identity.rpcClientPem,
            networkSpaceJson: identity.networkSpaceJson,
            instanceId: ""
        )
        #expect(vpnRunningTunnelBootstrapIdentity(
            candidates: [
                (
                    connectionState: VPNTunnelConnectionState.connected,
                    identity: Optional(identity)
                ),
            ],
            desiredIdentity: bootstrapIdentity
        ) == nil)
    }

    @Test func rpcSessionEnvelopeDistinguishesPendingAndConfirmed() throws {
        let session = testRpcSession()
        let pendingData = try #require(
            RpcSessionStore.encode(session, state: .pending)
        )
        let confirmedData = try #require(
            RpcSessionStore.encode(session, state: .confirmed)
        )

        #expect(RpcSessionStore.decode(pendingData) == .pending(session))
        #expect(RpcSessionStore.decode(confirmedData) == .confirmed(session))
    }

    @Test func rpcSessionEnvelopeRejectsCorruptAndUnknownVersions() throws {
        let corruptResult = RpcSessionStore.decode(Data("not-json".utf8))
        guard case .corrupt = corruptResult else {
            Issue.record("Malformed RPC session was not reported as corrupt")
            return
        }

        let unknownVersion = RpcSessionEnvelope(
            state: .confirmed,
            session: testRpcSession(),
            version: RpcSessionEnvelope.currentVersion + 1
        )
        let unknownData = try JSONEncoder().encode(unknownVersion)
        guard case .corrupt(let reason) = RpcSessionStore.decode(unknownData) else {
            Issue.record("Unknown RPC session version was accepted")
            return
        }
        #expect(reason.contains("unsupported version"))
    }

    @Test func rpcSessionEnvelopeRejectsInvalidTransportMaterial() throws {
        let invalidSession = RpcSession(
            clientPem: "",
            clientCertPem: "client-public",
            serverPem: "server-private",
            serverCertPem: "server-public",
            host: "0.0.0.0",
            port: 0
        )
        #expect(
            RpcSessionStore.encode(invalidSession, state: .confirmed) == nil
        )

        let invalidEnvelope = RpcSessionEnvelope(
            state: .confirmed,
            session: invalidSession
        )
        let invalidData = try JSONEncoder().encode(invalidEnvelope)
        guard case .corrupt(let reason) = RpcSessionStore.decode(invalidData) else {
            Issue.record("Invalid RPC transport material was accepted")
            return
        }
        #expect(reason.contains("invalid session"))
    }

    @Test func explicitProfileResetDoesNotAdoptRunningTunnel() {
        let identity = testTunnelIdentity()
        #expect(!vpnShouldAdoptRunningTunnel(
            reset: true,
            connectionState: .connected,
            installedIdentity: identity,
            desiredIdentity: identity
        ))
    }

    @Test func runningTunnelAdoptionFindsMatchingProfileAfterStaleProfile() {
        let identity = testTunnelIdentity()
        let candidates = [
            (
                connectionState: VPNTunnelConnectionState.disconnected,
                identity: Optional(identity)
            ),
            (
                connectionState: VPNTunnelConnectionState.connected,
                identity: Optional(identity)
            ),
        ]
        #expect(vpnRunningTunnelAdoptionIndex(
            reset: false,
            candidates: candidates,
            desiredIdentity: identity
        ) == 1)
    }

    @Test func runningTunnelAdoptionPrefersConnectedProfile() {
        let identity = testTunnelIdentity()
        let candidates = [
            (
                connectionState: VPNTunnelConnectionState.connecting,
                identity: Optional(identity)
            ),
            (
                connectionState: VPNTunnelConnectionState.connected,
                identity: Optional(identity)
            ),
            (
                connectionState: VPNTunnelConnectionState.reasserting,
                identity: Optional(identity)
            ),
        ]
        #expect(vpnRunningTunnelAdoptionIndex(
            reset: false,
            candidates: candidates,
            desiredIdentity: identity
        ) == 1)
    }

    @Test func runningTunnelAdoptionIgnoresMismatchedActiveProfile() {
        let identity = testTunnelIdentity()
        let mismatchedIdentity = VPNTunnelConfigurationIdentity(
            rpcListenHostPort: identity.rpcListenHostPort,
            rpcServerPemSha256: identity.rpcServerPemSha256,
            rpcClientPem: identity.rpcClientPem,
            networkSpaceJson: "{\"env\":\"other\"}",
            instanceId: identity.instanceId
        )
        let candidates = [
            (
                connectionState: VPNTunnelConnectionState.connected,
                identity: Optional(mismatchedIdentity)
            ),
            (
                connectionState: VPNTunnelConnectionState.connected,
                identity: Optional(identity)
            ),
        ]
        #expect(vpnRunningTunnelAdoptionIndex(
            reset: false,
            candidates: candidates,
            desiredIdentity: identity
        ) == 1)
    }

    // The adoption index alone still skips a running tunnel on a reset. The
    // start decides on top of it (vpnRunningTunnelDecision): since 2026-12-16 a
    // reset adopts a tunnel that holds the traffic instead of restarting it
    // (HoldTrafficWhileConnectedTests.aResetAdoptsATunnelThatHoldsTheTraffic).
    @Test func runningTunnelAdoptionDoesNotBypassExplicitReset() {
        let identity = testTunnelIdentity()
        let candidates = [
            (
                connectionState: VPNTunnelConnectionState.connected,
                identity: Optional(identity)
            ),
        ]
        #expect(vpnRunningTunnelAdoptionIndex(
            reset: true,
            candidates: candidates,
            desiredIdentity: identity
        ) == nil)
    }

    @Test func operationCallbackCompletesBeforeDeadline() async {
        let callbackCount = LockedCounter()
        let result: Result<Int, Error> = await withCheckedContinuation { continuation in
            performVPNOperation(
                operation: "test.callback",
                timeout: 1,
                callbackQueue: .global()
            ) { completion in
                completion(.success(7))
            } completion: { result in
                callbackCount.increment()
                continuation.resume(returning: result)
            }
        }

        #expect((try? result.get()) == 7)
        #expect(callbackCount.value == 1)
    }

    @Test func missingOperationCallbackTimesOut() async {
        let result: Result<Int, Error> = await withCheckedContinuation { continuation in
            performVPNOperation(
                operation: "test.missing",
                timeout: 0.02,
                callbackQueue: .global()
            ) { _ in
                // Deliberately never invoke the system callback.
            } completion: { result in
                continuation.resume(returning: result)
            }
        }

        guard case .failure(let error) = result else {
            Issue.record("Expected the missing callback to time out")
            return
        }
        #expect(error is VPNOperationTimeoutError)
    }

    @Test func lateOperationCallbackIsIgnoredAfterTimeout() async {
        let callbackCount = LockedCounter()
        let result: Result<Int, Error> = await withCheckedContinuation { continuation in
            performVPNOperation(
                operation: "test.late",
                timeout: 0.02,
                callbackQueue: .global()
            ) { completion in
                DispatchQueue.global().asyncAfter(deadline: .now() + 0.10) {
                    completion(.success(9))
                }
            } completion: { result in
                callbackCount.increment()
                continuation.resume(returning: result)
            }
        }

        try? await Task.sleep(nanoseconds: 150_000_000)
        guard case .failure(let error) = result else {
            Issue.record("Expected the deadline to win")
            return
        }
        #expect(error is VPNOperationTimeoutError)
        #expect(callbackCount.value == 1)
    }

    @Test func lateOperationCallbackIsReportedOnceAfterTimeout() async {
        let primaryCallbackCount = LockedCounter()
        let lateCallbackCount = LockedCounter()
        let result: Result<Int, Error> = await withCheckedContinuation { continuation in
            performVPNOperation(
                operation: "test.late-observer",
                timeout: 0.02,
                callbackQueue: .global(),
                lateCompletion: { (result: Result<Int, Error>) in
                    if (try? result.get()) == 9 {
                        lateCallbackCount.increment()
                    }
                }
            ) { completion in
                DispatchQueue.global().asyncAfter(deadline: .now() + 0.10) {
                    completion(.success(9))
                    completion(.success(10))
                }
            } completion: { result in
                primaryCallbackCount.increment()
                continuation.resume(returning: result)
            }
        }

        try? await Task.sleep(nanoseconds: 150_000_000)
        guard case .failure(let error) = result else {
            Issue.record("Expected the deadline to win")
            return
        }
        #expect(error is VPNOperationTimeoutError)
        #expect(primaryCallbackCount.value == 1)
        #expect(lateCallbackCount.value == 1)
    }

    @Test func duplicateOperationCallbackCompletesOnce() async {
        let callbackCount = LockedCounter()
        let result: Result<Int, Error> = await withCheckedContinuation { continuation in
            performVPNOperation(
                operation: "test.duplicate",
                timeout: 1,
                callbackQueue: .global()
            ) { completion in
                completion(.success(3))
                completion(.success(4))
            } completion: { result in
                callbackCount.increment()
                continuation.resume(returning: result)
            }
        }

        try? await Task.sleep(nanoseconds: 50_000_000)
        #expect((try? result.get()) == 3)
        #expect(callbackCount.value == 1)
    }

    @Test func sharedTunnelJwtEnvelopeRequiresExactInstance() throws {
        let data = try #require(
            SharedTunnelJwtStore.encode(
                byJwt: "fresh.jwt.value",
                instanceId: "instance-a"
            )
        )
        #expect(
            SharedTunnelJwtStore.decode(
                data,
                expectedInstanceId: "instance-a"
            ) == "fresh.jwt.value"
        )
        #expect(
            SharedTunnelJwtStore.decode(
                data,
                expectedInstanceId: "instance-b"
            ) == nil
        )
    }

    @Test func sharedTunnelJwtEnvelopeRejectsUnknownVersionAndEmptyValues() throws {
        let unknown = SharedTunnelJwtEnvelope(
            instanceId: "instance-a",
            byJwt: "jwt",
            version: SharedTunnelJwtEnvelope.currentVersion + 1
        )
        let data = try JSONEncoder().encode(unknown)
        #expect(
            SharedTunnelJwtStore.decode(
                data,
                expectedInstanceId: "instance-a"
            ) == nil
        )
        #expect(
            SharedTunnelJwtStore.encode(
                byJwt: "",
                instanceId: "instance-a"
            ) == nil
        )
    }

    @Test func sharedTunnelJwtFreshnessRejectsDelayedOlderWriter() {
        let instanceId = "instance-a"
        let older = SharedTunnelJwtCandidate(
            account: "older",
            instanceId: instanceId,
            byJwt: "older.jwt",
            issuedAt: 1_000,
            expiresAt: 9_000
        )
        let newer = SharedTunnelJwtCandidate(
            account: "newer",
            instanceId: instanceId,
            byJwt: "newer.jwt",
            issuedAt: 2_000,
            expiresAt: 10_000
        )

        #expect(
            SharedTunnelJwtStore.freshest(
                [newer, older],
                now: 3_000
            ) == newer
        )
        #expect(
            SharedTunnelJwtStore.freshest(
                [older, newer],
                now: 3_000
            ) == newer
        )
    }

    @Test func sharedTunnelJwtFreshnessPrefersUsableTokenOverExpiredToken() {
        let expiredButLaterIssued = SharedTunnelJwtCandidate(
            account: "expired",
            instanceId: "instance-a",
            byJwt: "expired.jwt",
            issuedAt: 4_000,
            expiresAt: 5_000
        )
        let usable = SharedTunnelJwtCandidate(
            account: "usable",
            instanceId: "instance-a",
            byJwt: "usable.jwt",
            issuedAt: 3_000,
            expiresAt: 7_000
        )

        #expect(
            SharedTunnelJwtStore.freshest(
                [expiredButLaterIssued, usable],
                now: 6_000
            ) == usable
        )
    }

    @Test func sharedTunnelJwtV1MigrationRecordRemainsReadable() throws {
        struct LegacyEnvelope: Codable {
            let version: Int
            let instanceId: String
            let byJwt: String
        }
        let data = try JSONEncoder().encode(
            LegacyEnvelope(
                version: 1,
                instanceId: "instance-a",
                byJwt: "legacy.jwt"
            )
        )
        #expect(
            SharedTunnelJwtStore.decode(
                data,
                expectedInstanceId: "instance-a"
            ) == "legacy.jwt"
        )
        #expect(
            SharedTunnelJwtStore.decode(
                data,
                expectedInstanceId: "instance-b"
            ) == nil
        )
    }

    private func testTunnelIdentity() -> VPNTunnelConfigurationIdentity {
        VPNTunnelConfigurationIdentity(
            rpcListenHostPort: "127.0.0.1:12000",
            rpcServerPemSha256: "server",
            rpcClientPem: "client",
            networkSpaceJson: "{\"env\":\"test\"}",
            instanceId: "instance"
        )
    }

    private func testRpcSession() -> RpcSession {
        RpcSession(
            clientPem: "client-private",
            clientCertPem: "client-public",
            serverPem: "server-private",
            serverCertPem: "server-public",
            host: "127.0.0.1",
            port: 12000
        )
    }

    // MARK: work repeated while a connection forms

    /// Each read of the health check asks the extension for five values once
    /// the rpc is up, so they are apart then; before it, they ask it nothing.
    @Test func theHealthCheckReadsTheExtensionApart() {
        let settings = VPNManagerSettings()
        let now = Date(timeIntervalSinceReferenceDate: 0)
        let deadline = now.addingTimeInterval(settings.tunnelCheckTimeout)
        #expect(vpnHealthPollDelay(
            rpcConnected: false, now: now, deadline: deadline, settings: settings
        ) == settings.healthPollInterval)

        var at = now
        var readCount = 0
        while at < deadline {
            at = at.addingTimeInterval(vpnHealthPollDelay(
                rpcConnected: true, now: at, deadline: deadline, settings: settings
            ))
            readCount += 1
        }
        #expect(at == deadline)
        #expect(readCount == Int(settings.tunnelCheckTimeout / settings.linkedHealthPollInterval))
    }

    /// A reconcile with no provider found yet adopts the running tunnel again.
    /// Each adoption synced the live rpc session, which closed it and dialed a
    /// new one; that one's start checked the tunnel again, and the next
    /// reconcile followed, until a provider was found.
    @Test func adoptingTheTunnelKeepsALiveRpcSession() {
        var connectCount = 1
        // the check after a session comes up, the reconcile it forces while no
        // provider is found, and the adoption
        for _ in 0..<10 where connectCount < 5 {
            if vpnAdoptionNeedsRpcSync(
                rpcConnected: true, sessionReplaced: false, sessionPredatesActivation: false
            ) {
                connectCount += 1
            }
        }
        #expect(connectCount == 1)
    }

    /// With no session the sync dials at once. One the extension replaced, or
    /// from before the app came back to the front, is made again.
    @Test func anAdoptionSyncsASessionThatIsMissingOrMayBeDead() {
        #expect(vpnAdoptionNeedsRpcSync(
            rpcConnected: false, sessionReplaced: false, sessionPredatesActivation: false
        ))
        #expect(vpnAdoptionNeedsRpcSync(
            rpcConnected: true, sessionReplaced: true, sessionPredatesActivation: false
        ))
        #expect(vpnAdoptionNeedsRpcSync(
            rpcConnected: true, sessionReplaced: false, sessionPredatesActivation: true
        ))
    }

    /// The recovery decision is not later for it: a read lands on the
    /// deadline, and a check past it keeps its pace rather than spinning.
    @Test func theHealthCheckStillReadsAtItsDeadline() {
        let settings = VPNManagerSettings()
        let now = Date(timeIntervalSinceReferenceDate: 0)
        #expect(vpnHealthPollDelay(
            rpcConnected: true, now: now, deadline: now.addingTimeInterval(0.25), settings: settings
        ) == 0.25)
        #expect(vpnHealthPollDelay(
            rpcConnected: true, now: now, deadline: now, settings: settings
        ) == settings.linkedHealthPollInterval)
        #expect(vpnHealthPollDelay(
            rpcConnected: true, now: now, deadline: now.addingTimeInterval(-30), settings: settings
        ) == settings.linkedHealthPollInterval)
    }
}

private final class LockedCounter: @unchecked Sendable {
    private let lock = NSLock()
    private var count = 0

    var value: Int {
        lock.lock()
        defer { lock.unlock() }
        return count
    }

    func increment() {
        lock.lock()
        count += 1
        lock.unlock()
    }
}
