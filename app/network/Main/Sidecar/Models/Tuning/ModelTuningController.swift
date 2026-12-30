//
//  ModelTuningController.swift
//  URnetwork
//
//  The tuning of one model, over the sdk's SidecarModelTuningViewController.
//  Every amount is rounded there and worked out nowhere else, and every act
//  names what the person saw: the tuning's id, or the file's digest.
//

import Foundation
import URnetworkSdk

struct ModelTuningScreen: SidecarScreenValue {
    /// Why a model can't be tuned.
    struct WhyNot: Equatable {
        /// an SdkSidecarTuningWhyNot*
        let id: String
        /// the core's own words, for a reason that has none here
        let text: String
        let pays: String

        /// Nil for one that can be.
        init?(id: String, text: String, pays: String) {
            guard !id.isEmpty || !text.isEmpty else { return nil }
            self.id = id
            self.text = text
            self.pays = pays
        }
    }

    struct Setting {
        let name: String
        var isOn = false
        /// of the effort alone
        var effort = ""
    }

    struct InUse {
        /// what going back confirms
        let tuningId: String
        let day: String
        let settings: [Setting]
        /// the release's count instead, an SdkSidecarTuningStale*
        let staleId: String
    }

    struct Progress {
        let runs: Int
        /// how many probably follow
        let likelyRuns: Int
        let likelySeconds: Int64
        /// `used` and `limit` are money, else runs
        let isCharged: Bool
        let used: Int64
        let limit: Int64
        /// what the remaining runs cost, 0 where that isn't known
        var likelyNanoUsd: Int64 = 0
        var mostNanoUsd: Int64 = 0
    }

    /// The form that starts one.
    struct Start {
        var shown = KitShown.loading
        var isCharged = false
        /// nothing was measured for this model yet
        var isGuess = false
        var likelyRuns = 0
        var mostRuns = 0
        var likelyNanoUsd: Int64 = 0
        var mostNanoUsd: Int64 = 0
        var likelySeconds: Int64 = 0
        /// what the limit's field shows at first
        var limitText = ""
        var canStart = false
    }

    struct Careful {
        let runs: Int
        let solved: Int
        let solvedBefore: Int
        /// a small difference doesn't show in so few runs
        let isRough: Bool
    }

    struct Result {
        /// what using it and sending it name
        let tuningId: String
        /// nothing beat the release's settings: there is nothing to compare
        var isNothingFound = false
        var isCarefulLost = false
        var settings: [Setting] = []
        var runs = 0
        var solved = 0
        var solvedBefore = 0
        /// how much more a solved task costs and takes, in percent; nil where
        /// that isn't known
        var costPercent: Int?
        var timePercent: Int?
        var careful: Careful?
        var canUse = false
        var canSend = false
        var sentDay = ""
    }

    /// What a tuning without a result measured, once a change ended it or an
    /// update paused it.
    struct Unfinished: Equatable {
        let runs: Int
        let canSend: Bool
        /// "" while it wasn't sent
        let sentDay: String
    }

    /// The page that sends a result, with all that goes.
    struct Send {
        var shown = KitShown.loading
        let tuningId: String
        var fileName = ""
        var fileText = ""
        /// what the yes is of
        var digest = ""
        /// what goes while `text` is empty
        var message = ""
        var text = ""
        /// the model's name where it may be the person's own word
        var ownName = ""
        var isWithName = false
        var canSend = false
        var isSecretAsked = false
        var isNoticeAsked = false
        /// an SdkSidecarSupportRefused*
        var refusalId = ""
        var refusalDetail = ""
        var retryAt: Date?

        /// The message as it goes.
        var sentMessage: String {
            text.contains { !$0.isWhitespace } ? text : message
        }
    }

    /// The last act that wasn't done.
    struct Failed: Equatable {
        /// an SdkSidecarTuningAct*
        let actId: String
        let reasonId: String
        let detail: String
    }

