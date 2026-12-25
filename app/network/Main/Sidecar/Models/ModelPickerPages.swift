//
//  ModelPickerPages.swift
//  URnetwork
//
//  What stands behind a model's tag: one combination, for each type of task
//  and against the reference (DESIGN-UI T48), and how every tag is made (T47).
//

import SwiftUI
import URnetworkSdk

/// T48: what a combination is, how it does for each type of task, and what it
/// costs against the reference.
struct ModelCombinationPage: View {
    let screen: ModelPickerScreen
    let combination: ModelPickerScreen.Combination
    let controller: ModelPickerController?

    @State private var showsMethod = false
    @State private var confirmation: KitConfirmation?

    private var row: ModelPickerScreen.Row { combination.row }

    var body: some View {
        KitScreen(
            title: row.name,
            primary: row.canPick && !row.isPicked
                ? KitAction(
                    label: sidecarText("picker_use_for", ModelWords.task(screen.taskId)), isEnabled: controller != nil
                ) { controller?.pick(row) }
                : nil
        ) {
            ModelPickerErrors(screen: screen, controller: controller)
            KitSection(note: sidecarText("picker_harness_note")) {
                KitGroup {
                    // a pair's name is longer than the bar
                    KitRow(
                        title: row.name,
                        supporting: ModelWords.lines(
                            [],
                            ModelWords.price(row),
                            KitRules.facts([row.tierId.isEmpty ? row.privacy : nil, row.holder] + row.efforts),
                            row.reason
                        ),
                        isWhole: true,
                        pill: ModelTierWords.pill(row.tierId)
                    )
                    ForEach(Array(combination.members.enumerated()), id: \.offset) { _, member in
                        self.member(member)
                    }
                }
            }
            if let file = row.file {
                KitSection {
                    KitGroup { self.file(file) }
                }
            }
            KitSection {
                KitRows(rows: combination.cells) { cell($0) }
            }
            figures
            if row.canUseAnySeller {
                KitSection {
                    KitGroup {
                        KitRow(
                            title: sidecarText("models_any_seller"),
                            supporting: row.sellers.map(ModelWords.sellers),
                            end: .toggle(isOn: row.isAnySeller) { controller?.setAnySeller(row, isOn: $0) }
                        )
                    }
                }
            }
            if !combination.alternates.isEmpty {
                KitSection(title: sidecarText("picker_alternates")) {
                    KitRows(rows: combination.alternates) { other in
                        KitRow(
                            title: other.providerName.isEmpty ? other.name : other.providerName,
                            supporting: ModelWords.lines(other.fullNames, KitRules.facts([other.price, other.disclosure])),
                            end: .toggle(isOn: other.isOn) { controller?.setAlternate(other, isOn: $0) },
                            isWhole: true,
                            pill: ModelTierWords.pill(other.tierId)
                        )
                    }
                }
            }
            KitSection {
                KitGroup {
                    KitRow(title: sidecarText("picker_method"), end: .go()) { showsMethod = true }
                }
            }
        }
        .modifier(ModelTagsPresenting(isShown: $showsMethod, screen: screen))
        .kitConfirmation($confirmation)
    }

    /// One model of it, with the name that `ur` and a harness's settings take,
    /// to copy.
    private func member(_ member: ModelPickerScreen.Member) -> some View {
        KitRow(
            title: member.name,
            supporting: ModelWords.lines([member.fullName].filter { !$0.isEmpty }, ModelWords.member(member)),
            end: member.fullName.isEmpty
                ? .none : .act(KitAction(label: String(localized: "Copy")) { KitCopy.copy(member.fullName) }),
            isWhole: true,
            pill: ModelTierWords.pill(member.tierId)
        )
    }

    @ViewBuilder
    private func file(_ file: ModelPickerScreen.File) -> some View {
        if file.stateId == SdkSidecarModelFileWhole {
            KitRow(
                title: SidecarDeviceWords.modelDownloaded,
                supporting: ModelWords.file(file),
                end: .act(KitAction(label: String(localized: "Remove"), isDanger: true) {
                    confirmation = KitConfirmation(
                        title: sidecarText("models_remove_title", sidecarName(row.name)),
                        message: SidecarDeviceWords.modelRemove,
                        action: KitAction(label: String(localized: "Remove"), isDanger: true) {
                            controller?.remove(row)
                        }
                    )
                })
            )
        } else {
            ModelFileRow(row: row, file: file, controller: controller)
        }
    }

    private func cell(_ cell: ModelPickerScreen.Cell) -> some View {
        KitRow(
            title: ModelWords.task(cell.taskId),
            supporting: cell.ownTag.flatMap {
                KitRules.facts([cell.ownName, sidecarText("picker_free"), ModelWords.tag($0)])
            },
            end: end(cell)
        )
    }

    private func end(_ cell: ModelPickerScreen.Cell) -> KitEnd {
        if cell.isAbsent {
            return .value(sidecarText("picker_cant"))
        }
        if let tag = cell.tag {
            return .value(ModelWords.tag(tag))
        }
        return cell.shown == .skeleton ? .busy : .value("—")
    }

    /// The type's figures beside the reference's: cost for a finished task,
    /// success and time.
    @ViewBuilder
    private var figures: some View {
        if let figures = combination.figures {
            KitSection(note: KitRules.facts([ModelWords.day(combination.priceDate), combination.source])) {
                KitGroup {
                    KitRow(title: row.name, supporting: ModelWords.figures(figures), isWhole: true)
                    if let reference = combination.reference {
                        KitRow(title: screen.baseline, supporting: ModelWords.figures(reference), isWhole: true)
                    }
                    if let day = ModelWords.day(row.tag.measured) {
                        KitRow(title: sidecarText("picker_rounds", day), isWhole: true)
                    }
                }
            }
        }
    }
}

/// Opens T47 over the page that asked for it.
struct ModelTagsPresenting: ViewModifier {
    @Binding var isShown: Bool
    let screen: ModelPickerScreen

    func body(content: Content) -> some View {
        content
            .signedInSheet(isPresented: $isShown) {
                ModelTagsSheet(sources: screen.sources) { isShown = false }
            }
    }
}

/// T47, How tags are made: what a number means, the types of task, and the
/// results it comes from.
struct ModelTagsSheet: View {
    @Environment(\.openURL) private var openURL

    let sources: [ModelPickerScreen.Source]
    let onDone: () -> Void

    var body: some View {
        KitSheet(heading: sidecarText("picker_method")) {
            KitPageNote(sidecarText("picker_explanation"))
            KitSection {
                KitGroup {
                    ForEach(ModelWords.tasks, id: \.self) { task in
                        KitRow(title: ModelWords.task(task), supporting: ModelWords.example(task))
                    }
                }
            }
            if !sources.isEmpty {
                KitSection(title: sidecarText("picker_sources")) {
                    KitRows(rows: sources) { source in
                        let day = ModelWords.day(source.priceDate)
                        KitRow(
                            title: day ?? source.source,
                            supporting: day == nil ? nil : source.source,
                            end: url(source) == nil ? .none : .go(),
                            isWhole: true,
                            action: url(source).map { url in { openURL(url) } }
                        )
                    }
                }
            }
        } foot: {
            KitButton(action: KitAction(label: String(localized: "Done"), run: onDone), isFullWidth: true)
        }
    }

    private func url(_ source: ModelPickerScreen.Source) -> URL? {
        source.canOpen ? URL(string: source.source) : nil
    }
}
