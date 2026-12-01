//
//  DnsLookupsSection.swift
//  URnetwork
//

import SwiftUI

/**
 * The dns screen's recent lookups (DnsLookupsStore), newest first, under
 * their title and the note that they stay on this device. A row follows the
 * local traffic list's activity rows (BlockActionRowView): the name with its
 * record type as a chip and the time, the result, then who answered and how
 * in a small muted line. What a row shows is the sdk's (`DescribeDnsLookup`)
 * and its words are DnsPresetCopy's. The section observes the store itself,
 * so a new lookup renders only this section.
 */
struct DnsLookupsSection: View {

    @EnvironmentObject var themeManager: ThemeManager
    @ObservedObject var store: DnsLookupsStore

    // a regional pick's country name, as the picker names it
    let countryName: (String) -> String

    var body: some View {
        Section {
            if store.lookups.isEmpty {
                Text(DnsLookupCopy.empty)
                    .font(themeManager.currentTheme.secondaryBodyFont)
                    .foregroundColor(themeManager.currentTheme.textFaintColor)
            } else {
                ForEach(store.lookups) { lookup in
                    DnsLookupRow(
                        lookup: lookup,
                        source: dnsLookupSourceText(
                            lookup.sourceKey,
                            provider: lookup.sourceNameProvider,
                            country: countryName(lookup.sourceCountryCode)
                        )
                    )
                }
            }
        } header: {
            VStack(alignment: .leading, spacing: 4) {
                Text(DnsLookupCopy.title)
                Text(DnsLookupCopy.note)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .font(themeManager.currentTheme.secondaryBodyFont)
            .foregroundColor(themeManager.currentTheme.textMutedColor)
            .textCase(nil)
        }
    }
}

/// A recent lookup: its name, record type and time; its result; then who
/// answered, the cache tags, how long it took and the server that answered.
private struct DnsLookupRow: View {

    @EnvironmentObject var themeManager: ThemeManager

    let lookup: DnsLookupItem
    // who answered (`dnsLookupSourceText`)
    let source: String?

    // the time of day with seconds, in the user's locale
    private static let timeFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateStyle = .none
        formatter.timeStyle = .medium
        return formatter
    }()

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {

            HStack(spacing: 6) {
                // the root's name is empty
                Text(verbatim: lookup.name.isEmpty ? "." : lookup.name)
                    .font(themeManager.currentTheme.bodyFont)
                    .foregroundColor(themeManager.currentTheme.textColor)
                    .lineLimit(1)
                    .truncationMode(.middle)

                if !lookup.type.isEmpty {
                    DnsLookupTypeChip(type: lookup.type)
                        .fixedSize()
                }

                Spacer(minLength: 8)

                Text(verbatim: Self.timeFormatter.string(from: lookup.time))
                    .font(.system(size: 11).monospacedDigit())
                    .foregroundColor(themeManager.currentTheme.textFaintColor)
                    .fixedSize()
            }

            resultText
                .font(themeManager.currentTheme.secondaryBodyFont)
                .foregroundColor(resultColor)
                .lineLimit(3)

            Text(verbatim: detail)
                .font(.system(size: 11).monospacedDigit())
                .foregroundColor(themeManager.currentTheme.textMutedColor)
                .fixedSize(horizontal: false, vertical: true)

        }
        .padding(.vertical, 4)
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder
    private var resultText: some View {
        switch lookup.resultLine {
        case .answer(let answer):
            if !answer.isEmpty {
                Text(verbatim: answer)
            }
        case .key(let key):
            if let message = dnsLookupResultText(key) {
                Text(message)
            }
        }
    }

    // blocked as the activity rows' Blocked chip
    private var resultColor: Color {
        switch lookup.resultTone {
        case .blocked:
            return .urCoral
        case .failed:
            return themeManager.currentTheme.textMutedColor
        case .normal:
            return themeManager.currentTheme.textColor
        }
    }

    private var detail: String {
        DnsLookupItem.detailLine([
            source ?? "",
            lookup.cached ? String(localized: DnsLookupCopy.cached) : "",
            lookup.stale ? String(localized: DnsLookupCopy.stale) : "",
            String(localized: DnsLookupCopy.latency(milliseconds: lookup.latencyMillis)),
            lookup.server,
        ])
    }
}

/// A lookup's record type in the activity rows' state chip style
/// (StateChip). A mnemonic, so never translated.
private struct DnsLookupTypeChip: View {

    @EnvironmentObject var themeManager: ThemeManager

    let type: String

    var body: some View {
        Text(verbatim: type)
            .font(.system(size: 10, weight: .medium))
            .foregroundColor(themeManager.currentTheme.textMutedColor)
            .padding(.horizontal, 7)
            .padding(.vertical, 3)
            .background(themeManager.currentTheme.textMutedColor.opacity(0.14))
            .clipShape(Capsule())
    }
}
