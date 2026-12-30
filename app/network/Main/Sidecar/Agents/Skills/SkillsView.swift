//
//  SkillsView.swift
//  URnetwork
//
//  Settings › Skills (DESIGN-UI T87): the library of SkillHub on this device,
//  the person's own skills, and the report of missing commands. Each is a card
//  that loads and fails by itself.
//

import SwiftUI
import URnetworkSdk

struct SkillsView: View {
    var body: some View {
        SidecarScreen(open: SkillsController.init) { screen, controller in
            SkillsPage(screen: screen ?? SkillsScreen(), controller: controller)
        }
    }
}

private struct SkillsPage: View {
    let screen: SkillsScreen
    let controller: SkillsController?

    @State private var confirmation: KitConfirmation?

    var body: some View {
        KitScreen(title: sidecarText("skills_kind_skills")) {
            if screen.hasLibrary {
                library
            }
            own
            missing
        }
        .kitConfirmation($confirmation)
    }

    private var retry: () -> Void { { controller?.retry() } }

    // MARK: the library

    @ViewBuilder
    private var library: some View {
        KitSection {
            if screen.shown.body == .skeleton {
                // as high as it is before anybody wanted the library
                KitGroup {
                    KitRow(
                        title: sidecarText("skill_library_title"), supporting: SkillsWords.line(screen.library),
                        end: .unreadToggle, isWhole: true
                    )
                    KitSkeletonRow(hasSupporting: false)
                }
                .skeletonGroup("Loading...")
            } else {
                KitRead(
                    shown: screen.shown,
                    words: .page(empty: "", failed: sidecarText("skill_library_alone_unread")),
                    isInCard: true,
                    onRetry: retry
                ) {
                    SkillsLibraryCard(library: screen.library, controller: controller, onDelete: askDelete)
                }
            }
        }
        problem(screen.libraryProblem)
    }

    private func askDelete() {
        confirmation = KitConfirmation(
            title: sidecarText("skill_library_delete_title"),
            message: sidecarText("skill_library_delete_body"),
            action: KitAction(label: String(localized: "Delete"), isDanger: true) { controller?.deleteLibrary() }
        )
    }

    // MARK: the person's own

    private var own: some View {
        KitSection(title: sidecarText("skills_own")) {
            if screen.shown.body == .skeleton {
                KitSkeleton(count: 1, hasSupporting: false)
            } else {
                KitRead(
                    shown: screen.ownShown,
                    words: .page(empty: "", failed: sidecarText("skills_own_failed")),
                    isInCard: true,
                    onRetry: retry
                ) {
                    if screen.ownLines.isEmpty {
                        KitMessage(text: sidecarText("skills_own_none"), isInCard: true)
                    } else {
                        KitRows(rows: screen.ownLines) { line in
                            switch line {
                            case .unread(let reason):
                                KitCardText(text: [sidecarText("skills_own_failed"), reason].joined(separator: "\n"))
                            case .skill(let skill):
                                row(skill)
                            }
                        }
                    }
                }
            }
        }
    }

    private func row(_ skill: SkillsScreen.Own) -> some View {
        let problem = SkillsWords.problem(screen.problem(of: skill))
        return KitRow(
            title: skill.name,
            supporting: problem,
            end: skill.isRemoving ? .busy : .act(KitAction(
                label: String(localized: "Remove"), isDanger: true, isEnabled: controller != nil
            ) { askRemove(skill) }),
            isWhole: true
        )
        .kitOnChange(of: problem) { problem in
            if let problem {
                KitAnnouncement.say(problem)
            }
        }
    }

    private func askRemove(_ skill: SkillsScreen.Own) {
        confirmation = KitConfirmation(
            title: sidecarText("models_remove_title", sidecarName(skill.name)),
            message: sidecarText("skills_own_remove_body"),
            action: KitAction(label: String(localized: "Remove"), isDanger: true) { controller?.remove(skill) }
        )
    }

    // MARK: the missing commands

    @ViewBuilder
    private var missing: some View {
        KitSection {
            if screen.reportShown.body == .skeleton {
                KitGroup {
                    reportRow(.unreadToggle)
                }
                .skeletonGroup("Loading...")
            } else {
                KitRead(
                    shown: screen.reportShown,
                    words: .page(empty: "", failed: sidecarText("missing_commands_failed")),
                    isInCard: true,
                    onRetry: retry
                ) {
                    let count = 1 + screen.reports.count
                    reportRow(
                        .toggle(isOn: screen.isReportOn) { controller?.setReportOn($0) },
                        isEnabled: screen.canSetReportOn && controller != nil
                    )
                    .kitSegment(KitRules.place(index: 0, count: count))
                    // up to a month of them, each with up to a hundred names
                    ForEach(Array(screen.reports.enumerated()), id: \.offset) { index, report in
                        KitRow(title: SkillsWords.title(report), supporting: SkillsWords.commands(report), isWhole: true)
                            .kitSegment(KitRules.place(index: 1 + index, count: count))
                    }
                }
            }
        }
        problem(screen.reportProblem)
    }

    private func reportRow(_ end: KitEnd, isEnabled: Bool = true) -> some View {
        KitRow(
            title: sidecarText("missing_commands"), supporting: sidecarText("missing_commands_line"), end: end,
            isEnabled: isEnabled, isWhole: true
        )
    }

    private func problem(_ problem: SkillsScreen.Problem?) -> some View {
        KitOutcome(
            SkillsWords.problem(problem),
            action: KitAction(label: String(localized: "Got it")) { controller?.clearProblem() }
        )
    }
}

/// The switch for new sessions, where the library is, and what can be done
/// about that.
private struct SkillsLibraryCard: View {
    let library: SkillsScreen.Library
    let controller: SkillsController?
    let onDelete: () -> Void

    var body: some View {
        KitGroup {
            KitRow(
                title: sidecarText("skill_library_title"),
                supporting: SkillsWords.line(library),
                end: .toggle(isOn: library.isOn) { controller?.setLibraryOn($0) },
                isEnabled: library.canSetOn && controller != nil,
                isWhole: true
            )
            if let place = SkillsWords.place(library) {
                KitRow(title: place, supporting: SkillsWords.about(library), end: end, isWhole: true)
            }
            if library.canDelete || library.isDeleting {
                KitRow(
                    title: String(localized: "Delete"), end: library.isDeleting ? .busy : .none,
                    isEnabled: !library.isDeleting && controller != nil, isDanger: true, action: onDelete
                )
            }
        }
    }

    private var end: KitEnd {
        if library.isAskedFor || library.isDownloadingNow {
            return .busy
        }
        if library.canDownload {
            return act(sidecarText("models_pull")) { controller?.download() }
        }
        if library.canDownloadNow {
            return act(sidecarText("auto_approvals_check_get")) { controller?.downloadNow() }
        }
        // it comes by itself
        return library.stateId == SdkSidecarSkillLibraryComing && !library.hasFailed ? .busy : .none
    }

    private func act(_ label: String, run: @escaping () -> Void) -> KitEnd {
        .act(KitAction(label: label, isEnabled: controller != nil, run: run))
    }
}
