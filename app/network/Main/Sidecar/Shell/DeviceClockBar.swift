//
//  DeviceClockBar.swift
//  URnetwork
//
//  The one line above every tab while this device's clock is wrong
//  (DESIGN-MCP 51.27): its connections and changes are refused then, and
//  without the line a person reads "Offline" and looks for the fault in the
//  network. The sdk measures the clock; Connect says it itself only where no
//  sidecar is open to do so.
//

import SwiftUI
import URnetworkSdk

extension View {
    /// Keeps the line over this tab.
    func deviceClockBar() -> some View {
        modifier(DeviceClockBarSlot())
    }

    /// Reads the clock while the shell is on the screen, once for all its tabs.
    func readsDeviceClock() -> some View {
        modifier(DeviceClockReading())
    }
}

/// How far the clock is off, as the sdk's Sidecar.deviceClock() says.
struct DeviceClockAnswer: Decodable, Equatable {
    /// The form that this app reads.
    static let version = 1

    let v: Int
    let wrong: Bool
    var device_ahead_ms: Int64?

    /// Ahead where it is above 0. Nil for a right clock, and for an answer that
    /// can't be read: nobody is told that their clock is wrong on a guess.
    static func skewMillis(_ json: String) -> Int64? {
        guard let answer = try? JSONDecoder().decode(Self.self, from: Data(json.utf8)),
              answer.v == version, answer.wrong, let skew = answer.device_ahead_ms, skew != 0
        else { return nil }
        return skew
    }

    static func read(_ sidecar: SdkSidecar) -> Int64? {
        var error: NSError?
        let json = sidecar.deviceClock(&error)
        return error == nil ? skewMillis(json) : nil
    }
}

private struct DeviceClockReading: ViewModifier {
    /// The sdk sends no event for it, and a read asks nothing of the network.
    private static let readEvery: UInt64 = 10_000_000_000

    @EnvironmentObject private var sidecarHost: SidecarHost
    @Environment(\.scenePhase) private var scenePhase

    func body(content: Content) -> some View {
        content
            .task(id: [sidecarHost.opened?.id ?? 0, scenePhase == .background ? 1 : 0]) {
                guard let sidecar = sidecarHost.opened?.sidecar else {
                    return DeviceClockMessage.shared.noteSidecar(skewMillis: nil)
                }
                guard scenePhase != .background else { return }
                while !Task.isCancelled {
                    let skew = await Task.detached { DeviceClockAnswer.read(sidecar) }.value
                    guard !Task.isCancelled else { return }
                    DeviceClockMessage.shared.noteSidecar(skewMillis: skew)
                    // it goes soon after the person has set the clock
                    try? await Task.sleep(nanoseconds: Self.readEvery)
                }
            }
    }
}

private struct DeviceClockBarSlot: ViewModifier {
    @ObservedObject private var message: DeviceClockMessage = .shared

    func body(content: Content) -> some View {
        content
            .safeAreaInset(edge: .top, spacing: 0) {
                if let skew = message.state.sidecarSkewMillis {
                    SidecarTopLine(
                        text: DeviceClockMessageText.message(skewMillis: skew),
                        action: KitAction(label: String(localized: "Settings"), run: DeviceClockSettings.open)
                    )
                }
            }
    }
}
