//
//  AdvancedSettingsEditor.swift
//  URnetwork
//
//  The Advanced editor (owner, 2026-12-07; design1207 AdvancedEditor): the
//  advanced provider settings the sdk keeps, in sections.
//
//  - Providers: the fewest and the most providers, stepped within the sdk's
//    bounds; the sdk clamps the two against each other.
//  - Exit type, Pro: residential exits only and a unique IP. Without Pro a
//    switch turned on opens the upgrade sheet instead (turning one off always
//    works). The device's exit filter status says when the server refused the
//    filter (with Get Pro), has no residential or unique exit to give, or
//    limits the unique exit's changes; the sdk puts a unique IP's status
//    first. The sdk says which rows pick: the carrier and the Fixed IP
//    backup grey out with its reason's note under each.
//  - Speed check: a row for every connected provider, where it is, its
//    latency and speed in the tone the sdk gives, and the indicator the sdk
//    chooses; the button the sdk says (Test connected providers, Stop
//    testing, or off); a row's remove where the sdk allows it (iOS: the
//    provider lists' swipe; macOS: a remove button); and Remove slow
//    providers. Not connected, or connected before the first provider, a
//    line says so in place of the rows.
//  - Mobile carrier: the carrier, any by default, picked from the carriers
//    the server lists where the connection would draw, which the panel asks
//    for while the picker shows; the status says when the server could not
//    filter by it.
//  - Excluded locations: their count, and Settings › Excluded exit locations.
//  - Fixed IP backup, in every mode (owner, 2026-12-08): the exit or place
//    Fixed IP falls back to, picked from a search of the location list; its
//    row picks as the sdk says (Fixed IP on, a unique IP off).
//  - Nearby locations, on by default, in every mode (owner, 2026-12-29).
//  - Post Quantum Encryption, on by default, where the sdk says its row shows.
//  - Reset to defaults, and Done.
//
//  No rule lives here (connect CODESTYLE, "SDK"): the editor draws the sdk's
//  Advanced panel (AdvancedSettingsViewController), its snapshot through
//  AdvancedSettingsStore.panel, with the app's strings, and calls its
//  actions. Every value, bound, state and choice of what to draw is the
//  snapshot's.
//

import SwiftUI
import URnetworkSdk

/// The editor's pushed screens.
enum AdvancedEditorDestination: Hashable {
    case carrier
    case excludedLocations
    case fixedIpBackup
}

struct AdvancedSettingsEditor: View {

    @EnvironmentObject var themeManager: ThemeManager
    @EnvironmentObject var advancedSettingsStore: AdvancedSettingsStore

    let urApiService: UrApiServiceProtocol
    let isPro: Bool
    // closes the editor, then opens the upgrade sheet at the entry
    let openUpgrade: (PaywallEntry) -> Void
    let dismiss: () -> Void

