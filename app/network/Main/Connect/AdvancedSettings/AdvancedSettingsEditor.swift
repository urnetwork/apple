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
//  - Speed check: the device's speed check, open while the editor is: Test
//    connected providers, each provider's latency and speed, and Remove slow
//    providers, which the sdk decides.
//  - Mobile carrier: the carrier, any by default, picked from the carriers
//    the server lists where the connection would draw; the status says when
//    the server could not filter by it.
//  - Excluded locations: their count, and Settings › Excluded exit locations.
//  - Fixed IP backup, only with Fixed IP on: the exit or place Fixed IP falls
//    back to, picked from a search of the location list.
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
                        if fixedIpOn {
                            fixedIpBackupSection(state)
                        }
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

            Button(action: { advancedSettingsStore.testConnectedProviders() }) {
                Group {
                    if advancedSettingsStore.speedCheckRunning {
                        Text("Testing…")
                    } else {
                        Text("Test connected providers")
                    }
                }
                .font(themeManager.currentTheme.bodyFont)
                .foregroundColor(themeManager.currentTheme.textColor)
                .frame(maxWidth: .infinity, minHeight: 44)
                .overlay(
                    RoundedRectangle(cornerRadius: 12)
                        .stroke(themeManager.currentTheme.accentColor, lineWidth: 1)
                )
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(advancedSettingsStore.speedCheckRunning)

            Grid(alignment: .leading, horizontalSpacing: 8, verticalSpacing: 6) {
                GridRow {
                    Text("Provider")
                    Text("Latency")
                    Text("Speed")
                }
                .font(.system(size: 12))
                .foregroundColor(themeManager.currentTheme.textMutedColor)

                ForEach(advancedSettingsStore.speedCheckRows) { row in
                    GridRow {
                        Text(verbatim: speedCheckPlace(row))
                            .lineLimit(1)
                        if let latencyMillis = row.latencyMillis {
                            Text("\(latencyMillis) ms")
                        } else {
                            Text(verbatim: "–")
                        }
                        if let speedMbps = row.speedMbps {
                            Text("\(speedMbps) Mbps")
                        } else {
                            Text(verbatim: "–")
                        }
                    }
                    .font(themeManager.currentTheme.secondaryBodyFont)
                    // a slow provider in the warning amber: Remove slow
                    // providers removes it
                    .foregroundColor(row.slow ? .urAmber : themeManager.currentTheme.textColor)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            if !advancedSettingsStore.speedCheckTested {
                Text("Run a test to see each provider here.")
                    .font(themeManager.currentTheme.secondaryBodyFont)
                    .foregroundColor(themeManager.currentTheme.textMutedColor)
            }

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

    /// Where a speed check row's provider is, as the provider list says it:
    /// its city, else its region, and its country.
    private func speedCheckPlace(_ row: AdvancedSpeedCheckRow) -> String {
        let country = locationDisplayName(isCountry: true, countryCode: row.countryCode, serverName: row.country)
        let place = row.city.isEmpty ? row.region : row.city
        let name = [place, country].filter { !$0.isEmpty }.joined(separator: ", ")
        return name.isEmpty ? "–" : name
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
            // a unique IP ignores the backup
            .disabled(state.uniqueIp)
            .opacity(state.uniqueIp ? 0.5 : 1)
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
