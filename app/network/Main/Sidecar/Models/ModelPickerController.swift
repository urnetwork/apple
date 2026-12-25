//
//  ModelPickerController.swift
//  URnetwork
//
//  The models for a type of task, over the sdk's
//  SidecarModelPickerViewController (DESIGN-UI T4, T47 and T48). Which rows
//  there are, their order, what is recommended and what can be picked is the
//  controller's. Money is in nano-USD, -1 for none.
//

import Foundation
import URnetworkSdk

/// What a picker is opened for.
struct ModelPickerTarget: Hashable {
    enum Use: Hashable {
        /// the person's own runs, by the type of task
        case personal
        /// the model of a program's entry agent, in the version that is edited
        case program(id: String, version: String)
        /// one model for the caller, which nothing is saved for
        case choice
    }

    var use = Use.personal
    /// the type it opens on, "" for the last one the person chose
    var task = ""
    /// the model there is now, "" for none
    var pick = ""
}

struct ModelPickerScreen: SidecarScreenValue {
    /// How much finished work a model gives for its money and time.
    struct Tag {
        /// an SdkSidecarModelTag*
        var stateId = ""
        var text = ""
        /// the one line about it, "" for none
        var detail = ""
        var measured = ""
    }

    /// The file of a model of this device.
    struct File {
        /// an SdkSidecarModelFile*
        let stateId: String
        let byteCount: Int64
        /// nil while the size isn't known
        let percent: Int?
        let errorId: String
        let memoryByteCount: Int64
        let tokensPerSecond: Int64
        let rateDevice: String
    }

    /// A harness left open, which takes a whole task.
    struct Session {
        /// opens its review, "" while it can't take one
        let offerId: String
        /// an SdkSidecarModelSession*
        let stateId: String
        let harness: String
        let device: String
        let effort: String
        let permission: String
        let path: String
    }

    /// The lowest offer among the verified sellers of a model.
    struct Sellers {
        let count: Int
        let inputNanoUsd: Int64
        let outputNanoUsd: Int64
    }

    struct Row: SidecarRow {
        let id: String
        let version: Int64
        /// the row as it is shown, which a pick names
        let revision: String
        /// an SdkSidecarModelGroup*
        let groupId: String
        /// an SdkSidecarModelTier*, the lower one of a pair, "" for not said
        let tierId: String
        let name: String
        /// the catalog's name of each model the row stands for
        let fullNames: [String]
        let price: String
        let privacy: String
        let holder: String
        let isLabelSigned: Bool
        let inputNanoUsd: Int64
        let outputNanoUsd: Int64
        let isLocal: Bool
        let isFree: Bool
        /// an SdkSidecarModelWhy*, "" for a row that is not recommended
        let whyId: String
        let isPicked: Bool
        let efforts: [String]
        let tag: Tag
        let isTagOpen: Bool
        let canPick: Bool
        /// why not, and an SdkSidecarModelFix* for what helps
        let reason: String
        let fixId: String
        /// who runs it, or the key of the person's that it is on
        var providerId = ""
        let file: File?
        let session: Session?
        /// several verified sellers serve it, and any of them may
        let canUseAnySeller: Bool
        let isAnySeller: Bool
        let sellers: Sellers?
    }

    /// A model of a combination, with what the person is told of the company
    /// that runs it.
    struct Member {
        let name: String
        /// the catalog's, to copy, "" for a session
        let fullName: String
        let providerName: String
        let label: String
        let isLabelSigned: Bool
        let disclosure: String
        /// "strong", "weak" or ""
        let harnessId: String
        let isHarnessMeasured: Bool
        let harnessMeasuredOn: String
        var tierId = ""
    }

    /// The question of a pick, whose companies the person is told of first.
    struct Review {
        let key: String
        /// what the answer names
        let revision: String
        /// it changed while it was shown
        let isChanged: Bool
        let name: String
        let price: String
        let privacy: String
        let tierId: String
        let members: [Member]
    }

