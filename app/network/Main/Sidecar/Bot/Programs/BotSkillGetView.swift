//
//  BotSkillGetView.swift
//  URnetwork
//
//  A skill of the release (DESIGN-UI T55), or one from a link, a file or a
//  copy (T56): where it comes from, then all that importing it means, whole,
//  then the import. Nothing is imported before that was shown.
//

import SwiftUI
import URnetworkSdk

struct BotSkillGetView: View {
    let of: BotSkillGetOf
    /// it is imported: its own page
    let onOpen: (_ importId: String) -> Void

    var body: some View {
        SidecarScreen(open: { BotSkillGetController($0, of: of) }) { screen, controller in
            BotSkillGetPage(screen: screen, of: of, controller: controller, onOpen: onOpen)
        }
    }
}

private struct BotSkillGetPage: View {
    @State private var isEditing = false

    let screen: BotSkillGetScreen?
    let of: BotSkillGetOf
    let controller: BotSkillGetController?
    let onOpen: (_ importId: String) -> Void

    private var review: BotReview { screen?.review ?? BotReview() }

    private var title: String {
        if let name = screen?.skill?.name {
            return name
        }
        switch of {
        case .featured: return sidecarText("skills_featured")
        case .link: return sidecarText("skills_link")
        case .copy: return String(localized: "Copy")
        case .file: return sidecarText("skills_import")
        }
    }

    var body: some View {
        KitScreen(title: title) {
            KitRead(
                shown: screen?.shown ?? .loading,
                words: .page(
                    empty: BotReviewWords.loadFailed, failed: BotReviewWords.loadFailed
                ),
                skeletonCount: 6,
                onRetry: { controller?.retry() }
            ) {
                if let screen {
                    if screen.isImported {
                        receipt(screen)
                    } else if screen.isNotYet {
                        if let skill = screen.skill {
                            BotSkillCard(skill: skill, hasPrice: false)
                        }
                    } else {
                        source(screen)
                    }
                }
            }
            .padding(.top, screen?.shown.body == .content ? 0 : KitSpace.gap(.block))
            KitRequestEnd()
        }
        .kitFoot(
            isShown: screen?.shown.body == .content,
            request: screen?.isImported == true || screen?.isNotYet == true ? nil : review.asked
        ) {
            if let screen, screen.isImported {
                KitButton(
                    action: KitAction(label: sidecarText("skills_open")) { onOpen(screen.receiptName) },
                    weight: .primary, isFullWidth: true
                )
            } else if screen?.isNotYet == true {
                BotNotYet()
            } else {
                BotReviewFoot(
                    review: review,
                    act: screen?.skill == nil ? sidecarText("skills_import") : sidecarText("skills_get"),
                    // values that are fixed have nothing to go back to
                    onChange: screen?.fields.isEmpty == false || screen?.canLink == true
                        ? { controller?.back() } : nil,
                    onReview: { controller?.review() },
                    onAct: { controller?.get($0) }
                )
            }
        }
    }

    private func receipt(_ screen: BotSkillGetScreen) -> some View {
        let phase = BotSkillWords.phase(screen.receiptPhaseId)
        return KitSection {
            KitGroup {
                KitRow(
                    title: phase,
                    supporting: screen.receiptPhaseId == SdkSidecarSkillPhaseApproval
                        ? sidecarText("bot_run_approval_elsewhere") : nil,
                    isWhole: true
                )
            }
        }
        .onAppear { KitAnnouncement.say(phase) }
    }

    @ViewBuilder
    private func source(_ screen: BotSkillGetScreen) -> some View {
        if screen.canLink {
            KitSection {
                BotFormField(label: sidecarText("skills_paste"), value: screen.link, kind: .name) {
                    controller?.setLink($0)
                }
            }
        }
        if !screen.copyOf.isEmpty {
            KitPageNote(sidecarText("skills_copy"))
        }
        if let skill = screen.skill {
            BotSkillCard(skill: skill)
        }
        BotReviewAsks(review: review, onRetry: { controller?.retry() }) { controller?.accept(review, $0, $1) }
        if let preview = screen.preview {
            self.preview(preview, screen)
        }
    }

    // MARK: all that it would be

