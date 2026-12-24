//
//  BotScheduleController.swift
//  URnetwork
//
//  A program's schedule (DESIGN-UI T18), new or as it is: the form, and all of
//  what its approval will allow, as the sdk's controller has them.
//

import Foundation
import URnetworkSdk

/// When a schedule runs, in its own zone.
struct BotScheduleTime {
    /// an SdkSidecarSchedule* value, "" for a time the controls can't show
    let everyId: String
    let hour: Int
    let minute: Int
    /// of mon to sun
    let days: [String]
    /// "2026-12-31", "" for none yet
    let date: String
    let hours: Int
    let hasDue: Bool
    let dueHour: Int
    let dueMinute: Int
    let dueMinutes: Int
    let zone: String

    init(_ form: SdkSidecarProgramScheduleForm, zone: String? = nil) {
        everyId = form.every
        hour = form.hour
        minute = form.minute
        days = form.days.map(sidecarStrings) ?? []
        date = form.date
        hours = form.hours
        hasDue = form.hasDue
        dueHour = form.dueHour
        dueMinute = form.dueMinute
        dueMinutes = form.dueMinutes
        self.zone = zone ?? botField(form, "zone")
    }
}

struct BotScheduleScreen: SidecarScreenValue {
    struct Runner: Identifiable {
        let id: String
        let name: String
        /// an SdkSidecarRunner* value: why it can't
        let unfitId: String

        var isFit: Bool { unfitId == SdkSidecarRunnerFits }
    }

    /// What a run may use and reach.
    struct Reach {
        let tools: [String]
        let recipients: [String]
        let domains: [String]
        let sites: [String]

        /// the names of an SdkSidecarScheduleReach* kind
        func names(_ kindId: String) -> [String] {
            switch kindId {
            case SdkSidecarScheduleReachTool: return tools
            case SdkSidecarScheduleReachRecipient: return recipients
            case SdkSidecarScheduleReachDomain: return domains
            default: return sites
            }
        }
    }

    /// A branch a run may finish.
    struct Finish: Identifiable {
        var id = ""
        var repository = ""
        var branch = ""
        var target = ""
        var remote = "origin"
        var destination = ""
        /// an SdkSidecarFinish* value
        var practiceId = SdkSidecarFinishPullRequest
    }

    struct Form {
        let time: BotScheduleTime
        let runnerId: String
        let runners: [Runner]
        let catchUpMinutes: Int64
        let pauseMinutes: Int64
        let reach: Reach
        let allowsFinish: Bool
        let finishes: [Finish]
        let runBudget: String
        let monthBudget: String
        /// what it reaches and costs now could not be read
        let isReachUnread: Bool
        /// SdkSidecarSchedule* values: what it still needs
        let problemIds: [String]
        // the lengths of time that are offered: hours, then minutes
        let hourChoices: [Int64]
        let dueChoices: [Int64]
        let catchUpChoices: [Int64]
        let pauseChoices: [Int64]
    }

    /// An agent, the model it runs on, and who reviews it at what price.
    struct Agent: Identifiable {
        let name: String
        let model: String
        let label: String
        let reviewer: BotProgramScreen.Reviewer

        var id: String { name }
    }

    /// A calendar or a connection a run may use.
    struct Link {
        let label: String
        let link: String
        let target: String
        let methods: [String]
    }

    struct Template {
        let name: String
        let release: String
        let repository: String
        let prefix: String
        let files: [String]
        /// "" for no drafts
        let draftModel: String
        let draftLabel: String
        let draftNanoUsd: Int64
    }

    /// Waiting for a cheaper time.
    struct Cheapest {
        let isOn: Bool
        let seconds: Int64
        let savesNanoUsd: Int64
    }

    /// The schedule as it will be approved, held in the sdk to what was asked.
    struct Terms {
        /// it allows less than now
        let isNarrower: Bool
        /// what it allows that isn't allowed now, in the core's words
        let widens: [String]
        let agents: [Agent]
        let time: BotScheduleTime?
        let runnerName: String
        let catchUpMinutes: Int64
        let pauseMinutes: Int64
        let reach: Reach
        let links: [Link]
        let finishes: [Finish]
        let runBudgetNanoUsd: Int64
        let monthBudgetNanoUsd: Int64
        /// nil where no time is cheaper
        let cheapest: Cheapest?
        let template: Template?
    }

