//
//  ProviderLocationsView.swift
//  URnetwork
//

import SwiftUI
import URnetworkSdk

/**
 * The connected providers and where they are: a fixed globe on top and an
 * independently scrolling list below. Selection is shared between the two —
 * tapping a row spins the globe to that provider, and stepping the globe's
 * wheel moves the list selection.
 *
 * The rows are in the SDK view controller's display order, west to east, so
 * scrolling the list and stepping the wheel walk the providers the same way.
 * (They were once sorted by connected duration, which put the rows in an order
 * the wheel did not follow.)
 *
 * There is deliberately no device-location sync here. Core Location has no
 * injection point an app can reach on a shipping device (see
 * PROVIDERLOCATIONS.md, "Apple"), so the Android toggle has no counterpart.
 *
 * The selected row offers "Stay on this exit" (see `stayOnExitState`), which
 * reconnects to that one provider by its client id, and through its extender
 * alone when one carries the connection (EXTENDER.md K10).
 */
struct ProviderLocationsView: View {

    @EnvironmentObject var themeManager: ThemeManager
    @EnvironmentObject var deviceManager: DeviceManager
    @EnvironmentObject var connectViewModel: ConnectViewModel
    @Environment(\.dismiss) private var dismiss

    @StateObject private var store = ProviderLocationsStore()
    @StateObject private var identityStore = PostQuantumIdentityStore()

    // providers with an identity-verified e2e session, keyed by the same
    // egress client id the rows carry — membership is the "end-to-end
    // encrypted" signal, and the value is the peer's identity identicon
    // rendered at badge size (see ProviderIdentityRow.identiconBadge)
    private var pqIdenticonByClientId: [String: IdenticonImage] {
        var byClientId: [String: IdenticonImage] = [:]
        for identity in identityStore.providerIdentities {
            if let badge = identity.identiconBadge {
                byClientId[identity.clientId] = badge
            }
        }
        return byClientId
    }

    // the client id of the current location when it is a client id location
    // (a stayed exit or a network peer)
    private var stayingClientId: String? {
        connectViewModel.selectedProvider?.connectLocationId?.clientId?.idStr
    }

    private var stayingExtenderIp: String? {
        stayOnExitPinnedExtenderIp(connectViewModel.selectedProvider)
    }

    var body: some View {
        GeometryReader { geometry in
            VStack(spacing: 0) {

                // the globe is fixed at the top and the list scrolls under it;
                // its height is set explicitly because two flexible siblings in
                // a VStack would otherwise negotiate the split between them
                ProviderGlobeView(
                    rows: store.rows,
                    selectedClientId: store.selectedClientId,
                    onSelect: { store.select($0) },
                    onStep: { store.step($0) }
                )
                .frame(height: providerGlobeHeight(in: geometry.size))

                if !store.providersAvailable {

                    // The window state lives in the network extension's device,
                    // which only runs while the tunnel is up. With the RPC down
                    // there is nothing real to report, and an empty list would
                    // present a stale zero as fact.
                    unavailableState

                } else if store.rows.isEmpty {

                    VStack {
                        Spacer()
                        Group {
                            if let stayingExtenderIp {
                                // a stay pinned to an extender waits for the
                                // exit through that address alone (K10)
                                Text("Waiting for this exit through extender \(stayOnExitExtenderAddress(stayingExtenderIp)).")
                            } else {
                                Text("No providers connected")
                            }
                        }
                            .font(themeManager.currentTheme.bodyFont)
                            .foregroundColor(themeManager.currentTheme.textMutedColor)
                            .multilineTextAlignment(.center)
                            .padding(24)
                        Spacer()
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)

                } else {

                    // ScrollViewReader so the selection can be brought on
                    // screen: it moves without the list being touched — a wheel
                    // step on the globe, the default landing on the longest
                    // connected provider, a removal handing it to the nearest.
                    ScrollViewReader { proxy in
                        List {
                            ForEach(store.rows) { row in
                                ProviderLocationRowView(
                                    row: row,
                                    selected: row.id == store.selectedClientId,
                                    onSelect: { store.select(row.id) },
                                    pqIdenticon: pqIdenticonByClientId[row.id],
                                    stayState: stayOnExitState(
                                        row,
                                        selectedClientId: store.selectedClientId,
                                        stayingClientId: stayingClientId,
                                        stayingExtenderIp: stayingExtenderIp,
                                        pinsExtender: store.supportsExtenderPin
                                    ),
                                    // the context menu offers it on any provider
                                    // the connection does not already stay on
                                    onStay: stayAction(row)
                                )
                                .listRowBackground(themeManager.currentTheme.backgroundColor)
                                .listRowInsets(EdgeInsets(top: 0, leading: 0, bottom: 0, trailing: 0))
                                // swipe alone never removes: the destructive action
                                // has to be tapped (allowsFullSwipe: false), the
                                // same rule the blocked-locations list uses
                                .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                                    Button(role: .destructive) {
                                        store.removeProvider(row)
                                    } label: {
                                        Label("Remove", systemImage: "trash")
                                    }
                                }
                            }
                        }
                        .listStyle(.plain)
                        .scrollContentBackground(.hidden)
                        .background(themeManager.currentTheme.backgroundColor)
                        .onChange(of: store.selectedClientId) { selected in
                            guard let selected else {
                                return
                            }
                            // scrollTo without an anchor moves the minimum
                            // needed, so a row already on screen stays put
                            withAnimation {
                                proxy.scrollTo(selected)
                            }
                        }
                    }
                }
            }
            .frame(width: geometry.size.width, height: geometry.size.height)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(themeManager.currentTheme.backgroundColor)
        .onAppear {
            if let device = deviceManager.device {
                store.setup(device)
                identityStore.setup(device)
            }
        }
        .onDisappear {
            store.reset()
            identityStore.reset()
        }
    }