    @ViewBuilder
    private func preview(_ preview: BotSkillPreview, _ screen: BotSkillGetScreen) -> some View {
        KitSection {
            KitGroup {
                KitRow(
                    title: sidecarAddress(preview.runs.source),
                    supporting: KitRules.facts([
                        preview.runs.ref, preview.runs.commit.isEmpty ? nil : sidecarAddress(preview.runs.commit),
                        preview.runs.isFeatured ? sidecarText("skills_featured") : nil,
                    ]),
                    isWhole: true
                )
            }
        }
        // one without commands of its own says here what it is
        let isPlain = screen.skill?.commands.isEmpty ?? true
        KitSection(title: isPlain ? sidecarText("skills_what") : sidecarText("programs_how")) {
            KitGroup {
                BotSkillRunRows(runs: preview.runs)
                if !screen.fields.isEmpty {
                    KitRow(title: String(localized: "Change"), end: .go()) { isEditing.toggle() }
                }
            }
        }
        if !screen.fields.isEmpty, isEditing || screen.isChanged {
            KitSection {
                VStack(alignment: .leading, spacing: KitSpace.m) {
                    ForEach(screen.fields) { field in
                        BotFormField(
                            label: BotSkillWords.field(field.id), value: field.text, kind: kind(field.id),
                            note: field.isFit ? nil : sidecarText("skills_field_unfit")
                        ) { controller?.setField(field.id, $0) }
                    }
                }
            }
        }
        BotSkillPrices(preview: preview)
        BotSkillLicences(licences: preview.runs.licences)
        KitFolds(
            groups: preview.groups.map { group in
                KitFoldGroup(
                    id: group.id, title: BotSkillWords.kind(group.id), rows: group.items,
                    isUrgent: group.items.contains(where: \.isBlocked)
                )
            },
            totalCount: preview.itemCount
        ) { item in
            BotSkillItemRow(item: item, isEnabled: !review.isActing && !review.isReviewing) {
                controller?.setItem(item, $0)
            }
        }
        BotSkillFacts(title: sidecarText("skills_setup"), facts: preview.setupSites)
        BotSkillNotices(notices: preview.notices)
        // where it isn't accepted by itself above
        if let reach = preview.reach, !review.asks.contains(where: { $0.kindId == SdkSidecarReviewAskImport }) {
            BotSkillReach(reach: reach)
        }
    }

    private func kind(_ fieldId: String) -> BotFormField.Kind {
        switch fieldId {
        case SdkSidecarSkillFieldSetupHosts, SdkSidecarSkillFieldRuntimeHosts, SdkSidecarSkillFieldEnv:
            return .names
        case SdkSidecarSkillFieldIdleStop, SdkSidecarSkillFieldSetupMinutes, SdkSidecarSkillFieldBudget:
            return .amount
        default: return .name
        }
    }
}

/// The release's own card: what it does, at which commit, and what it costs,
/// drawn before anything is read of the source.
private struct BotSkillCard: View {
    let skill: BotSkill
    var hasPrice = true

    var body: some View {
        KitSection {
            KitGroup {
                VStack(alignment: .leading, spacing: 0) {
                    KitCardText(text: skill.summary, isLarge: true)
                    if !skill.detail.isEmpty {
                        KitCardText(text: skill.detail, isMuted: true)
                    }
                }
                KitRow(
                    title: sidecarAddress(skill.repository),
                    supporting: KitRules.facts([
                        sidecarAddress(skill.commit), skill.date.isEmpty ? nil : BotSkillWords.day(skill.date),
                    ]),
                    isWhole: true
                )
                // 0 is no price to tell, not one of nothing: a review tells it, or says what is wrong
                if hasPrice && skill.pricePerHourNanoUsd != 0 {
                    KitRow(
                        title: BotSkillWords.perHour(skill.pricePerHourNanoUsd),
                        supporting: sidecarText("skills_hour"), isWhole: true
                    )
                }
                if !skill.sites.isEmpty {
                    KitRow(title: sidecarText("skills_runtime"), supporting: BotScheduleWords.list(skill.sites))
                }
            }
        }
        BotSkillFacts(title: sidecarText("skills_commands"), facts: skill.commands)
        BotSkillLicences(licences: skill.licences)
    }
}

/// One part of a source, on or off, or why it can't be on.
private struct BotSkillItemRow: View {
    let item: BotSkillItem
    let isEnabled: Bool
    let onSet: (Bool) -> Void

    var body: some View {
        KitRow(
            title: item.name,
            supporting: KitRules.facts([
                item.folder.isEmpty ? nil : sidecarAddress(item.folder), item.reason,
                item.isSwap ? sidecarText("skills_swaps") : nil,
            ]),
            end: item.isBlocked
                ? .value(sidecarText("templates_unavailable")) : .toggle(isOn: item.isOn, onChange: onSet),
            isEnabled: item.isBlocked || isEnabled,
            isWhole: true
        )
    }
}

/// What the source says of itself, once each.
struct BotSkillNotices: View {
    let notices: [String]

    var body: some View {
        ForEach(Array(notices.enumerated()), id: \.offset) { index, notice in
            if notices.firstIndex(of: notice) == index {
                KitPageNote(notice)
            }
        }
    }
}

/// What an import can reach, whole (T59).
struct BotSkillReach: View {
    let reach: DisclosureText

    var body: some View {
        KitSection {
            KitGroup { KitCardText(text: sidecarText("skills_reach"), isMuted: true) }
        }
        DisclosureSections(text: reach)
    }
}