    var version: Int64 = 0
    var shown = KitShown.loading
    var form: Form?
    /// the kind of the last name or branch typed that was not one, "" for none
    var badEntryId = ""
    var review = BotReview()
    var terms: Terms?
}

final class BotScheduleController: SidecarScreenController {
    private let schedule: SdkSidecarProgramScheduleViewController

    init?(_ source: SidecarSource, programId: String) {
        guard let schedule = source.sidecar.openProgramScheduleViewController(source.api, programId: programId) else {
            return nil
        }
        schedule.setDefaultZone(TimeZone.current.identifier)
        self.schedule = schedule
    }

    func listen(_ changed: @escaping () -> Void) -> () -> Void {
        let sub = schedule.add(BotScheduleChanges(changed))
        return { sub?.close() }
    }

    func start() { schedule.start() }
    func stop() { schedule.stop() }
    func close() { schedule.close() }

    func read(after held: BotScheduleScreen?) -> BotScheduleScreen? {
        guard let snapshot = schedule.getSnapshot() else { return nil }
        return BotScheduleScreen(
            version: snapshot.version,
            shown: KitShown(snapshot.read),
            form: snapshot.form.map(BotScheduleScreen.Form.init),
            badEntryId: snapshot.badEntry,
            review: BotReview(snapshot.review),
            terms: snapshot.terms.map(BotScheduleScreen.Terms.init)
        )
    }

    // MARK: what the person does. Each returns at once

    func retry() { schedule.refresh() }
    func setEvery(_ everyId: String) { schedule.setEvery(everyId) }
    func setTime(hour: Int, minute: Int) { schedule.setTime(hour, minute: minute) }
    func setDay(_ dayId: String, _ isOn: Bool) { schedule.setDay(dayId, on: isOn) }
    func setDate(_ day: String) { schedule.setDate(day) }
    func setHours(_ hours: Int) { schedule.setHours(hours) }
    func setHasDue(_ hasDue: Bool) { schedule.setHasDue(hasDue) }
    func setDueTime(hour: Int, minute: Int) { schedule.setDueTime(hour, minute: minute) }
    func setDueMinutes(_ minutes: Int) { schedule.setDueMinutes(minutes) }
    func setRunner(_ runner: BotScheduleScreen.Runner) { schedule.setRunner(runner.id) }
    func setCatchUp(minutes: Int64) { schedule.setCatchUpMinutes(minutes) }
    func setPause(minutes: Int64) { schedule.setPauseMinutes(minutes) }
    func addReach(_ kindId: String, _ name: String) { schedule.addReach(kindId, name: name) }
    func removeReach(_ kindId: String, _ name: String) { schedule.removeReach(kindId, name: name) }
    func setAllowsFinish(_ allows: Bool) { schedule.setAllowsFinish(allows) }
    func add(_ finish: BotScheduleScreen.Finish) {
        schedule.addFinish(
            finish.repository, branch: finish.branch, target: finish.target, remote: finish.remote,
            destination: finish.destination, practice: finish.practiceId
        )
    }
    func remove(_ finish: BotScheduleScreen.Finish) { schedule.removeFinish(finish.id) }
    /// In USD, as typed.
    func setRunBudget(_ usd: String) { schedule.setRunBudget(usd) }
    func setMonthBudget(_ usd: String) { schedule.setMonthBudget(usd) }

    func review() { schedule.review() }
    func setCheapest(_ review: BotReview, _ isCheapest: Bool) {
        schedule.setCheapest(review.version, cheapest: isCheapest)
    }
    func accept(_ review: BotReview, _ ask: BotReview.Ask, _ isAccepted: Bool) {
        schedule.accept(review.version, key: ask.id, accepted: isAccepted)
    }
    func act(_ reviewVersion: Int64) { schedule.act(reviewVersion) }
    /// To the form, which stands.
    func back() { schedule.back() }
}

private final class BotScheduleChanges: NSObject, SdkSidecarProgramScheduleListenerProtocol {
    private let changed: () -> Void

    init(_ changed: @escaping () -> Void) {
        self.changed = changed
    }

    func programScheduleChanged() {
        changed()
    }
}

// MARK: the sdk's values as this app's

