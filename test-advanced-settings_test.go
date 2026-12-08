package main

import (
	"encoding/json"
	"io/fs"
	"os"
	"path/filepath"
	"runtime"
	"strings"
	"testing"
)

// The connect drawer's Advanced row and its editor on iOS and macOS (owner,
// 2026-12-07: "All the mocks look good. Go ahead and fully implement on all
// apps"; design1207 Drawer and AdvancedEditor).
//
// The advanced provider settings live in the sdk's local state
// (advanced_provider_settings.go, sdk aefae2ed), with every rule there: the
// steppers' bounds and clamping, the summary the chips show, what can be a
// Fixed IP backup, and the performance profile, which replaces the 2 to 4
// providers (1 with Fixed IP) the app hard-coded. The app only reads, writes
// and draws them.
//
// Swift cannot be built here, so this reads the sources.
// Run: GOWORK=off go test -count=1 test-advanced-settings_test.go

func advancedRead(t *testing.T, rel string) string {
	t.Helper()
	_, source, _, ok := runtime.Caller(0)
	if !ok {
		t.Fatal("cannot locate the Apple source")
	}
	data, err := os.ReadFile(filepath.Join(filepath.Dir(source), rel))
	if err != nil {
		t.Fatal(err)
	}
	return advancedCode(string(data))
}

// The code of a Swift source with its comments gone, every run of white space
// one space.
func advancedCode(source string) string {
	var lines []string
	for _, line := range strings.Split(source, "\n") {
		trimmed := strings.TrimSpace(line)
		if strings.HasPrefix(trimmed, "//") || strings.HasPrefix(trimmed, "*") || strings.HasPrefix(trimmed, "/*") {
			continue
		}
		if i := strings.Index(line, " // "); i >= 0 {
			line = line[:i]
		}
		lines = append(lines, line)
	}
	return strings.Join(strings.Fields(strings.Join(lines, "\n")), " ")
}

func advancedInOrder(t *testing.T, where, code string, parts ...string) {
	t.Helper()
	from := 0
	for _, part := range parts {
		at := strings.Index(code[from:], part)
		if at < 0 {
			t.Errorf("%s: missing %q, or out of order", where, part)
			return
		}
		from += at + len(part)
	}
}

// The text from `from` to the first `to` after it.
func advancedSection(t *testing.T, where, code, from, to string) string {
	t.Helper()
	start := strings.Index(code, from)
	if start < 0 {
		t.Fatalf("%s no longer has %q", where, from)
	}
	end := strings.Index(code[start+len(from):], to)
	if end < 0 {
		t.Fatalf("%s: no %q after %q", where, to, from)
	}
	return code[start : start+len(from)+end+len(to)]
}

const (
	advancedDeviceManager = "app/network/Shared/ViewModels/DeviceManager.swift"
	advancedStore         = "app/network/Shared/ViewModels/AdvancedSettingsStore.swift"
	advancedRow           = "app/network/Main/Connect/AdvancedSettings/AdvancedSettingsRow.swift"
	advancedEditor        = "app/network/Main/Connect/AdvancedSettings/AdvancedSettingsEditor.swift"
)

// The performance profile is the sdk's: built from the drawer's options and
// the advanced settings, read back as Fixed IP by the sdk, and built again on
// each change of the advanced settings. No window size is made in the app.
func TestAdvancedPerformanceProfileIsTheSdks(t *testing.T) {
	manager := advancedRead(t, advancedDeviceManager)

	create := advancedSection(t, "DeviceManager", manager, "private func createPerformanceProfile(", "private func propagatePerformanceProfileToDevice() {")
	advancedInOrder(t, "createPerformanceProfile", create,
		"localState: SdkLocalState,",
		"case .auto: sdkWindowType = SdkWindowTypeAuto",
		"case .quality: sdkWindowType = SdkWindowTypeQuality",
		"case .speed: sdkWindowType = SdkWindowTypeSpeed",
		"return localState.buildPerformanceProfile( sdkWindowType, fixedIp: isFixedSize, allowDirect: allowDirect, postQuantumEncryption: postQuantumEncryption )")
	advancedInOrder(t, "propagatePerformanceProfileToDevice", manager,
		"private func propagatePerformanceProfileToDevice() {",
		"guard let localState = asyncLocalState?.getLocalState(), let profile = createPerformanceProfile( localState: localState,",
		"try localState.setPerformanceProfile(performanceProfile.value)",
		"device.setPerformanceProfile(performanceProfile.value)")
	if !strings.Contains(manager, "self.fixedIpSize = SdkIsFixedIpPerformanceProfile(performanceProfile)") {
		t.Error("the Fixed IP switch is not read back with SdkIsFixedIpPerformanceProfile")
	}

	// the advanced settings rebuild it, for each network space
	advancedInOrder(t, "DeviceManager.networkSpace", manager,
		"@Published private(set) var networkSpace: SdkNetworkSpace? {",
		"didSet {",
		"followAdvancedProviderSettings()")
	advancedInOrder(t, "followAdvancedProviderSettings", manager,
		"private func followAdvancedProviderSettings() {",
		"advancedProviderSettingsSub?.close()",
		"guard let localState = networkSpace?.getAsyncLocalState()?.getLocalState() else {",
		"advancedProviderSettingsSub = localState.add(AdvancedProviderSettingsListener {",
		"DispatchQueue.main.async { self?.advancedProviderSettingsChanged() }",
		"private func advancedProviderSettingsChanged() {",
		"guard !isLoadingFromDevice else { return }",
		"propagatePerformanceProfileToDevice()")

	// nothing in the app sizes a window or reads one as Fixed IP itself
	root := filepath.Dir(advancedRootFile(t))
	err := filepath.WalkDir(filepath.Join(root, "app/network"), func(path string, entry fs.DirEntry, err error) error {
		if err != nil {
			return err
		}
		if entry.IsDir() || !strings.HasSuffix(path, ".swift") {
			return nil
		}
		data, err := os.ReadFile(path)
		if err != nil {
			return err
		}
		code := advancedCode(string(data))
		for _, made := range []string{"SdkWindowSizeSettings()", "windowSizeMin = ", "windowSizeMax = ", "windowSizeMin == 1"} {
			if strings.Contains(code, made) {
				t.Errorf("%s makes or reads a window size itself (%s): the sdk builds the profile", path, made)
			}
		}
		return nil
	})
	if err != nil {
		t.Fatal(err)
	}
}

