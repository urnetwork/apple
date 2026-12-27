//
//  ApprovalFilesView.swift
//  URnetwork
//
//  Under a message to support that waits for the person's yes: its files, each
//  of which opens whole over the request.
//

import SwiftUI
import URnetworkSdk

struct ApprovalFileRows: View {
    @ObservedObject private var seen = ApprovalFilesSeen.shared

    let approval: PendingApproval
    /// what came of the last yes, an SdkSidecarApprovalsOutcome*
    let outcomeId: String

    @State private var opened: ApprovalFiles.File?

    var body: some View {
        if let files = approval.files, !files.files.isEmpty {
            VStack(alignment: .leading, spacing: KitSpace.s) {
                KitGroup {
                    KitRows(rows: files.files) { file in
                        KitRow(
                            title: sidecarName(file.name),
                            supporting: sidecarSize(file.byteCount),
                            end: opens(file, of: files) ? .act(open(file)) : .none,
                            isWhole: true
                        )
                    }
                }
                if !files.isWithheld, !seen.holdsAll(of: approval) {
                    KitNote(text: sidecarText("approval_files_first"))
                }
            }
            .kitOnChange(of: outcomeId) { outcome in
                if outcome == SdkSidecarApprovalsOutcomeFiles {
                    seen.forget(approval.approvalId)
                }
            }
            .burnerSheet(opened, onClose: { opened = nil }) { file in
                ApprovalFileSheet(approvalId: approval.approvalId, file: file) { opened = nil }
            }
        }
    }

    private func opens(_ file: ApprovalFiles.File, of files: ApprovalFiles) -> Bool {
        !files.isWithheld && !file.isInText
    }

    private func open(_ file: ApprovalFiles.File) -> KitAction {
        let isSeen = seen.holds(file, of: approval.approvalId)
        return KitAction(label: sidecarText(isSeen ? "approval_file_again" : "approval_file_open")) { opened = file }
    }
}

private struct ApprovalFileSheet: View {
    @EnvironmentObject private var themeManager: ThemeManager

    let approvalId: String
    let file: ApprovalFiles.File
    let onClose: () -> Void

    /// a picture across the sheet, or at its own size, for words too small to
    /// read otherwise
    @State private var isWhole = true

    var body: some View {
        KitSheet(heading: sidecarName(file.name)) {
            SidecarScreen(
                isPart: true,
                open: { [approvalId, file] in ApprovalFileController($0, approvalId: approvalId, index: file.id) }
            ) { screen, _ in
                content(screen?.content ?? .reading)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        } foot: {
            KitButton(action: KitAction(label: String(localized: "Close"), run: onClose), weight: .secondary, isFullWidth: true)
        }
    }

    @ViewBuilder
    private func content(_ content: ApprovalFileScreen.Content) -> some View {
        switch content {
        case .reading:
            KitSection { KitSkeleton(count: 4) }
        case .failed:
            KitNote(text: sidecarText("approval_file_failed"), tone: .caution)
                .onAppear { KitAnnouncement.say(sidecarText("approval_file_failed")) }
        case .text(let text):
            KitSection { KitCode(text: text) }
                .onAppear(perform: see)
        case .picture(let image):
            KitSection { picture(image) }
                .onAppear(perform: see)
        }
    }

    private func see() {
        ApprovalFilesSeen.shared.add(file, of: approvalId)
    }

    @ViewBuilder
    private func picture(_ image: CGImage) -> some View {
        let drawn = Image(decorative: image, scale: 1)
        Button { isWhole.toggle() } label: {
            if isWhole {
                drawn.resizable().scaledToFit().frame(maxWidth: .infinity)
            } else {
                ScrollView(.horizontal) { drawn }
            }
        }
        .buttonStyle(.plain)
        .accessibilityLabel(sidecarName(file.name))
        .accessibilityAddTraits(.isImage)
    }
}
