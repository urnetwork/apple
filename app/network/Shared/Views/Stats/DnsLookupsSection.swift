//
//  DnsLookupsSection.swift
//  URnetwork
//

import SwiftUI
#if os(iOS)
import UIKit
#endif

/**
 * The dns screen's recent lookups (DnsLookupsStore), newest first, under
 * their title and the note that they stay on this device. A row follows the
 * local traffic list's activity rows (BlockActionRowView): the name with its
 * record type as a chip and the time, the result, then who answered and how
 * in a small muted line. What a row shows is the sdk's (`DescribeDnsLookup`)
 * and its words are DnsPresetCopy's. The section observes the store itself,
 * so a new lookup renders only this section and its pill
 * (DnsLookupsNewPill). The title and the rows report where they are in the
 * list (DnsLookupsPlace).
 */
struct DnsLookupsSection: View {

    @EnvironmentObject var themeManager: ThemeManager
    @ObservedObject var store: DnsLookupsStore
    let scroll: DnsLookupsScroll

    // a regional pick's country name, as the picker names it
    let countryName: (String) -> String

    var body: some View {
        Section {
            if store.lookups.isEmpty {
                Text(DnsLookupCopy.empty)
                    .font(themeManager.currentTheme.secondaryBodyFont)
                    .foregroundColor(themeManager.currentTheme.textFaintColor)
                    .dnsLookupsRowPlace()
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
                    .dnsLookupsRowPlace()
                }
            }
        } header: {
            VStack(alignment: .leading, spacing: KitSpace.xs) {
                Text(DnsLookupCopy.title)
                    .dnsLookupsPlace { DnsLookupsPlace(titleBottom: $0.maxY) }
                Text(DnsLookupCopy.note)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .font(themeManager.currentTheme.secondaryBodyFont)
            .foregroundColor(themeManager.currentTheme.textMutedColor)
            .textCase(nil)
            .id(DnsLookupsScroll.titleId)
            #if os(iOS)
            .background(DnsLookupsListReader(scroll: scroll))
            #endif
        }
    }
}

// MARK: the "N new" pill

private struct DnsLookupsPlaceKey: PreferenceKey {
    static let defaultValue = DnsLookupsPlace()
    static func reduce(value: inout DnsLookupsPlace, nextValue: () -> DnsLookupsPlace) {
        value.merge(nextValue())
    }
}

private extension View {

    /// Reports a part of the lookups' place from this view's frame. The frame
    /// is the window's: a row of a list on iOS does not find the list's own
    /// coordinate space.
    func dnsLookupsPlace(_ place: @escaping (CGRect) -> DnsLookupsPlace) -> some View {
        background(
            GeometryReader { geometry in
                Color.clear.preference(
                    key: DnsLookupsPlaceKey.self,
                    value: place(geometry.frame(in: .global))
                )
            }
        )
    }

    /// Reports a row's place. Only on iOS, whose list lays out what shows: a
    /// form on macOS lays out every row, and its title always reports.
    @ViewBuilder
    func dnsLookupsRowPlace() -> some View {
        #if os(iOS)
        dnsLookupsPlace { DnsLookupsPlace(rowsTop: $0.minY) }
        #else
        self
        #endif
    }
}

/**
 * Put on the list that hosts the lookups' section: tells the store where they
 * are in it as it scrolls, and shows their "N new" pill over it. It does not
 * observe the store, so a new lookup does not render the list.
 */
struct DnsLookupsNewPillOverlay: ViewModifier {

    let store: DnsLookupsStore
    let scroll: DnsLookupsScroll
    let proxy: ScrollViewProxy

    func body(content: Content) -> some View {
        content
            .dnsLookupsPlace { DnsLookupsPlace(listTop: $0.minY, listBottom: $0.maxY) }
            .onPreferenceChange(DnsLookupsPlaceKey.self) { place in
                store.listScrolled(place)
            }
            .overlay(alignment: .top) {
                DnsLookupsNewPill(store: store) {
                    store.returnToTop()
                    scroll.toTitle(proxy) {
                        store.returned()
                    }
                }
            }
    }
}

/// The local traffic list's pill (SplitRulesView), for the lookups: shown
/// while the list is away from their top and there are newer ones.
private struct DnsLookupsNewPill: View {

    @EnvironmentObject var themeManager: ThemeManager
    @ObservedObject var store: DnsLookupsStore

    let showNewest: () -> Void

    var body: some View {
        if !store.atTop && 0 < store.pendingCount {
            Button(action: showNewest) {
                HStack(spacing: KitSpace.xs) {
                    Image(systemName: "arrow.up")
                        .font(themeManager.currentTheme.kitCaptionFont)
                    // real plural rules live in Localizable.xcstrings ("%lld new")
                    Text("\(store.pendingCount) new")
                        .font(themeManager.currentTheme.kitCaptionFont.monospacedDigit())
                }
                .foregroundColor(ThemePalette.onBlueFillTextColor)
                .padding(.horizontal, KitSpace.s)
                .padding(.vertical, KitSpace.s)
                .background(themeManager.currentTheme.accentColor)
                .clipShape(Capsule())
            }
            .buttonStyle(.plain)
            .padding(.top, KitSpace.s)
        }
    }
}

/**
 * Scrolls the dns screen's list so that the lookups' title is at its top.
 *
 * On iOS SwiftUI scrolls a list only to rows: with the first row at the top,
 * the header above it, and the title in it, stay hidden. So there the list, a
 * collection view, is scrolled to the header itself, frame by frame. Each
 * frame goes a part of the way from where the list is then to where the
 * header is then: rows laid out for the first time on the way, and rows added
 * meanwhile, move both.
 */