    var version: Int64 = 0
    var shown = KitShown.loading
    /// the other computer whose tuning this is, nil for this device
    var device: TuningDevice?
    var name = ""
    var fullName = ""
    /// an SdkSidecarTuning*
    var stateId = ""
    var whyNot: WhyNot?
    var pays = ""
    var planName = ""
    var inUse: InUse?
    /// what Stop and Continue name, "" for no tuning
    var tuningId = ""
    var progress: Progress?
    var pauseId = ""
    var until: Date?
    var canGoOn = false
    var needsLimit = false
    var goOnLimitText = ""
    /// it pauses while the person is out of the app
    var pausesAway = false
    var result: Result?
    /// the app was updated since it paused
    var isUpdated = false
    var unfinished: Unfinished?
    /// what the page's one button at its foot does, and one that may stand
    /// beside it, quieter: an SdkSidecarTuningAct*, "" for none
    var firstActId = ""
    var secondActId = ""
    var start: Start?
    /// a tuning is removed on the computer that ran it
    var canForget = false
    /// another model that is tuned now
    var busyName = ""
    var send: Send?
    /// what is on its way, an SdkSidecarTuningAct*
    var actId = ""
    var failed: Failed?

    var isActing: Bool { !actId.isEmpty }
    var isRunning: Bool { stateId == SdkSidecarTuningRunning }
}

final class ModelTuningController: SidecarScreenController {
    private let tuning: SdkSidecarModelTuningViewController

    init?(_ source: SidecarSource, place: TuningPlace) {
        guard let tuning = source.sidecar.openModelTuningViewController(
            on: source.api, deviceKey: place.deviceId, model: place.model
        ) else { return nil }
        self.tuning = tuning
    }

    func listen(_ changed: @escaping () -> Void) -> () -> Void {
        let sub = tuning.add(ModelTuningChanges(changed))
        return { sub?.close() }
    }

    func start() { tuning.start() }
    func stop() { tuning.stop() }
    func close() { tuning.close() }

    func read(after held: ModelTuningScreen?) -> ModelTuningScreen? {
        sidecarRead(after: held, from: ModelTuningScreen(), since: tuning.getSnapshotSince) { next, snapshot in
            next = ModelTuningScreen(snapshot)
            return true
        }
    }

    // MARK: what the person does. Each returns at once

    func refresh() { tuning.refresh() }
    func openStart() { tuning.openStart() }
    func closeStart() { tuning.closeStart() }
    /// With the limit as it was typed.
    func begin(limit: String) { tuning.begin(limit) }
    func stopTuning(_ tuningId: String) { tuning.stopTuning(tuningId) }
    /// "" keeps the limit that it has.
    func goOn(_ tuningId: String, limit: String) { tuning.go(on: tuningId, limitText: limit) }
    func use(_ result: ModelTuningScreen.Result) { tuning.use(result.tuningId) }
    func goBack(from inUse: ModelTuningScreen.InUse) { tuning.goBack(inUse.tuningId) }
    func forget(_ tuningId: String) { tuning.forget(tuningId) }
    func clearFailed() { tuning.clearFailed() }
    func openSend(_ tuningId: String) { tuning.openSend(tuningId) }
    func closeSend() { tuning.closeSend() }
    func setWithName(_ isWithName: Bool) { tuning.setWithName(isWithName) }
    func setSendText(_ text: String) { tuning.setSendText(text) }
    func send(_ send: ModelTuningScreen.Send) { tuning.send(send.digest) }
    /// The person said that what looks like a secret is none.
    func sendAnyway(_ send: ModelTuningScreen.Send) { tuning.sendAnyway(send.digest) }
}

/// The controller's listener, on an sdk thread.
private final class ModelTuningChanges: NSObject, SdkSidecarModelTuningListenerProtocol {
    private let changed: () -> Void

    init(_ changed: @escaping () -> Void) {
        self.changed = changed
    }

    func modelTuningChanged() {
        changed()
    }
}

// MARK: from the sdk's values

extension ModelTuningScreen.Unfinished {
    init(_ unfinished: SdkSidecarTuningUnfinished) {
        self.init(runs: unfinished.runs, canSend: unfinished.canSend, sentDay: unfinished.sentDay)
    }
}