    /**
     * Stay on this exit: reconnect to the one provider, through the same
     * connect gate as a location pick, and return to the grid.
     */
    private func stayOnExit(_ row: ProviderLocationRow, extenderIp: String?) {
        connectViewModel.connect(stayOnExitLocation(row, extenderIp: extenderIp))
        dismiss()
    }

    /// Stays on `row` through the extender its offer names, if any; nil when
    /// the connection already stays on it.
    private func stayAction(_ row: ProviderLocationRow) -> (() -> Void)? {
        guard case .offer(let extenderIp) = stayOnExitState(
            row,
            selectedClientId: row.id,
            stayingClientId: stayingClientId,
            stayingExtenderIp: stayingExtenderIp,
            pinsExtender: store.supportsExtenderPin
        ) else {
            return nil
        }
        return { stayOnExit(row, extenderIp: extenderIp) }
    }

    private var unavailableState: some View {
        VStack {
            Spacer()
            HStack(spacing: 8) {
                Circle()
                    .fill(themeManager.currentTheme.textMutedColor)
                    .frame(width: 8, height: 8)
                Text("Provider details are unavailable until connected")
                    .font(themeManager.currentTheme.secondaryBodyFont)
                    .foregroundColor(themeManager.currentTheme.textMutedColor)
            }
            .padding(24)
            Spacer()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

/**
 * One provider: a fixed-size country-color dot column on the left (so the row
 * never shifts when the selection ring appears) and four stacked labels on the
 * right — the client id (tap to copy), the place, the coordinates, and how long
 * the provider has been connected — then one line per extender carrying the
 * connection to it (EXTENDER.md K9), then the "Stay on this exit" action on the
 * selected row, or the line that says the connection already stays here.
 *
 * A provider reached through extenders has their rings on its dot, the same
 * glyph as on the connect grid (K2).
 */
private struct ProviderLocationRowView: View {

    @EnvironmentObject var themeManager: ThemeManager
    @EnvironmentObject var snackbarManager: UrSnackbarManager

    let row: ProviderLocationRow
    let selected: Bool
    let onSelect: () -> Void
    // the provider's post-quantum identity identicon at badge size, non-nil
    // only when the provider has an identity-verified end-to-end encrypted
    // session; rendered as a small badge to the right of the client id
    let pqIdenticon: IdenticonImage?
    let stayState: StayOnExitState
    // stays on this provider; nil when the connection already stays on it
    let onStay: (() -> Void)?

    private static let rowPadding: CGFloat = 16

    var body: some View {
        HStack(alignment: .top, spacing: Self.rowPadding) {

            ProviderSelectableDot(
                color: providerDotColor(row),
                extenderColorHexes: row.extenders.map(\.colorHex),
                selected: selected
            )

            VStack(alignment: .leading, spacing: 2) {

                // the client id, tap to copy, with the identity identicon as a
                // trailing badge when the session is verified end-to-end
                // encrypted. The badge is conditionally built — never
                // IdenticonView(image: nil, ...), which draws the placeholder
                // square — so absence is the "not e2e" state.
                HStack(alignment: .center, spacing: 6) {
                    Text(row.id)
                        .font(.system(size: 11, weight: .medium).monospaced())
                        .foregroundColor(
                            selected
                                ? themeManager.currentTheme.textColor
                                : themeManager.currentTheme.textFaintColor
                        )
                        .lineLimit(1)
                        .truncationMode(.middle)
                        .contentShape(Rectangle())
                        .onTapGesture {
                            copyClientId()
                        }
                    if let pqIdenticon {
                        IdenticonView(
                            image: pqIdenticon,
                            size: PostQuantumIdentityStore.badgeIdenticonSize
                        )
                        .accessibilityLabel(String(localized: "Post Quantum Encryption"))
                    }
                }

                // the place, with the provider's address families as a small
                // tag: "both", "v4" or "v6", the same words as the histogram
                // rows in the connect drawer
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text(providerPlaceLabel(row))
                        .font(themeManager.currentTheme.bodyFont)
                        .foregroundColor(themeManager.currentTheme.textColor)
                        .lineLimit(2)
                    ProviderIpFamilyTag(label: providerIpFamilyTagLabel(row))
                }

                Text(providerCoordinatesLabel(row))
                    .font(themeManager.currentTheme.secondaryBodyFont)
                    .foregroundColor(themeManager.currentTheme.textMutedColor)
                    .lineLimit(1)

                // the duration ticks locally against the absolute
                // connected-since stamp. The timeline is scoped to this label
                // so the per-second tick never reaches the globe above.
                TimelineView(.periodic(from: .now, by: 1)) { context in
                    Text(providerConnectedDurationLabel(row, now: context.date))
                        .font(themeManager.currentTheme.secondaryBodyFont)
                        .foregroundColor(themeManager.currentTheme.textMutedColor)
                        .lineLimit(1)
                }

                // the extenders carrying the connection to this provider, one
                // line each with its ring color: usually none, one through an
                // extender, briefly two across a transport migration
                ForEach(row.extenders) { extender in
                    ProviderExtenderLine(extender: extender, selected: selected) {
                        copyExtenderAddress(extender.ip)
                    }
                }

                switch stayState {
                case .offer(let extenderIp):
                    Group {
                        if extenderIp != nil {
                            Text("Keeps this provider's IP address and extender until either goes offline.")
                        } else {
                            Text("Keeps this provider's IP address until it goes offline.")
                        }
                    }
                        .font(themeManager.currentTheme.secondaryBodyFont)
                        .foregroundColor(themeManager.currentTheme.textMutedColor)
                        .padding(.top, 4)
                    if let onStay {
                        // borderless, so only the button takes the tap and the
                        // row's own tap still selects
                        Button(action: onStay) {
                            Text("Stay on this exit")
                                .font(themeManager.currentTheme.secondaryBodyFont)
                        }
                        .buttonStyle(.borderless)
                    }
                case .staying(let extenderIp):
                    Group {
                        if let extenderIp {
                            Text("Staying on this exit through extender \(stayOnExitExtenderAddress(extenderIp)). If either goes offline, choose another location.")
                        } else {
                            Text("Staying on this exit. If it goes offline, choose another location.")
                        }
                    }
                        .font(themeManager.currentTheme.secondaryBodyFont)
                        .foregroundColor(themeManager.currentTheme.textMutedColor)
                        .padding(.top, 4)
                case .none:
                    EmptyView()
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.horizontal, Self.rowPadding)
        .padding(.vertical, 12)
        .contentShape(Rectangle())
        .onTapGesture {
            onSelect()
        }
        .contextMenu {
            Button {
                copyClientId()
            } label: {
                Label("Copy client ID", systemImage: "doc.on.doc")
            }
            // the outermost ring's extender; during a migration the second
            // one's line still copies on a tap
            if let extender = row.extenders.first {
                Button {
                    copyExtenderAddress(extender.ip)
                } label: {
                    Label("Copy extender address", systemImage: "doc.on.doc")
                }
            }
            if let onStay {
                Button(action: onStay) {
                    Label("Stay on this exit", systemImage: "pin")
                }
            }
        }
    }

    private func copyClientId() {
        copyToPasteboard(row.id)
        snackbarManager.showSnackbar(message: String(localized: "Client ID copied"))
    }

    private func copyExtenderAddress(_ ip: String) {
        copyToPasteboard(ip)
        snackbarManager.showSnackbar(message: String(localized: "Extender address copied"))
    }

    private func copyToPasteboard(_ value: String) {
        #if os(iOS)
        UIPasteboard.general.string = value
        #elseif os(macOS)
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.setString(value, forType: .string)
        #endif
    }
}

/**
 * One extender on a provider row (EXTENDER.md K9): a small ring in the
 * extender's color, then its address, which is the extender's id, in the
 * client id's monospaced style. Tapping it copies the address.
 */
private struct ProviderExtenderLine: View {

    @EnvironmentObject var themeManager: ThemeManager

    let extender: ProviderExtender
    let selected: Bool
    let onCopy: () -> Void

    // the connect drawer extender panel's ring
    private static let ringSize: CGFloat = 10

    var body: some View {
        HStack(alignment: .center, spacing: 6) {
            Circle()
                .strokeBorder(Color(hex: extender.colorHex), lineWidth: extenderRingStrokeWidth)
                .frame(width: Self.ringSize, height: Self.ringSize)
            Text(verbatim: extender.ip)
                .font(.system(size: 11, weight: .medium).monospaced())
                .foregroundColor(
                    selected
                        ? themeManager.currentTheme.textColor
                        : themeManager.currentTheme.textFaintColor
                )
                .lineLimit(1)
                .truncationMode(.middle)
        }
        .padding(.top, 2)
        .contentShape(Rectangle())
        .onTapGesture {
            onCopy()
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text("Extender \(extender.ip)"))
        .accessibilityAddTraits(.isButton)
    }
}

/**
 * The country-color dot in its fixed-size column. The selection ring is an
 * outline sitting `ringGap` outside the dot's edge and is drawn inside the same
 * box, so the column width never changes with the selection.
 *
 * Extender rings grow inward from the dot's edge with the connect grid's
 * geometry (`extenderRingGeometry`, K2), so a ringed dot keeps its footprint
 * and the selection ring stays where it is.
 */
private struct ProviderSelectableDot: View {

    let color: Color
    // the provider's extender colors in the SDK's order, outermost ring first
    let extenderColorHexes: [String]
    let selected: Bool

    // matches ProviderColorCircle, so a country reads the same size everywhere
    #if os(iOS)
    private static let diameter: CGFloat = 40
    #else
    private static let diameter: CGFloat = 30
    #endif
    private static let ringGap: CGFloat = 4
    private static let ringStroke: CGFloat = 1.5
    private static let box = diameter + (ringGap + ringStroke) * 2

    var body: some View {
        let geometry = extenderRingGeometry(cellSize: Self.diameter, colorHexes: extenderColorHexes)
        ZStack {
            Circle()
                .fill(color)
                .frame(width: geometry.dotDiameter, height: geometry.dotDiameter)
            // a ring is sized to its stroke centerline, so the outermost one's
            // outer edge lands on the dot's edge
            ForEach(Array(geometry.rings.enumerated()), id: \.offset) { _, ring in
                Circle()
                    .stroke(
                        ring.color,
                        style: StrokeStyle(
                            lineWidth: geometry.strokeWidth,
                            dash: ring.dashed ? [geometry.dashLength, geometry.dashLength] : []
                        )
                    )
                    .frame(width: ring.diameter, height: ring.diameter)
            }
            if selected {
                Circle()
                    .stroke(color, lineWidth: Self.ringStroke)
                    .frame(
                        width: Self.diameter + 2 * Self.ringGap + Self.ringStroke,
                        height: Self.diameter + 2 * Self.ringGap + Self.ringStroke
                    )
            }
        }
        .frame(width: Self.box, height: Self.box)
    }
}

/**
 * The provider's address families as a small capsule: the SDK's label
 * verbatim ("both", "v4", "v6"), monospaced like the client id.
 */
private struct ProviderIpFamilyTag: View {

    @EnvironmentObject var themeManager: ThemeManager

    let label: String

    var body: some View {
        Text(verbatim: label)
            .font(.system(size: 10, weight: .medium).monospaced())
            .foregroundColor(themeManager.currentTheme.textMutedColor)
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .background(Capsule().fill(themeManager.currentTheme.borderBaseColor))
            .accessibilityLabel(providerIpFamilyAccessibilityLabel(label))
    }
}

// MARK: - row labels
//
// Free functions rather than view helpers so the formatting is exercised
// directly by the unit tests.

/// The address-family tag: the SDK's label when it has one, else "v4", which
/// is what a provider with no category carries.
func providerIpFamilyTagLabel(_ row: ProviderLocationRow) -> String {
    row.ipFamilyLabel.isEmpty ? SdkIpFamilyLabelV4 : row.ipFamilyLabel
}

/// The spoken form of the tag.
func providerIpFamilyAccessibilityLabel(_ label: String) -> String {
    switch label {
    case SdkIpFamilyLabelBoth:
        return String(localized: "IPv4 and IPv6")
    case SdkIpFamilyLabelV6:
        return String(localized: "IPv6")
    default:
        return String(localized: "IPv4")
    }
}

/// "City, Region, Country", omitting whichever parts the server does not know.
func providerPlaceLabel(_ row: ProviderLocationRow) -> String {
    providerPlaceLabel(city: row.city, region: row.region, country: row.country, hasLocation: row.hasLocation)
}

/// The same name from a place's parts, for a provider shown elsewhere (the
/// Advanced editor's speed check rows), so it reads as it does here.
func providerPlaceLabel(city: String, region: String, country: String, hasLocation: Bool = true) -> String {
    let parts = [city, region, country].filter { !$0.isEmpty }
    if !hasLocation || parts.isEmpty {
        return String(localized: "Location unknown")
    }
    return parts.joined(separator: ", ")
}

/// "37.7749, -122.4194", or an em dash when the provider has no coordinates.
func providerCoordinatesLabel(_ row: ProviderLocationRow) -> String {
    guard let lat = row.lat, let lon = row.lon else {
        return "—"
    }
    // no locale argument: a fixed decimal separator, as on android
    return String(format: "%.4f, %.4f", lat, lon)
}

/// How long the provider has been connected, as "3h 24m" / "24m" / "42s".
/// Empty when the SDK has no connected-since stamp (an older device peer).
func providerConnectedDurationLabel(_ row: ProviderLocationRow, now: Date) -> String {
    guard 0 < row.connectedSinceMillis else {
        return ""
    }
    let nowMillis = Int64(now.timeIntervalSince1970 * 1000)
    let elapsedSeconds = max(0, nowMillis - row.connectedSinceMillis) / 1000
    let hours = elapsedSeconds / 3600
    let minutes = (elapsedSeconds % 3600) / 60
    let seconds = elapsedSeconds % 60
    if 0 < hours {
        return String(format: String(localized: "%1$lldh %2$lldm"), hours, minutes)
    }
    if 0 < minutes {
        return String(format: String(localized: "%lldm"), minutes)
    }
    return String(format: String(localized: "%llds"), seconds)
}

// MARK: - stay on this exit
//
// "Stay on this exit" reconnects to one provider of the current connection, by
// its client id, so new connections keep that provider's IP address. The SDK
// dials a client id location directly (connect's fixed destination: nothing is
// discovered and nothing replaces it), and the location is not marked as a
// network peer, so the provider keeps carrying the traffic as the public exit
// it already is. The rows are the user's own current exits, so this pins one
// of them; it is not a way to browse or pick from all providers.
//
// On a row reached through an extender, the stay pins the extender too
// (EXTENDER.md K10): the location carries its address, and the SDK reaches the
// provider through that extender and nothing else, so the stay names it.

/// What a provider row shows for "Stay on this exit".
enum StayOnExitState: Equatable {
    case none
    /// the selected row offers the action, through `extenderIp` alone when set
    case offer(extenderIp: String?)
    /// the connection already stays on this provider, through `extenderIp`
    /// alone when the stay pinned one
    case staying(extenderIp: String?)
}

/// The selected row offers to stay on its provider; the provider the connection
/// already stays on says so instead, selected or not. `stayingClientId` is the
/// client id of the current location when it is a client id location (a stayed
/// exit or a network peer), and `stayingExtenderIp` the extender it pins.
///
/// The offer pins the row's first extender, its dot's outermost ring, when the
/// device keeps a pin (`pinsExtender`). During a transport migration a row
/// briefly carries two, in address order; the stay text then names the one
/// pinned.
func stayOnExitState(
    _ row: ProviderLocationRow,
    selectedClientId: String?,
    stayingClientId: String?,
    stayingExtenderIp: String?,
    pinsExtender: Bool
) -> StayOnExitState {
    let clientId = row.id
    if clientId.isEmpty {
        return .none
    }
    if let stayingClientId, clientId.caseInsensitiveCompare(stayingClientId) == .orderedSame {
        return .staying(extenderIp: stayingExtenderIp)
    }
    if let selectedClientId, clientId.caseInsensitiveCompare(selectedClientId) == .orderedSame {
        return .offer(extenderIp: pinsExtender ? row.extenders.first?.ip : nil)
    }
    return .none
}

/// The extender `location` stays on its exit through: only a client id
/// location carries one, and nil when it pins none.
func stayOnExitPinnedExtenderIp(_ location: SdkConnectLocation?) -> String? {
    guard let location, location.connectLocationId?.clientId != nil else {
        return nil
    }
    let extenderIp = location.extenderIp.trimmingCharacters(in: .whitespaces)
    return extenderIp.isEmpty ? nil : extenderIp
}

/// An extender address set inside a sentence: isolated, so an IPv6 address
/// keeps its order in a right-to-left translation.
func stayOnExitExtenderAddress(_ extenderIp: String) -> String {
    "\u{2068}\(extenderIp)\u{2069}"
}

/// "018f…5c6d": the first and last four characters of a client id, the form the
/// Android connect drawer shows a client id location in. A short id is returned
/// as it is.
func shortClientId(_ clientId: String) -> String {
    let id = clientId.trimmingCharacters(in: .whitespaces)
    if id.count <= 12 {
        return id
    }
    return "\(id.prefix(4))…\(id.suffix(4))"
}

/// "018f…5c6d · Berlin, Germany": the short client id, which is what makes the
/// location one provider, then the city (or the region) and the country. The
/// id comes first so a narrow drawer trims the place rather than the id. Just
/// the short id when the server does not know where the provider is.
func stayOnExitName(_ row: ProviderLocationRow) -> String {
    let shortId = shortClientId(row.id)
    guard row.hasLocation else {
        return shortId
    }
    let place = [row.city.isEmpty ? row.region : row.city, row.country]
        .filter { !$0.isEmpty }
        .joined(separator: ", ")
    return place.isEmpty ? shortId : "\(shortId) · \(place)"
}

/// The location "Stay on this exit" connects to: the provider alone, by its
/// client id, as a public exit rather than one of the user's own network peers
/// (which would egress under the network provide mode), and through
/// `extenderIp` alone when the stay pins the row's extender.
func stayOnExitLocation(_ row: ProviderLocationRow, extenderIp: String?) -> SdkConnectLocation {
    let location = SdkConnectLocation()
    let locationId = SdkConnectLocationId()
    locationId.clientId = row.clientId
    location.connectLocationId = locationId
    location.name = stayOnExitName(row)
    location.city = row.city
    location.region = row.region
    location.country = row.country
    location.countryCode = row.countryCode
    location.networkPeer = false
    location.extenderIp = extenderIp ?? ""
    return location
}
