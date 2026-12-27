//
//  BotArchiveController.swift
//  URnetwork
//
//  A program as a file (DESIGN-UI T15) or behind a link (T16): the whole of
//  it, or a smaller one that a model makes for a goal, and all of what leaves,
//  as the sdk's controller has them.
//

import Foundation
import URnetworkSdk

/// One line of a change; a fold counts the lines it stands for.
struct BotDiffLine {
    /// an SdkSidecarDiff* value
    let kindId: String
    let text: String
    let count: Int

    static func all(_ list: SdkSidecarDiffLineList) -> [BotDiffLine] {
        sidecarValues(list.len(), list.get) { BotDiffLine(kindId: $0.kind, text: $0.text, count: $0.count) }
    }
}

/// Whom a link is for. There is none for a link that isn't reviewed yet, nor for
/// a word that this version doesn't know: the page then says nothing of who can
/// open it, and makes no link.
enum BotShareAudience {
    /// the network's own members
    case team
    /// everyone with an account, in any network
    case anyone

    init?(_ id: String) {
        switch id {
        case SdkSidecarShareTeam: self = .team
        case SdkSidecarShareAnyone: self = .anyone
        default: return nil
        }
    }

    /// the sdk's word for it
    var id: String {
        switch self {
        case .team: return SdkSidecarShareTeam
        case .anyone: return SdkSidecarShareAnyone
        }
    }
}

struct BotArchiveScreen: SidecarScreenValue {
    /// The goal as it will be sent, and the model it goes to.
    struct EditorTerms {
        let goal: String
        let model: String
        let allowsHistory: Bool
    }

    /// A smaller program as a model wrote it. Its version goes with every
    /// decision on it.
    struct Proposal {
        struct Agent: Identifiable {
            let name: String
            let role: String
            let model: String
            let profile: String
            let instructions: String
            /// characters in them that draw nothing
            let hiddenCount: Int
            /// nil for one whose words are new or didn't change
            let diff: [BotDiffLine]?
            let isLeftOut: Bool
            let needsPlan: Bool
            let isPlanAccepted: Bool

            var id: String { name }
        }

        struct Citation: Identifiable {
            let id: String
            let agent: String
            let isIncluded: Bool
        }

        let version: Int64
        let name: String
        let about: String
        let goal: String
        let model: String
        let isUntrusted: Bool
        let agents: [Agent]
        let edges: [BotProgramScreen.Edge]
        let citations: [Citation]
        let canAccept: Bool
        let isAccepted: Bool
    }

    /// All of what leaves.
    struct Contents {
        struct Agent: Identifiable {
            let name: String
            let model: String

            var id: String { name }
        }

        struct Count: Identifiable {
            /// the core's own name of what is counted, or of a scan's rule
            let id: String
            let count: Int64
        }

        /// A file that no scan can read.
        struct Binary: Identifiable {
            let id: String
            let type: String
            let byteCount: Int64
            let isIncluded: Bool
        }

        struct Server: Identifiable {
            let id: String
            let name: String
            let isEnclave: Bool
        }

        let name: String
        let about: String
        let goal: String
        let agents: [Agent]
        let hasHistory: Bool
        let counts: [Count]
        let binary: [Binary]
        /// what the scans took out, by rule
        let removed: [Count]
        let removedCount: Int64
        let byteCount: Int64
        /// nil for a file, and for a link that this version can't say it of
        let audience: BotShareAudience?
        let link: String
        /// of a link, an SdkSidecarShare* value; "" for none
        let warningId: String
        let isUntilIndexer: Bool
        /// what is approved, in the core's words
        let lines: [String]
        let servers: [Server]
    }

    var version: Int64 = 0
    /// a smaller one for the goal, and not the whole program
    var isForGoal = false
    var goal = ""
    var allowsHistory = false
    /// of the model that makes the smaller one, and what that says
    var editor = BotReview()
    var editorTerms: EditorTerms?
    var proposal: Proposal?
    var isDeciding = false
    /// an SdkSidecarReviewProblem*
    var proposalProblemId = ""
    var hasHistory = false
    /// of an import: the person can say what it does, which anyone with the link
    /// reads. As it was typed
    var takesDescription = false
    var description = ""
    var isDescriptionTooLong = false
    /// whom a link is asked for, and those to pick from, the narrowest first. The
    /// sdk keeps both while a pick is reviewed again, and has neither once a review
    /// names one that isn't known. Whom a link is for is said by the contents alone
    var audience: BotShareAudience?
    var audiences: [BotShareAudience] = []
    /// of what leaves, and what does
    var review = BotReview()
    var contents: Contents?
    /// 0 before the file was written
    var writtenByteCount: Int64 = 0

