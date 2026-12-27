//
//  BotSkillValues.swift
//  URnetwork
//
//  A skill of this release, and one the person imported, as the sdk has them
//  (DESIGN-UI T54 to T59). All but the release's own words are someone else's.
//

import Foundation
import URnetworkSdk

/// A name with a text.
struct BotSkillFact {
    let name: String
    let text: String
}

struct BotSkillLicence {
    /// "." for the whole source
    let folder: String
    let licence: String
    let attribution: String
    let notice: String
    /// what it was before an update, "" for no change
    let before: String
}

/// A skill of the release.
struct BotSkill: Identifiable {
    let id: String
    let name: String
    let summary: String
    let detail: String
    let repository: String
    let commit: String
    let date: String
    let commands: [BotSkillFact]
    let sites: [String]
    let licences: [BotSkillLicence]
    let pricePerHourNanoUsd: Int64
    let isImported: Bool
    let hasUpdate: Bool
}

/// What an import runs with.
struct BotSkillRuns {
    let source: String
    let ref: String
    let commit: String
    let harness: String
    let model: String
    let size: String
    let egress: String
    let hosts: [String]
    let variables: [BotSkillFact]
    let repository: String
    let idleStopMinutes: Int
    /// how long its setup may take
    let setupMinutes: Int
    let monthNanoUsd: Int64
    let licences: [BotSkillLicence]
    let isFeatured: Bool
}

/// Who runs its machine, what that provider could see, and what the machine
/// and the model cost.
struct BotSkillOffer {
    let provider: String
    let label: String
    let pricePerHourNanoUsd: Int64
    let model: String
    let inputNanoUsd: Int64
    let outputNanoUsd: Int64
    let cachedNanoUsd: Int64
}

/// A skill, a command, a hook, a server or a setup step of a source.
struct BotSkillItem: Identifiable {
    let id: String
    let name: String
    let folder: String
    let isOn: Bool
    let isBlocked: Bool
    let reason: String
    /// turning it on turns another of its name off
    let isSwap: Bool
}

struct BotSkillItemGroup: Identifiable {
    /// the source's word for them
    let id: String
    let items: [BotSkillItem]
}

/// All that an import would be.
struct BotSkillPreview {
    let runs: BotSkillRuns
    let offer: BotSkillOffer
    /// what runs by itself first
    let groups: [BotSkillItemGroup]
    let itemCount: Int
    let setupSites: [BotSkillFact]
    let notices: [String]
    let reach: DisclosureText?
}

/// Why a skill was taken back.
struct BotSkillWarning {
    let reason: String
    let advice: String
    let date: String
    let commit: String
}

/// A pull request that an import proposes, whole.
struct BotSkillPull {
    let repository: String
    let target: String
    let branch: String
    let base: String
    let head: String
    let title: String
    let body: String
    let commits: [BotSkillFact]
    let files: [String]
}

/// One the person imported.
struct BotSkillImport: Identifiable {
    struct Branch: Identifiable {
        let id: String
        let pull: BotSkillPull
    }

    /// What it sent to a site, or tried to.
    struct Usage {
        let host: String
        let byteCount: Int64
        let isDenied: Bool
    }

    let id: String
    let name: String
    /// an SdkSidecarSkillPhase* value
    let phaseId: String
    let runs: BotSkillRuns?
    let spentNanoUsd: Int64
    /// 0 where the core doesn't say
    let limitNanoUsd: Int64
    let pricePerHourNanoUsd: Int64
    let commands: [BotSkillFact]
    let branches: [Branch]
    let usage: [Usage]
    let setupStep: String
    let log: String
    let warning: BotSkillWarning?
    let hasUpdate: Bool
    let canTalk: Bool
    let canStop: Bool
    let canRetry: Bool
    let canRaise: Bool
}

// MARK: the sdk's values as this app's

extension BotSkillFact {
    static func all(_ list: SdkSidecarSkillFactList?) -> [BotSkillFact] {
        sidecarValues(list?.len(), { list?.get($0) }) { BotSkillFact(name: $0.name, text: $0.text) }
    }
}

extension BotSkillLicence {
    static func all(_ list: SdkSidecarSkillLicenceList?) -> [BotSkillLicence] {
        sidecarValues(list?.len(), { list?.get($0) }) {
            BotSkillLicence(
                folder: $0.folder, licence: $0.licence, attribution: $0.attribution, notice: $0.notice,
                before: $0.before
            )
        }
    }
}