func advancedRootFile(t *testing.T) string {
	t.Helper()
	_, source, _, ok := runtime.Caller(0)
	if !ok {
		t.Fatal("cannot locate the Apple source")
	}
	return source
}

// The store reads and writes the local state on its own queue, never on the
// main actor, reads everything again on each listener fire and each write,
// and shows only the followed local state's values.
func TestAdvancedStoreReadsAndWritesTheSdkOffTheMainActor(t *testing.T) {
	store := advancedRead(t, advancedStore)

	advancedInOrder(t, "AdvancedSettingsStore.follow", store,
		"func follow(localState: SdkLocalState?) {",
		"advancedSub?.close()",
		"state = nil",
		"advancedSub = localState.add(AdvancedProviderSettingsListener {",
		"DispatchQueue.main.async { self?.reload() }",
		"reload()")
	advancedInOrder(t, "AdvancedSettingsStore.reload", store,
		"func reload() {",
		"storeQueue.async {",
		"let state = Self.read(localState)",
		"DispatchQueue.main.async { self?.show(state, from: localState) }")
	advancedInOrder(t, "AdvancedSettingsStore.write", store,
		"private func write(_ change: @escaping @Sendable (SdkLocalState) throws -> Void) {",
		"storeQueue.async {",
		"try change(localState)",
		"let state = Self.read(localState)",
		"DispatchQueue.main.async { self?.show(state, from: localState) }")
	advancedInOrder(t, "AdvancedSettingsStore.show", store,
		"private func show(_ state: AdvancedSettingsState, from localState: SdkLocalState) {",
		"guard localState === self.localState else {",
		"self.state = state")

	// every change is a local state call through write
	for _, call := range []string{
		"write { try $0.setMinProviders(minProviders) }",
		"write { try $0.setMaxProviders(maxProviders) }",
		"write { try $0.setResidentialOnly(residentialOnly) }",
		"write { try $0.setUniqueIp(uniqueIp) }",
		"write { try $0.setFixedIpBackup(location) }",
		"write { try $0.resetAdvancedToDefaults() }",
	} {
		if !strings.Contains(store, call) {
			t.Errorf("AdvancedSettingsStore lost %s", call)
		}
	}

	// the read: the sdk's values, bounds and summary, nonisolated for the
	// store queue
	read := advancedSection(t, "AdvancedSettingsStore", store, "nonisolated private static func read(", "chips: chips )")
	advancedInOrder(t, "AdvancedSettingsStore.read", read,
		"localState.getMinProvidersLowerBound()",
		"localState.getMaxProvidersLowerBound()",
		"if let summary = localState.getAdvancedSummary() {",
		"for i in 0..<summary.len() {",
		"case SdkAdvancedSummaryKindProviders: chips.append(.providers(min: item.minProviders, max: item.maxProviders))",
		"case SdkAdvancedSummaryKindResidentialOnly: chips.append(.residentialOnly)",
		"case SdkAdvancedSummaryKindUniqueIp: chips.append(.uniqueIp)",
		"case SdkAdvancedSummaryKindCarrier: chips.append(.carrier(name: item.carrierName))",
		"case SdkAdvancedSummaryKindExcludedLocations: excludedLocationCount = item.count chips.append(.excludedLocations(count: item.count))",
		"case SdkAdvancedSummaryKindFixedIpBackup: chips.append(.fixedIpBackup)",
		"default: break",
		"minProviders: localState.getMinProviders(),",
		"maxProviders: localState.getMaxProviders(),",
		"minProvidersBounds: minLower...max(minLower, localState.getMinProvidersUpperBound()),",
		"maxProvidersBounds: maxLower...max(maxLower, localState.getMaxProvidersUpperBound()),",
		"residentialOnly: localState.getResidentialOnly(),",
		"uniqueIp: localState.getUniqueIp(),",
		"carrierId: localState.getCarrierId(),",
		"carrierName: localState.getCarrierName(),",
		"fixedIpBackup: localState.getFixedIpBackup(),")

	// the carrier, by the id and name the list gave it
	if !strings.Contains(store, "write { try $0.setCarrier(id, carrierName: name) }") {
		t.Error("AdvancedSettingsStore does not save the carrier with LocalState.SetCarrier")
	}

	// followed for the network space in use, and in every window's environment
	app := advancedRead(t, "app/network/NetworkApp.swift")
	if n := strings.Count(app, "advancedSettingsStore.follow(localState: localState)"); n != 2 {
		t.Errorf("NetworkApp follows the local state for the advanced settings %d times, expected both roots", n)
	}
	if n := strings.Count(app, ".environmentObject(advancedSettingsStore)"); n != 2 {
		t.Errorf("NetworkApp gives %d roots the advanced settings store, expected both", n)
	}
}