    /// A combination's tag for one type of task, beside this device's model.
    struct Cell: Identifiable {
        let taskId: String
        let shown: KitBody
        /// it is no choice for the type
        let isAbsent: Bool
        let tag: Tag?
        let ownName: String
        let ownTag: Tag?

        var id: String { taskId }
    }

    struct Figures {
        /// of its tasks, 0 to 1
        let success: Double
        let nanoUsdPerTask: Int64
        let minutesPerTask: Double
    }

    /// The same model at another provider, which calls may go to.
    struct Alternate: Identifiable {
        let id: String
        let name: String
        let fullNames: [String]
        let providerName: String
        let tierId: String
        let price: String
        let disclosure: String
        let isOn: Bool
    }

    /// T48.
    struct Combination {
        let row: Row
        let members: [Member]
        let cells: [Cell]
        /// for the type shown, nil without any
        let figures: Figures?
        let reference: Figures?
        let source: String
        let priceDate: String
        let alternates: [Alternate]
    }

    /// Where tags come from.
    struct Source: Identifiable {
        let source: String
        let priceDate: String
        /// an address of ur.io; any other is only shown
        let canOpen: Bool

        var id: String { source + "\n" + priceDate }
    }

    struct Search: Identifiable {
        let id: String
        let providerName: String
        let tierId: String
        let usdPerSearch: String
        let disclosure: String
    }

    var version: Int64 = 0
    var shown = KitShown.loading
    /// an SdkSidecarModelTask*
    var taskId = ""
    var showsAll = false
    var query = ""
    /// what the tags compare with
    var baseline = ""
    /// Why this device runs no model itself, "" where it can.
    var localNoneId = ""
    var recommended: [Row] = []
    var rows = SidecarRows<Row>()
    /// the rows that Show all would add
    var hiddenCount = 0
    var searches: [Search] = []
    var sources: [Source] = []
    var canConnectGoogle = false
    /// of a person who has no model: it stands in the list's place
    var none: ModelNone?
    /// how many tiers are off, whose models are not in the list
    var tiersOffCount = 0
    /// the settings don't read, so no model may run
    var isUnreadable = false
    var review: Review?
    var combination: Combination?
    /// a program's pick was saved, or the caller's model chosen
    var isSaved = false
    var chosen = ""
    var errorActId = ""
    var errorId = ""

    /// The page has nothing left to ask.
    var isDone: Bool { isSaved || !chosen.isEmpty }

    /// A line for where the sidecar can't run stands for the whole page.
    var isRunning: Bool { shown.body != .unavailable }
}

final class ModelPickerController: SidecarScreenController {
    private let picker: SdkSidecarModelPickerViewController
    private let isPersonal: Bool

    init?(_ source: SidecarSource, target: ModelPickerTarget) {
        var use = SdkSidecarModelUsePersonal
        var programId = ""
        var programVersion = ""
        switch target.use {
        case .personal:
            break
        case .program(let id, let version):
            use = SdkSidecarModelUseProgram
            programId = id
            programVersion = version
        case .choice:
            use = SdkSidecarModelUseChoice
        }
        isPersonal = target.use == .personal
        let task = target.task.isEmpty && isPersonal ? ModelLastTask.id : target.task
        guard let picker = source.sidecar.openModelPickerViewController(
            source.api, use: use, task: task, programId: programId, programVersion: programVersion, pick: target.pick
        ) else { return nil }
        self.picker = picker
    }

    func listen(_ changed: @escaping () -> Void) -> () -> Void {
        let sub = picker.add(ModelPickerChanges(changed))
        return { sub?.close() }
    }

    func start() { picker.start() }
    func stop() { picker.stop() }
    func close() { picker.close() }

