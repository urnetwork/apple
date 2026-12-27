//
//  LostKeysController.swift
//  URnetwork
//
//  A device that lost its keys, and the way back from having started new, as
//  the sdk's controllers have them (sidecar_lost_keys_view_controller.go,
//  sidecar_take_back_view_controller.go).
//

import Foundation
import URnetworkSdk

extension LostKeysScreen: SidecarScreenValue {}

final class LostKeysController: SidecarScreenController {
    private let lostKeys: SdkSidecarLostKeysViewController

    init?(_ source: SidecarSource) {
        // the waiting page takes the code of a device that started new
        guard let lostKeys = source.sidecar.openLostKeysViewController(source.api, hasCodePage: true) else { return nil }
        self.lostKeys = lostKeys
    }

    func listen(_ changed: @escaping () -> Void) -> () -> Void {
        let sub = lostKeys.add(LostKeysChanges(changed))
        return { sub?.close() }
    }

    func start() { lostKeys.start() }
    func stop() { lostKeys.stop() }
    func close() { lostKeys.close() }

    func read(after held: LostKeysScreen?) -> LostKeysScreen? {
        guard let snapshot = lostKeys.getSnapshot() else { return nil }
        return LostKeysScreen(
            version: snapshot.version,
            shown: KitShown(snapshot.read),
            stateId: snapshot.stateId,
            hasPassField: snapshot.hasPassField,
            hasCodeField: snapshot.hasCodeField,
            canUnlock: snapshot.canUnlock,
            canComeBack: snapshot.canComeBack,
            passErrorId: snapshot.passErrorId,
            codeErrorId: snapshot.codeErrorId,
            wordPosition: Int(snapshot.codeWordPosition),
            retryAt: retryTime(after: snapshot.retryAfterSeconds),
            admitterId: snapshot.admitterId,
            isOffline: snapshot.offline,
            canStartNew: snapshot.canStartNew,
            offersStart: snapshot.offersStartNew,
            codeAdmits: snapshot.codeAdmits,
            codeWaits: 0 < snapshot.codeWaitSeconds,
            codeNeeded: snapshot.codeNeeded,
            startErrorId: snapshot.startErrorId,
            tryCount: snapshot.tryCount
        )
    }

    // MARK: what the person does. Each returns at once

    func setOffline(_ isOffline: Bool) { lostKeys.setOffline(isOffline) }
    func retry() { lostKeys.refresh() }
    func startNew() { lostKeys.startNew() }
    func open(code: String) { hand(code) { lostKeys.unlock($0) } }
    func open(pass: String) { hand(pass) { lostKeys.unlock(withPass: $0) } }
}

extension TakeBackScreen: SidecarScreenValue {}

final class TakeBackController: SidecarScreenController {
    private let takeBack: SdkSidecarTakeBackViewController

    init?(_ source: SidecarSource, chosenId: String?) {
        guard let takeBack = source.sidecar.openTakeBackViewController(source.api) else { return nil }
        if let chosenId {
            takeBack.choose(chosenId)
        }
        self.takeBack = takeBack
    }

    func listen(_ changed: @escaping () -> Void) -> () -> Void {
        let sub = takeBack.add(TakeBackChanges(changed))
        return { sub?.close() }
    }

    func start() { takeBack.start() }
    func stop() { takeBack.stop() }
    func close() { takeBack.close() }

    func read(after held: TakeBackScreen?) -> TakeBackScreen? {
        guard let snapshot = takeBack.getSnapshot() else { return nil }
        return TakeBackScreen(
            version: snapshot.version,
            shown: KitShown(snapshot.read),
            stateId: snapshot.stateId,
            startedAt: sidecarDate(millis: snapshot.startedAtMillis),
            staysSince: snapshot.staysSince,
            refusalId: snapshot.refusalId,
            hasPassField: snapshot.hasPassField,
            hasCodeField: snapshot.hasCodeField,
            needsNothing: snapshot.needsNothing,
            canTakeBack: snapshot.canTakeBack,
            retryAt: retryTime(after: snapshot.retryAfterSeconds),
            errorId: snapshot.errorId,
            wordPosition: Int(snapshot.codeWordPosition),
            tryCount: snapshot.tryCount
        )
    }

    // MARK: what the person does. Each returns at once

    func retry() { takeBack.refresh() }
    func goBack() { takeBack.takeBack() }
    func goBack(code: String) { hand(code) { takeBack.takeBack(withCode: $0) } }
    func goBack(pass: String) { hand(pass) { takeBack.takeBack(withPass: $0) } }
}

/// Hands what was typed to the sdk, which copies it: the bytes are wiped here
/// after the call.
private func hand(_ typed: String, to call: (Data) -> Void) {
    var bytes = Data(typed.utf8)
    call(bytes)
    bytes.resetBytes(in: 0..<bytes.count)
}

private func retryTime(after seconds: Int64) -> Date? {
    0 < seconds ? Date(timeIntervalSinceNow: TimeInterval(seconds)) : nil
}

/// The controllers' listeners, on an sdk thread.
private final class LostKeysChanges: NSObject, SdkSidecarLostKeysViewListenerProtocol {
    private let changed: () -> Void

    init(_ changed: @escaping () -> Void) {
        self.changed = changed
    }

    func lostKeysChanged() {
        changed()
    }
}

private final class TakeBackChanges: NSObject, SdkSidecarTakeBackViewListenerProtocol {
    private let changed: () -> Void

    init(_ changed: @escaping () -> Void) {
        self.changed = changed
    }

    func takeBackChanged() {
        changed()
    }
}