// The row sits under the drawer's provider options, with a chip for each
// setting off its default, in the strings every platform uses.
func TestAdvancedRowUnderTheProviderOptions(t *testing.T) {
	actions := advancedRead(t, "app/network/Main/Connect/ConnectActions/ConnectActions.swift")
	advancedInOrder(t, "ConnectActions.connectDetails", actions,
		`Picker( "Connection Mode",`,
		`Text("Fixed IP")`,
		`Text("Strong Anonymization")`,
		`Text("Post Quantum Encryption")`,
		"Divider()",
		"AdvancedSettingsRow(open: openAdvanced)")

	row := advancedRead(t, advancedRow)
	advancedInOrder(t, "AdvancedSettingsRow", row,
		`Text("Advanced")`,
		"let chips = advancedSettingsStore.state?.chips ?? []",
		"AdvancedChipFlow(spacing: 6) {",
		"AdvancedSummaryChipView(chip: chip)",
		`Image(systemName: "chevron.right")`)
	advancedInOrder(t, "AdvancedSummaryChipView", row,
		"case .providers(let min, let max):",
		`if min == max { return Text("\(min) providers") }`,
		`return Text("\(min)–\(max) providers")`,
		`case .residentialOnly: return Text("Residential only")`,
		`case .uniqueIp: return Text("Unique IP")`,
		`case .carrier(let name): return Text("Carrier: \(name)")`,
		`case .excludedLocations(let count): return Text("\(count) regions excluded")`,
		`case .fixedIpBackup: return Text("Fixed IP backup")`)

	// both connect views present the editor, and open the upgrade once it
	// has closed
	for _, rel := range []string{
		"app/network/Main/Connect/ConnectView-iOS.swift",
		"app/network/Main/Connect/ConnectView-macOS.swift",
	} {
		view := advancedRead(t, rel)
		if !strings.Contains(view, "openAdvanced: { isPresentedAdvanced = true },") {
			t.Errorf("%s does not open the editor from the Advanced row", rel)
		}
		advancedInOrder(t, rel, view,
			".sheetOffTheFold(isPresented: $isPresentedAdvanced, onDismiss: {",
			"if let entry = upgradeAfterAdvanced {",
			"upgradeAfterAdvanced = nil",
			"AdvancedSettingsEditor( urApiService: urApiService, api: deviceManager.api, isPro: isPro, fixedIpOn: deviceManager.fixedIpSize, openUpgrade: { entry in upgradeAfterAdvanced = entry isPresentedAdvanced = false },",
			".environmentObject(advancedSettingsStore)",
			".environmentObject(connectViewModel)")
	}
}

// The editor: its sections in the mock's order, each change the sdk's, the
// Pro switches opening the upgrade without Pro, the backup in every mode, and
// the milestone 2 actions not offered until they are wired.
func TestAdvancedEditorAsDrawn(t *testing.T) {
	editor := advancedRead(t, advancedEditor)

	advancedInOrder(t, "AdvancedSettingsEditor.body", editor,
		"if let state = advancedSettingsStore.state {",
		"providersSection(state)",
		"exitTypeSection(state)",
		"speedCheckSection",
		"carrierSection(state)",
		"excludedLocationsSection(state) fixedIpBackupSection(state)",
		`.navigationTitle("Advanced")`,
		"ToolbarItem(placement: .cancellationAction) {",
		`.accessibilityLabel(Text("Close"))`,
		"case .excludedLocations: ExcludedExitLocationsView(api: urApiService)",
		"case .fixedIpBackup: FixedIpBackupPicker(api: urApiService)")

	advancedInOrder(t, "providersSection", editor,
		`section(Text("Providers")) {`,
		`Text("Fewest providers"), value: state.minProviders, bounds: state.minProvidersBounds, set: { advancedSettingsStore.setMinProviders($0) }`,
		`Text("Most providers"), value: state.maxProviders, bounds: state.maxProvidersBounds, set: { advancedSettingsStore.setMaxProviders($0) }`,
		`note(Text("Web and Streaming use both. Auto uses only the most."))`)
	// the steppers ask the sdk for one more or one fewer, off at its bounds
	advancedInOrder(t, "stepperRow", editor,
		"Button(action: { set(value - 1) }) {",
		".disabled(value <= bounds.lowerBound)",
		`.accessibilityLabel(Text("Fewer"))`,
		"Text(value, format: .number)",
		"Button(action: { set(value + 1) }) {",
		".disabled(bounds.upperBound <= value)",
		`.accessibilityLabel(Text("More"))`)

	advancedInOrder(t, "exitTypeSection", editor,
		`section(Text("Exit type"), proBadge: true) {`,
		`Text("Residential exits only"),`,
		"if isPro || !on { advancedSettingsStore.setResidentialOnly(on) } else { openUpgrade(.getPro) }",
		`Text("Unique IP"),`,
		"if isPro || !on { advancedSettingsStore.setUniqueIp(on) } else { openUpgrade(.featureGate(SdkPaywallFeatureUniqueExit)) }")
	// what the server said: upgrade required with Get Pro, no residential
	// supply; carrier unsupported in the carrier section
	advancedInOrder(t, "exitTypeSection's status", editor,
		"switch advancedSettingsStore.exitFilterStatus {",
		"case SdkExitFilterStatusUpgradeRequired:",
		`status(Text("Residential exits only is part of Pro."))`,
		"Button(action: { openUpgrade(.getPro) }) {",
		`Text("Get Pro")`,
		"case SdkExitFilterStatusNoResidentialSupply:",
		`status(Text("No residential exits are available here right now."))`,
		"case SdkExitFilterStatusNoUniqueSupply:",
		`status(Text("No unique exit is available here right now."))`,
		"case SdkExitFilterStatusUniqueRateLimited:",
		`status(Text("Too many unique exit changes. Try again later."))`,
		"default: EmptyView()")
	// a unique IP ignores the carrier: its row greys out while it is on (the
	// Fixed IP backup's too: TestFixedIpBackupAlwaysShown)
	for _, destination := range []string{"carrier"} {
		advancedInOrder(t, "the "+destination+" row", editor,
			"NavigationLink(value: AdvancedEditorDestination."+destination+") {",
			".buttonStyle(.plain)",
			".disabled(state.uniqueIp)",
			".opacity(state.uniqueIp ? 0.5 : 1)",
			`if state.uniqueIp { note(Text("Not used while Unique IP is on.")) }`)
	}
	if !strings.Contains(editor, `Text("Pro") .font(.system(size: 11, weight: .semibold)) .foregroundColor(.urReferralGoldInk)`) {
		t.Error("the Exit type section has no Pro badge")
	}

	speed := advancedSection(t, "AdvancedSettingsEditor", editor, "private var speedCheckSection: some View {", "private func carrierSection(")
	advancedInOrder(t, "speedCheckSection", speed,
		`section(Text("Speed check")) {`,
		"Button(action: { if advancedSettingsStore.speedCheckRunning { advancedSettingsStore.stopSpeedCheck() } else { advancedSettingsStore.testConnectedProviders() } }) {",
		"speedCheckContent",
		"Button(action: { advancedSettingsStore.removeSlowProviders() }) {",
		`Text("Remove slow providers")`,
		".disabled(!advancedSettingsStore.speedCheckHasSlowProviders || advancedSettingsStore.speedCheckRunning)")
	if strings.Contains(editor, ".disabled(true)") {
		t.Error("the editor still holds an action back for the sdk's milestone 2")
	}
	// open for as long as the editor is
	advancedInOrder(t, "AdvancedSettingsEditor's speed check", editor,
		".onAppear {", "advancedSettingsStore.openSpeedCheck()", "}",
		".onDisappear { advancedSettingsStore.closeSpeedCheck() }")

	advancedInOrder(t, "carrierSection", editor,
		`section(Text("Mobile carrier")) {`,
		"NavigationLink(value: AdvancedEditorDestination.carrier) {",
		`value: state.carrierId.isEmpty ? Text("Any") : Text(verbatim: state.carrierName),`,
		"if advancedSettingsStore.exitFilterStatus == SdkExitFilterStatusCarrierUnsupported {",
		`status(Text("Needs carrier data on each provider first."))`)
	advancedInOrder(t, "CarrierPicker", editor,
		"struct CarrierPicker: View {",
		`row(name: Text("Any"), detail: nil, selected: carrierId.isEmpty) { choose(id: "", name: "") }`,
		"switch advancedSettingsStore.carrierList {",
		"case .failed: SectionLoadFailedView(retry: load)",
		"case .loaded(let carriers):",
		`detail: Text("\(carrier.providerCount) providers"),`,
		"choose(id: carrier.id, name: carrier.name)",
		".onAppear(perform: load)",
		"advancedSettingsStore.loadCarriers(api: api, location: location)",
		"advancedSettingsStore.setCarrier(id: id, name: name)")
	if !strings.Contains(editor, "case .carrier: CarrierPicker(api: api, location: connectViewModel.selectedProvider)") {
		t.Error("the carrier picker does not list the carriers where the connection draws")
	}
	advancedInOrder(t, "excludedLocationsSection", editor,
		`section(Text("Excluded locations")) {`,
		"NavigationLink(value: AdvancedEditorDestination.excludedLocations) {",
		`Text("Excluded exit locations"), value: Text(state.excludedLocationCount, format: .number),`,
		`note(Text("The same list as Settings → Excluded exit locations."))`)
	advancedInOrder(t, "fixedIpBackupSection", editor,
		`section(Text("Fixed IP backup")) {`,
		"NavigationLink(value: AdvancedEditorDestination.fixedIpBackup) {",
		`Text("Backup exit"), value: state.fixedIpBackup.map { Text(verbatim: locationDisplayName($0)) } ?? Text("None"),`,
		`note(Text("Used only if the fixed exit goes offline. Works with Fixed IP on."))`)
	advancedInOrder(t, "bottomBar", editor,
		"Button(action: { advancedSettingsStore.resetToDefaults() }) {",
		`Text("Reset to defaults")`,
		`UrButton(text: "Done", action: dismiss, isFullWidth: false)`)

	// the backup picker: None, or a place or exit the sdk allows
	advancedInOrder(t, "FixedIpBackupPicker", editor,
		`row(name: Text("None"), selected: backup == nil) { choose(nil) }`,
		`TextField("Search countries, regions and cities", text: $searchStore.searchQuery)`,
		"].joined().filter { SdkCanBeFixedIpBackup($0) }",
		"advancedSettingsStore.setFixedIpBackup(location)")
}