    func read(after held: ModelPickerScreen?) -> ModelPickerScreen? {
        sidecarRead(after: held, from: ModelPickerScreen(), since: picker.getSnapshotSince) { next, snapshot in
            next.version = snapshot.version
            next.shown = KitShown(snapshot.read)
            next.taskId = snapshot.task
            next.showsAll = snapshot.showAll
            next.query = snapshot.query
            next.baseline = snapshot.baseline
            next.localNoneId = snapshot.localNoneId
            next.recommended = sidecarValues(
                snapshot.recommended?.len(), { snapshot.recommended?.get($0) }, ModelPickerScreen.Row.init
            )
            next.hiddenCount = snapshot.hiddenCount
            next.searches = sidecarValues(snapshot.search?.len(), { snapshot.search?.get($0) }) {
                .init(
                    id: $0.key, providerName: $0.providerName, tierId: $0.tierId, usdPerSearch: $0.usdPerSearch,
                    disclosure: $0.disclosure
                )
            }
            next.sources = sidecarValues(snapshot.sources?.len(), { snapshot.sources?.get($0) }) {
                .init(source: $0.source, priceDate: $0.priceDate, canOpen: $0.opens)
            }
            next.canConnectGoogle = snapshot.canConnectGoogle
            next.none = snapshot.noModel.map(ModelNone.init)
            next.tiersOffCount = Int(snapshot.tiersOffCount)
            next.isUnreadable = snapshot.settingsUnreadable
            next.review = snapshot.confirm.map {
                .init(
                    key: $0.key, revision: $0.revision, isChanged: $0.changed, name: $0.name, price: $0.price,
                    privacy: $0.privacy, tierId: $0.tierId, members: ModelPickerScreen.members($0.members)
                )
            }
            next.combination = snapshot.combination.flatMap(ModelPickerScreen.Combination.init)
            next.isSaved = snapshot.saved
            next.chosen = snapshot.chosen
            next.errorActId = snapshot.errorAct
            next.errorId = snapshot.errorId
            return next.rows.apply(snapshot.list) { snapshot.rows?.get($0).map(ModelPickerScreen.Row.init) }
        }
    }

    // MARK: what the person does. Each returns at once

    func refresh() { picker.refresh() }
    func setTask(_ taskId: String) {
        if isPersonal {
            ModelLastTask.id = taskId
        }
        picker.setTask(taskId)
    }
    func setShowsAll(_ showsAll: Bool) { picker.setShowAll(showsAll) }
    func setQuery(_ query: String) { picker.setQuery(query) }
    func loadOlder() { picker.loadOlder() }
    /// Shows the one line of a row's tag, or hides it.
    func toggleDetail(_ row: ModelPickerScreen.Row) { picker.toggleDetail(row.id) }
    func openCombination(_ row: ModelPickerScreen.Row) { picker.openCombination(row.id) }
    func closeCombination() { picker.closeCombination() }
    func pick(_ row: ModelPickerScreen.Row) { picker.pick(row.id, revision: row.revision) }
    func confirmPick(_ review: ModelPickerScreen.Review) { picker.confirmPick(review.revision) }
    func cancelPick() { picker.cancelPick() }
    func setAnySeller(_ row: ModelPickerScreen.Row, isOn: Bool) { picker.setAnySeller(row.id, anySeller: isOn) }
    func setAlternate(_ alternate: ModelPickerScreen.Alternate, isOn: Bool) { picker.setAlternate(alternate.id, on: isOn) }
    func download(_ row: ModelPickerScreen.Row) { picker.download(row.id) }
    func download(_ way: ModelNone.Way) { picker.download(way.modelId) }
    func remove(_ row: ModelPickerScreen.Row) { picker.remove(row.id) }
    func clearError() { picker.clearError() }
}

/// The type of task the person last chose on this device, which their own
/// picker opens on. A model, a program or a prompt never belongs here.
private enum ModelLastTask {
    private static let key = "sidecar.models.task"

    static var id: String {
        get { UserDefaults.standard.string(forKey: key) ?? "" }
        set { UserDefaults.standard.set(newValue, forKey: key) }
    }
}

/// The controller's listener, on an sdk thread.
private final class ModelPickerChanges: NSObject, SdkSidecarModelPickerViewListenerProtocol {
    private let changed: () -> Void

    init(_ changed: @escaping () -> Void) {
        self.changed = changed
    }

    func modelPickerViewChanged() {
        changed()
    }
}