private extension ModelTuningScreen {
    init(_ snapshot: SdkSidecarModelTuningSnapshot) {
        version = snapshot.version
        shown = KitShown(snapshot.read)
        device = .chosen(id: snapshot.deviceKey, name: snapshot.deviceName, isAway: snapshot.unreachable)
        name = snapshot.name
        fullName = snapshot.fullName
        stateId = snapshot.state
        whyNot = WhyNot(id: snapshot.whyNotId, text: snapshot.whyNot, pays: snapshot.pays)
        pays = snapshot.pays
        planName = snapshot.planName
        inUse = snapshot.inUse.map {
            InUse(tuningId: $0.tuningId, day: $0.measuredDay, settings: Setting.list($0.settings), staleId: $0.staleId)
        }
        tuningId = snapshot.tuningId
        progress = snapshot.progress.map {
            Progress(
                runs: $0.runs, likelyRuns: $0.likelyRuns, likelySeconds: $0.likelySeconds, isCharged: $0.charged,
                used: $0.used, limit: $0.limit, likelyNanoUsd: $0.likelyNanoUsd, mostNanoUsd: $0.mostNanoUsd
            )
        }
        pauseId = snapshot.pauseId
        until = sidecarDate(millis: snapshot.untilMillis)
        canGoOn = snapshot.canGoOn
        needsLimit = snapshot.needsLimit
        goOnLimitText = snapshot.goOnLimitText
        pausesAway = snapshot.pausesAway
        result = snapshot.result.map(Result.init)
        isUpdated = snapshot.updated
        unfinished = snapshot.unfinished.map(Unfinished.init)
        firstActId = snapshot.firstActId
        secondActId = snapshot.secondActId
        start = snapshot.start.map {
            Start(
                shown: KitShown($0.read), isCharged: $0.charged, isGuess: $0.guess, likelyRuns: $0.likelyRuns,
                mostRuns: $0.mostRuns, likelyNanoUsd: $0.likelyNanoUsd, mostNanoUsd: $0.mostNanoUsd,
                likelySeconds: $0.likelySeconds, limitText: $0.limitText, canStart: $0.canStart
            )
        }
        canForget = snapshot.canForget
        busyName = snapshot.busyName
        send = snapshot.send.map(Send.init)
        actId = snapshot.act
        failed = snapshot.failedAct.isEmpty
            ? nil
            : Failed(actId: snapshot.failedAct, reasonId: snapshot.failedReason, detail: snapshot.failedDetail)
    }
}

private extension ModelTuningScreen.Setting {
    static func list(_ settings: SdkSidecarTuningSettingList?) -> [ModelTuningScreen.Setting] {
        sidecarValues(settings?.len(), { settings?.get($0) }) { .init(name: $0.name, isOn: $0.on, effort: $0.effort) }
    }
}

private extension ModelTuningScreen.Result {
    init(_ result: SdkSidecarTuningResult) {
        self.init(
            tuningId: result.tuningId, isNothingFound: result.nothingFound, isCarefulLost: result.carefulLost,
            settings: ModelTuningScreen.Setting.list(result.settings), runs: result.runs, solved: result.solved,
            solvedBefore: result.byBefore, costPercent: result.hasChange ? result.costPercent : nil,
            timePercent: result.hasChange ? result.timePercent : nil,
            careful: result.careful.map {
                .init(runs: $0.runs, solved: $0.solved, solvedBefore: $0.byBefore, isRough: result.carefulIsRough)
            },
            canUse: result.canUse, canSend: result.canSend, sentDay: result.sentDay
        )
    }
}

private extension ModelTuningScreen.Send {
    init(_ send: SdkSidecarTuningSend) {
        self.init(
            shown: KitShown(send.read), tuningId: send.tuningId, fileName: send.fileName, fileText: send.fileText,
            digest: send.digest, message: send.message, text: send.text, ownName: send.ownName,
            isWithName: send.withName, canSend: send.canSend, isSecretAsked: send.asksSecret,
            isNoticeAsked: send.asksNotice, refusalId: send.refusalId, refusalDetail: send.refusalDetail,
            retryAt: sidecarDate(millis: send.retryAtMillis)
        )
    }
}