// Every string the row and the editor show is in the string catalog, in
// every language the app carries.
func TestAdvancedStringsAreInTheCatalog(t *testing.T) {
	var catalog struct {
		Strings map[string]struct {
			Localizations map[string]json.RawMessage `json:"localizations"`
		} `json:"strings"`
	}
	_, source, _, _ := runtime.Caller(0)
	data, err := os.ReadFile(filepath.Join(filepath.Dir(source), "app/network/Shared/Resources/Localizable.xcstrings"))
	if err != nil {
		t.Fatal(err)
	}
	if err := json.Unmarshal(data, &catalog); err != nil {
		t.Fatal(err)
	}
	for _, key := range []string{
		"Advanced", "%lld providers", "%lld–%lld providers", "Residential only", "Unique IP",
		"Carrier: %@", "%lld regions excluded", "Fixed IP backup", "Providers", "Fewest providers",
		"Most providers", "Fewer", "More", "Web and Streaming use both. Auto uses only the most.",
		"Exit type", "Pro", "Residential exits only",
		"Home internet connections, checked in the last day. Same rule as hosted proxies.",
		"An exit no other device in your network uses.",
		"Residential exits only is part of Pro.", "No residential exits are available here right now.",
		"Speed check", "Measure latency and speed through each connected provider, then drop the slow ones.",
		"Stop testing", "Test connected providers", "%lld ms", "%lld Mbps", "Remove slow providers",
		"Testing latency…", "Testing speed…", "No answer", "Remove provider",
		"Connect to test your providers.", "Finding providers…", "Location unknown",
		"Mobile carrier", "Carrier", "Any",
		"Needs carrier data on each provider first.", "Excluded locations", "Excluded exit locations",
		"The same list as Settings → Excluded exit locations.", "Backup exit", "None",
		"Used only if the fixed exit goes offline. Works with Fixed IP on.", "Reset to defaults", "Done", "Close",
		"Search countries, regions and cities",
		"No unique exit is available here right now.", "Too many unique exit changes. Try again later.",
		"Not used while Unique IP is on.",
	} {
		entry, ok := catalog.Strings[key]
		if !ok {
			t.Errorf("%q is not in the string catalog", key)
			continue
		}
		if len(entry.Localizations) < 29 {
			t.Errorf("%q has %d languages, expected the app's 29", key, len(entry.Localizations))
		}
	}
}