private extension ModelPickerScreen {
    static func members(_ list: SdkSidecarModelMemberList?) -> [Member] {
        sidecarValues(list?.len(), { list?.get($0) }) {
            .init(
                name: $0.name, fullName: $0.fullName, providerName: $0.providerName, label: $0.label,
                isLabelSigned: $0.labelSigned, disclosure: $0.disclosure, harnessId: $0.harness,
                isHarnessMeasured: $0.harnessMeasured, harnessMeasuredOn: $0.harnessMeasuredOn, tierId: $0.tierId
            )
        }
    }
}

private extension ModelPickerScreen.Tag {
    init(_ tag: SdkSidecarModelTag?) {
        guard let tag else {
            self.init()
            return
        }
        self.init(stateId: tag.state, text: tag.text, detail: tag.detail, measured: tag.measured)
    }
}

private extension ModelPickerScreen.Figures {
    init(_ figures: SdkSidecarModelFigures) {
        self.init(
            success: figures.success, nanoUsdPerTask: figures.nanoUsdPerTask, minutesPerTask: figures.minutesPerTask
        )
    }
}

private extension ModelPickerScreen.Row {
    init(_ row: SdkSidecarModelRow) {
        self.init(
            id: row.key,
            version: row.version,
            revision: row.revision,
            groupId: row.group,
            tierId: row.tierId,
            name: row.name,
            fullNames: row.fullNames.map(sidecarStrings) ?? [],
            price: row.price,
            privacy: row.privacy,
            holder: row.holder,
            isLabelSigned: row.labelSigned,
            inputNanoUsd: row.inputNanoUsdPerMillion,
            outputNanoUsd: row.outputNanoUsdPerMillion,
            isLocal: row.local,
            isFree: row.free,
            whyId: row.whyId,
            isPicked: row.picked,
            efforts: row.efforts.map(sidecarStrings) ?? [],
            tag: .init(row.tag),
            isTagOpen: row.tagOpen,
            canPick: row.canPick,
            reason: row.reason,
            fixId: row.fix,
            providerId: row.provider,
            file: row.onDevice.map {
                .init(
                    stateId: $0.state, byteCount: $0.byteCount, percent: $0.percent < 0 ? nil : $0.percent,
                    errorId: $0.errorId, memoryByteCount: $0.minMemoryByteCount, tokensPerSecond: $0.tokensPerSecond,
                    rateDevice: $0.rateDevice
                )
            },
            session: row.session.map {
                .init(
                    offerId: $0.offerId, stateId: $0.state, harness: $0.harness, device: $0.device, effort: $0.effort,
                    permission: $0.permission, path: $0.path
                )
            },
            canUseAnySeller: row.sellerEligible,
            isAnySeller: row.anySeller,
            sellers: row.sellers.map {
                .init(
                    count: $0.count, inputNanoUsd: $0.fromInputNanoUsdPerMillion,
                    outputNanoUsd: $0.fromOutputNanoUsdPerMillion
                )
            }
        )
    }
}

private extension ModelPickerScreen.Combination {
    init?(_ combination: SdkSidecarModelCombination) {
        guard let row = combination.row else { return nil }
        self.init(
            row: .init(row),
            members: ModelPickerScreen.members(combination.members),
            cells: sidecarValues(combination.cells?.len(), { combination.cells?.get($0) }) {
                .init(
                    taskId: $0.task, shown: KitBody(readState: $0.state), isAbsent: $0.absent,
                    tag: $0.tag.map(ModelPickerScreen.Tag.init), ownName: $0.ownName,
                    ownTag: $0.ownTag.map(ModelPickerScreen.Tag.init)
                )
            },
            figures: combination.figures.map(ModelPickerScreen.Figures.init),
            reference: combination.reference.map(ModelPickerScreen.Figures.init),
            source: combination.source,
            priceDate: combination.priceDate,
            alternates: sidecarValues(combination.alternates?.len(), { combination.alternates?.get($0) }) {
                .init(
                    id: $0.key, name: $0.name, fullNames: $0.fullNames.map(sidecarStrings) ?? [],
                    providerName: $0.providerName, tierId: $0.tierId, price: $0.price, disclosure: $0.disclosure,
                    isOn: $0.on
                )
            }
        )
    }
}
