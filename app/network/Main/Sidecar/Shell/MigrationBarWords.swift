//
//  MigrationBarWords.swift
//  URnetwork
//

import Foundation

extension SidecarMigrationBar {

    /// "3 repos, 1.2 GB on sam-phone aren't on nas yet"
    func line(now: Date = Date()) -> String {
        switch kind {
        case .waiting:
            // a source that names no repo or holder still knows how much
            guard 0 < repoCount, !holderName.isEmpty, !destinationName.isEmpty else {
                return sidecarText("migration_bar_outside", Self.size(byteCount))
            }
            return sidecarText(
                "migration_bar_waiting",
                Int(repoCount), Self.size(byteCount), Self.name(holderName), Self.name(destinationName)
            )
        case .moving:
            return sidecarText(
                "migration_bar_moving",
                Self.name(destinationName), Self.size(movedByteCount), Self.size(byteCount)
            )
        case .skipped:
            return sidecarText(
                "migration_bar_skipped",
                Self.name(skippedRepoNames.formatted(.list(type: .and))), Self.name(holderName)
            )
        case .countdown:
            let when = endsAt.map { RelativeDateTimeFormatter().localizedString(for: $0, relativeTo: now) } ?? ""
            return sidecarText("migration_bar_countdown", Self.name(holderName), when)
        }
    }

    /// What its button says, nil without one.
    var actionLabel: String? {
        switch action {
        case .move:
            return sidecarText("migration_bar_move")
        case .open:
            return sidecarText("migration_bar_open")
        case .review:
            return sidecarText("migration_bar_review")
        case nil:
            return nil
        }
    }

    private static func size(_ byteCount: Int64) -> String {
        byteCount.formatted(.byteCount(style: .file))
    }

    /// A name someone chose keeps its own direction in the sentence.
    private static func name(_ name: String) -> String {
        "\u{2068}\(name)\u{2069}"
    }
}
