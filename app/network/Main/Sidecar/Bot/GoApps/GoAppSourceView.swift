//
//  GoAppSourceView.swift
//  URnetwork
//
//  The source of a Go app and its build (DESIGN-UI T73): what a build does or
//  found, each error at its line, the file that was built last, and every file
//  of the source, which the person can always see and edit.
//

import SwiftUI
import URnetworkSdk

struct GoAppSourceView: View {
    /// a row's, a folder or a file in it
    let key: String
    let links: GoAppLinks

    var body: some View {
        SidecarScreen(open: { GoAppController($0, key: key) }) { screen, controller in
            GoAppSourcePage(screen: screen, controller: controller, links: links)
        }
    }
}

private struct GoAppSourcePage: View {
    @State private var asked: KitConfirmation?

    let screen: GoAppScreen?
    let controller: GoAppController?
    let links: GoAppLinks

    private var shown: KitShown { screen?.shown ?? .loading }
    private var isRead: Bool { shown.body == .content }

    var body: some View {
        KitScreen(title: title, menu: menu) {
            GoAppRead(shown: shown) { controller?.refresh() }
            if let screen, isRead {
                GoAppProblem(problem: screen.problem)
                building(screen)
                if 0 < screen.faults.count, !screen.build.isOut {
                    GoAppFaults(
                        faults: screen.faults, canAdd: screen.canBuild, controller: controller,
                        onEdit: { links.edit($0, line: $1) }
                    ) { asked = GoAppWords.addModules(screen) { controller?.addModules() } }
                    if screen.file != nil {
                        KitPageNote(sidecarText("go_app_file_kept"))
                    }
                }
                if let file = screen.file {
                    lastBuild(file, screen)
                }
                files(screen)
            }
        }
        .kitFoot(isShown: isRead && hasFoot) {
            if let screen {
                foot(screen)
            }
        }
        .kitConfirmation($asked)
        .modifier(GoAppSheets(screen: isRead ? screen : nil, controller: controller, links: links))
        .onChange(of: screen.flatMap { GoAppWords.phase($0.build) }) {
            if let phase = $0 {
                KitAnnouncement.say(phase)
            }
        }
    }

    private var title: String {
        guard let name = screen?.name, !name.isEmpty else { return sidecarText("go_app_build") }
        return name
    }

    private var menu: [KitAction] {
        // built, and only to run: the same source can still be built once more
        guard let screen, isRead, screen.canBuild, screen.buildPrimaryId == SdkSidecarGoAppDoRun else { return [] }
        return [KitAction(label: sidecarText("go_app_build_again")) { controller?.build() }]
    }

    // MARK: Cancel while it builds, then the one thing that comes next

    private var hasFoot: Bool {
        guard let screen else { return false }
        return screen.build.isOut || [SdkSidecarGoAppDoRun, SdkSidecarGoAppDoBuild].contains(screen.buildPrimaryId)
            || whyNotBuilt(screen) != nil
    }

    /// Why there is no Build where it would be the page's button.
    private func whyNotBuilt(_ screen: GoAppScreen) -> String? {
        screen.buildPrimaryId.isEmpty && !screen.hasNoSource ? GoAppWords.cannotBuild(screen) : nil
    }

    @ViewBuilder
    private func foot(_ screen: GoAppScreen) -> some View {
        if screen.build.isOut {
            KitButton(
                action: KitAction(label: String(localized: "Cancel"), isEnabled: screen.canCancelBuild) {
                    controller?.cancelBuild()
                },
                isFullWidth: true, isBusy: screen.makingId == SdkSidecarGoAppDoCancelBuild
            )
        } else if screen.buildPrimaryId == SdkSidecarGoAppDoRun {
            GoAppRunButton(screen: screen, controller: controller)
        } else if let why = whyNotBuilt(screen) {
            KitNote(text: why)
        } else {
            GoAppBuildButton(screen: screen, controller: controller)
        }
    }

    // MARK: what it does now, or for want of what the last one ended

    @ViewBuilder
    private func building(_ screen: GoAppScreen) -> some View {
        let build = screen.build
        if build.isOut {
            KitSection {
                KitGroup {
                    GoAppBuildLine(build: build)
                }
            }
        } else {
            if build.toolsByteCount != 0 {
                KitPageNote(sidecarText("go_app_tools_first", sidecarSize(build.toolsByteCount)))
            }
            if !build.missingModules.isEmpty {
                KitSection {
                    KitNote(text: sidecarText("go_app_modules_missing"), tone: .danger)
                        .padding(.bottom, KitSpace.m)
                    KitGroup {
                        ForEach(build.missingModules, id: \.self) { KitRow(title: sidecarAddress($0), isWhole: true) }
                    }
                }
            } else if !build.errorText.isEmpty {
                KitSection {
                    KitNote(text: sidecarText("go_app_build_failed"), tone: .danger)
                    KitNote(text: build.errorText)
                }
            }
        }
    }

    // MARK: the file that was built last, which stays when a later build fails