@MainActor
final class DnsLookupsScroll: NSObject {

    static let titleId = "dns-lookups-title"

    #if os(iOS)

    // the list, as the title inside it finds it (DnsLookupsListReader)
    fileprivate weak var list: UICollectionView?

    // a scroll goes two thirds of the way in each time constant, and holds
    // the title at the top for the rest of its duration
    private static let timeConstant: CFTimeInterval = 0.05
    private static let duration: CFTimeInterval = 0.8

    private var displayLink: CADisplayLink?
    private var startTime: CFTimeInterval = 0
    private var ended: (() -> Void)?

    /// `ended` runs once the title is at the top, or the scroll stops short.
    func toTitle(_ proxy: ScrollViewProxy, ended: @escaping () -> Void) {
        stopFrames()
        guard let list, titleOffset(list) != nil else {
            // the first row in the middle shows the title above it too
            withAnimation(.spring(duration: 0.3)) {
                proxy.scrollTo(Self.titleId, anchor: .center)
            }
            ended()
            return
        }
        // ends the reader's own scroll, if one is slowing down
        list.setContentOffset(list.contentOffset, animated: false)
        startTime = CACurrentMediaTime()
        let displayLink = CADisplayLink(target: self, selector: #selector(frame(_:)))
        displayLink.add(to: .main, forMode: .common)
        self.displayLink = displayLink
        self.ended = ended
    }

    private func stopFrames() {
        displayLink?.invalidate()
        displayLink = nil
        let ended = self.ended
        self.ended = nil
        ended?()
    }

    @objc private func frame(_ displayLink: CADisplayLink) {
        // a touch takes the list over
        guard let list, !list.isTracking, let offset = titleOffset(list) else {
            stopFrames()
            return
        }
        let over = Self.duration <= CACurrentMediaTime() - startTime
        let distance = offset - list.contentOffset.y
        let frameDuration = displayLink.targetTimestamp - displayLink.timestamp
        // at least a point: the list rounds less away
        let step = max(abs(distance) * (1 - exp(-frameDuration / Self.timeConstant)), 1)
        if over || abs(distance) <= step {
            list.contentOffset.y = offset
        } else {
            list.contentOffset.y += distance < 0 ? -step : step
        }
        if over {
            stopFrames()
        }
    }

    /// The offset of the list with the header of its last section, the
    /// lookups', at its top, or as near to it as the list goes.
    private func titleOffset(_ list: UICollectionView) -> CGFloat? {
        guard 0 < list.numberOfSections,
              let header = list.layoutAttributesForSupplementaryElement(
                ofKind: UICollectionView.elementKindSectionHeader,
                at: IndexPath(item: 0, section: list.numberOfSections - 1)
              ) else {
            return nil
        }
        let inset = list.adjustedContentInset
        let maxOffset = list.contentSize.height + inset.bottom - list.bounds.height
        return max(min(header.frame.minY - inset.top, maxOffset), -inset.top)
    }

    #else

    /// `ended` runs once the title is at the top.
    func toTitle(_ proxy: ScrollViewProxy, ended: @escaping () -> Void) {
        withAnimation(.spring(duration: 0.3)) {
            proxy.scrollTo(Self.titleId, anchor: .top)
        }
        // the spring settles
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
            ended()
        }
    }

    #endif
}

#if os(iOS)
/// Finds the list this view is in for the scroll, as HostingWindowReader
/// finds the window.
private struct DnsLookupsListReader: UIViewRepresentable {

    let scroll: DnsLookupsScroll

    func makeUIView(context: Context) -> ReaderView {
        let view = ReaderView()
        view.isUserInteractionEnabled = false
        view.scroll = scroll
        return view
    }

    func updateUIView(_ view: ReaderView, context: Context) {
        view.scroll = scroll
    }

    final class ReaderView: UIView {
        var scroll: DnsLookupsScroll?

        override func didMoveToWindow() {
            super.didMoveToWindow()
            var ancestor = superview
            while let view = ancestor {
                if let list = view as? UICollectionView {
                    scroll?.list = list
                    return
                }
                ancestor = view.superview
            }
        }
    }
}
#endif

// MARK: the rows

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
        VStack(alignment: .leading, spacing: KitSpace.xs) {

            HStack(spacing: KitSpace.s) {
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

                Spacer(minLength: KitSpace.s)

                Text(verbatim: Self.timeFormatter.string(from: lookup.time))
                    .font(themeManager.currentTheme.kitCaptionFont.monospacedDigit())
                    .foregroundColor(themeManager.currentTheme.textFaintColor)
                    .fixedSize()
            }

            resultText
                .font(themeManager.currentTheme.secondaryBodyFont)
                .foregroundColor(resultColor)
                .lineLimit(3)

            Text(verbatim: detail)
                .font(themeManager.currentTheme.kitCaptionFont.monospacedDigit())
                .foregroundColor(themeManager.currentTheme.textMutedColor)
                .fixedSize(horizontal: false, vertical: true)

        }
        .padding(.vertical, KitSpace.xs)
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
            .font(themeManager.currentTheme.kitCaptionFont)
            .foregroundColor(themeManager.currentTheme.textMutedColor)
            .padding(.horizontal, KitSpace.s)
            .padding(.vertical, KitSpace.xs)
            .background(themeManager.currentTheme.textMutedColor.opacity(0.14))
            .clipShape(Capsule())
    }
}
