//
//  BotNamedFiles.swift
//  URnetwork
//
//  The files that an agent's answers name (DESIGN-UI T1, T43): one on a line
//  of its own has its card, where such a file is found, and one inside a
//  sentence a row that opens it. The sdk finds them; each text is asked about
//  once.
//

import SwiftUI
import URnetworkSdk

struct BotNamedFile {
    /// for the page that opens it. Someone else's words
    let path: String
    /// nil for one inside a sentence
    let card: FileEditorCard?
}

/// Of one agent's folder, on one Sidecar.
final class BotNamedFiles: @unchecked Sendable {
    let agentId: String

    private let source: SidecarSource
    private let queue = DispatchQueue(label: "network.ur.bot.named-files", qos: .utility)
    private let lock = NSLock()
    // the queue's
    private var editor: SdkFileEditorViewController?
    // the lock's
    private var held: [String: [BotNamedFile]] = [:]
    private var order: [String] = []

    /// as many answers as a window of the transcript holds
    private static let mostHeld = 64

    init(_ source: SidecarSource, agentId: String) {
        self.source = source
        self.agentId = agentId
    }

    deinit {
        editor?.close()
    }

    /// Nil for a text that wasn't asked about.
    func known(_ text: String) -> [BotNamedFile]? {
        lock.withLock { held[text] }
    }

    func named(_ text: String) async -> [BotNamedFile] {
        if let known = known(text) { return known }
        return await withCheckedContinuation { done in
            queue.async { done.resume(returning: self.read(text)) }
        }
    }

    private func read(_ text: String) -> [BotNamedFile] {
        if let known = known(text) { return known }
        if editor == nil {
            editor = source.sidecar.openFileEditorViewController(source.api)
        }
        // no files can be read here now, and maybe later
        guard let editor else { return [] }
        let files = editor.namedFiles(text, agentId: agentId)
        let named = sidecarValues(files?.len(), { files?.get($0) }) {
            BotNamedFile(path: $0.path, card: $0.card.map(FileEditorCard.init))
        }
        lock.withLock {
            held[text] = named
            order.append(text)
            if Self.mostHeld < order.count {
                held[order.removeFirst()] = nil
            }
        }
        return named
    }
}

private struct BotNamedFilesKey: EnvironmentKey {
    static let defaultValue: BotNamedFiles? = nil
}

extension EnvironmentValues {
    /// Nil where no file can be opened from an answer.
    var botNamedFiles: BotNamedFiles? {
        get { self[BotNamedFilesKey.self] }
        set { self[BotNamedFilesKey.self] = newValue }
    }
}

/// Under an answer that was written to its end.
struct BotAnswerFiles: View {
    private struct Asked: Equatable {
        let text: String
        let files: ObjectIdentifier
    }

    @Environment(\.botNamedFiles) private var files
    @State private var named: [BotNamedFile]?

    let text: String
    let onOpen: (_ path: String, _ agentId: String) -> Void

    var body: some View {
        if let files {
            let shown = named ?? files.known(text) ?? []
            Group {
                if !shown.isEmpty {
                    KitGroup {
                        ForEach(Array(shown.enumerated()), id: \.offset) { _, file in
                            if let card = file.card {
                                FileCardRow(card: card) { onOpen(file.path, files.agentId) }
                            } else {
                                KitRow(title: file.path, end: .go()) { onOpen(file.path, files.agentId) }
                            }
                        }
                    }
                } else {
                    // a view that is there, for the task to run
                    Color.clear.frame(height: 0)
                }
            }
            .task(id: Asked(text: text, files: ObjectIdentifier(files))) {
                named = await files.named(text)
            }
        }
    }
}