// The device's side of the advanced settings (sdk milestone 2, b01066b9):
// its exit filter status, read off the main actor and on every change it
// reports, and its speed check, which the editor opens and closes, with every
// call on the store queue; the carrier list from the api.
func TestAdvancedStoreFollowsTheDevice(t *testing.T) {
	store := advancedRead(t, advancedStore)

	advancedInOrder(t, "AdvancedSettingsStore.follow(device:)", store,
		"func follow(device: SdkDeviceRemote?) {",
		"closeSpeedCheck()",
		"exitFilterStatusSub?.close()",
		`exitFilterStatus = ""`,
		"exitFilterStatusSub = device.add(ExitFilterStatusChangeListener {",
		`DispatchQueue.main.async { self?.showExitFilterStatus(status ?? "", from: device) }`,
		"storeQueue.async {",
		"let status = device.getExitFilterStatus()",
		"DispatchQueue.main.async { self?.showExitFilterStatus(status, from: device) }")
	advancedInOrder(t, "AdvancedSettingsStore.openSpeedCheck", store,
		"func openSpeedCheck() {",
		"let viewController = device.openProviderSpeedCheckViewController()",
		"speedCheckSub = viewController.add(ProviderSpeedCheckListener {",
		"DispatchQueue.main.async { self?.reloadSpeedCheck() }",
		"reloadSpeedCheck()")
	advancedInOrder(t, "AdvancedSettingsStore.closeSpeedCheck", store,
		"func closeSpeedCheck() {",
		"speedCheckSub?.close()",
		"device.close(speedCheck)",
		"speedCheck = nil")
	advancedInOrder(t, "AdvancedSettingsStore's speed check calls", store,
		"func testConnectedProviders() {", "storeQueue.async { speedCheck.testConnectedProviders() }",
		"func removeSlowProviders() {", "storeQueue.async { _ = speedCheck.removeSlowProviders() }",
		"private func reloadSpeedCheck() {", "storeQueue.async {",
		"let running = speedCheck.getRunning()",
		"let connected = speedCheck.getConnected()",
		"let hasSlowProviders = speedCheck.getHasSlowProviders()",
		"let rows = Self.speedCheckRows(speedCheck.getResults())")
	// a row: where the provider is, its latency and its speed in Mbps
	advancedInOrder(t, "AdvancedSettingsStore.speedCheckRows", store,
		"latencyMillis: result.hasLatency ? Int(result.latencyMillis.rounded()) : nil,",
		"speedMbps: result.hasSpeed ? Int((Double(result.speedBytesPerSecond) * 8 / 1_000_000).rounded()) : nil,",
		"slow: result.slow")
	advancedInOrder(t, "AdvancedSettingsStore.loadCarriers", store,
		"func loadCarriers(api: SdkApi?, location: SdkConnectLocation?) {",
		"carrierLoadRevision += 1",
		"carrierList = .loading",
		"id: carrier.carrierId, name: carrier.name, providerCount: carrier.providerCount",
		"guard let self, revision == self.carrierLoadRevision else {",
		"api.findProviderCarriers(SdkFindProviderCarriersArgsForLocation(location), callback: callback)")

	app := advancedRead(t, "app/network/NetworkApp.swift")
	if n := strings.Count(app, "advancedSettingsStore.follow(device: device)"); n != 2 {
		t.Errorf("NetworkApp follows the device for the advanced settings %d times, expected both roots", n)
	}
}

