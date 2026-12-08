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
//    first. A unique IP ignores the carrier and the Fixed IP backup, whose
//    rows grey out while it is on, each with a note that says so.
//  - Speed check: the device's speed check, open while the editor is: a row
//    for every connected provider from the start, named as the provider list
//    names it, with its state in the test as it runs and, once done, its
//    latency and speed; Test connected providers; a row's remove (iOS: the
//    provider lists' swipe; macOS: a remove button); and Remove slow
//    providers, which the sdk decides. Not connected, or connected before
//    the first provider, a line says so in place of the rows and the test is
//    off.
//  - Mobile carrier: the carrier, any by default, picked from the carriers
//    the server lists where the connection would draw; the status says when
//    the server could not filter by it.
//  - Excluded locations: their count, and Settings › Excluded exit locations.
//  - Fixed IP backup, in every mode (owner, 2026-12-08): the exit or place
//    Fixed IP falls back to, picked from a search of the location list; its
//    row is off while Fixed IP is off, and while a unique IP is on.
//  - Reset to defaults, and Done.
//
//  No rule lives here: every value, bound and change is the sdk's, through
//  AdvancedSettingsStore.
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
    @EnvironmentObject var connectViewModel: ConnectViewModel

    let urApiService: UrApiServiceProtocol
    // the carrier list's
    let api: SdkApi?
    let isPro: Bool
    // the connect drawer's Fixed IP switch: the backup applies only with it
    let fixedIpOn: Bool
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
                VStack(spacing: 12) {
                    if let state = advancedSettingsStore.state {
                        providersSection(state)
                        exitTypeSection(state)
                        speedCheckSection
                        carrierSection(state)
                        excludedLocationsSection(state)
                        fixedIpBackupSection(state)
                    } else {
                        ProgressView()
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 32)
                    }
                }
                .padding(.horizontal, 16)
                .padding(.top, 8)
                .padding(.bottom, 16)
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
                    CarrierPicker(api: api, location: connectViewModel.selectedProvider)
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
        .onAppear {
            // the summary counts the excluded locations, which Settings
            // changes without the listener's knowledge in another process
            advancedSettingsStore.reload()
            // the device's speed check, for as long as the editor is open
            advancedSettingsStore.openSpeedCheck()
        }
        .onDisappear {
            advancedSettingsStore.closeSpeedCheck()
        }
    }

    // MARK: sections

    private func providersSection(_ state: AdvancedSettingsState) -> some View {
        section(Text("Providers")) {
            stepperRow(
                Text("Fewest providers"),
                value: state.minProviders,
                bounds: state.minProvidersBounds,
                set: { advancedSettingsStore.setMinProviders($0) }
            )
            stepperRow(
                Text("Most providers"),
                value: state.maxProviders,
                bounds: state.maxProvidersBounds,
                set: { advancedSettingsStore.setMaxProviders($0) }
            )
            note(Text("Web and Streaming use both. Auto uses only the most."))
        }
    }

    private func exitTypeSection(_ state: AdvancedSettingsState) -> some View {
        section(Text("Exit type"), proBadge: true) {
            switchRow(
                Text("Residential exits only"),
                note: Text("Home internet connections, checked in the last day. Same rule as hosted proxies."),
                isOn: state.residentialOnly,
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
                isOn: state.uniqueIp,
                set: { on in
                    if isPro || !on {
                        advancedSettingsStore.setUniqueIp(on)
                    } else {
                        openUpgrade(.featureGate(SdkPaywallFeatureUniqueExit))
                    }
                }
            )
            switch advancedSettingsStore.exitFilterStatus {
            case SdkExitFilterStatusUpgradeRequired:
                // the server refused the filter: the network is not on Pro
                status(Text("Residential exits only is part of Pro."))
                Button(action: { openUpgrade(.getPro) }) {
                    Text("Get Pro")
                        .font(themeManager.currentTheme.bodyFont.weight(.semibold))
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

    /// A line of what the server said about the exit filters.
    private func status(_ text: Text) -> some View {
        text
            .font(themeManager.currentTheme.secondaryBodyFont)
            .foregroundColor(.urAmber)
            .fixedSize(horizontal: false, vertical: true)
    }

    private var speedCheckSection: some View {
        section(Text("Speed check")) {
            note(Text("Measure latency and speed through each connected provider, then drop the slow ones."))

            // while a test runs the button stops it (owner, 2026-12-07:
            // ""speed check" testing button needs to turn into a "stop
            // testing" when testing is running"), in the secondary style, in
            // the same place and size
            Button(action: {
                if advancedSettingsStore.speedCheckRunning {
                    advancedSettingsStore.stopSpeedCheck()
                } else {
                    advancedSettingsStore.testConnectedProviders()
                }
            }) {
                Group {
                    if advancedSettingsStore.speedCheckRunning {
                        Text("Stop testing")
                            .foregroundColor(ThemePalette.inkColor)
                    } else {
                        Text("Test connected providers")
                            .foregroundColor(themeManager.currentTheme.textColor)
                    }
                }
                .font(themeManager.currentTheme.bodyFont)
                .frame(maxWidth: .infinity, minHeight: 44)
                .background(
                    RoundedRectangle(cornerRadius: 12)
                        .fill(advancedSettingsStore.speedCheckRunning ? ThemePalette.secondaryButtonColor : Color.clear)
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 12)
                        .stroke(
                            advancedSettingsStore.speedCheckRunning ? ThemePalette.secondaryButtonBorderColor : themeManager.currentTheme.accentColor,
                            lineWidth: 1
                        )
                )
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            // nothing to test: not connected, or no provider yet
            .disabled(!speedCheckCanTest && !advancedSettingsStore.speedCheckRunning)
            .opacity(speedCheckCanTest || advancedSettingsStore.speedCheckRunning ? 1 : 0.5)

            speedCheckContent

            Button(action: { advancedSettingsStore.removeSlowProviders() }) {
                Text("Remove slow providers")
                    .font(themeManager.currentTheme.bodyFont.weight(.semibold))
                    .foregroundColor(.urPink)
            }
            .buttonStyle(.plain)
            .disabled(!advancedSettingsStore.speedCheckHasSlowProviders || advancedSettingsStore.speedCheckRunning)
            .opacity(advancedSettingsStore.speedCheckHasSlowProviders && !advancedSettingsStore.speedCheckRunning ? 1 : 0.5)
        }
    }

    /// A test needs the device connected and a provider to test, and none
    /// running.
    private var speedCheckCanTest: Bool {
        advancedSettingsStore.speedCheckConnected == true
            && !advancedSettingsStore.speedCheckRows.isEmpty
            && !advancedSettingsStore.speedCheckRunning
    }

    /// The rows, or in their place why there are none: not connected, or
    /// connected before the first provider. Nothing before the first read.
    @ViewBuilder
    private var speedCheckContent: some View {
        switch advancedSettingsStore.speedCheckConnected {
        case .some(false):
            note(Text("Connect to test your providers."))
        case .some(true) where advancedSettingsStore.speedCheckRows.isEmpty:
            note(Text("Finding providers…"))
        case .some(true):
            speedCheckRowList
        case nil:
            EmptyView()
        }
    }

    /// A row for every connected provider, in the sdk's order, each with its
    /// remove.
    @ViewBuilder
    private var speedCheckRowList: some View {
        #if os(iOS)
        // the provider lists' swipe: a list, which does not scroll in the
        // editor's scroll view, as tall as its rows
        List {
            ForEach(advancedSettingsStore.speedCheckRows) { row in
                AdvancedSpeedCheckRowView(row: row, running: advancedSettingsStore.speedCheckRunning)
                    .frame(height: speedCheckRowHeight)
                    .listRowInsets(EdgeInsets())
                    .listRowSeparator(.hidden)
                    .listRowBackground(themeManager.currentTheme.tintedBackgroundBase)
                    // swipe alone never removes: the remove has to be tapped
                    // (allowsFullSwipe: false), as in the provider list.
                    // VoiceOver lists it as the row's action
                    .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                        Button(role: .destructive) {
                            advancedSettingsStore.removeSpeedCheckProvider(row)
                        } label: {
                            Label("Remove provider", systemImage: "trash")
                        }
                    }
            }
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .scrollDisabled(true)
        .environment(\.defaultMinListRowHeight, speedCheckRowHeight)
        .frame(height: speedCheckRowHeight * CGFloat(advancedSettingsStore.speedCheckRows.count))
        #else
        VStack(spacing: 0) {
            ForEach(advancedSettingsStore.speedCheckRows) { row in
                HStack(spacing: 8) {
                    AdvancedSpeedCheckRowView(row: row, running: advancedSettingsStore.speedCheckRunning)
                    Button(action: { advancedSettingsStore.removeSpeedCheckProvider(row) }) {
                        Image(systemName: "trash")
                            .foregroundColor(themeManager.currentTheme.textMutedColor)
                            .frame(width: 28, height: 28)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .help(Text("Remove provider"))
                    .accessibilityLabel(Text("Remove provider"))
                }
                .frame(height: speedCheckRowHeight)
            }
        }
        #endif
    }

    private func carrierSection(_ state: AdvancedSettingsState) -> some View {
        section(Text("Mobile carrier")) {
            NavigationLink(value: AdvancedEditorDestination.carrier) {
                valueRow(
                    Text("Carrier"),
                    value: state.carrierId.isEmpty ? Text("Any") : Text(verbatim: state.carrierName),
                    chevron: true
                )
            }
            .buttonStyle(.plain)
            // a unique IP ignores the carrier
            .disabled(state.uniqueIp)
            .opacity(state.uniqueIp ? 0.5 : 1)
            if state.uniqueIp {
                note(Text("Not used while Unique IP is on."))
            }
            if advancedSettingsStore.exitFilterStatus == SdkExitFilterStatusCarrierUnsupported {
                // the server answered without the carrier filter
                status(Text("Needs carrier data on each provider first."))
            }
        }
    }

    private func excludedLocationsSection(_ state: AdvancedSettingsState) -> some View {
        section(Text("Excluded locations")) {
            NavigationLink(value: AdvancedEditorDestination.excludedLocations) {
                valueRow(
                    Text("Excluded exit locations"),
                    value: Text(state.excludedLocationCount, format: .number),
                    chevron: true
                )
            }
            .buttonStyle(.plain)
            note(Text("The same list as Settings → Excluded exit locations."))
        }
    }

    private func fixedIpBackupSection(_ state: AdvancedSettingsState) -> some View {
        section(Text("Fixed IP backup")) {
            NavigationLink(value: AdvancedEditorDestination.fixedIpBackup) {
                valueRow(
                    Text("Backup exit"),
                    value: state.fixedIpBackup.map { Text(verbatim: locationDisplayName($0)) } ?? Text("None"),
                    chevron: true
                )
            }
            .buttonStyle(.plain)
            // the backup applies only with Fixed IP on, and a unique IP
            // ignores it: the row shows the backup either way, and is off
            .disabled(state.uniqueIp || !fixedIpOn)
            .opacity(state.uniqueIp || !fixedIpOn ? 0.5 : 1)
            if state.uniqueIp {
                note(Text("Not used while Unique IP is on."))
            }
            note(Text("Used only if the fixed exit goes offline. Works with Fixed IP on."))
        }
    }

    private var bottomBar: some View {
        VStack(spacing: 0) {
            Divider()
            HStack(spacing: 12) {
                Button(action: { advancedSettingsStore.resetToDefaults() }) {
                    Text("Reset to defaults")
                        .font(themeManager.currentTheme.bodyFont.weight(.semibold))
                        .foregroundColor(.urPink)
                }
                .buttonStyle(.plain)
                .disabled(advancedSettingsStore.state == nil)

                Spacer()

                UrButton(text: "Done", action: dismiss, isFullWidth: false)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
        }
        .background(themeManager.currentTheme.backgroundColor)
    }

    // MARK: parts

    /// A card: its title, the Pro badge when the section needs Pro, then its
    /// rows.
    private func section<Content: View>(
        _ title: Text,
        proBadge: Bool = false,
        @ViewBuilder content: () -> Content
    ) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                title
                    .font(themeManager.currentTheme.secondaryBodyFont)
                    .foregroundColor(themeManager.currentTheme.textMutedColor)
                if proBadge {
                    Text("Pro")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundColor(.urReferralGoldInk)
                        .padding(.horizontal, 7)
                        .padding(.vertical, 2)
                        .background(introProGold)
                        .cornerRadius(8)
                }
            }
            content()
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(themeManager.currentTheme.tintedBackgroundBase)
        .cornerRadius(12)
    }

    private func note(_ text: Text) -> some View {
        text
            .font(themeManager.currentTheme.secondaryBodyFont)
            .foregroundColor(themeManager.currentTheme.textMutedColor)
            .fixedSize(horizontal: false, vertical: true)
    }

    /// A label, and the count in a pill between Fewer and More, each off at
    /// its bound.
    private func stepperRow(
        _ label: Text,
        value: Int,
        bounds: ClosedRange<Int>,
        set: @escaping (Int) -> Void
    ) -> some View {
        HStack(spacing: 12) {
            label
                .font(themeManager.currentTheme.bodyFont)
                .foregroundColor(themeManager.currentTheme.textColor)
                .frame(maxWidth: .infinity, alignment: .leading)

            HStack(spacing: 0) {
                Button(action: { set(value - 1) }) {
                    Image(systemName: "minus")
                        .frame(width: 40, height: 36)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .disabled(value <= bounds.lowerBound)
                .accessibilityLabel(Text("Fewer"))

                Text(value, format: .number)
                    .font(themeManager.currentTheme.bodyFont)
                    .frame(minWidth: 28)

                Button(action: { set(value + 1) }) {
                    Image(systemName: "plus")
                        .frame(width: 40, height: 36)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .disabled(bounds.upperBound <= value)
                .accessibilityLabel(Text("More"))
            }
            .foregroundColor(themeManager.currentTheme.textColor)
            .overlay(
                Capsule()
                    .stroke(themeManager.currentTheme.borderEmphasisColor, lineWidth: 1)
            )
        }
    }

    /// A label over its note, and a switch.
    private func switchRow(
        _ label: Text,
        note: Text,
        isOn: Bool,
        set: @escaping (Bool) -> Void
    ) -> some View {
        Toggle(isOn: Binding(get: { isOn }, set: set)) {
            VStack(alignment: .leading, spacing: 3) {
                label
                    .font(themeManager.currentTheme.bodyFont)
                    .foregroundColor(themeManager.currentTheme.textColor)
                note
                    .font(themeManager.currentTheme.secondaryBodyFont)
                    .foregroundColor(themeManager.currentTheme.textMutedColor)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .toggleStyle(.switch)
    }

    /// A label, its value, and a chevron when the row opens something.
    private func valueRow(_ label: Text, value: Text, chevron: Bool) -> some View {
        HStack(spacing: 12) {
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

/// One provider's row in the speed check, live (owner, 2026-12-07: "the
/// latency and speed should be combined into a single component with a
/// single progress spinner ... the spinner should be aligned to the right
/// side of the row"):
///
/// - where it is, as the provider list names it, on one line;
/// - its latency and speed on one line, "42 ms · 24 Mbps", a value not yet
///   measured "—" with its unit kept, all faint when it was never tested and
///   no test runs, all in the warning amber with "· Slow" once a test found
///   it slow; "No answer" in the amber in place of both when it answered no
///   ping;
/// - at the right edge one indicator, in a box always kept for it: a ring
///   filling from 0 to 1 while the sdk measures its latency, then its speed;
///   a spinner while a test runs and it waits for a measurement; nothing
///   otherwise.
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

    let row: AdvancedSpeedCheckRow
    // a test runs
    let running: Bool

    var body: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: providerPlaceLabel(city: row.city, region: row.region, country: row.country))
                    .font(themeManager.currentTheme.bodyFont)
                    .foregroundColor(themeManager.currentTheme.textColor)
                    .lineLimit(1)
                    .truncationMode(.tail)
                lineView
                    .font(themeManager.currentTheme.secondaryBodyFont)
                    .monospacedDigit()
                    .lineLimit(1)
                    .truncationMode(.tail)
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            indicatorView
                .frame(width: Self.indicatorBox, height: Self.indicatorBox)
        }
        .accessibilityElement(children: .combine)
    }

    /// The second line.
    var line: AdvancedSpeedCheckLine {
        if row.state == .noAnswer {
            return .noAnswer
        }
        if row.state == .done && row.slow {
            return .metrics(latencyMillis: row.latencyMillis, speedMbps: row.speedMbps, tone: .slow)
        }
        if !running && row.state == .waiting && row.latencyMillis == nil && row.speedMbps == nil {
            return .metrics(latencyMillis: nil, speedMbps: nil, tone: .faint)
        }
        return .metrics(latencyMillis: row.latencyMillis, speedMbps: row.speedMbps, tone: .secondary)
    }

    /// The indicator at the right edge.
    var indicator: AdvancedSpeedCheckIndicator {
        switch row.state {
        case .testingLatency:
            return .latency(row.latencyProgress)
        case .testingSpeed:
            return .speed(row.speedProgress)
        case .waiting where running && (row.latencyMillis == nil || row.speedMbps == nil):
            return .queued
        default:
            return .none
        }
    }

    @ViewBuilder
    private var lineView: some View {
        switch line {
        case .noAnswer:
            Text("No answer")
                .foregroundColor(.urAmber)
        case .metrics(let latencyMillis, let speedMbps, let tone):
            Text(verbatim: Self.metricsText(latencyMillis: latencyMillis, speedMbps: speedMbps, slow: tone == .slow))
                .foregroundColor(color(of: tone))
        }
    }

    private func color(of tone: AdvancedSpeedCheckLine.Tone) -> Color {
        switch tone {
        case .secondary:
            return themeManager.currentTheme.textMutedColor
        case .faint:
            return themeManager.currentTheme.textFaintColor
        case .slow:
            return .urAmber
        }
    }

    /// "42 ms · 24 Mbps" in the app's language, a value not yet measured "—"
    /// with its unit kept, and "· Slow" after a slow provider's (the Advanced
    /// table's: the Dynamic Island's "Slow" is the internet's).
    static func metricsText(latencyMillis: Int?, speedMbps: Int?, slow: Bool) -> String {
        let latency = latencyMillis.map { String(localized: "\($0) ms") } ?? pendingText("%lld ms")
        let speed = speedMbps.map { String(localized: "\($0) Mbps") } ?? pendingText("%lld Mbps")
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

    @ViewBuilder
    private var indicatorView: some View {
        switch indicator {
        case .latency(let progress):
            AdvancedSpeedCheckRing(progress: progress)
                .accessibilityElement()
                .accessibilityLabel(Text("Testing latency…"))
                .accessibilityValue(Text(progress, format: .percent.precision(.fractionLength(0))))
        case .speed(let progress):
            AdvancedSpeedCheckRing(progress: progress)
                .accessibilityElement()
                .accessibilityLabel(Text("Testing speed…"))
                .accessibilityValue(Text(progress, format: .percent.precision(.fractionLength(0))))
        case .queued:
            AdvancedSpeedCheckSpinner()
                .accessibilityElement()
                .accessibilityLabel(Text("Waiting", tableName: "Advanced"))
        case .none:
            Color.clear
                .accessibilityHidden(true)
        }
    }
}

/// A speed check row's second line.
enum AdvancedSpeedCheckLine: Equatable {
    enum Tone: Equatable {
        // the secondary text
        case secondary
        // never tested, and no test runs
        case faint
        // a test found it slow: the warning amber, and "· Slow"
        case slow
    }
    // its latency and speed, nil for one not yet measured
    case metrics(latencyMillis: Int?, speedMbps: Int?, tone: Tone)
    // it answered no ping
    case noAnswer
}

/// A speed check row's indicator, at its right edge.
enum AdvancedSpeedCheckIndicator: Equatable {
    // its latency being measured, 0 to 1
    case latency(Double)
    // its speed being measured, 0 to 1
    case speed(Double)
    // a test runs and the row waits for a measurement
    case queued
    case none
}

/// A measurement being measured, as a download in the app stores: a ring in
/// the action blue that fills from 0 to 1 over a faint track.
struct AdvancedSpeedCheckRing: View {

    @EnvironmentObject var themeManager: ThemeManager

    let progress: Double

    var body: some View {
        ZStack {
            Circle()
                .stroke(themeManager.currentTheme.textMutedColor.opacity(0.25), lineWidth: 2)
            Circle()
                .trim(from: 0, to: min(1, max(0, progress)))
                .stroke(themeManager.currentTheme.accentColor, style: StrokeStyle(lineWidth: 2, lineCap: .round))
                .rotationEffect(.degrees(-90))
                .animation(.linear(duration: 0.25), value: progress)
        }
        .padding(2)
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
                .stroke(themeManager.currentTheme.accentColor, style: StrokeStyle(lineWidth: 2, lineCap: .round))
                .rotationEffect(.degrees(turning ? 360 : 0))
                .animation(
                    reduceMotion ? nil : .linear(duration: 1).repeatForever(autoreverses: false),
                    value: turning
                )
        }
        .padding(2)
        .onAppear {
            turning = true
        }
    }
}

/// The carrier: Any, or one of the mobile carriers the server lists where a
/// connection to the location would draw, with how many providers are on
/// it, most first (Api.FindProviderCarriers). The pick saves the carrier's id
/// with its name (LocalState.SetCarrier).
struct CarrierPicker: View {

    @EnvironmentObject var themeManager: ThemeManager
    @EnvironmentObject var advancedSettingsStore: AdvancedSettingsStore
    @Environment(\.dismiss) private var dismiss

    let api: SdkApi?
    let location: SdkConnectLocation?

    var body: some View {
        List {
            Section {
                row(name: Text("Any"), detail: nil, selected: carrierId.isEmpty) {
                    choose(id: "", name: "")
                }

                switch advancedSettingsStore.carrierList {
                case .loading:
                    ProgressView()
                        .frame(maxWidth: .infinity, alignment: .center)
                        .listRowBackground(themeManager.currentTheme.backgroundColor)
                case .failed:
                    SectionLoadFailedView(retry: load)
                        .listRowBackground(themeManager.currentTheme.backgroundColor)
                case .loaded(let carriers):
                    ForEach(carriers) { carrier in
                        row(
                            name: Text(verbatim: carrier.name),
                            detail: Text("\(carrier.providerCount) providers"),
                            selected: carrier.id == carrierId
                        ) {
                            choose(id: carrier.id, name: carrier.name)
                        }
                    }
                }
            }
        }
        .listStyle(.inset)
        .scrollContentBackground(.hidden)
        .background(themeManager.currentTheme.backgroundColor)
        .onAppear(perform: load)
    }

    private var carrierId: String {
        advancedSettingsStore.state?.carrierId ?? ""
    }

    private func load() {
        advancedSettingsStore.loadCarriers(api: api, location: location)
    }

    private func choose(id: String, name: String) {
        advancedSettingsStore.setCarrier(id: id, name: name)
        dismiss()
    }

    private func row(name: Text, detail: Text?, selected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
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
                        .foregroundColor(themeManager.currentTheme.accentColor)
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
                HStack(spacing: 8) {
                    Image(systemName: "magnifyingglass")
                        .foregroundColor(themeManager.currentTheme.textMutedColor)
                    TextField("Search countries, regions and cities", text: $searchStore.searchQuery)
                        .textFieldStyle(.plain)
                        .autocorrectionDisabled()
                }
                .padding(8)
                .background(themeManager.currentTheme.tintedBackgroundBase)
                .cornerRadius(8)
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
        advancedSettingsStore.state?.fixedIpBackup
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
                        .foregroundColor(themeManager.currentTheme.accentColor)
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