/// A field whose name NSObject has too, `zone` and `release`: Swift sees only
/// NSObject's, so the sdk's is read by its key. The sdk's next names are
/// `timeZone` and `version`, and nothing but a crash tells that these keys are
/// gone: this goes with them.
private func botField(_ object: NSObject, _ key: String) -> String {
    object.value(forKey: key) as? String ?? ""
}

func botNumbers(_ list: SdkInt64List?) -> [Int64] {
    guard let list else { return [] }
    return (0..<list.len()).map { list.get($0) }
}

private func botFinishes(_ list: SdkSidecarProgramFinishList?) -> [BotScheduleScreen.Finish] {
    sidecarValues(list?.len(), { list?.get($0) }) {
        .init(
            id: $0.key, repository: $0.repository, branch: $0.branch, target: $0.target, remote: $0.remote,
            destination: $0.destination, practiceId: $0.practice
        )
    }
}

private extension BotScheduleScreen.Form {
    init(_ form: SdkSidecarProgramScheduleForm) {
        self.init(
            time: BotScheduleTime(form),
            runnerId: form.runner,
            runners: sidecarValues(form.runners?.len(), { form.runners?.get($0) }) {
                .init(id: $0.key, name: $0.name, unfitId: $0.unfit)
            },
            catchUpMinutes: form.catchUpMinutes,
            pauseMinutes: form.pauseMinutes,
            reach: .init(
                tools: form.tools.map(sidecarStrings) ?? [], recipients: form.recipients.map(sidecarStrings) ?? [],
                domains: form.domains.map(sidecarStrings) ?? [], sites: form.sites.map(sidecarStrings) ?? []
            ),
            allowsFinish: form.allowsFinish,
            finishes: botFinishes(form.finishes),
            runBudget: form.runBudget,
            monthBudget: form.monthBudget,
            isReachUnread: form.reachUnread,
            problemIds: form.problems.map(sidecarStrings) ?? [],
            hourChoices: botNumbers(form.hourChoices),
            dueChoices: botNumbers(form.dueChoices),
            catchUpChoices: botNumbers(form.catchUpChoices),
            pauseChoices: botNumbers(form.pauseChoices)
        )
    }
}

private extension BotScheduleScreen.Terms {
    init(_ terms: SdkSidecarProgramScheduleTerms) {
        let links = [terms.calendars, terms.connections].flatMap { list in
            sidecarValues(list?.len(), { list?.get($0) }) {
                BotScheduleScreen.Link(
                    label: $0.label, link: $0.link, target: $0.target, methods: $0.methods.map(sidecarStrings) ?? []
                )
            }
        }
        self.init(
            isNarrower: terms.narrows,
            widens: terms.widens.map(sidecarStrings) ?? [],
            agents: sidecarValues(terms.agents?.len(), { terms.agents?.get($0) }) {
                .init(name: $0.name, model: $0.model, label: $0.label, reviewer: .init($0))
            },
            time: terms.when.map { BotScheduleTime($0, zone: botField(terms, "zone")) },
            runnerName: terms.runnerName,
            catchUpMinutes: terms.catchUpMinutes,
            pauseMinutes: terms.pauseMinutes,
            reach: .init(
                tools: terms.tools.map(sidecarStrings) ?? [], recipients: terms.recipients.map(sidecarStrings) ?? [],
                domains: terms.domains.map(sidecarStrings) ?? [], sites: terms.sites.map(sidecarStrings) ?? []
            ),
            links: links,
            finishes: botFinishes(terms.finishes),
            runBudgetNanoUsd: terms.runBudgetNanoUsd,
            monthBudgetNanoUsd: terms.monthBudgetNanoUsd,
            cheapest: terms.hasCheapest ? .init(
                isOn: terms.cheapest, seconds: terms.cheapestSeconds, savesNanoUsd: terms.cheapestSavesNanoUsd
            ) : nil,
            template: terms.template.map {
                .init(
                    name: $0.id_, release: botField($0, "release"), repository: $0.repository, prefix: $0.prefix,
                    files: $0.files.map(sidecarStrings) ?? [], draftModel: $0.draftModel, draftLabel: $0.draftLabel,
                    draftNanoUsd: $0.draftNanoUsd
                )
            }
        )
    }
}
