//
//  IndexerNotice.swift
//  URnetwork
//
//  A computer in a cloud receives the network's mail, which every member is
//  told of: on the Burner's first page until they said Got it on this device,
//  and on the indexer's page for as long as there is one (sdk,
//  sidecar_mail_indexer_notice.go). Nothing here says that the computer was
//  looked at or can be trusted: nobody knows that.
//

import SwiftUI
import URnetworkSdk

struct IndexerNotice: Equatable {
    /// names it for Got it. A new one is another notice
    let key: String
    /// who else can read the mail there, an SdkSidecarMailReaders*, "" for nobody
    /// that is known of
    var readersId = ""
    var isMine = false
    /// a member's name and a device's are other people's words
    var setUpBy = ""
    var setUpAt: Date?
    var receivesFrom: Date?
    var isReceiving = false
    /// for an Owner or Admin alone
    var wasRestarted = false
    var startedByDevice = ""
    /// when it last answered this device
    var answeredAt: Date?
}

extension IndexerNotice {
    init(_ notice: SdkSidecarMailIndexerNotice) {
        self.init(
            key: notice.key,
            readersId: notice.readers,
            isMine: notice.setUpByMe,
            setUpBy: notice.setUpBy,
            setUpAt: sidecarDate(millis: notice.setUpAtMillis),
            receivesFrom: sidecarDate(millis: notice.receivesFromMillis),
            isReceiving: notice.receiving,
            wasRestarted: notice.restarted,
            startedByDevice: notice.startedByDevice,
            answeredAt: sidecarDate(millis: notice.answeredAtMillis)
        )
    }
}

enum IndexerNoticeWords {
    /// Who else can read the mail of a computer, nil for nobody that is known
    /// of. It is shown with a warning's look (IndexerReadersWarning).
    static func readers(_ readersId: String) -> String? {
        readersId == SdkSidecarMailReadersCathedral ? sidecarText("burner_indexer_readers_cathedral") : nil
    }

    static func setUp(_ notice: IndexerNotice) -> String? {
        guard let at = notice.setUpAt.map(CategoryWords.date) else { return nil }
        if notice.isMine {
            return sidecarText("burner_indexer_set_up_by_me", at)
        }
        return notice.setUpBy.isEmpty
            ? sidecarText("burner_indexer_set_up_on", at)
            : sidecarText("burner_indexer_set_up_by", sidecarName(notice.setUpBy), at)
    }

    /// Nil once it should receive and nobody knows that it does.
    static func receives(_ notice: IndexerNotice, now: Date) -> String? {
        if notice.isReceiving {
            return sidecarText("burner_indexer_receives_now")
        }
        guard let from = notice.receivesFrom, now < from else { return nil }
        return sidecarText("burner_indexer_receives_from", from.formatted(date: .abbreviated, time: .shortened))
    }

    /// The lines after the warning. `isShared` says that the person lets it
    /// search their saved mail.
    static func lines(_ notice: IndexerNotice, isShared: Bool, now: Date = Date()) -> [String] {
        [
            setUp(notice),
            receives(notice, now: now),
            isShared ? nil : sidecarText("burner_indexer_saved_mail"),
        ].compactMap { $0 }
    }

    /// Which device started it on a new computer, and what to do about one that
    /// the person doesn't know.
    static func restarted(_ notice: IndexerNotice) -> [String] {
        guard notice.wasRestarted else { return [] }
        return [
            notice.startedByDevice.isEmpty
                ? sidecarText("burner_indexer_restarted_unnamed")
                : sidecarText("burner_indexer_restarted", sidecarName(notice.startedByDevice)),
            sidecarText("burner_indexer_restarted_unknown"),
        ]
    }

    static func answered(_ notice: IndexerNotice) -> String {
        notice.answeredAt.map { sidecarText("burner_indexer_answered", burnerAgo($0)) }
            ?? sidecarText("burner_indexer_not_answered")
    }
}

/// Who else can read the mail: whole at all times, and never smaller than the
/// words beside it.
struct IndexerReadersWarning: View {
    @EnvironmentObject private var themeManager: ThemeManager

    let text: String

    init?(readersId: String) {
        guard let text = IndexerNoticeWords.readers(readersId) else { return nil }
        self.text = text
    }

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: KitSpace.s) {
            Image(systemName: "exclamationmark.triangle")
                .foregroundColor(KitTone.caution.markColor)
                .accessibilityHidden(true)
            Text(verbatim: text)
                .font(themeManager.currentTheme.kitBodyFont)
                .foregroundColor(KitTone.caution.textColor)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .accessibilityElement(children: .combine)
    }
}

/// The words of the notice under its title. `isWhole` has those that only the
/// indexer's page shows.
struct IndexerNoticeLines: View {
    let notice: IndexerNotice
    var isShared = false
    var isWhole = false

    var body: some View {
        IndexerReadersWarning(readersId: notice.readersId)
        ForEach(IndexerNoticeWords.lines(notice, isShared: isShared), id: \.self) { KitPlainNote(text: $0) }
        ForEach(IndexerNoticeWords.restarted(notice), id: \.self) { KitPlainText(text: $0) }
        if isWhole {
            KitPlainNote(text: IndexerNoticeWords.answered(notice))
        }
    }
}

/// On the Burner's first page, until the person has read it.
struct IndexerNoticeCard: View {
    let notice: IndexerNotice
    let onOpen: () -> Void
    let onRead: () -> Void

    var body: some View {
        KitAttentionCard(title: sidecarText("burner_indexer_notice"), request: AnyHashable(notice.key)) {
            VStack(alignment: .leading, spacing: KitSpace.s) {
                IndexerNoticeLines(notice: notice)
            }
            .contentShape(Rectangle())
            .onTapGesture(perform: onOpen)
        } acts: {
            KitActions(
                actions: [
                    KitAction(label: String(localized: "Got it"), needsAll: true, run: onRead),
                    KitAction(label: sidecarText("burner_indexer"), run: onOpen),
                ],
                menuLabel: sidecarText("burner_indexer_notice")
            )
        }
        .privacySensitive()
    }
}
