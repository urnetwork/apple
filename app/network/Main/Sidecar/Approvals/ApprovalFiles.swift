//
//  ApprovalFiles.swift
//  URnetwork
//
//  The files of an agent's message to support, which waits for the person's
//  yes (DESIGN-COMPUTE 28.8): each is shown whole before the message can go.
//  The sdk counts a file as shown once it was read, so it is read only as it
//  is opened, and one that can't be drawn leaves Approve off.
//

import Foundation
import ImageIO
import URnetworkSdk

struct ApprovalFiles: Equatable {
    struct File: Identifiable, Equatable {
        /// its place in the message
        let id: Int64
        /// the core wrote out what a screen would not show of it
        let name: String
        let byteCount: Int64
        /// the hash that the request signed
        let sha256: String
        /// the request's own text holds it whole
        let isInText: Bool
    }

    let files: [File]
    /// Another device holds them, or one changed: this one takes no yes, and the
    /// request says why.
    let isWithheld: Bool

    /// What a request is, among the rest of it.
    var asked: [String] { files.flatMap { [$0.name, $0.sha256] } }
}

extension ApprovalFiles {
    init(_ files: SdkSidecarApprovalFiles) {
        self.init(
            files: sidecarValues(files.files?.len(), { files.files?.get($0) }) {
                File(
                    id: $0.index, name: $0.name, byteCount: $0.byteCount, sha256: $0.sha256, isInText: $0.inText
                )
            },
            isWithheld: !files.withheld.isEmpty
        )
    }
}

/// The files that the person saw whole since the app started, by their request
/// and their hash.
@MainActor
final class ApprovalFilesSeen: ObservableObject {
    static let shared = ApprovalFilesSeen()

    @Published private var hashes: [String: Set<String>] = [:]

    func holds(_ file: ApprovalFiles.File, of approvalId: String) -> Bool {
        file.isInText || hashes[approvalId]?.contains(file.sha256) == true
    }

    /// Nothing that the person hasn't seen goes out with a yes.
    func holdsAll(of approval: PendingApproval) -> Bool {
        guard let files = approval.files else { return true }
        return !files.isWithheld && files.files.allSatisfy { holds($0, of: approval.approvalId) }
    }

    func add(_ file: ApprovalFiles.File, of approvalId: String) {
        hashes[approvalId, default: []].insert(file.sha256)
    }

    /// The sidecar was opened anew and asks for each again.
    func forget(_ approvalId: String) {
        hashes[approvalId] = nil
    }
}

struct ApprovalFileScreen: SidecarScreenValue {
    enum Content {
        case reading
        case failed
        case text(String)
        case picture(CGImage)
    }

    var version: Int64 = 1
    var content = Content.reading
}

/// Reads one file, once.
final class ApprovalFileController: SidecarScreenController {
    /// decoded at most this large on its longest side, which every device draws
    private static let pictureMaxEdge = 4096

    private let approvals: SdkSidecarApprovals
    private let approvalId: SdkId
    private let index: Int64
    private let work = DispatchQueue(label: "network.ur.sidecar.approvalfile", qos: .userInitiated)
    private let lock = NSLock()
    private var screen = ApprovalFileScreen()
    private var changed: (() -> Void)?
    private var isStarted = false

    init?(_ source: SidecarSource, approvalId: String, index: Int64) {
        var failed: NSError?
        guard let approvals = source.sidecar.getApprovals(), let id = SdkParseId(approvalId, &failed) else { return nil }
        self.approvals = approvals
        self.approvalId = id
        self.index = index
    }

    func listen(_ changed: @escaping () -> Void) -> () -> Void {
        lock.withLock { self.changed = changed }
        return { [weak self] in
            guard let self else { return }
            lock.withLock { self.changed = nil }
        }
    }

    func start() {
        let isFirst = lock.withLock {
            defer { isStarted = true }
            return !isStarted
        }
        guard isFirst else { return }
        work.async { [weak self] in self?.load() }
    }

    func stop() {}
    func close() {}

    func read(after held: ApprovalFileScreen?) -> ApprovalFileScreen? {
        lock.withLock { screen.version == held?.version ? nil : screen }
    }

    private func load() {
        let content: ApprovalFileScreen.Content
        if let file = try? approvals.readFile(approvalId, index: index) {
            if let image = file.image, !image.isEmpty {
                content = FilePictureReading.upright(image, side: Self.pictureMaxEdge).map { .picture($0) } ?? .failed
            } else {
                content = .text(file.text)
            }
        } else {
            content = .failed
        }
        let changed = lock.withLock {
            screen = ApprovalFileScreen(version: screen.version + 1, content: content)
            return self.changed
        }
        changed?()
    }
}