    /// What to take can be chosen here. The sdk reviews the whole program as the
    /// page opens, so its choices stay over what leaves until that is sent. A
    /// smaller one goes step by step, and its goal is the first.
    var isChoosing: Bool {
        isForGoal
            ? editorTerms == nil && proposal == nil && contents == nil
            : !review.isPending && !review.isDone
    }

    /// Whom a link is for can be said here: the network allows more than its own
    /// members, and nothing was sent.
    var isChoosingAudience: Bool {
        audience != nil && 1 < audiences.count && !review.isPending && !review.isDone
    }

    /// The review as a link's page acts on it: none is made before the page can
    /// say whom it is for.
    var shareReview: BotReview {
        var review = review
        review.canAct = review.canAct && contents?.audience != nil
        return review
    }
}

final class BotArchiveController: SidecarScreenController {
    private let archive: SdkSidecarProgramArchiveViewController

    init?(_ source: SidecarSource, programId: String, isSharing: Bool) {
        let archive = isSharing
            ? source.sidecar.openProgramShareViewController(source.api, programId: programId)
            : source.sidecar.openProgramExportViewController(source.api, programId: programId)
        guard let archive else { return nil }
        self.archive = archive
    }

    func listen(_ changed: @escaping () -> Void) -> () -> Void {
        let sub = archive.add(BotArchiveChanges(changed))
        return { sub?.close() }
    }

    func start() { archive.start() }
    func stop() { archive.stop() }
    func close() { archive.close() }

    func read(after held: BotArchiveScreen?) -> BotArchiveScreen? {
        guard let snapshot = archive.getSnapshot() else { return nil }
        return BotArchiveScreen(
            version: snapshot.version,
            isForGoal: snapshot.forGoal,
            goal: snapshot.goal,
            allowsHistory: snapshot.allowHistory,
            editor: BotReview(snapshot.editor),
            editorTerms: snapshot.editorTerms.map {
                .init(goal: $0.goal, model: $0.model, allowsHistory: $0.allowHistory)
            },
            proposal: snapshot.proposal.map(BotArchiveScreen.Proposal.init),
            isDeciding: snapshot.deciding,
            proposalProblemId: snapshot.proposalProblem,
            hasHistory: snapshot.history,
            takesDescription: snapshot.takesDescription,
            description: snapshot.description,
            isDescriptionTooLong: 0 < snapshot.descriptionOverCount,
            audience: BotShareAudience(snapshot.audience),
            audiences: (snapshot.audiences.map(sidecarStrings) ?? []).compactMap(BotShareAudience.init),
            review: BotReview(snapshot.review),
            contents: snapshot.contents.map(BotArchiveScreen.Contents.init),
            writtenByteCount: snapshot.writtenByteCount
        )
    }

    // MARK: what the person does. Each returns at once

    /// Reads again what a review couldn't read.
    func retry() { archive.refresh() }
    func setForGoal(_ isForGoal: Bool) { archive.setForGoal(isForGoal) }
    func setGoal(_ goal: String) { archive.setGoal(goal) }
    func setAllowsHistory(_ allows: Bool) { archive.setAllowHistory(allows) }
    func setHistory(_ hasHistory: Bool) { archive.setHistory(hasHistory) }
    /// The review before is given up: the link's page shows these words.
    func setDescription(_ description: String) { archive.setDescription(description) }

    func reviewEditor() { archive.reviewEditor() }
    func acceptEditor(_ review: BotReview, _ ask: BotReview.Ask, _ isAccepted: Bool) {
        archive.acceptEditor(review.version, key: ask.id, accepted: isAccepted)
    }
    /// Sends the goal to the model.
    func propose(_ reviewVersion: Int64) { archive.propose(reviewVersion) }