// The speed check lists every connected provider, live (owner, 2026-12-07:
// "when doing a speed check on providers in the advanced screen, we need to
// see a list of all the providers, and status updates in real time as the
// checks are running. there should be a remove icon next to each result to
// remove that provider, or use our normal swipe to reveal remove icon gesture
// on each result"). The sdk's rows are every connected provider from the
// moment the speed check opens, each with its state in the test (sdk
// 7118bd0a), and it says whether the device is connected (b4eaf673): the
// editor shows the rows as the sdk keeps them, names each provider as the
// provider list does, and removes one through the sdk. Not connected, or
// connected before the first provider, a line says so in place of the rows
// and the test is off.
func TestSpeedCheckListIsLive(t *testing.T) {
	store := advancedRead(t, advancedStore)

	// a row's state is the sdk's
	advancedInOrder(t, "AdvancedSpeedCheckState", store,
		"enum AdvancedSpeedCheckState: Equatable {",
		"case waiting", "case testingLatency", "case testingSpeed", "case done", "case noAnswer",
		"init(sdkState: String) { switch sdkState {",
		"case SdkProviderSpeedStateTestingLatency: self = .testingLatency",
		"case SdkProviderSpeedStateTestingSpeed: self = .testingSpeed",
		"case SdkProviderSpeedStateDone: self = .done",
		"case SdkProviderSpeedStateNoAnswer: self = .noAnswer",
		"default: self = .waiting")
	advancedInOrder(t, "AdvancedSettingsStore.speedCheckRows", store,
		"guard let result = list.get(i), let clientId = result.clientId?.idStr else { continue }",
		"id: clientId,",
		"state: AdvancedSpeedCheckState(sdkState: result.state),")
	// every read says whether the device is connected, and leaves out the
	// rows removed after it was queued
	advancedInOrder(t, "AdvancedSettingsStore.reloadSpeedCheck", store,
		"private func reloadSpeedCheck() {",
		"let revision = speedCheckRevision",
		"storeQueue.async {",
		"let connected = speedCheck.getConnected()",
		"self.speedCheckRemovals = self.speedCheckRemovals.filter { revision < $0.value }",
		"let shownRows = rows.filter { self.speedCheckRemovals[$0.id] == nil }",
		"self.speedCheckConnected = connected",
		"if self.speedCheckRows != shownRows { self.speedCheckRows = shownRows }")
	// a row's remove is the sdk's, on the store queue, and the row goes at
	// once, as the sdk drops it
	advancedInOrder(t, "AdvancedSettingsStore.removeSpeedCheckProvider", store,
		"func removeSpeedCheckProvider(_ row: AdvancedSpeedCheckRow) {",
		"speedCheckRevision += 1",
		"speedCheckRemovals[row.id] = speedCheckRevision",
		"speedCheckRows.removeAll { $0.id == row.id }",
		"storeQueue.async { speedCheck.removeProvider(clientId) }")
	advancedInOrder(t, "AdvancedSettingsStore.closeSpeedCheck", store,
		"func closeSpeedCheck() {", "speedCheckConnected = nil", "speedCheckRemovals = [:]")

	editor := advancedRead(t, advancedEditor)
	advancedInOrder(t, "AdvancedSettingsEditor.speedCheckCanTest", editor,
		"private var speedCheckCanTest: Bool {",
		"advancedSettingsStore.speedCheckConnected == true && !advancedSettingsStore.speedCheckRows.isEmpty && !advancedSettingsStore.speedCheckRunning")
	advancedInOrder(t, "AdvancedSettingsEditor.speedCheckContent", editor,
		"private var speedCheckContent: some View {",
		"switch advancedSettingsStore.speedCheckConnected {",
		`case .some(false): note(Text("Connect to test your providers."))`,
		`case .some(true) where advancedSettingsStore.speedCheckRows.isEmpty: note(Text("Finding providers…"))`,
		"case .some(true): speedCheckRowList")
	// iOS: the provider lists' swipe, whose remove has to be tapped; macOS: a
	// remove button
	advancedInOrder(t, "AdvancedSettingsEditor.speedCheckRowList", editor,
		"private var speedCheckRowList: some View {",
		"#if os(iOS)",
		"List { ForEach(advancedSettingsStore.speedCheckRows) { row in AdvancedSpeedCheckRowView(row: row, running: advancedSettingsStore.speedCheckRunning)",
		".swipeActions(edge: .trailing, allowsFullSwipe: false) {",
		"Button(role: .destructive) { advancedSettingsStore.removeSpeedCheckProvider(row) } label: {",
		`Label("Remove provider", systemImage: "trash")`,
		".scrollDisabled(true)",
		".frame(height: speedCheckRowHeight * CGFloat(advancedSettingsStore.speedCheckRows.count))",
		"#else",
		"Button(action: { advancedSettingsStore.removeSpeedCheckProvider(row) }) {",
		`Image(systemName: "trash")`,
		`.help(Text("Remove provider"))`,
		`.accessibilityLabel(Text("Remove provider"))`,
		"#endif")
	// a row: named as the provider list names it, what is measured so far
	// and the state while the test runs, and once done its latency and speed
	advancedInOrder(t, "AdvancedSpeedCheckRowView", editor,
		"struct AdvancedSpeedCheckRowView: View {",
		"Text(verbatim: providerPlaceLabel(city: row.city, region: row.region, country: row.country))",
		"lineView",
		"indicatorView")
	// the rows are there from the start: nothing waits for a first test
	for _, gone := range []string{"Run a test to see each provider here.", "speedCheckTested", "getTested()", "GridRow"} {
		if strings.Contains(editor, gone) || strings.Contains(store, gone) {
			t.Errorf("the speed check still has %q", gone)
		}
	}

	// one name for a provider on both screens
	locations := advancedRead(t, "app/network/Shared/Views/Connect/ProviderLocationsView.swift")
	advancedInOrder(t, "providerPlaceLabel", locations,
		"func providerPlaceLabel(_ row: ProviderLocationRow) -> String { providerPlaceLabel(city: row.city, region: row.region, country: row.country, hasLocation: row.hasLocation) }",
		"func providerPlaceLabel(city: String, region: String, country: String, hasLocation: Bool = true) -> String {",
		"let parts = [city, region, country].filter { !$0.isEmpty }",
		`return String(localized: "Location unknown")`,
		`return parts.joined(separator: ", ")`)
}

// Support inbox 10222: a provider removed on the Provider Locations screen came
// back for a second or two. The sdk now keeps a removed provider out of the
// connected provider locations until the window reports it gone, and tells
// the listeners at once (sdk 2c0803b6), so the app's own trim of the list,
// which raced the sdk's report, is gone: the removal is the view
// controller's alone.
func TestProviderRemovalLeavesTheListToTheSdk(t *testing.T) {
	locations := advancedRead(t, "app/network/Shared/ViewModels/ProviderLocationsStore.swift")
	remove := advancedSection(t, "ProviderLocationsStore", locations, "func removeProvider(_ row: ProviderLocationRow) {", "}")
	if remove != "func removeProvider(_ row: ProviderLocationRow) { viewController?.removeProvider(row.id) }" {
		t.Errorf("ProviderLocationsStore.removeProvider is %q, expected only the view controller's removal", remove)
	}
	if strings.Contains(locations, "rows = rows.filter") {
		t.Error("ProviderLocationsStore still trims its rows itself")
	}
}

