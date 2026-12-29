//
//  MigrationBarWords.swift
//  URnetwork
//

import Foundation

extension SidecarMigrationBar {

    /// What it says, a line each.
    var words: [String] {
        switch kind {
        case .planEnd, .offer:
            return lines.compactMap { StorageLineWords.text($0) }
        case .outside, .waiting, .moving, .skipped, .countdown, .ends:
            return [line]
        }
    }

    /// "3 repos, 1.2 GB on sam-phone aren't on nas yet"
    private var line: String {
        switch kind {
        case .planEnd, .offer:
            return ""
        case .outside:
            return sidecarText("migration_bar_outside", Self.size(byteCount))
        case .waiting:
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
            return sidecarText("migration_bar_countdown", Self.name(holderName), day)
        case .ends:
            return sidecarText("migration_bar_ends", day)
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

    /// "in 3 days"
    private var day: String {
        RelativeDateTimeFormatter().localizedString(from: DateComponents(day: Int(daysLeft)))
    }

    private static func size(_ byteCount: Int64) -> String {
        byteCount.formatted(.byteCount(style: .file))
    }

    /// A name someone chose keeps its own direction in the sentence.
    private static func name(_ name: String) -> String {
        "\u{2068}\(name)\u{2069}"
    }
}
