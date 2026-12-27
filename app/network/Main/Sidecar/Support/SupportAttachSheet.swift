//
//  SupportAttachSheet.swift
//  URnetwork
//
//  What to add to the message (DESIGN-UI S2): pictures from the system's own
//  picker, which gives the app those alone, the support bundle, and this
//  device's logs. Each can be seen first, and nothing goes unless it is
//  switched on.
//

import PhotosUI
import SwiftUI
import UniformTypeIdentifiers
import URnetworkSdk

struct SupportAttachSheet: View {
    let screen: SupportScreen
    let controller: SupportController?

    /// what is shown over the sheet, whole
    private enum Preview {
        case bundle(SupportScreen.Bundle)
        case picture(SupportScreen.File)
        case deviceLogs(SupportScreen.DeviceLogs)

        var id: String {
            switch self {
            case .bundle: return "bundle"
            case .picture(let file): return file.id
            case .deviceLogs: return "device logs"
            }
        }
    }

    @State private var isChoosing = false
    @State private var picked: [PhotosPickerItem] = []
    /// pictures are being copied in
    @State private var isCopying = false
    /// one of the last couldn't be read
    @State private var hasUnreadable = false
    @State private var viewed: SupportScreen.File?

    private var isBusy: Bool { isCopying || screen.isSelectionBusy }

    private var room: Int { max(1, screen.fileMaxCount - screen.selection.files.count) }

    var body: some View {
        let count = screen.selection.checkedCount
        KitSheet(heading: sidecarText("support_attach_title")) {
            pictures
            KitSection {
                KitGroup {
                    KitRow(
                        title: sidecarText("support_attach_bundle"),
                        supporting: sidecarText("support_attach_bundle_line"),
                        end: .toggle(isOn: screen.selection.isBundleChecked) { controller?.setBundleChecked($0) },
                        isWhole: true
                    )
                    KitRow(title: sidecarText("support_preview"), end: .go(), action: { controller?.readBundle() })
                }
            }
            if let logs = screen.deviceLogs {
                SupportDeviceLogsRows(logs: logs, controller: controller)
            }
            KitPageNote(sidecarText("support_attach_note"))
        } foot: {
            KitButton(
                action: KitAction(
                    label: count == 0 ? String(localized: "Done") : sidecarText("support_attach_add", count),
                    isEnabled: !isBusy && controller != nil
                ) { controller?.attach() },
                weight: .primary,
                isFullWidth: true
            )
        }
        #if os(iOS)
        .photosPicker(isPresented: $isChoosing, selection: $picked, maxSelectionCount: room, matching: .images)
        .onChange(of: picked) { items in
            guard !items.isEmpty else { return }
            picked = []
            copy(items.map { item in { try? await item.loadTransferable(type: Data.self) } })
        }
        #else
        // a Mac's screenshots are files
        .fileImporter(isPresented: $isChoosing, allowedContentTypes: [.image], allowsMultipleSelection: true) { chosen in
            guard case .success(let files) = chosen, !files.isEmpty else { return }
            copy(files.prefix(room).map { file in { Self.data(of: file) } })
        }
        #endif
        .sidecarSheet(preview, id: \.id, onClose: closePreview) { preview in
            switch preview {
            case .bundle(let bundle):
                SupportBundleSheet(bundle: bundle, controller: controller)
            case .deviceLogs(let logs):
                SupportDeviceLogsSheet(logs: logs, controller: controller)
            case .picture(let file):
                KitSheet(heading: sidecarText("support_preview")) {
                    KitSection {
                        SupportPicture(file: file, maxEdge: SupportPictures.shared.settings.maxEdge, isWhole: true)
                    }
                } foot: {
                    KitButton(
                        action: KitAction(label: String(localized: "Close"), run: closePreview), isFullWidth: true
                    )
                }
            }
        }
    }

    // MARK: the pictures

    private var choose: KitAction {
        #if os(iOS)
        let label = String(localized: "Choose photo")
        #else
        let label = String(localized: "Choose file")
        #endif
        return KitAction(label: label, isEnabled: controller != nil) { isChoosing = true }
    }