// A speed check row is one component (owner, 2026-12-07: "the latency and
// speed should be combined into a single component with a single progress
// spinner. when any meausrement is in progress, show the spinner for that
// measurement. when there is no active measurement and a pending value, show
// the indefinite spinner. the spinner should be aligned to the right side of
// the row. i want a clean and thoughtful complete layout for both values"),
// the same on every app: the place on one line; one metrics line, "42 ms · 24
// Mbps", in the secondary text with monospaced digits, a pending value "—"
// with its unit, faint when never tested and no test runs, the warning amber
// with "· Slow" once found slow, "No answer" in its place; and one indicator
// at the right edge in a box always kept for it: a ring for the latency, then
// for the speed, as the sdk measures them (ProviderSpeedResult.LatencyProgress,
// SpeedProgress), a spinner while a test runs and the row waits for a
// measurement, else nothing. The per-measurement indicators are gone.
func TestSpeedCheckRowLayout(t *testing.T) {
	store := advancedRead(t, advancedStore)
	advancedInOrder(t, "AdvancedSettingsStore.speedCheckRows", store,
		"latencyProgress: min(1, max(0, Double(result.latencyProgress))),",
		"speedProgress: min(1, max(0, Double(result.speedProgress))),")

	editor := advancedRead(t, advancedEditor)
	if n := strings.Count(editor, "AdvancedSpeedCheckRowView(row: row, running: advancedSettingsStore.speedCheckRunning)"); n != 2 {
		t.Errorf("the editor tells %d of its 2 row lists whether a test runs", n)
	}
	row := editor[strings.Index(editor, "struct AdvancedSpeedCheckRowView: View {"):strings.Index(editor, "enum AdvancedSpeedCheckLine: Equatable {")]

	// the layout: the place and the metrics line, then the indicator's box
	advancedInOrder(t, "the row's layout", row,
		"static let indicatorBox: CGFloat = 20",
		"HStack(spacing: 12) { VStack(alignment: .leading, spacing: 2) {",
		"Text(verbatim: providerPlaceLabel(city: row.city, region: row.region, country: row.country)) .font(themeManager.currentTheme.bodyFont) .foregroundColor(themeManager.currentTheme.textColor) .lineLimit(1) .truncationMode(.tail)",
		"lineView .font(themeManager.currentTheme.secondaryBodyFont) .monospacedDigit() .lineLimit(1) .truncationMode(.tail)",
		".frame(maxWidth: .infinity, alignment: .leading)",
		"indicatorView .frame(width: Self.indicatorBox, height: Self.indicatorBox)",
		".accessibilityElement(children: .combine)")

	// each state of the metrics line
	advancedInOrder(t, "the metrics line's states", row,
		"var line: AdvancedSpeedCheckLine {",
		// no answer: the words in place of the values
		"if row.state == .noAnswer { return .noAnswer }",
		// done and slow: the warning amber, and Slow
		"if row.state == .done && row.slow { return .metrics(latencyMillis: row.latencyMillis, speedMbps: row.speedMbps, tone: .slow) }",
		// never tested, and no test runs: faint dashes
		"if !running && row.state == .waiting && row.latencyMillis == nil && row.speedMbps == nil { return .metrics(latencyMillis: nil, speedMbps: nil, tone: .faint) }",
		// the values, a pending one a dash with its unit
		"return .metrics(latencyMillis: row.latencyMillis, speedMbps: row.speedMbps, tone: .secondary)")
	advancedInOrder(t, "the metrics line's views", row,
		`case .noAnswer: Text("No answer") .foregroundColor(.urAmber)`,
		"Text(verbatim: Self.metricsText(latencyMillis: latencyMillis, speedMbps: speedMbps, slow: tone == .slow)) .foregroundColor(color(of: tone))",
		"case .secondary: return themeManager.currentTheme.textMutedColor",
		"case .faint: return themeManager.currentTheme.textFaintColor",
		"case .slow: return .urAmber")
	advancedInOrder(t, "the metrics line's text", row,
		"static func metricsText(latencyMillis: Int?, speedMbps: Int?, slow: Bool) -> String {",
		`let latency = latencyMillis.map { String(localized: "\($0) ms") } ?? pendingText("%lld ms")`,
		`let speed = speedMbps.map { String(localized: "\($0) Mbps") } ?? pendingText("%lld Mbps")`,
		`if slow { parts.append(String(localized: "Slow", table: "Advanced")) }`,
		`return parts.joined(separator: " · ")`,
		"static func pendingText(_ formatKey: String) -> String {",
		"Bundle.main.localizedString(forKey: formatKey, value: nil, table: nil)",
		`.replacingOccurrences(of: #"%(\d+\$)?lld"#, with: "—", options: .regularExpression)`)

	// each state of the indicator
	advancedInOrder(t, "the indicator's states", row,
		"var indicator: AdvancedSpeedCheckIndicator {",
		"case .testingLatency: return .latency(row.latencyProgress)",
		"case .testingSpeed: return .speed(row.speedProgress)",
		"case .waiting where running && (row.latencyMillis == nil || row.speedMbps == nil): return .queued",
		"default: return .none")
	advancedInOrder(t, "the indicator's views", row,
		"case .latency(let progress): AdvancedSpeedCheckRing(progress: progress)",
		`.accessibilityLabel(Text("Testing latency…"))`,
		".accessibilityValue(Text(progress, format: .percent.precision(.fractionLength(0))))",
		"case .speed(let progress): AdvancedSpeedCheckRing(progress: progress)",
		`.accessibilityLabel(Text("Testing speed…"))`,
		".accessibilityValue(Text(progress, format: .percent.precision(.fractionLength(0))))",
		"case .queued: AdvancedSpeedCheckSpinner()",
		`.accessibilityLabel(Text("Waiting", tableName: "Advanced"))`,
		"case .none: Color.clear .accessibilityHidden(true)")
	// the action blue over a faint track; the spinner still with Reduce Motion
	advancedInOrder(t, "AdvancedSpeedCheckRing", editor,
		"struct AdvancedSpeedCheckRing: View {",
		".stroke(themeManager.currentTheme.textMutedColor.opacity(0.25), lineWidth: 2)",
		".trim(from: 0, to: min(1, max(0, progress)))",
		".stroke(ThemePalette.accentMarkColor, style: StrokeStyle(lineWidth: 2, lineCap: .round))",
		".rotationEffect(.degrees(-90))")
	advancedInOrder(t, "AdvancedSpeedCheckSpinner", editor,
		"struct AdvancedSpeedCheckSpinner: View {",
		"@Environment(\\.accessibilityReduceMotion) private var reduceMotion",
		".trim(from: 0, to: 0.25)",
		".stroke(ThemePalette.accentMarkColor, style: StrokeStyle(lineWidth: 2, lineCap: .round))",
		"reduceMotion ? nil : .linear(duration: 1).repeatForever(autoreverses: false)")

	// remove: iOS's swipe with nothing after the indicator; the Mac's trash
	// button after it, trailing-most
	advancedInOrder(t, "the Mac's remove", editor,
		"HStack(spacing: 8) { AdvancedSpeedCheckRowView(row: row, running: advancedSettingsStore.speedCheckRunning)",
		`Button(action: { advancedSettingsStore.removeSpeedCheckProvider(row) }) { Image(systemName: "trash")`)

	// the per-measurement indicators are gone
	for _, gone := range []string{"AdvancedSpeedCheckSlot", "slotView(", "latencySlot", "speedSlot", "indicatorSize", `Text("Testing latency…") .foregroundColor`} {
		if strings.Contains(editor, gone) {
			t.Errorf("the editor still has %q", gone)
		}
	}
}