    @ViewBuilder
    private func lastBuild(_ file: GoAppScreen.File, _ screen: GoAppScreen) -> some View {
        KitSection(
            title: sidecarText("go_app_last_build"),
            note: file.isSourceMoved
                ? sidecarText("go_app_source_moved")
                : file.isOlderGo && !file.hasHole ? sidecarText("go_app_older_go") : nil
        ) {
            KitGroup {
                KitFacts(facts: [
                    KitFact(label: sidecarText("programs_size"), value: sidecarSize(file.byteCount)),
                    KitFact(label: sidecarText("go_app_go_version"), value: file.goVersion),
                    file.builtAt.map { KitFact(label: sidecarText("go_app_built_at"), value: sidecarWhen($0)) },
                ].compactMap { $0 })
            }
        }
        if file.isSourceMoved, file.isOlderGo, !file.hasHole {
            KitPageNote(sidecarText("go_app_older_go"))
        }
        if file.hasHole {
            KitSection {
                GoAppHole(screen: screen, controller: controller)
            }
        }
    }

    // MARK: every file of the source

    @ViewBuilder
    private func files(_ screen: GoAppScreen) -> some View {
        let moreCount = screen.sourceCount - screen.sources.count
        KitSection(
            title: sidecarText("bot_thr_files"), note: 0 < moreCount ? sidecarText("go_app_more_files", moreCount) : nil
        ) {
            if !screen.folder.isEmpty {
                KitNote(text: sidecarAddress(screen.folder))
                    .padding(.bottom, KitSpace.m)
            }
            if screen.hasNoSource {
                KitMessage(text: sidecarText("go_app_no_source"), isInCard: true)
            }
            KitRows(rows: screen.sources) { source in
                // one that the editor can't open is a plain row
                if source.address.isEmpty {
                    KitRow(title: sidecarAddress(source.path), end: .value(sidecarSize(source.byteCount)), isWhole: true)
                } else {
                    KitRow(
                        title: sidecarAddress(source.path), end: .go(sidecarSize(source.byteCount)), isWhole: true
                    ) { links.edit(source.address) }
                }
            }
        }
    }
}

/// The errors of the source, by file where there are many. A tap on one opens
/// its line. Put it in a KitColumn, as KitRows.
private struct GoAppFaults: View {
    @State private var query = ""

    let faults: GoAppScreen.Faults
    let canAdd: Bool
    let controller: GoAppController?
    let onEdit: (_ address: String, _ line: Int) -> Void
    let onAdd: () -> Void

    var body: some View {
        KitSection(title: GoAppWords.errors(faults.count)) {
            if faults.canSearch || faults.foundCount == 0 {
                head
                    .padding(.bottom, KitSpace.m)
            }
            if faults.files.isEmpty {
                KitRows(rows: faults.rows.rows, content: row)
            }
        }
        if !faults.files.isEmpty {
            KitFolds(groups: groups, totalCount: faults.count, content: row)
        }
        BurnerMore(
            edges: faults.rows.edges, count: faults.rows.rows.count, failed: sidecarText("go_apps_failed")
        ) { controller?.loadMoreFaults() }
    }

    private var groups: [KitFoldGroup<GoAppScreen.Fault>] {
        let first = faults.rows.rows.first?.path
        return faults.files.map { file in
            KitFoldGroup(
                id: file.path, title: GoAppWords.file(file.path),
                rows: faults.rows.rows.filter { $0.path == file.path }, isUrgent: file.path == first
            )
        }
    }

    private var head: some View {
        VStack(alignment: .leading, spacing: KitSpace.m) {
            if faults.canSearch {
                KitSearch(text: $query, label: sidecarText("go_app_errors_search"))
                    .onChange(of: query) { controller?.findFaults($0, path: faults.path) }
                    .onAppear { query = faults.search }
                // one file at a time, with how many errors each has
                KitFilters(
                    options: faults.files.map {
                        KitOption(id: $0.path, label: "\(GoAppWords.file($0.path)) \($0.count.formatted())")
                    },
                    selected: faults.path.map { [$0] } ?? [],
                    onToggle: { controller?.findFaults(query, path: $0 == faults.path ? nil : $0) }
                )
            }
            if faults.foundCount == 0 {
                KitNote(text: sidecarText("go_app_errors_none_found", sidecarName(faults.search)))
            }
        }
    }

    /// "main.go:14" and what is wrong there, read as one.
    private func row(_ fault: GoAppScreen.Fault) -> some View {
        let place = GoAppWords.place(fault)
        let end: KitEnd = !fault.missingImport.isEmpty
            ? .act(KitAction(label: sidecarText("go_app_add_module"), isEnabled: canAdd, run: onAdd))
            : fault.address.isEmpty ? .none : .go()
        return KitRow(
            title: place ?? fault.message, supporting: place == nil ? nil : fault.message, end: end, isWhole: true,
            action: fault.address.isEmpty ? nil : { onEdit(fault.address, fault.line) }
        )
    }
}
