//
//  BotPrivacyCard.swift
//  URnetwork
//
//  The secrets that were found in the run shown (DESIGN-UI T38): one line that
//  opens to a question for each, under what a redaction just made didn't reach.
//  Nothing waits on them, so they interrupt nothing and are not counted with
//  what needs the person.
//

import SwiftUI

struct BotPrivacyCard: View {
    let screen: PrivacyScreen
    let runName: String
    let controller: PrivacyController?
    /// opens Privacy in Settings (T40)
    let onPrivacy: () -> Void

    @State private var isOpen = false

    var body: some View {
        let asked = screen.entries.filter(\.canKeep)
        ForEach(PrivacyWords.reach(screen.reach), id: \.self) { KitNote(text: $0) }
        if !asked.isEmpty {
            KitGroup {
                KitRow(
                    title: Self.title(count: asked.count, runName: runName),
                    end: isOpen ? .none : .go(),
                    isWhole: true
                ) { isOpen.toggle() }
            }
            if isOpen {
                ForEach(asked) { question($0) }
                if asked.contains(where: \.leavesCommits) {
                    KitNote(text: sidecarText("private_commits"))
                }
                if screen.isDeviceOnly {
                    KitNote(text: sidecarText("private_local"))
                }
                KitButton(action: KitAction(label: sidecarText("private_title"), run: onPrivacy), weight: .text)
            }
        }
    }

    static func title(count: Int, runName: String) -> String {
        runName.isEmpty
            ? sidecarText("private_questions", count)
            : sidecarText("private_run_questions", count, sidecarName(runName))
    }

    /// Only what the sdk offers can be answered, and nothing while an answer
    /// is on its way.
    private func question(_ entry: PrivacyScreen.Entry) -> some View {
        let version = screen.version
        let canAnswer = !screen.isBusy && controller != nil
        let answers: [(Bool, String, Bool, Bool)] = [
            (entry.canRedact, sidecarText("private_redact"), false, false),
            (entry.canKeep, sidecarText("private_keep"), true, false),
            (entry.canRedactAll, sidecarText("private_redact_all"), false, true),
        ]
        return KitAttention(
            title: BotPrivacyWords.name(entry),
            message: BotPrivacyWords.about(entry),
            command: entry.maskedContext.isEmpty ? nil : entry.maskedContext,
            actions: answers.filter { $0.0 }.map { _, label, isKept, isAll in
                KitAction(label: label, isEnabled: canAnswer) {
                    controller?.decide(entry, keep: isKept, all: isAll, version: version)
                }
            }
        )
    }
}

enum BotPrivacyWords {
    static func name(_ entry: PrivacyScreen.Entry) -> String {
        KitRules.facts([
            entry.kind.isEmpty ? sidecarText("private_secret") : entry.kind,
            entry.tail.isEmpty ? nil : sidecarText("private_ends", sidecarAddress(entry.tail)),
        ]) ?? ""
    }

    static func about(_ entry: PrivacyScreen.Entry) -> String? {
        let lines = [
            entry.isRedactAdvised ? sidecarText("private_recommended") : nil,
            entry.foundAt.map { sidecarWhen($0) },
        ].compactMap { $0 } + entry.copies.map(copy)
        return lines.isEmpty ? nil : lines.joined(separator: "\n")
    }

    /// Who has it as it was, and that it is to be replaced: a redaction does
    /// not reach there.
    static func copy(_ copy: PrivacyScreen.Copy) -> String {
        [
            KitRules.facts([
                copy.provider, copy.model, BotRunWords.seen(label: copy.label), copy.at.map { sidecarWhen($0) },
            ]).map { sidecarText("private_already_sent", $0) },
            copy.isExposed ? sidecarText("private_sent") : nil,
        ].compactMap { $0 }.joined(separator: "\n")
    }

    /// What redacting the selected text reaches, and what it does not.
    static func preview(_ preview: PrivacyScreen.Preview, isDeviceOnly: Bool) -> String {
        var parts = [sidecarText("private_counts", preview.placeCount, preview.runCount, preview.exportCount)]
        // a value in the memory or a thread alone would read as one that stands
        // nowhere
        if 0 < preview.memoryCount || 0 < preview.threadCount || 0 < preview.otherCount {
            parts.append(sidecarText(
                "private_counts_more", preview.memoryCount, preview.threadCount, preview.otherCount
            ))
        }
        if !preview.isComplete {
            // a count that is not whole is never said as one that is
            parts.append(sidecarText("private_incomplete"))
        }
        parts += preview.repositories.map { sidecarText("private_repository", sidecarAddress($0)) }
        parts += preview.copies.map(copy)
        if preview.hasNeverLeft {
            parts.append(sidecarText("private_never_left"))
        }
        if isDeviceOnly {
            parts.append(sidecarText("private_local"))
        }
        parts.append(sidecarText("private_copies"))
        if preview.leavesCommits {
            parts.append(sidecarText("private_commits"))
        }
        return parts.joined(separator: "\n\n")
    }
}

/// Offers Redact on the run's texts, and asks before it is done (T39).
struct BotRedacting: ViewModifier {
    @ObservedObject var privacy: BotHolder<PrivacyController>
    let redaction: BotRedaction
    let runId: String

    /// What is still held of the run before it is not this one's.
    private var screen: PrivacyScreen? {
        privacy.screen.flatMap { !runId.isEmpty && $0.run == runId ? $0 : nil }
    }

    func body(content: Content) -> some View {
        let version = screen?.version ?? 0
        let _ = redaction.select = { [weak privacy] secret in
            // of the reading on screen; the sdk refuses any other
            guard version != 0, let controller = privacy?.controller else { return }
            controller.preview(secret, version: version)
        }
        content
            .environment(\.botRedaction, screen == nil ? nil : redaction)
            .sidecarSheet(screen?.preview, id: { "\($0.version)" }, onClose: answerNo) { preview in
                SidecarQuestion(
                    title: sidecarText("private_redact"),
                    message: BotPrivacyWords.preview(preview, isDeviceOnly: screen?.isDeviceOnly == true),
                    confirm: KitAction(
                        label: sidecarText("private_redact"), isEnabled: screen?.isBusy == false
                    ) { privacy.controller?.confirm(preview, isRedacted: true) },
                    onCancel: answerNo
                )
            }
    }

    private func answerNo() {
        if let preview = screen?.preview {
            privacy.controller?.confirm(preview, isRedacted: false)
        }
    }
}