    // a speed check row's height, its two lines and their padding, scaled
    // with the text: on iOS the rows are a list, for the swipe to remove,
    // which cannot size itself inside the editor's scroll view
    @ScaledMetric(relativeTo: .body) private var speedCheckRowHeight = AdvancedSpeedCheckRowView.height

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: KitSpace.m) {
                    if let panel = advancedSettingsStore.panel {
                        providersSection(panel)
                        exitTypeSection(panel)
                        speedCheckSection(panel)
                        carrierSection(panel)
                        excludedLocationsSection(panel)
                        fixedIpBackupSection(panel)
                        nearbyLocationsSection(panel)
                        if panel.postQuantumEncryptionAvailable {
                            postQuantumSection(panel)
                        }
                    } else {
                        ProgressView()
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, KitSpace.xxl)
                    }
                }
                .padding(.horizontal, KitSpace.l)
                .padding(.top, KitSpace.s)
                .padding(.bottom, KitSpace.l)
                .frame(maxWidth: TabletLayout.contentWidth)
                .frame(maxWidth: .infinity)
            }
            .safeAreaInset(edge: .bottom) {
                bottomBar
            }
            .background(themeManager.currentTheme.backgroundColor)
            .navigationTitle("Advanced")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(action: dismiss) {
                        Image(systemName: "xmark")
                    }
                    .accessibilityLabel(Text("Close"))
                }
            }
            .navigationDestination(for: AdvancedEditorDestination.self) { destination in
                switch destination {
                case .carrier:
                    CarrierPicker()
                        .navigationTitle("Carrier")
                case .excludedLocations:
                    ExcludedExitLocationsView(api: urApiService)
                        .navigationTitle("Excluded exit locations")
                case .fixedIpBackup:
                    FixedIpBackupPicker(api: urApiService)
                        .navigationTitle("Backup exit")
                }
            }
        }
        .presentationBackgroundIfAvailable(themeManager.currentTheme.backgroundColor)
    }

    // MARK: sections

    private func providersSection(_ panel: AdvancedPanel) -> some View {
        section(Text("Providers")) {
            stepperRow(
                Text("Fewest providers"),
                value: panel.minProviders,
                lowerBound: panel.minProvidersLowerBound,
                upperBound: panel.minProvidersUpperBound,
                step: { advancedSettingsStore.stepMinProviders($0) }
            )
            stepperRow(
                Text("Most providers"),
                value: panel.maxProviders,
                lowerBound: panel.maxProvidersLowerBound,
                upperBound: panel.maxProvidersUpperBound,
                step: { advancedSettingsStore.stepMaxProviders($0) }
            )
            note(Text("Web and Streaming use both. Auto uses only the most."))
        }
    }

    private func exitTypeSection(_ panel: AdvancedPanel) -> some View {
        section(Text("Exit type"), proBadge: true) {
            switchRow(
                Text("Residential exits only"),
                note: Text("Home internet connections, checked in the last day. Same rule as hosted proxies."),
                isOn: panel.residentialOnly,
                set: { on in
                    if isPro || !on {
                        advancedSettingsStore.setResidentialOnly(on)
                    } else {
                        openUpgrade(.getPro)
                    }
                }
            )
            switchRow(
                Text("Unique IP"),
                note: Text("An exit no other device in your network uses."),
                isOn: panel.uniqueIp,
                set: { on in
                    if isPro || !on {
                        advancedSettingsStore.setUniqueIp(on)
                    } else {
                        openUpgrade(.featureGate(SdkPaywallFeatureUniqueExit))
                    }
                }
            )
            if panel.uniqueIp {
                newAddress(panel)
            }
            switch panel.exitFilterStatus {
            case SdkExitFilterStatusUpgradeRequired:
                // the server refused the filter: the network is not on Pro
                status(Text("Residential exits only is part of Pro."))
                Button(action: { openUpgrade(.getPro) }) {
                    Text("Get Pro")
                        .font(themeManager.currentTheme.bodyBoldFont)
                        .foregroundColor(.urPink)
                }
                .buttonStyle(.plain)
            case SdkExitFilterStatusNoResidentialSupply:
                status(Text("No residential exits are available here right now."))
            case SdkExitFilterStatusNoUniqueSupply:
                status(Text("No unique exit is available here right now."))
            case SdkExitFilterStatusUniqueRateLimited:
                status(Text("Too many unique exit changes. Try again later."))
            default:
                EmptyView()
            }
        }
    }

    /// Unique IP's New address, in the secondary style, and the sdk's note
    /// under it (AdvancedNewAddressNote*). The note's place is as tall as the
    /// longest one in the language, so a note that comes, changes or goes moves
    /// nothing under it.
    private func newAddress(_ panel: AdvancedPanel) -> some View {
        VStack(alignment: .leading, spacing: KitSpace.s) {
            Button(action: { advancedSettingsStore.requestNewAddress() }) {
                Text("New address")
                    .font(themeManager.currentTheme.bodyFont)
                    .foregroundColor(themeManager.currentTheme.textColor)
                    .frame(maxWidth: .infinity, minHeight: 44)
                    .overlay(
                        RoundedRectangle(cornerRadius: KitRadius.group)
                            .stroke(ThemePalette.accentMarkColor, lineWidth: 1)
                    )
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(!panel.newAddressEnabled)
            .opacity(panel.newAddressEnabled ? 1 : 0.5)

            ZStack(alignment: .topLeading) {
                ForEach(Self.newAddressNotes, id: \.self) { note in
                    newAddressNote(note)
                        .hidden()
                }
                newAddressNote(panel.newAddressNote)
            }
        }
    }

    // every note, for the room the note's place keeps
    private static let newAddressNotes = [
        SdkAdvancedNewAddressNoteNotConnected,
        SdkAdvancedNewAddressNoteChanging,
        SdkAdvancedNewAddressNoteChanged,
        SdkAdvancedNewAddressNoteUnconfirmed,
        SdkAdvancedNewAddressNoteRateLimited,
        SdkAdvancedNewAddressNoteNoSupply,
        SdkAdvancedNewAddressNoteFailed,
    ]

    /// What became of New address; what went wrong has the look of the exit
    /// filter's lines.
    @ViewBuilder
    private func newAddressNote(_ name: String) -> some View {
        switch name {
        case SdkAdvancedNewAddressNoteNotConnected:
            note(Text("Works while you're connected to a location."))
        case SdkAdvancedNewAddressNoteChanging:
            note(Text("Changing address…"))
        case SdkAdvancedNewAddressNoteChanged:
            note(Text("Address changed."))
        case SdkAdvancedNewAddressNoteUnconfirmed:
            note(Text("We couldn't confirm that the address changed."))
        case SdkAdvancedNewAddressNoteRateLimited:
            status(Text("You can get a new address once a minute and up to 60 times a day. Try again later."))
        case SdkAdvancedNewAddressNoteNoSupply:
            status(Text("No other unique IP is available in this location right now. This device keeps its current one."))
        case SdkAdvancedNewAddressNoteFailed:
            status(Text("Couldn't change the address. Try again in a minute."))
        default:
            EmptyView()
        }
    }

    /// The note under a greyed row, for the sdk's reason (AdvancedRowReason*):
    /// nil for a row that picks, and for a reason this app does not know.
    private func reasonText(_ reason: String) -> Text? {
        switch reason {
        case SdkAdvancedRowReasonUniqueIp:
            return Text("Not used while Unique IP is on.")
        case SdkAdvancedRowReasonFixedIpOff:
            return Text("Works with Fixed IP on.")
        default:
            return nil
        }
    }

    /// A line of what the server said about the exit filters.
    private func status(_ text: Text) -> some View {
        text
            .font(themeManager.currentTheme.secondaryBodyFont)
            .foregroundColor(.urAmber)
            .fixedSize(horizontal: false, vertical: true)
    }

    private func speedCheckSection(_ panel: AdvancedPanel) -> some View {
        section(Text("Speed check")) {
            note(Text("Measure latency and speed through each connected provider, then drop the slow ones."))

            // the button the sdk says: Test connected providers; Stop testing
            // while a test runs (owner, 2026-12-07), in the secondary style,
            // in the same place and size; or off, with nothing to test
            let stops = panel.speedButton == SdkProviderSpeedButtonStop
            let off = panel.speedButton == SdkProviderSpeedButtonDisabled
            Button(action: {
                if stops {
                    advancedSettingsStore.stopTest()
                } else {
                    advancedSettingsStore.testConnectedProviders()
                }
            }) {
                Group {
                    if stops {
                        Text("Stop testing")
                            .foregroundColor(themeManager.currentTheme.textColor)
                    } else {
                        Text("Test connected providers")
                            .foregroundColor(themeManager.currentTheme.textColor)
                    }
                }
                .font(themeManager.currentTheme.bodyFont)
                .frame(maxWidth: .infinity, minHeight: 44)
                .overlay(
                    RoundedRectangle(cornerRadius: KitRadius.group)
                        .stroke(
                            themeManager.currentTheme.borderEmphasisColor,
                            lineWidth: 1
                        )
                )
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(off)
            .opacity(off ? 0.5 : 1)

            speedCheckContent(panel)

            // the slow and the legacy providers (owner, 2026-12-09: "Call it
            // remove slow and legacy providers"), as the sdk decides
            Button(action: { advancedSettingsStore.removeSlowProviders() }) {
                Text("Remove slow and legacy providers")
                    .font(themeManager.currentTheme.bodyBoldFont)
                    .foregroundColor(.urPink)
            }
            .buttonStyle(.plain)
            .disabled(!panel.speedHasSlowProviders)
            .opacity(panel.speedHasSlowProviders ? 1 : 0.5)
        }
    }

    /// The rows, or in their place why there are none: not connected, or
    /// connected before the first provider.
    @ViewBuilder
    private func speedCheckContent(_ panel: AdvancedPanel) -> some View {
        if !panel.speedConnected {
            note(Text("Connect to test your providers."))
        } else if panel.speedRows.isEmpty {
            note(Text("Finding providers…"))
        } else {
            speedCheckRowList(panel.speedRows)
        }
    }

    /// A row for every connected provider, in the sdk's order, each with its
    /// remove where the sdk allows one.
    @ViewBuilder
    private func speedCheckRowList(_ rows: [AdvancedPanelSpeedRow]) -> some View {
        #if os(iOS)
        // the provider lists' swipe: a list, which does not scroll in the
        // editor's scroll view, as tall as its rows
        List {
            ForEach(rows) { row in
                AdvancedSpeedCheckRowView(row: row)
                    .frame(height: speedCheckRowHeight)
                    .listRowInsets(EdgeInsets())
                    .listRowSeparator(.hidden)
                    .listRowBackground(themeManager.currentTheme.tintedBackgroundBase)
                    // swipe alone never removes: the remove has to be tapped
                    // (allowsFullSwipe: false), as in the provider list.
                    // VoiceOver lists it as the row's action
                    .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                        if row.removable {
                            Button(role: .destructive) {
                                advancedSettingsStore.removeProvider(row)
                            } label: {
                                Label("Remove provider", systemImage: "trash")
                            }
                        }
                    }
            }
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .scrollDisabled(true)
        .environment(\.defaultMinListRowHeight, speedCheckRowHeight)
        .frame(height: speedCheckRowHeight * CGFloat(rows.count))
        #else
        VStack(spacing: 0) {
            ForEach(rows) { row in
                HStack(spacing: KitSpace.s) {
                    AdvancedSpeedCheckRowView(row: row)
                    if row.removable {
                        Button(action: { advancedSettingsStore.removeProvider(row) }) {
                            Image(systemName: "trash")
                                .foregroundColor(themeManager.currentTheme.textMutedColor)
                                .frame(width: 28, height: 28)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .help(Text("Remove provider"))
                        .accessibilityLabel(Text("Remove provider"))
                    } else {
                        // the trash's place, kept so the rows line up
                        Color.clear
                            .frame(width: 28, height: 28)
                            .accessibilityHidden(true)
                    }
                }
                .frame(height: speedCheckRowHeight)
            }
        }
        #endif
    }

    private func carrierSection(_ panel: AdvancedPanel) -> some View {
        section(Text("Mobile carrier")) {
            NavigationLink(value: AdvancedEditorDestination.carrier) {
                valueRow(
                    Text("Carrier"),
                    value: panel.carrierId.isEmpty ? Text("Any") : Text(verbatim: panel.carrierName),
                    chevron: true
                )
            }
            .buttonStyle(.plain)
            // the sdk says whether the row picks, and why not
            .disabled(!panel.carrierEnabled)
            .opacity(panel.carrierEnabled ? 1 : 0.5)
            if let reason = reasonText(panel.carrierReason) {
                note(reason)
            }
            if panel.exitFilterStatus == SdkExitFilterStatusCarrierUnsupported {
                // the server answered without the carrier filter
                status(Text("Needs carrier data on each provider first."))
            }
        }
    }

    private func excludedLocationsSection(_ panel: AdvancedPanel) -> some View {
        section(Text("Excluded locations")) {
            NavigationLink(value: AdvancedEditorDestination.excludedLocations) {
                valueRow(
                    Text("Excluded exit locations"),
                    value: Text(panel.excludedLocationCount, format: .number),
                    chevron: true
                )
            }
            .buttonStyle(.plain)
            note(Text("The same list as Settings → Excluded exit locations."))
        }
    }

    private func fixedIpBackupSection(_ panel: AdvancedPanel) -> some View {
        section(Text("Fixed IP backup")) {
            NavigationLink(value: AdvancedEditorDestination.fixedIpBackup) {
                valueRow(
                    Text("Backup exit"),
                    value: panel.fixedIpBackup.map { Text(verbatim: locationDisplayName($0)) } ?? Text("None"),
                    chevron: true
                )
            }
            .buttonStyle(.plain)
            // the sdk says whether the row picks, and why not; the row shows
            // the backup either way, over the reason it is greyed, or the
            // backup's own note
            .disabled(!panel.fixedIpBackupEnabled)
            .opacity(panel.fixedIpBackupEnabled ? 1 : 0.5)
            note(reasonText(panel.fixedIpBackupReason)
                ?? Text("Used only if the fixed exit goes offline. Works with Fixed IP on."))
        }
    }

    /// One switch, which is its own title.
    private func nearbyLocationsSection(_ panel: AdvancedPanel) -> some View {
        section(nil) {
            switchRow(
                Text("Use nearby locations"),
                note: Text("If no provider is available in the place you chose, connect through one in the same region or country."),
                isOn: panel.useNearbyLocations,
                set: { advancedSettingsStore.setUseNearbyLocations($0) }
            )
            if panel.exitFilterStatus == SdkExitFilterStatusNoLocationSupply {
                // off, and the chosen place has no provider
                status(Text("No provider is available here right now."))
            }
        }
    }

    private func postQuantumSection(_ panel: AdvancedPanel) -> some View {
        section(nil) {
            switchRow(
                Text("Post Quantum Encryption"),
                note: nil,
                isOn: panel.postQuantumEncryption,
                set: { advancedSettingsStore.setPostQuantumEncryption($0) }
            )
        }
    }

    private var bottomBar: some View {
        VStack(spacing: 0) {
            Divider()
            HStack(spacing: KitSpace.m) {
                Button(action: { advancedSettingsStore.resetToDefaults() }) {
                    Text("Reset to defaults")
                        .font(themeManager.currentTheme.bodyBoldFont)
                        .foregroundColor(.urPink)
                }
                .buttonStyle(.plain)
                .disabled(advancedSettingsStore.panel == nil)

                Spacer()

                UrButton(text: "Done", action: dismiss, isFullWidth: false)
            }
            .padding(.horizontal, KitSpace.l)
            .padding(.vertical, KitSpace.m)
        }
        .background(themeManager.currentTheme.backgroundColor)
    }

    // MARK: parts

    /// A card: its title when it has one, the Pro badge when the section
    /// needs Pro, then its rows.
    private func section<Content: View>(
        _ title: Text?,
        proBadge: Bool = false,
        @ViewBuilder content: () -> Content
    ) -> some View {
        VStack(alignment: .leading, spacing: KitSpace.m) {
            if let title {
                HStack(spacing: KitSpace.s) {
                    title
                        .font(themeManager.currentTheme.secondaryBodyFont)
                        .foregroundColor(themeManager.currentTheme.textMutedColor)
                    if proBadge {
                        Text("Pro")
                            .font(themeManager.currentTheme.kitCaptionFont)
                            .foregroundColor(.urReferralGoldInk)
                            .padding(.horizontal, KitSpace.s)
                            .padding(.vertical, KitSpace.xs)
                            .background(introProGold)
                            .cornerRadius(KitRadius.small)
                    }
                }
            }
            content()
        }
        .padding(KitSpace.l)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(themeManager.currentTheme.tintedBackgroundBase)
        .cornerRadius(KitRadius.group)
    }

    private func note(_ text: Text) -> some View {
        text
            .font(themeManager.currentTheme.secondaryBodyFont)
            .foregroundColor(themeManager.currentTheme.textMutedColor)
            .fixedSize(horizontal: false, vertical: true)
    }

    /// A label, and the count in a pill between Fewer and More, each off at
    /// the sdk's bound; a tap steps the count by one (the sdk steps from the
    /// count when the step runs, so each tap counts). Each is 44 pt to touch.
    private func stepperRow(
        _ label: Text,
        value: Int,
        lowerBound: Int,
        upperBound: Int,
        step: @escaping (Int) -> Void
    ) -> some View {
        HStack(spacing: KitSpace.m) {
            label
                .font(themeManager.currentTheme.bodyFont)
                .foregroundColor(themeManager.currentTheme.textColor)
                .frame(maxWidth: .infinity, alignment: .leading)

            HStack(spacing: 0) {
                Button(action: { step(-1) }) {
                    Image(systemName: "minus")
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .disabled(value <= lowerBound)
                .accessibilityLabel(Text("Fewer"))

                Text(value, format: .number)
                    .font(themeManager.currentTheme.bodyFont)
                    .frame(minWidth: 28)

                Button(action: { step(1) }) {
                    Image(systemName: "plus")
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .disabled(upperBound <= value)
                .accessibilityLabel(Text("More"))
            }
            .foregroundColor(themeManager.currentTheme.textColor)
            .overlay(
                Capsule()
                    .stroke(themeManager.currentTheme.borderEmphasisColor, lineWidth: 1)
            )
        }
    }

    /// A label, over its note when it has one, and a switch.
    private func switchRow(
        _ label: Text,
        note: Text?,
        isOn: Bool,
        set: @escaping (Bool) -> Void
    ) -> some View {
        Toggle(isOn: Binding(get: { isOn }, set: set)) {
            VStack(alignment: .leading, spacing: KitSpace.xs) {
                label
                    .font(themeManager.currentTheme.bodyFont)
                    .foregroundColor(themeManager.currentTheme.textColor)
                if let note {
                    note
                        .font(themeManager.currentTheme.secondaryBodyFont)
                        .foregroundColor(themeManager.currentTheme.textMutedColor)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .toggleStyle(.switch)
    }

    /// A label, its value, and a chevron when the row opens something.
    private func valueRow(_ label: Text, value: Text, chevron: Bool) -> some View {
        HStack(spacing: KitSpace.m) {
            label
                .font(themeManager.currentTheme.bodyFont)
                .foregroundColor(themeManager.currentTheme.textColor)
                .frame(maxWidth: .infinity, alignment: .leading)
            value
                .font(themeManager.currentTheme.secondaryBodyFont)
                .foregroundColor(themeManager.currentTheme.textMutedColor)
                .lineLimit(1)
            if chevron {
                Image(systemName: "chevron.right")
                    .foregroundColor(themeManager.currentTheme.textMutedColor)
                    .accessibilityHidden(true)
            }
        }
        .frame(minHeight: 44)
        .contentShape(Rectangle())
    }
}

/// One provider's row in the speed check, as the sdk made it to draw (owner,
/// 2026-12-07: "the latency and speed should be combined into a single
/// component with a single progress spinner ... aligned to the right side of
/// the row"):
///
/// - where it is, the sdk's place, on one line ("Location unknown" when it
///   has none);
/// - its latency and speed on one line, "42 ms · 24 Mbps", a value not yet
///   measured "—" with its unit kept, " · Slow" after a slow provider's,
///   "Speed test not supported" in place of a legacy provider's speed, after
///   its latency, and "No answer" in their place when it answered no ping, in
///   the tone the sdk gives the line;
/// - at the right edge the indicator the sdk chooses, in a box always kept
///   for it: a ring with the sdk's progress, a spinner, a dash, or nothing.
///
/// VoiceOver reads it as one: the place, then the values or the state.
struct AdvancedSpeedCheckRowView: View {

    #if os(iOS)
    static let height: CGFloat = 56
    #else
    static let height: CGFloat = 44
    #endif

    /// The indicator's box, kept whether it shows or not, so the lines never
    /// move.
    static let indicatorBox: CGFloat = 20

    @EnvironmentObject var themeManager: ThemeManager

    let row: AdvancedPanelSpeedRow

    var body: some View {
        HStack(spacing: KitSpace.m) {
            VStack(alignment: .leading, spacing: KitSpace.xs) {
                Text(verbatim: row.place.isEmpty ? String(localized: "Location unknown") : row.place)
                    .font(themeManager.currentTheme.bodyFont)
                    .foregroundColor(themeManager.currentTheme.textColor)
                    .lineLimit(1)
                    .truncationMode(.tail)
                Text(verbatim: lineText)
                    .font(themeManager.currentTheme.secondaryBodyFont)
                    .monospacedDigit()
                    .foregroundColor(toneColor)
                    .lineLimit(1)
                    .truncationMode(.tail)
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            indicatorView
                .frame(width: Self.indicatorBox, height: Self.indicatorBox)
        }
        .accessibilityElement(children: .combine)
    }

    /// The second line's words: "No answer" for a provider that answered no
    /// ping, else its values.
    private var lineText: String {
        if row.state == SdkProviderSpeedStateNoAnswer {
            return String(localized: "No answer")
        }
        return Self.metricsText(latencyMillis: row.latencyMillis, speedMbps: row.speedMbps, speedAtLeast: row.speedAtLeast, slow: row.slow, legacy: row.legacy)
    }

    /// The sdk's tone of the line: the secondary text, the faint text, or the
    /// warning amber.
    private var toneColor: Color {
        switch row.tone {
        case SdkProviderSpeedToneWarning:
            return .urAmber
        case SdkProviderSpeedToneFaint:
            return themeManager.currentTheme.textFaintColor
        default:
            return themeManager.currentTheme.textMutedColor
        }
    }

    /// "42 ms · 24 Mbps" in the app's language, a value not yet measured "—"
    /// with its unit kept, "10 Mbps or more" when the test could measure no
    /// more, "Speed test not supported" in place of a legacy
    /// provider's speed, and "· Slow" after a slow provider's (the Advanced
    /// table's).
    static func metricsText(latencyMillis: Int?, speedMbps: Int?, speedAtLeast: Bool, slow: Bool, legacy: Bool) -> String {
        let latency = latencyMillis.map { String(localized: "\($0) ms") } ?? pendingText("%lld ms")
        let speed = legacy
            ? String(localized: "Speed test not supported")
            : speedMbps.map { speedAtLeast ? String(localized: "\($0) Mbps or more") : String(localized: "\($0) Mbps") } ?? pendingText("%lld Mbps")
        var parts = [latency, speed]
        if slow {
            parts.append(String(localized: "Slow", table: "Advanced"))
        }
        return parts.joined(separator: " · ")
    }

    /// A unit's string in the app's language with the dash for its number:
    /// the unit's own format, read as it is, its number put back as "—".
    static func pendingText(_ formatKey: String) -> String {
        Bundle.main.localizedString(forKey: formatKey, value: nil, table: nil)
            .replacingOccurrences(of: #"%(\d+\$)?lld"#, with: "—", options: .regularExpression)
    }

    /// The sdk's indicator.
    @ViewBuilder
    private var indicatorView: some View {
        switch row.indicator {
        case SdkProviderSpeedIndicatorRing:
            AdvancedSpeedCheckRing(progress: row.indicatorProgress)
                .accessibilityElement()
                .accessibilityLabel(row.state == SdkProviderSpeedStateTestingSpeed ? Text("Testing speed…") : Text("Testing latency…"))
                .accessibilityValue(Text(row.indicatorProgress, format: .percent.precision(.fractionLength(0))))
        case SdkProviderSpeedIndicatorSpinner:
            AdvancedSpeedCheckSpinner()
                .accessibilityElement()
                .accessibilityLabel(Text("Waiting", tableName: "Advanced"))
        case SdkProviderSpeedIndicatorDash:
            Text(verbatim: "–")
                .font(themeManager.currentTheme.secondaryBodyFont)
                .foregroundColor(themeManager.currentTheme.textMutedColor)
                .accessibilityHidden(true)
        default:
            Color.clear
                .accessibilityHidden(true)
        }
    }
}

/// A measurement being measured, as a download in the app stores: a ring in
/// the action blue that fills from 0 to 1 over a faint track, in steps with
/// Reduce Motion. The connect screen's Optimize line draws it too.
struct AdvancedSpeedCheckRing: View {

    @EnvironmentObject var themeManager: ThemeManager
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    let progress: Double

    var body: some View {
        ZStack {
            Circle()
                .stroke(themeManager.currentTheme.textMutedColor.opacity(0.25), lineWidth: 2)
            Circle()
                .trim(from: 0, to: min(1, max(0, progress)))
                .stroke(ThemePalette.accentMarkColor, style: StrokeStyle(lineWidth: 2, lineCap: .round))
                .rotationEffect(.degrees(-90))
                .animation(reduceMotion ? nil : .linear(duration: 0.25), value: progress)
        }
        .padding(KitSpace.xs)
    }
}

/// A measurement waited for, as a queued download in the app stores: a short
/// arc in the action blue turning over a faint track. Still with Reduce
/// Motion.
struct AdvancedSpeedCheckSpinner: View {

    @EnvironmentObject var themeManager: ThemeManager
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var turning = false

    var body: some View {
        ZStack {
            Circle()
                .stroke(themeManager.currentTheme.textMutedColor.opacity(0.25), lineWidth: 2)
            Circle()
                .trim(from: 0, to: 0.25)
                .stroke(ThemePalette.accentMarkColor, style: StrokeStyle(lineWidth: 2, lineCap: .round))
                .rotationEffect(.degrees(turning ? 360 : 0))
                .animation(
                    reduceMotion ? nil : .linear(duration: 1).repeatForever(autoreverses: false),
                    value: turning
                )
        }
        .padding(KitSpace.xs)
        .onAppear {
            turning = true
        }
    }
}

/// The carrier: Any, or one of the mobile carriers the server lists where a
/// connection would draw, with how many providers are on it, most first, as
/// the sdk's panel asks for them and marks the one chosen. The pick saves the
/// carrier's id with its name.
struct CarrierPicker: View {

    @EnvironmentObject var themeManager: ThemeManager
    @EnvironmentObject var advancedSettingsStore: AdvancedSettingsStore
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        List {
            Section {
                row(name: Text("Any"), detail: nil, selected: advancedSettingsStore.panel?.carrierId.isEmpty ?? true) {
                    choose(id: "", name: "")
                }

                if let panel = advancedSettingsStore.panel {
                    if panel.carriersLoading {
                        ProgressView()
                            .frame(maxWidth: .infinity, alignment: .center)
                            .listRowBackground(themeManager.currentTheme.backgroundColor)
                    } else if panel.carriersFailed {
                        SectionLoadFailedView(retry: { advancedSettingsStore.reloadCarriers() })
                            .listRowBackground(themeManager.currentTheme.backgroundColor)
                    } else {
                        ForEach(panel.carriers) { carrier in
                            row(
                                name: Text(verbatim: carrier.name),
                                detail: Text("\(carrier.providerCount) providers"),
                                selected: carrier.selected
                            ) {
                                choose(id: carrier.id, name: carrier.name)
                            }
                        }
                    }
                }
            }
        }
        .listStyle(.inset)
        .scrollContentBackground(.hidden)
        .background(themeManager.currentTheme.backgroundColor)
        // the panel asks for the carriers only while the picker shows
        .onAppear {
            advancedSettingsStore.setCarriersWanted(true)
        }
        .onDisappear {
            advancedSettingsStore.setCarriersWanted(false)
        }
    }

    private func choose(id: String, name: String) {
        advancedSettingsStore.setCarrier(id: id, name: name)
        dismiss()
    }

    private func row(name: Text, detail: Text?, selected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack {
                VStack(alignment: .leading, spacing: KitSpace.xs) {
                    name
                        .font(themeManager.currentTheme.bodyFont)
                        .foregroundColor(themeManager.currentTheme.textColor)
                    if let detail {
                        detail
                            .font(themeManager.currentTheme.secondaryBodyFont)
                            .foregroundColor(themeManager.currentTheme.textMutedColor)
                    }
                }
                Spacer()
                if selected {
                    Image(systemName: "checkmark")
                        .foregroundColor(ThemePalette.accentMarkColor)
                        .accessibilityHidden(true)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
        .listRowBackground(themeManager.currentTheme.backgroundColor)
    }
}

/// Fixed IP's backup: None, or an exit or place found by searching the
/// location list, as Excluded exit locations searches it. Best available
/// cannot be a backup (SdkCanBeFixedIpBackup).
struct FixedIpBackupPicker: View {

    @EnvironmentObject var themeManager: ThemeManager
    @EnvironmentObject var advancedSettingsStore: AdvancedSettingsStore
    @Environment(\.dismiss) private var dismiss

    // the location list's search, with a query of its own
    @StateObject private var searchStore: ProviderListStore

    init(api: UrApiServiceProtocol) {
        _searchStore = StateObject(wrappedValue: ProviderListStore(urApiService: api))
    }

    var body: some View {
        List {
            Section {
                row(name: Text("None"), selected: backup == nil) {
                    choose(nil)
                }
                if let backup {
                    row(name: Text(verbatim: locationDisplayName(backup)), selected: true) {
                        dismiss()
                    }
                }
            }

            Section {
                HStack(spacing: KitSpace.s) {
                    Image(systemName: "magnifyingglass")
                        .foregroundColor(themeManager.currentTheme.textMutedColor)
                    TextField("Search countries, regions and cities", text: $searchStore.searchQuery)
                        .textFieldStyle(.plain)
                        .autocorrectionDisabled()
                }
                .padding(KitSpace.s)
                .background(themeManager.currentTheme.tintedBackgroundBase)
                .cornerRadius(KitRadius.small)
                .listRowBackground(themeManager.currentTheme.backgroundColor)

                if searchStore.providersLoading && searchResults.isEmpty && !searchQuery.isEmpty {
                    ProgressView()
                        .frame(maxWidth: .infinity, alignment: .center)
                        .listRowBackground(themeManager.currentTheme.backgroundColor)
                }

                ForEach(searchResults, id: \.connectLocationId) { location in
                    row(name: Text(verbatim: locationDisplayName(location)), selected: isBackup(location)) {
                        choose(location)
                    }
                }
            }
        }
        .listStyle(.inset)
        .scrollContentBackground(.hidden)
        .background(themeManager.currentTheme.backgroundColor)
    }

    private var backup: SdkConnectLocation? {
        advancedSettingsStore.panel?.fixedIpBackup
    }

    private var searchQuery: String {
        searchStore.searchQuery.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// What the search found that can be a backup: its best matches first,
    /// then the rest, as the location list orders them. None before a query.
    private var searchResults: [SdkConnectLocation] {
        if searchQuery.isEmpty {
            return []
        }
        return [
            searchStore.providerBestSearchMatches,
            searchStore.providerCountries,
            searchStore.providerRegions,
            searchStore.providerCities,
            searchStore.providerDevices,
        ].joined().filter { SdkCanBeFixedIpBackup($0) }
    }

    private func isBackup(_ location: SdkConnectLocation) -> Bool {
        guard let backup, let id = location.connectLocationId else {
            return false
        }
        return backup.connectLocationId?.cmp(id) == 0
    }

    private func choose(_ location: SdkConnectLocation?) {
        advancedSettingsStore.setFixedIpBackup(location)
        dismiss()
    }

    private func row(name: Text, selected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack {
                name
                    .font(themeManager.currentTheme.bodyFont)
                    .foregroundColor(themeManager.currentTheme.textColor)
                Spacer()
                if selected {
                    Image(systemName: "checkmark")
                        .foregroundColor(ThemePalette.accentMarkColor)
                        .accessibilityHidden(true)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
        .listRowBackground(themeManager.currentTheme.backgroundColor)
    }
}