extension BotSkill {
    init(_ skill: SdkSidecarSkill) {
        self.init(
            id: skill.key,
            name: skill.name,
            summary: skill.summary,
            detail: skill.detail,
            repository: skill.repository,
            commit: skill.commit,
            date: skill.date,
            commands: BotSkillFact.all(skill.commands),
            sites: skill.sites.map(sidecarStrings) ?? [],
            licences: BotSkillLicence.all(skill.licences),
            pricePerHourNanoUsd: skill.pricePerHourNanoUsd,
            isImported: skill.isImported,
            hasUpdate: skill.hasUpdate
        )
    }
}

extension BotSkillRuns {
    init(_ values: SdkSidecarSkillValues) {
        self.init(
            source: values.source,
            ref: values.ref,
            commit: values.commit,
            harness: values.harness,
            model: values.model,
            size: values.size,
            egress: values.egress,
            hosts: values.runtimeHosts.map(sidecarStrings) ?? [],
            variables: BotSkillFact.all(values.env),
            repository: values.repository,
            idleStopMinutes: values.idleStopMinutes,
            setupMinutes: values.setupMinutes,
            monthNanoUsd: values.budgetMonthNanoUsd,
            licences: BotSkillLicence.all(values.licences),
            isFeatured: values.isFeatured
        )
    }
}

extension BotSkillPreview {
    init?(_ preview: SdkSidecarSkillPreview) {
        guard let values = preview.values, let offer = preview.offer else { return nil }
        self.init(
            runs: BotSkillRuns(values),
            offer: BotSkillOffer(
                provider: offer.provider, label: offer.label, pricePerHourNanoUsd: offer.pricePerHourNanoUsd,
                model: offer.model, inputNanoUsd: offer.inputNanoUsdPerMillion,
                outputNanoUsd: offer.outputNanoUsdPerMillion, cachedNanoUsd: offer.cachedInputNanoUsdPerMillion
            ),
            groups: sidecarValues(preview.groups?.len(), { preview.groups?.get($0) }) { group in
                BotSkillItemGroup(
                    id: group.kind,
                    items: sidecarValues(group.items?.len(), { group.items?.get($0) }) {
                        BotSkillItem(
                            id: $0.key, name: $0.name, folder: $0.folder, isOn: $0.enabled, isBlocked: $0.blocked,
                            reason: $0.reason, isSwap: !$0.swapKey.isEmpty
                        )
                    }
                )
            },
            itemCount: preview.itemCount,
            setupSites: BotSkillFact.all(preview.setupSites),
            notices: preview.notices.map(sidecarStrings) ?? [],
            reach: preview.reach.map(DisclosureText.init)
        )
    }
}

extension BotSkillWarning {
    init(_ warning: SdkSidecarSkillWarning) {
        self.init(reason: warning.reason, advice: warning.advice, date: warning.date, commit: warning.commit)
    }
}

extension BotSkillPull {
    init(_ pull: SdkSidecarSkillPull) {
        self.init(
            repository: pull.repository, target: pull.target, branch: pull.branch, base: pull.base, head: pull.head,
            title: pull.title, body: pull.body, commits: BotSkillFact.all(pull.commits),
            files: pull.files.map(sidecarStrings) ?? []
        )
    }
}

extension BotSkillImport {
    init(_ item: SdkSidecarSkillImport) {
        self.init(
            id: item.key,
            name: item.name,
            phaseId: item.phase,
            runs: item.values.map(BotSkillRuns.init),
            spentNanoUsd: item.spentNanoUsd,
            limitNanoUsd: item.limitNanoUsd,
            pricePerHourNanoUsd: item.pricePerHourNanoUsd,
            commands: BotSkillFact.all(item.commands),
            branches: sidecarValues(item.branches?.len(), { item.branches?.get($0) }) { $0 }.compactMap { branch in
                branch.pull.map { Branch(id: branch.key, pull: BotSkillPull($0)) }
            },
            usage: sidecarValues(item.usage?.len(), { item.usage?.get($0) }) {
                Usage(host: $0.host, byteCount: $0.byteCount, isDenied: $0.denied)
            },
            setupStep: item.setupStep,
            log: item.log,
            warning: item.warning.map(BotSkillWarning.init),
            hasUpdate: item.hasUpdate,
            canTalk: item.canTalk,
            canStop: item.canStop,
            canRetry: item.canRetry,
            canRaise: item.canRaise
        )
    }
}