    // on the proposal that was shown
    func edit(_ proposal: BotArchiveScreen.Proposal, agent: String, instructions: String) {
        archive.editProposal(proposal.version, agent: agent, instructions: instructions)
    }
    func acceptPlan(_ proposal: BotArchiveScreen.Proposal, agent: String, _ isAccepted: Bool) {
        archive.acceptPlan(proposal.version, agent: agent, accepted: isAccepted)
    }
    func accept(_ proposal: BotArchiveScreen.Proposal) { archive.acceptProposal(proposal.version) }
    func discard(_ proposal: BotArchiveScreen.Proposal) { archive.discardProposal(proposal.version) }
    func setCitation(_ proposal: BotArchiveScreen.Proposal, _ id: String, _ isIncluded: Bool) {
        archive.setCitation(proposal.version, key: id, included: isIncluded)
    }

    /// Whom the link is for. What leaves is reviewed again, for any account with
    /// no history in it.
    func setAudience(_ audience: BotShareAudience) { archive.setAudience(audience.id) }

    func review() { archive.review() }
    func setBinary(_ review: BotReview, _ id: String, _ isIncluded: Bool) {
        archive.setBinary(review.version, key: id, included: isIncluded)
    }
    /// Writes the file the review showed, where nothing stands yet.
    func export(_ reviewVersion: Int64, path: String) { archive.export(reviewVersion, path: path) }
    func share(_ reviewVersion: Int64) { archive.share(reviewVersion) }
    /// One step back: from what leaves to the proposal, or from the editor's
    /// review to the goal.
    func back() { archive.back() }
}

private final class BotArchiveChanges: NSObject, SdkSidecarProgramArchiveListenerProtocol {
    private let changed: () -> Void

    init(_ changed: @escaping () -> Void) {
        self.changed = changed
    }

    func programArchiveChanged() {
        changed()
    }
}

// MARK: the sdk's values as this app's

private extension BotArchiveScreen.Proposal {
    init(_ proposal: SdkSidecarProgramProposal) {
        self.init(
            version: proposal.version,
            name: proposal.name,
            about: proposal.description,
            goal: proposal.goal,
            model: proposal.model,
            isUntrusted: proposal.untrusted,
            agents: sidecarValues(proposal.agents?.len(), { proposal.agents?.get($0) }) {
                .init(
                    name: $0.name, role: $0.role, model: $0.model, profile: $0.profile, instructions: $0.instructions,
                    hiddenCount: $0.hiddenCount, diff: $0.diff.map(BotDiffLine.all), isLeftOut: $0.leftOut,
                    needsPlan: $0.needsPlan, isPlanAccepted: $0.planAccepted
                )
            },
            edges: sidecarValues(proposal.edges?.len(), { proposal.edges?.get($0) }) {
                .init(from: $0.from, to: $0.to, isLaunch: $0.launches)
            },
            citations: sidecarValues(proposal.citations?.len(), { proposal.citations?.get($0) }) {
                .init(id: $0.key, agent: $0.agent, isIncluded: $0.included)
            },
            canAccept: proposal.canAccept,
            isAccepted: proposal.accepted
        )
    }
}

private extension BotArchiveScreen.Contents {
    init(_ contents: SdkSidecarProgramContents) {
        func counts(_ list: SdkSidecarProgramCountList?) -> [Count] {
            sidecarValues(list?.len(), { list?.get($0) }) { Count(id: $0.id_, count: $0.count) }
        }
        self.init(
            name: contents.name,
            about: contents.description,
            goal: contents.goal,
            agents: sidecarValues(contents.agents?.len(), { contents.agents?.get($0) }) {
                .init(name: $0.name, model: $0.model)
            },
            hasHistory: contents.history,
            counts: counts(contents.counts),
            binary: sidecarValues(contents.binary?.len(), { contents.binary?.get($0) }) {
                .init(id: $0.key, type: $0.type, byteCount: $0.byteCount, isIncluded: $0.included)
            },
            removed: counts(contents.removed),
            removedCount: contents.removedCount,
            byteCount: contents.byteCount,
            audience: BotShareAudience(contents.audience),
            link: contents.link,
            warningId: contents.warning,
            isUntilIndexer: contents.untilIndexer,
            lines: contents.lines.map(sidecarStrings) ?? [],
            servers: sidecarValues(contents.servers?.len(), { contents.servers?.get($0) }) {
                .init(id: $0.key, name: $0.name, isEnclave: $0.enclave)
            }
        )
    }
}