// The speed check can be stopped (owner, 2026-12-07: ""speed check" testing
// button needs to turn into a "stop testing" when testing is running. There
// needs to be a way to stop testing."): while a test runs the Test button
// reads "Stop testing", in the secondary style, in its own place and size,
// and ends the test (ProviderSpeedCheckViewController.StopTest); idle it is
// the Test button as before. It is off, as before, only with nothing to test.
func TestSpeedCheckStopsTesting(t *testing.T) {
	store := advancedRead(t, advancedStore)
	advancedInOrder(t, "AdvancedSettingsStore.stopSpeedCheck", store,
		"func stopSpeedCheck() {",
		"guard let speedCheck else { return }",
		"storeQueue.async { speedCheck.stopTest() }")

	editor := advancedRead(t, advancedEditor)
	speed := advancedSection(t, "AdvancedSettingsEditor", editor, "private var speedCheckSection: some View {", "speedCheckContent")
	advancedInOrder(t, "the Test button", speed,
		"Button(action: { if advancedSettingsStore.speedCheckRunning { advancedSettingsStore.stopSpeedCheck() } else { advancedSettingsStore.testConnectedProviders() } }) {",
		`if advancedSettingsStore.speedCheckRunning { Text("Stop testing") .foregroundColor(ThemePalette.inkColor) } else { Text("Test connected providers") .foregroundColor(themeManager.currentTheme.textColor) }`,
		// the same place and size either way
		".frame(maxWidth: .infinity, minHeight: 44)",
		// the secondary style while it stops: its fill and its edge
		".fill(advancedSettingsStore.speedCheckRunning ? ThemePalette.secondaryButtonColor : Color.clear)",
		"advancedSettingsStore.speedCheckRunning ? ThemePalette.secondaryButtonBorderColor : ThemePalette.accentMarkColor,",
		// off only with nothing to test
		".disabled(!speedCheckCanTest && !advancedSettingsStore.speedCheckRunning)",
		".opacity(speedCheckCanTest || advancedSettingsStore.speedCheckRunning ? 1 : 0.5)")
	if strings.Contains(editor, `Text("Testing…")`) {
		t.Error("the Test button still reads Testing… while a test runs")
	}

	var catalog struct {
		Strings map[string]struct {
			Localizations map[string]json.RawMessage `json:"localizations"`
		} `json:"strings"`
	}
	_, source, _, _ := runtime.Caller(0)
	data, err := os.ReadFile(filepath.Join(filepath.Dir(source), "app/network/Shared/Resources/Localizable.xcstrings"))
	if err != nil {
		t.Fatal(err)
	}
	if err := json.Unmarshal(data, &catalog); err != nil {
		t.Fatal(err)
	}
	if entry, ok := catalog.Strings["Stop testing"]; !ok || len(entry.Localizations) < 29 {
		t.Error("Stop testing is not in the string catalog in the app's 29 languages")
	}
}

// The Fixed IP backup section shows in every mode (owner, 2026-12-08: always
// show the Fixed IP backup section in the Advanced editor, not only when
// Fixed IP is on): the row shows the backup or None either way, and is off
// while Fixed IP is off, as it is while a unique IP is on, which keeps its
// own note; the backup's note shows always. No new strings.
func TestFixedIpBackupAlwaysShown(t *testing.T) {
	editor := advancedRead(t, advancedEditor)
	if strings.Contains(editor, "if fixedIpOn {") {
		t.Error("the Fixed IP backup section still shows only with Fixed IP on")
	}
	advancedInOrder(t, "AdvancedSettingsEditor.body", editor,
		"excludedLocationsSection(state)",
		"fixedIpBackupSection(state)",
		"} else { ProgressView()")
	advancedInOrder(t, "fixedIpBackupSection", editor,
		"private func fixedIpBackupSection(_ state: AdvancedSettingsState) -> some View {",
		`section(Text("Fixed IP backup")) {`,
		`Text("Backup exit"), value: state.fixedIpBackup.map { Text(verbatim: locationDisplayName($0)) } ?? Text("None"),`,
		".disabled(state.uniqueIp || !fixedIpOn)",
		".opacity(state.uniqueIp || !fixedIpOn ? 0.5 : 1)",
		`if state.uniqueIp { note(Text("Not used while Unique IP is on.")) }`,
		`note(Text("Used only if the fixed exit goes offline. Works with Fixed IP on."))`)
}

// Fixed IP applies in Auto too (owner, 2026-12-08: "Allow it in Auto"): the
// sdk says in which modes the connect drawer's Fixed IP switch applies
// (CanUseFixedIp: Auto, Web and Streaming, and an unset mode, sdk 1a47a783),
// and the app enables the switch from it, and turns Fixed IP off on a mode
// change only where it does not apply; no mode check of the app's own. The
// Advanced editor's backup section follows the switch. Interim until the
// sdk's AdvancedSettingsViewController.
func TestFixedIpInAuto(t *testing.T) {
	actions := advancedRead(t, "app/network/Main/Connect/ConnectActions/ConnectActions.swift")
	advancedInOrder(t, "the Fixed IP switch", actions,
		"Toggle(isOn: $fixedIpSize) {",
		`Text("Fixed IP")`,
		".disabled(!SdkCanUseFixedIp(selectedWindowType.rawValue))")
	manager := advancedRead(t, advancedDeviceManager)
	advancedInOrder(t, "DeviceManager.selectedWindowType", manager,
		"@Published var selectedWindowType: WindowType = .auto {",
		"if !SdkCanUseFixedIp(selectedWindowType.rawValue) && fixedIpSize != false { self.fixedIpSize = false",
		"propagatePerformanceProfileToDevice()")
	for rel, code := range map[string]string{"ConnectActions": actions, "DeviceManager": manager} {
		if strings.Contains(code, "selectedWindowType == .auto") {
			t.Errorf("%s still keeps Fixed IP out of Auto itself", rel)
		}
	}
}
