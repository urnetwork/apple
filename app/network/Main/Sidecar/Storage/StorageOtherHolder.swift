//
//  StorageOtherHolder.swift
//  URnetwork
//
//  The question about a device that URnetwork's servers have as the one with the
//  network's storage and that this one never heard of (owner decision 1661),
//  the same on the three pages that can be told of it. The sdk says when it is
//  asked and what each answer does; the person's earlier yes is sent again by
//  the sdk, so nothing here asks twice.
//

import SwiftUI
import URnetworkSdk

struct StorageOtherHolder: Hashable {
    /// the yes names it: another device is another question
    let key: String
    /// "" for a device without a name, which `shortId` then stands for
    let name: String
    let shortId: String
    /// when it joined the network, nil where nobody knows
    let since: Date?

    init?(_ holder: SdkSidecarStorageOtherHolder?) {
        guard let holder else { return nil }
        key = holder.key
        name = holder.name
        shortId = holder.shortId
        since = sidecarDate(millis: holder.sinceMillis)
    }

    private var shownName: String {
        name.isEmpty ? sidecarText("storage_other_holder_unnamed", shortId) : sidecarName(name)
    }

    /// The question, whose default keeps everything as it is.
    func question(keep: @escaping () -> Void, confirm: @escaping (String) -> Void) -> KitConfirmation {
        let body = since.map { sidecarText("storage_other_holder_body", shownName, StorageWords.day($0)) }
            ?? sidecarText("storage_other_holder_body_undated", shownName)
        return KitConfirmation(
            title: sidecarText("storage_other_holder_title", shownName),
            message: body + "\n\n" + sidecarText("storage_other_holder_loss"),
            action: KitAction(label: sidecarText("storage_other_holder_confirm"), isDanger: true) { confirm(key) },
            cancel: KitAction(label: sidecarText("storage_other_holder_keep"), run: keep)
        )
    }
}

extension View {
    /// Open while the page's snapshot has `holder`.
    func storageOtherHolderQuestion(
        _ holder: StorageOtherHolder?,
        keep: @escaping () -> Void,
        confirm: @escaping (String) -> Void
    ) -> some View {
        modifier(StorageOtherHolderQuestion(holder: holder, keep: keep, confirm: confirm))
    }
}

private struct StorageOtherHolderQuestion: ViewModifier {
    let holder: StorageOtherHolder?
    let keep: () -> Void
    let confirm: (String) -> Void

    @State private var confirmation: KitConfirmation?

    func body(content: Content) -> some View {
        content
            .kitConfirmation($confirmation)
            .onAppear(perform: ask)
            .kitOnChange(of: holder) { _ in ask() }
    }

    private func ask() {
        confirmation = holder?.question(keep: keep, confirm: confirm)
    }
}

/// What a copy, an export or a picked file lacks because it couldn't be read
/// where it was kept.
struct StorageLeftOut: View {
    @EnvironmentObject private var themeManager: ThemeManager

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: KitSpace.s) {
            Image(systemName: "exclamationmark.triangle")
                .accessibilityHidden(true)
            Text(verbatim: sidecarText("storage_left_out"))
                .fixedSize(horizontal: false, vertical: true)
        }
        .font(themeManager.currentTheme.kitDetailFont)
        .foregroundColor(KitTone.caution.textColor)
        .padding(.horizontal, KitSpace.edge)
        .padding(.vertical, KitSpace.s)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
