//
//  SplitTunnelEnforcementFollower.swift
//  URnetwork
//
//  macOS only: the sdk's split tunnel enforcement (sdk
//  split_tunnel_enforcement.go) drives the split tunnel system extension.
//  The sdk derives the plan from the device's rules and what this Mac can
//  enforce (SplitTunnelPlatform: bypass on macOS 15 and later), and hands it
//  to the adapter here, which gives the plan's bypass apps to the
//  SplitTunnelProxyController. The app derives no app set itself.
//
//  The plan follows the device's rules for the life of the process, window
//  shown or not. The enforcement is opened and closed off the main actor:
//  on the sdk's DeviceRemote both take the device's state lock, which a
//  connect or disconnect command holds through its rpc (DeviceStores).
//

#if os(macOS)

import Combine
import Foundation
import URnetworkSdk

/// Hands each plan to a closure; the sdk calls it on a goroutine of its own.
private class SplitTunnelPlanAdapter: NSObject, SdkSplitTunnelAdapterProtocol {
    private let callback: (SdkSplitTunnelPlan) -> Void
    init(callback: @escaping (SdkSplitTunnelPlan) -> Void) {
        self.callback = callback
    }
    // ApplySplitTunnelPlan; Swift's import names it apply(_:)
    func apply(_ plan: SdkSplitTunnelPlan?) {
        if let plan {
            callback(plan)
        }
    }
}

/// Opens the sdk's enforcement on each device and gives its plans to the
/// proxy controller (see the file comment).
@MainActor
final class SplitTunnelEnforcementFollower: ObservableObject {

    private var cancellables = Set<AnyCancellable>()
    private var device: SdkDeviceRemote?
    private var enforcement: SdkSplitTunnelEnforcement?
    // a plan from a retired enforcement changes nothing
    private var generation = 0
    private var isSetUp = false
    private let workQueue = DispatchQueue(label: "network.ur.split-tunnel-enforcement", qos: .userInitiated)

    /// Once, from the app's root view.
    func setup(deviceManager: DeviceManager, proxyController: SplitTunnelProxyController) {
        guard !isSetUp, SplitTunnelProxyController.isSupported else {
            return
        }
        isSetUp = true
        deviceManager.$device
            .receive(on: DispatchQueue.main)
            .sink { [weak self, weak proxyController] device in
                guard let proxyController else {
                    return
                }
                self?.follow(device, proxyController: proxyController)
            }
            .store(in: &cancellables)
    }

    /// Closes the last device's enforcement and opens one on `device`.
    private func follow(_ device: SdkDeviceRemote?, proxyController: SplitTunnelProxyController) {
        guard device !== self.device else {
            return
        }
        generation += 1
        let generation = self.generation
        let previous = (device: self.device, enforcement: self.enforcement)
        self.device = device
        self.enforcement = nil

        let adapter = SplitTunnelPlanAdapter { [weak self, weak proxyController] plan in
            let bypassAppIds = Self.strings(plan.bypassAppIds)
            DispatchQueue.main.async {
                guard let self, self.generation == generation else {
                    return
                }
                proxyController?.setExcludedApps(bypassAppIds)
            }
        }
        let work = SplitTunnelEnforcementWork(
            previousDevice: previous.device,
            previousEnforcement: previous.enforcement,
            device: device,
            adapter: adapter
        )
        let workQueue = self.workQueue
        workQueue.async {
            let enforcement = work.run()
            DispatchQueue.main.async { [weak self] in
                guard let self, self.generation == generation else {
                    // a newer device took over meanwhile: close this one,
                    // off the main actor like every close
                    if let enforcement, let device = work.device {
                        let retired = SplitTunnelEnforcementWork(
                            previousDevice: device,
                            previousEnforcement: enforcement,
                            device: nil,
                            adapter: work.adapter
                        )
                        workQueue.async {
                            _ = retired.run()
                        }
                    }
                    return
                }
                self.enforcement = enforcement
            }
        }
    }

    nonisolated private static func strings(_ list: SdkStringList?) -> [String] {
        guard let list else {
            return []
        }
        return (0..<list.len()).map { list.get($0) }
    }
}

/// Closes the previous enforcement and opens the next, on the work queue.
/// Unchecked: the device and the enforcement are gomobile proxies that may be
/// called from any thread.
private struct SplitTunnelEnforcementWork: @unchecked Sendable {
    let previousDevice: SdkDeviceRemote?
    let previousEnforcement: SdkSplitTunnelEnforcement?
    let device: SdkDeviceRemote?
    let adapter: SdkSplitTunnelAdapterProtocol

    func run() -> SdkSplitTunnelEnforcement? {
        if let previousEnforcement, let previousDevice {
            Self.close(previousEnforcement, on: previousDevice)
        }
        guard let device, let enforcement = device.openSplitTunnelEnforcement() else {
            return nil
        }
        enforcement.setCapabilities(SplitTunnelPlatform.capabilities())
        // the current plan arrives at once, then each change
        enforcement.setAdapter(adapter)
        return enforcement
    }

    static func close(_ enforcement: SdkSplitTunnelEnforcement, on device: SdkDeviceRemote) {
        enforcement.setAdapter(nil)
        device.close(enforcement)
    }
}

#endif
