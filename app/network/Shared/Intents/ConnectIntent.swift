//
//  ConnectIntent.swift
//  URnetwork
//
//  Created by Stuart Kuentzel on 2025/01/16.
//

import Foundation
import AppIntents
import URnetworkSdk

struct ConnectIntent: AppIntent {
    
    static let title: LocalizedStringResource = "Connect URnetwork VPN"
    
    static var isSiriAvailable: Bool = true
    
    static var authenticationPolicy: IntentAuthenticationPolicy = .requiresAuthentication
    
    // @Parameter(title: location)
    
    func perform() async throws -> some IntentResult & ProvidesDialog {
        
        let deviceManager = await DeviceManager()
        
        await deviceManager.waitForDeviceInitialization()
        
        guard let device = await deviceManager.device else {
            return .result(
                dialog: "Please login to URnetwork to connect"
            )
        }
        
        guard let connectViewController = device.openConnectViewController() else {
            return .result(dialog: "Failed to connect")
        }
        defer {
            device.close(connectViewController)
        }
        
        var status = connectViewController.getConnectionStatus()
        if (status != SdkDisconnected) {
            return .result(dialog: "URnetwork VPN already started")
        }

        // a start: out of balance the sdk's start gate refuses it and the app
        // opens, where the connect view offers the upgrade. While it reads a
        // stale balance the vpn manager holds the traffic (owner 2026-12-18)
        let holdingVpnManager = await deviceManager.vpnManager
        let admission = await Self.admit(device: device) { event in
            await holdingVpnManager?.connectGateHold(event)
        }
        if admission == StartGateValues.blocked {
            // the out-of-data title (SPEC P17): the day's free data on a plan
            // known to be free, else the data limit (a plan not read yet is
            // never called free)
            let dialog: IntentDialog = WidgetSnapshotStore.loadBalance()?.isPro == false
                ? "You've used today's free data"
                : "Data limit reached"
            if #available(iOS 18.2, macOS 15.2, *) {
                return .result(opensIntent: OpenURnetworkIntent(), dialog: dialog)
            }
            return .result(dialog: dialog)
        }

        if let location = device.getConnectLocation() {
            connectViewController.connect(location)
        } else {
            connectViewController.connectBestAvailable()
        }

        guard let vpnManager = await deviceManager.vpnManager else {
            return .result(dialog: "Failed to start URnetwork VPN")
        }

        let vpnUpdateResult = await vpnManager.updateVpnServiceAndWait()
        if case .failure(let error) = vpnUpdateResult {
            print("[ConnectIntent] failed to update VPN service: \(error.localizedDescription)")
            return .result(dialog: "Failed to start URnetwork VPN")
        }
        
        status = connectViewController.getConnectionStatus()
        print("post connect status is: \(status)")
        
        return .result(dialog: "URnetwork VPN started")
             
    }

    /// Asks the sdk's start gate of the device's network space for a start
    /// from Shortcuts or Siri, told what the intent reads (the device's
    /// contract status and the App Group balance; the plan stays the app's),
    /// and waits for its answer while it reads a stale balance, with the
    /// traffic held meanwhile (`hold`, VPNManager.connectGateHold).
    private static func admit(
        device: SdkDeviceRemote,
        hold: (ConnectGateHoldEvent) async -> Void
    ) async -> String {
        guard let gate = device.getNetworkSpace()?.getConnectStartGate() else {
            return StartGateValues.admitted
        }
        gate.setContractInsufficientBalance(device.getContractStatus()?.insufficientBalance == true)
        if let balance = WidgetSnapshotStore.loadBalance() {
            gate.setAccountBalance(
                balance.balanceByteCount,
                openTransferByteCount: balance.openTransferByteCount,
                pro: balance.isPro,
                readAgeMillis: Int64(max(0, Date().timeIntervalSince(balance.updatedAt)) * 1000)
            )
        }
        let answer = StartGateAnswer()
        let admission = SdkStartGate(gate).admitConnect(StartGateValues.gestureTray) { answered in
            answer.resume(answered)
        }
        if admission != StartGateValues.waiting {
            if admission == StartGateValues.admitted {
                await hold(.admittedAtOnce)
            }
            return admission
        }
        await hold(.waiting)
        let answered = await answer.value()
        await hold(.answered(admitted: answered == StartGateValues.admitted))
        return answered
    }
    
}