    @ViewBuilder
    private var pictures: some View {
        let files = screen.selection.pictures
        KitSection(note: refusal) {
            KitGroup {
                KitRow(
                    title: sidecarText("support_attach_screenshot"),
                    supporting: files.isEmpty ? nil : sidecarText("support_screenshots", files.count),
                    end: picturesEnd
                )
                if !files.isEmpty {
                    KitFlow(gap: KitSpace.s) {
                        ForEach(files) { file in
                            SupportThumbnail(file: file, onOpen: { viewed = file }) { controller?.removeFile(file) }
                        }
                        if screen.selection.files.count < screen.fileMaxCount && !isBusy {
                            KitButton(action: choose, weight: .text)
                        }
                    }
                    .padding(.horizontal, KitSpace.edge)
                    .padding(.vertical, KitSpace.s)
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
        }
    }

    private var picturesEnd: KitEnd {
        if isBusy {
            return .busy
        }
        if screen.selection.pictures.isEmpty {
            return .act(choose)
        }
        return .toggle(isOn: screen.selection.areFilesChecked) { controller?.setFilesChecked($0) }
    }

    private var refusal: String? {
        if screen.selectionErrorId == SdkSidecarSupportFileErrorLimit {
            return sidecarText("support_image_limit", screen.fileMaxCount)
        }
        if hasUnreadable || screen.selectionErrorId == SdkSidecarSupportFileErrorRefused {
            return sidecarText("support_image_refused")
        }
        return nil
    }

    private func copy(_ reads: [() async -> Data?]) {
        isCopying = true
        hasUnreadable = false
        Task {
            for read in reads {
                guard let data = await read(), let file = await Self.make(data) else {
                    hasUnreadable = true
                    continue
                }
                controller?.addFile(file)
            }
            isCopying = false
        }
    }

    private static func make(_ data: Data) async -> URL? {
        await Task.detached(priority: .userInitiated) { SupportPictures.shared.copy(data) }.value
    }

    #if os(macOS)
    private static func data(of file: URL) -> Data? {
        let isScoped = file.startAccessingSecurityScopedResource()
        defer {
            if isScoped {
                file.stopAccessingSecurityScopedResource()
            }
        }
        return try? Data(contentsOf: file)
    }
    #endif

    // MARK: shown whole

    private var preview: Preview? {
        if let logs = screen.deviceLogs, logs.stateId == SdkSidecarSupportDeviceLogsShown {
            return .deviceLogs(logs)
        }
        return screen.bundle.map { .bundle($0) } ?? viewed.map { .picture($0) }
    }

    private func closePreview() {
        viewed = nil
        if screen.deviceLogs?.stateId == SdkSidecarSupportDeviceLogsShown {
            controller?.closeDeviceLogs()
        }
        if screen.bundle != nil {
            controller?.closeBundle()
        }
    }
}

/// A picture as it will be sent, small: a tap shows it whole.
private struct SupportThumbnail: View {
    @EnvironmentObject private var themeManager: ThemeManager

    let file: SupportScreen.File
    let onOpen: () -> Void
    let onRemove: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            Button(action: onOpen) {
                SupportPicture(file: file, maxEdge: SupportPictures.shared.settings.thumbnailEdge)
                    .frame(width: KitSpace.row, height: KitSpace.row)
                    .clipShape(RoundedRectangle(cornerRadius: KitRadius.small))
            }
            .buttonStyle(.plain)
            .accessibilityLabel(Text(verbatim: file.name))
            .accessibilityHint(Text(verbatim: sidecarText("support_preview")))
            Button(action: onRemove) {
                Image(systemName: "xmark")
                    .foregroundColor(themeManager.currentTheme.textMutedColor)
                    .frame(width: KitSpace.target, height: KitSpace.target)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(Text("Remove"))
        }
    }
}

/// A picture of the message, read off the main actor.
private struct SupportPicture: View {
    let file: SupportScreen.File
    let maxEdge: Int
    var isWhole = false

    @State private var image: CGImage?

    var body: some View {
        Group {
            if let image {
                Image(decorative: image, scale: 1)
                    .resizable()
                    .aspectRatio(contentMode: isWhole ? .fit : .fill)
            } else {
                KitColor.selected
                    .frame(minHeight: KitSpace.row)
            }
        }
        .task(id: file.path) {
            let path = file.path
            let maxEdge = maxEdge
            image = await Task.detached { SupportPictures.thumbnail(path: path, maxEdge: maxEdge) }.value
        }
    }
}

/// The support bundle whole: every event it holds, as support would read it.
private struct SupportBundleSheet: View {
    @EnvironmentObject private var themeManager: ThemeManager

    let bundle: SupportScreen.Bundle
    let controller: SupportController?

    var body: some View {
        let events = sidecarText("support_bundle_events", bundle.eventCount)
        KitSheet(heading: sidecarText("support_attach_bundle")) {
            KitSection {
                KitRead(
                    shown: bundle.shown,
                    words: .page(
                        empty: events,
                        failed: String(localized: "Couldn't load. Check your connection and try again.")
                    ),
                    onRetry: { controller?.readBundle() }
                ) {
                    KitPlainText(text: events)
                    if 0 < bundle.omittedCount {
                        KitNote(text: sidecarText("support_bundle_omitted", bundle.omittedCount))
                    }
                    ForEach(Array(bundle.lines.enumerated()), id: \.offset) { _, line in
                        Text(verbatim: line)
                            .font(themeManager.currentTheme.kitCodeFont)
                            .foregroundColor(themeManager.currentTheme.textColor)
                            .textSelection(.enabled)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.top, KitSpace.xs)
                            .environment(\.layoutDirection, .leftToRight)
                    }
                }
            }
        } foot: {
            KitButton(
                action: KitAction(label: String(localized: "Close")) { controller?.closeBundle() }, isFullWidth: true
            )
        }
    }
}
