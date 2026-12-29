package main

import (
	"encoding/json"
	"io/fs"
	"os"
	"path/filepath"
	"regexp"
	"runtime"
	"strconv"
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

	save := advancedSection(t, "DeviceManager", manager, "private func savePerformanceProfile(", "private func propagatePerformanceProfileToDevice() {")
	advancedInOrder(t, "savePerformanceProfile", save,
		"localState: SdkLocalState,",
		"case .auto: sdkWindowType = SdkWindowTypeAuto",
		"case .quality: sdkWindowType = SdkWindowTypeQuality",
		"case .speed: sdkWindowType = SdkWindowTypeSpeed",
		"return try localState.saveConnectOptionsPerformanceProfile( sdkWindowType, fixedIp: isFixedSize, allowDirect: allowDirect )")
	advancedInOrder(t, "propagatePerformanceProfileToDevice", manager,
		"private func propagatePerformanceProfileToDevice() {",
		"guard let localState = asyncLocalState?.getLocalState(), let profile = savePerformanceProfile( localState: localState,",
		"device.setPerformanceProfile(performanceProfile.value)")
	// built and saved in one step of the sdk's, never a built profile saved
	// after it, over a change made meanwhile
	for _, gone := range []string{"localState.buildPerformanceProfile(", "localState.setPerformanceProfile("} {
		if strings.Contains(manager, gone) {
			t.Errorf("DeviceManager still has %q", gone)
		}
	}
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

// The store draws the sdk's Advanced panel and keeps no rule of it: one
// controller per device, kept open for the drawer's row and the editor alike;
// each snapshot hops to the main actor, and each action is the controller's
// and returns at once. It reads the local state for nothing.
func TestAdvancedStoreReadsAndWritesTheSdkOffTheMainActor(t *testing.T) {
	store := advancedRead(t, advancedStore)

	// the summary's kinds as chips, from the snapshot
	advancedInOrder(t, "AdvancedSettingsStore.chips", store,
		"nonisolated private static func chips(_ summary: SdkAdvancedSummaryItemList?) -> [AdvancedSummaryChip] {",
		"for i in 0..<summary.len() {",
		"case SdkAdvancedSummaryKindProviders: chips.append(.providers(min: item.minProviders, max: item.maxProviders))",
		"case SdkAdvancedSummaryKindResidentialOnly: chips.append(.residentialOnly)",
		"case SdkAdvancedSummaryKindUniqueIp: chips.append(.uniqueIp)",
		"case SdkAdvancedSummaryKindCarrier: chips.append(.carrier(name: item.carrierName))",
		"case SdkAdvancedSummaryKindExcludedLocations: chips.append(.excludedLocations(count: item.count))",
		"case SdkAdvancedSummaryKindFixedIpBackup: chips.append(.fixedIpBackup)",
		"case SdkAdvancedSummaryKindNearbyLocationsOff: chips.append(.nearbyLocationsOff)",
		"case SdkAdvancedSummaryKindPostQuantumOff: chips.append(.postQuantumOff)",
		"default: break")
	if !strings.Contains(store, "chips: chips(snapshot.chips),") {
		t.Error("the panel's chips are not the snapshot's")
	}

	// every action is the controller's
	for _, call := range []string{
		"func stepMinProviders(_ step: Int) { controller?.stepMinProviders(step) }",
		"func stepMaxProviders(_ step: Int) { controller?.stepMaxProviders(step) }",
		"func setResidentialOnly(_ residentialOnly: Bool) { controller?.setResidentialOnly(residentialOnly) }",
		"func setUniqueIp(_ uniqueIp: Bool) { controller?.setUniqueIp(uniqueIp) }",
		"func setCarrier(id: String, name: String) { controller?.setCarrier(id, carrierName: name) }",
		"func setCarriersWanted(_ wanted: Bool) { carriersWanted = wanted controller?.setCarriersWanted(wanted) }",
		"func reloadCarriers() { controller?.reloadCarriers() }",
		"func setFixedIpBackup(_ location: SdkConnectLocation?) { controller?.setFixedIpBackup(location) }",
		"func setUseNearbyLocations(_ useNearbyLocations: Bool) { controller?.setUseNearbyLocations(useNearbyLocations) }",
		"func setPostQuantumEncryption(_ postQuantumEncryption: Bool) { controller?.setPostQuantumEncryption(postQuantumEncryption) }",
		"func resetToDefaults() { controller?.resetToDefaults() }",
		"func testConnectedProviders() { controller?.testConnectedProviders() }",
		"func stopTest() { controller?.stopTest() }",
		"func removeSlowProviders() { controller?.removeSlowProviders() }",
	} {
		if !strings.Contains(store, call) {
			t.Errorf("AdvancedSettingsStore lost %s", call)
		}
	}

	// in every window's environment, following the device; the local state
	// is the panel's to read
	app := advancedRead(t, "app/network/NetworkApp.swift")
	if n := strings.Count(app, ".environmentObject(advancedSettingsStore)"); n != 2 {
		t.Errorf("NetworkApp gives %d roots the advanced settings store, expected both", n)
	}
	if strings.Contains(app, "advancedSettingsStore.follow(localState:") {
		t.Error("NetworkApp still follows the local state for the advanced row")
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
		"Divider()",
		"AdvancedSettingsRow(open: openAdvanced)")

	row := advancedRead(t, advancedRow)
	advancedInOrder(t, "AdvancedSettingsRow", row,
		`Text("Advanced")`,
		"let chips = advancedSettingsStore.panel?.chips ?? []",
		"AdvancedChipFlow(spacing: 6) {",
		"AdvancedSummaryChipView(chip: chip)",
		"if advancedSettingsStore.panel?.exitFilterStatus == SdkExitFilterStatusNoLocationSupply {",
		`Text("No provider is available here right now.")`,
		`Image(systemName: "chevron.right")`)
	advancedInOrder(t, "AdvancedSummaryChipView", row,
		"case .providers(let min, let max):",
		`if min == max { return Text("\(min) providers") }`,
		`return Text("\(min)–\(max) providers")`,
		`case .residentialOnly: return Text("Residential only")`,
		`case .uniqueIp: return Text("Unique IP")`,
		`case .carrier(let name): return Text("Carrier: \(name)")`,
		`case .excludedLocations(let count): return Text("\(count) regions excluded")`,
		`case .fixedIpBackup: return Text("Fixed IP backup")`,
		`case .nearbyLocationsOff: return Text("Nearby locations off")`,
		`case .postQuantumOff: return Text("Post-quantum off")`)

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
			"AdvancedSettingsEditor( urApiService: urApiService, isPro: isPro, openUpgrade: { entry in upgradeAfterAdvanced = entry isPresentedAdvanced = false },",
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
		"if let panel = advancedSettingsStore.panel {",
		"providersSection(panel)",
		"exitTypeSection(panel)",
		"speedCheckSection(panel)",
		"carrierSection(panel)",
		"excludedLocationsSection(panel) fixedIpBackupSection(panel) nearbyLocationsSection(panel)",
		"if panel.postQuantumEncryptionAvailable { postQuantumSection(panel) }",
		`.navigationTitle("Advanced")`,
		"ToolbarItem(placement: .cancellationAction) {",
		`.accessibilityLabel(Text("Close"))`,
		"case .carrier: CarrierPicker()",
		"case .excludedLocations: ExcludedExitLocationsView(api: urApiService)",
		"case .fixedIpBackup: FixedIpBackupPicker(api: urApiService)")

	advancedInOrder(t, "providersSection", editor,
		`section(Text("Providers")) {`,
		`Text("Fewest providers"), value: panel.minProviders, lowerBound: panel.minProvidersLowerBound, upperBound: panel.minProvidersUpperBound, step: { advancedSettingsStore.stepMinProviders($0) }`,
		`Text("Most providers"), value: panel.maxProviders, lowerBound: panel.maxProvidersLowerBound, upperBound: panel.maxProvidersUpperBound, step: { advancedSettingsStore.stepMaxProviders($0) }`,
		`note(Text("Web and Streaming use both. Auto uses only the most."))`)
	// the steppers ask the sdk for one more or one fewer, off at its bounds
	advancedInOrder(t, "stepperRow", editor,
		"Button(action: { step(-1) }) {",
		".disabled(value <= lowerBound)",
		`.accessibilityLabel(Text("Fewer"))`,
		"Text(value, format: .number)",
		"Button(action: { step(1) }) {",
		".disabled(upperBound <= value)",
		`.accessibilityLabel(Text("More"))`)

	advancedInOrder(t, "exitTypeSection", editor,
		`section(Text("Exit type"), proBadge: true) {`,
		`Text("Residential exits only"),`,
		"isOn: panel.residentialOnly,",
		"if isPro || !on { advancedSettingsStore.setResidentialOnly(on) } else { openUpgrade(.getPro) }",
		`Text("Unique IP"),`,
		"isOn: panel.uniqueIp,",
		"if isPro || !on { advancedSettingsStore.setUniqueIp(on) } else { openUpgrade(.featureGate(SdkPaywallFeatureUniqueExit)) }")
	// what the server said, as the panel has it
	advancedInOrder(t, "exitTypeSection's status", editor,
		"switch panel.exitFilterStatus {",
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
	// the carrier row picks as the sdk says, its reason under it
	advancedInOrder(t, "the carrier row", editor,
		"NavigationLink(value: AdvancedEditorDestination.carrier) {",
		".buttonStyle(.plain)",
		".disabled(!panel.carrierEnabled)",
		".opacity(panel.carrierEnabled ? 1 : 0.5)",
		"if let reason = reasonText(panel.carrierReason) { note(reason) }")
	if !strings.Contains(editor, `Text("Pro") .font(.system(size: 11, weight: .semibold)) .foregroundColor(.urReferralGoldInk)`) {
		t.Error("the Exit type section has no Pro badge")
	}
	if strings.Contains(editor, ".disabled(true)") {
		t.Error("the editor still holds an action back for the sdk's milestone 2")
	}

	advancedInOrder(t, "carrierSection", editor,
		`section(Text("Mobile carrier")) {`,
		"NavigationLink(value: AdvancedEditorDestination.carrier) {",
		`value: panel.carrierId.isEmpty ? Text("Any") : Text(verbatim: panel.carrierName),`,
		"if panel.exitFilterStatus == SdkExitFilterStatusCarrierUnsupported {",
		`status(Text("Needs carrier data on each provider first."))`)
	// the carriers as the panel asks for them: loading, failed with a retry,
	// or each with the one chosen marked
	advancedInOrder(t, "CarrierPicker", editor,
		"struct CarrierPicker: View {",
		`row(name: Text("Any"), detail: nil, selected: advancedSettingsStore.panel?.carrierId.isEmpty ?? true) { choose(id: "", name: "") }`,
		"if let panel = advancedSettingsStore.panel {",
		"if panel.carriersLoading { ProgressView()",
		"} else if panel.carriersFailed { SectionLoadFailedView(retry: { advancedSettingsStore.reloadCarriers() })",
		"ForEach(panel.carriers) { carrier in",
		`detail: Text("\(carrier.providerCount) providers"),`,
		"selected: carrier.selected",
		"choose(id: carrier.id, name: carrier.name)",
		"advancedSettingsStore.setCarrier(id: id, name: name)")
	advancedInOrder(t, "excludedLocationsSection", editor,
		`section(Text("Excluded locations")) {`,
		"NavigationLink(value: AdvancedEditorDestination.excludedLocations) {",
		`Text("Excluded exit locations"), value: Text(panel.excludedLocationCount, format: .number),`,
		`note(Text("The same list as Settings → Excluded exit locations."))`)
	advancedInOrder(t, "fixedIpBackupSection", editor,
		`section(Text("Fixed IP backup")) {`,
		"NavigationLink(value: AdvancedEditorDestination.fixedIpBackup) {",
		`Text("Backup exit"), value: panel.fixedIpBackup.map { Text(verbatim: locationDisplayName($0)) } ?? Text("None"),`,
		`note(reasonText(panel.fixedIpBackupReason) ?? Text("Used only if the fixed exit goes offline. Works with Fixed IP on."))`)
	advancedInOrder(t, "bottomBar", editor,
		"Button(action: { advancedSettingsStore.resetToDefaults() }) {",
		`Text("Reset to defaults")`,
		".disabled(advancedSettingsStore.panel == nil)",
		`UrButton(text: "Done", action: dismiss, isFullWidth: false)`)

	// the backup picker: None, or a place or exit the sdk allows
	advancedInOrder(t, "FixedIpBackupPicker", editor,
		`row(name: Text("None"), selected: backup == nil) { choose(nil) }`,
		`TextField("Search countries, regions and cities", text: $searchStore.searchQuery)`,
		"].joined().filter { SdkCanBeFixedIpBackup($0) }",
		"advancedSettingsStore.setFixedIpBackup(location)")
	if !strings.Contains(editor, "private var backup: SdkConnectLocation? { advancedSettingsStore.panel?.fixedIpBackup }") {
		t.Error("the backup picker does not read the panel's backup")
	}
}

// Nearby locations is the Advanced editor's switch, in every mode, with the
// words the owner approved (2026-12-29). Its value, on by default, and its
// action are the sdk's: the app keeps neither a value nor a default of its own.
func TestAdvancedNearbyLocationsSwitchIsTheSdks(t *testing.T) {
	advancedInOrder(t, "nearbyLocationsSection", advancedRead(t, advancedEditor),
		"private func nearbyLocationsSection(_ panel: AdvancedPanel) -> some View { section(nil) { switchRow(",
		`Text("Use nearby locations"),`,
		`note: Text("If no provider is available in the place you chose, connect through one in the same region or country."),`,
		"isOn: panel.useNearbyLocations,",
		"set: { advancedSettingsStore.setUseNearbyLocations($0) }",
		"if panel.exitFilterStatus == SdkExitFilterStatusNoLocationSupply {",
		`status(Text("No provider is available here right now."))`)
	advancedInOrder(t, "AdvancedSettingsStore.panel", advancedRead(t, advancedStore),
		"useNearbyLocations: snapshot.useNearbyLocations,")
	catalog := advancedRead(t, "app/network/Shared/Resources/Localizable.xcstrings")
	for _, text := range []string{
		"Use nearby locations", "Nearby locations off", "No provider is available here right now.",
		"If no provider is available in the place you chose, connect through one in the same region or country.",
	} {
		if !strings.Contains(catalog, `"`+text+`" : {`) {
			t.Errorf("the catalog has no %q", text)
		}
	}
}

// Post-quantum encryption is the Advanced editor's switch, in no other part of
// the drawer, and the sdk's saved profile holds its one value: the app keeps a
// copy it only reads, from the profile it builds, for the location list. The
// drawer's no post-quantum exits notice turns off the same value.
func TestAdvancedPostQuantumSwitchIsTheSdks(t *testing.T) {
	editor := advancedRead(t, advancedEditor)
	advancedInOrder(t, "postQuantumSection", editor,
		"private func postQuantumSection(_ panel: AdvancedPanel) -> some View { section(nil) { switchRow(",
		`Text("Post Quantum Encryption"), note: nil,`,
		"isOn: panel.postQuantumEncryption,",
		"set: { advancedSettingsStore.setPostQuantumEncryption($0) }")
	store := advancedRead(t, advancedStore)
	advancedInOrder(t, "AdvancedSettingsStore.panel", store,
		"postQuantumEncryption: snapshot.postQuantumEncryption,",
		"postQuantumEncryptionAvailable: snapshot.postQuantumEncryptionAvailable,")

	actions := advancedRead(t, "app/network/Main/Connect/ConnectActions/ConnectActions.swift")
	if strings.Contains(actions, `Text("Post Quantum Encryption")`) || strings.Contains(actions, "postQuantumEncryption") {
		t.Error("the drawer still has the switch beside the Advanced editor's")
	}
	advancedInOrder(t, "the no post-quantum exits notice", actions,
		"let turnOffPostQuantum: () -> Void",
		`text: "Turn off post-quantum", action: turnOffPostQuantum,`)
	for _, rel := range []string{
		"app/network/Main/Connect/ConnectView-iOS.swift",
		"app/network/Main/Connect/ConnectView-macOS.swift",
	} {
		if !strings.Contains(advancedRead(t, rel), "turnOffPostQuantum: { deviceManager.turnOffPostQuantum() },") {
			t.Errorf("%s does not hand the notice the sdk's switch", rel)
		}
	}

	manager := advancedRead(t, advancedDeviceManager)
	advancedInOrder(t, "DeviceManager.turnOffPostQuantum", manager,
		"@Published private(set) var postQuantumEncryption: Bool = SdkDefaultPostQuantumEncryption.boolValue",
		"func turnOffPostQuantum() {",
		"try localState.setPostQuantumEncryption(false)")
	advancedInOrder(t, "propagatePerformanceProfileToDevice", manager,
		"private func propagatePerformanceProfileToDevice() {",
		"let profile = savePerformanceProfile(",
		"if postQuantumEncryption != profile.postQuantumEncryption { postQuantumEncryption = profile.postQuantumEncryption }")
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
		"Stop testing", "Test connected providers", "%lld ms", "%lld Mbps", "Remove slow and legacy providers",
		"Speed test not supported",
		"Testing latency…", "Testing speed…", "No answer", "Remove provider",
		"Connect to test your providers.", "Finding providers…", "Location unknown",
		"Mobile carrier", "Carrier", "Any",
		"Needs carrier data on each provider first.", "Excluded locations", "Excluded exit locations",
		"The same list as Settings → Excluded exit locations.", "Backup exit", "None",
		"Used only if the fixed exit goes offline. Works with Fixed IP on.", "Reset to defaults", "Done", "Close",
		"Search countries, regions and cities", "Post Quantum Encryption", "Post-quantum off",
		"No unique exit is available here right now.", "Too many unique exit changes. Try again later.",
		"Not used while Unique IP is on.", "Works with Fixed IP on.",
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

// The connection reminder, which the app and the tunnel extension schedule, and
// the welcome-back sheet say that post-quantum encryption is on by default, and
// the reminder that it is under Advanced. The app looks their words up by the
// English text, so each is the catalog's own key, in every language.
func TestPostQuantumLinesAreTheCatalogs(t *testing.T) {
	var catalog struct {
		Strings map[string]struct {
			ExtractionState string                     `json:"extractionState"`
			Localizations   map[string]json.RawMessage `json:"localizations"`
		} `json:"strings"`
	}
	data, err := os.ReadFile(filepath.Join(filepath.Dir(advancedRootFile(t)), "app/network/Shared/Resources/Localizable.xcstrings"))
	if err != nil {
		t.Fatal(err)
	}
	if err := json.Unmarshal(data, &catalog); err != nil {
		t.Fatal(err)
	}
	reminder := "Post Quantum Encryption is on by default. Find it under Advanced in the connection options on the Connect screen."
	item := "Post Quantum Encryption is on by default in the app. It seals your session between your device and the provider."
	for file, line := range map[string]string{
		"app/network/Shared/Services/Reengagement.swift":  reminder,
		"app/extension/TunnelReengageRecorder.swift":      reminder,
		"app/network/Shared/Views/WelcomeBackSheet.swift": item,
	} {
		words := advancedSection(t, file, advancedRead(t, file), "case SdkReengageHighlightPostQuantum:", "default:")
		if !strings.Contains(words, strconv.Quote(line)) {
			t.Errorf("%s does not say %q", file, line)
		}
		entry, ok := catalog.Strings[line]
		if !ok || entry.ExtractionState == "stale" || len(entry.Localizations) < 29 {
			t.Errorf("the catalog has no live %q in every language", line)
		}
	}
}

// The panel follows the device: a setup opens the sdk's controller on it
// (Device.OpenAdvancedSettingsViewController), hears each snapshot, and a
// suspend or a reset closes it through the device; a setup on another device
// drops the panel of the one before. The open and the close run on the device
// work queue, never on the main actor: the open reads the local state, the
// close takes the device's state lock.
func TestAdvancedStoreFollowsTheDevice(t *testing.T) {
	store := advancedRead(t, advancedStore)

	advancedInOrder(t, "AdvancedSettingsStore.setup", store,
		"func setup(_ device: SdkDeviceRemote) {",
		"suspend()",
		"if device !== self.device { reset() }",
		"self.device = device",
		"let generation = self.generation",
		"let work = AdvancedSettingsOpenWork(device: device)",
		"readOnDeviceWorkQueue(deviceWorkQueue, work.run) { [weak self] controller in",
		"guard let self, self.generation == generation else {",
		"closeAdvancedSettingsViewController(controller, device: device, on: deviceWorkQueue)",
		"self.adopt(controller)")
	advancedInOrder(t, "AdvancedSettingsOpenWork", store,
		"private struct AdvancedSettingsOpenWork: @unchecked Sendable {",
		"func run() -> SdkAdvancedSettingsViewController? { device.openAdvancedSettingsViewController() }")
	if n := strings.Count(store, "openAdvancedSettingsViewController()"); n != 1 {
		t.Errorf("the store opens the controller %d times, expected only on the device work queue", n)
	}
	advancedInOrder(t, "AdvancedSettingsStore.adopt", store,
		"private func adopt(_ controller: SdkAdvancedSettingsViewController) {",
		"self.controller = controller",
		"controllerSub = controller.add(AdvancedSettingsChangeListener { [weak self] snapshot in",
		"let panel = snapshot.flatMap { Self.panel(of: $0) }",
		"DispatchQueue.main.async { self?.show(panel, from: controller) }",
		"if carriersWanted { controller.setCarriersWanted(true) }",
		"show(controller.getSnapshot().flatMap { Self.panel(of: $0) }, from: controller)")
	advancedInOrder(t, "AdvancedSettingsStore.suspend", store,
		"func suspend() {",
		"generation += 1",
		"controllerSub?.close()",
		"closeAdvancedSettingsViewController(controller, device: device, on: deviceWorkQueue)",
		"controller = nil")
	advancedInOrder(t, "AdvancedSettingsStore.reset", store,
		"func reset() {",
		"suspend()",
		"device = nil",
		"panel = nil")
	advancedInOrder(t, "closeAdvancedSettingsViewController", store,
		"private func closeAdvancedSettingsViewController(",
		"closeOnDeviceWorkQueue(queue, []) { if let device { device.close(controller) } else { controller.close() } }")
	if n := strings.Count(store, "device.close(controller)"); n != 1 {
		t.Errorf("the store closes the controller %d times, expected only on the device work queue", n)
	}
	// the snapshot's fields as they are, nothing derived
	advancedInOrder(t, "AdvancedSettingsStore.panel(of:)", store,
		"nonisolated private static func panel(of snapshot: SdkAdvancedSettingsSnapshot) -> AdvancedPanel? {",
		"guard snapshot.loaded else { return nil }",
		"id: carrier.carrierId, name: carrier.name, providerCount: carrier.providerCount, selected: carrier.selected",
		"place: row.place,",
		"state: row.state,",
		"latencyMillis: row.hasLatency ? row.latencyMillis : nil,",
		"speedMbps: row.hasSpeed ? row.speedMbps : nil,",
		"speedAtLeast: row.speedAtLeast,",
		"slow: row.slow,",
		"removable: row.removable,",
		"indicator: row.indicator,",
		"indicatorProgress: row.indicatorProgress,",
		"tone: row.tone",
		"minProviders: snapshot.minProviders,",
		"minProvidersLowerBound: snapshot.minProvidersLowerBound,",
		"minProvidersUpperBound: snapshot.minProvidersUpperBound,",
		"maxProvidersUpperBound: snapshot.maxProvidersUpperBound,",
		"carriersLoading: snapshot.carriersLoading,",
		"carriersFailed: snapshot.carriersFailed,",
		"carrierEnabled: snapshot.carrierEnabled,",
		"carrierReason: snapshot.carrierReason,",
		"fixedIpBackup: snapshot.fixedIpBackup,",
		"fixedIpBackupEnabled: snapshot.fixedIpBackupEnabled,",
		"fixedIpBackupReason: snapshot.fixedIpBackupReason,",
		"exitFilterStatus: snapshot.exitFilterStatus,",
		"speedConnected: snapshot.speedConnected,",
		"speedHasSlowProviders: snapshot.speedHasSlowProviders,",
		"speedButton: snapshot.speedButton,")
	// NetworkApp sets it up and suspends it with the device stores, on both
	// roots (TestAdvancedPanelOpenOnlyWhileShown)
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

	// a row's remove is the sdk's, and the row stays out of sight until a
	// snapshot comes without it
	advancedInOrder(t, "AdvancedSettingsStore.removeProvider", store,
		"func removeProvider(_ row: AdvancedPanelSpeedRow) {",
		"removing.insert(row.id)",
		"show(lastPanel, from: controller)",
		"controller.removeProvider(row.id)")
	advancedInOrder(t, "AdvancedSettingsStore.show", store,
		"private func show(_ panel: AdvancedPanel?, from controller: SdkAdvancedSettingsViewController) {",
		"guard controller === self.controller else { return }",
		"removing = removing.filter { id in shown.speedRows.contains { $0.id == id } }",
		"shown.speedRows = shown.speedRows.filter { !removing.contains($0.id) }",
		"self.panel = shown")
	advancedInOrder(t, "AdvancedSettingsStore.reset", store,
		"func reset() {", "panel = nil", "removing = []")

	editor := advancedRead(t, advancedEditor)
	// not connected, or connected before the first provider: a line in place
	// of the rows
	advancedInOrder(t, "AdvancedSettingsEditor.speedCheckContent", editor,
		"private func speedCheckContent(_ panel: AdvancedPanel) -> some View {",
		`if !panel.speedConnected { note(Text("Connect to test your providers."))`,
		`} else if panel.speedRows.isEmpty { note(Text("Finding providers…"))`,
		"} else { speedCheckRowList(panel.speedRows) }")
	// iOS: the provider lists' swipe, whose remove has to be tapped; macOS: a
	// remove button; each only where the sdk allows a remove
	advancedInOrder(t, "AdvancedSettingsEditor.speedCheckRowList", editor,
		"private func speedCheckRowList(_ rows: [AdvancedPanelSpeedRow]) -> some View {",
		"#if os(iOS)",
		"List { ForEach(rows) { row in AdvancedSpeedCheckRowView(row: row)",
		".swipeActions(edge: .trailing, allowsFullSwipe: false) { if row.removable {",
		"Button(role: .destructive) { advancedSettingsStore.removeProvider(row) } label: {",
		`Label("Remove provider", systemImage: "trash")`,
		".scrollDisabled(true)",
		".frame(height: speedCheckRowHeight * CGFloat(rows.count))",
		"#else",
		"if row.removable { Button(action: { advancedSettingsStore.removeProvider(row) }) {",
		`Image(systemName: "trash")`,
		`.help(Text("Remove provider"))`,
		`.accessibilityLabel(Text("Remove provider"))`,
		"#endif")
	// a row: the sdk's place, its values, its words
	advancedInOrder(t, "AdvancedSpeedCheckRowView", editor,
		"struct AdvancedSpeedCheckRowView: View {",
		"let row: AdvancedPanelSpeedRow",
		`Text(verbatim: row.place.isEmpty ? String(localized: "Location unknown") : row.place)`,
		"Text(verbatim: lineText)",
		"if row.state == SdkProviderSpeedStateNoAnswer { return String(localized: \"No answer\") }",
		"return Self.metricsText(latencyMillis: row.latencyMillis, speedMbps: row.speedMbps, speedAtLeast: row.speedAtLeast, slow: row.slow, legacy: row.legacy)")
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
	editor := advancedRead(t, advancedEditor)
	if n := strings.Count(editor, "AdvancedSpeedCheckRowView(row: row)"); n != 2 {
		t.Errorf("the editor draws %d of its 2 row lists with the row view", n)
	}
	row := editor[strings.Index(editor, "struct AdvancedSpeedCheckRowView: View {"):strings.Index(editor, "struct AdvancedSpeedCheckRing: View {")]

	// the layout: the place and the metrics line, then the indicator's box
	advancedInOrder(t, "the row's layout", row,
		"static let indicatorBox: CGFloat = 20",
		"HStack(spacing: 12) { VStack(alignment: .leading, spacing: 2) {",
		`.font(themeManager.currentTheme.bodyFont) .foregroundColor(themeManager.currentTheme.textColor) .lineLimit(1) .truncationMode(.tail)`,
		"Text(verbatim: lineText) .font(themeManager.currentTheme.secondaryBodyFont) .monospacedDigit() .foregroundColor(toneColor) .lineLimit(1) .truncationMode(.tail)",
		".frame(maxWidth: .infinity, alignment: .leading)",
		"indicatorView .frame(width: Self.indicatorBox, height: Self.indicatorBox)",
		".accessibilityElement(children: .combine)")

	// the line's tone is the sdk's
	advancedInOrder(t, "the line's tone", row,
		"private var toneColor: Color { switch row.tone {",
		"case SdkProviderSpeedToneWarning: return .urAmber",
		"case SdkProviderSpeedToneFaint: return themeManager.currentTheme.textFaintColor",
		"default: return themeManager.currentTheme.textMutedColor")
	advancedInOrder(t, "the metrics line's text", row,
		"static func metricsText(latencyMillis: Int?, speedMbps: Int?, speedAtLeast: Bool, slow: Bool, legacy: Bool) -> String {",
		`let latency = latencyMillis.map { String(localized: "\($0) ms") } ?? pendingText("%lld ms")`,
		`let speed = legacy ? String(localized: "Speed test not supported") : speedMbps.map { speedAtLeast ? String(localized: "\($0) Mbps or more") : String(localized: "\($0) Mbps") } ?? pendingText("%lld Mbps")`,
		`if slow { parts.append(String(localized: "Slow", table: "Advanced")) }`,
		`return parts.joined(separator: " · ")`,
		"static func pendingText(_ formatKey: String) -> String {",
		"Bundle.main.localizedString(forKey: formatKey, value: nil, table: nil)",
		`.replacingOccurrences(of: #"%(\d+\$)?lld"#, with: "—", options: .regularExpression)`)

	// the indicator is the sdk's
	advancedInOrder(t, "the indicator", row,
		"private var indicatorView: some View { switch row.indicator {",
		"case SdkProviderSpeedIndicatorRing: AdvancedSpeedCheckRing(progress: row.indicatorProgress)",
		`.accessibilityLabel(row.state == SdkProviderSpeedStateTestingSpeed ? Text("Testing speed…") : Text("Testing latency…"))`,
		".accessibilityValue(Text(row.indicatorProgress, format: .percent.precision(.fractionLength(0))))",
		"case SdkProviderSpeedIndicatorSpinner: AdvancedSpeedCheckSpinner()",
		`.accessibilityLabel(Text("Waiting", tableName: "Advanced"))`,
		`case SdkProviderSpeedIndicatorDash: Text(verbatim: "–")`,
		"default: Color.clear .accessibilityHidden(true)")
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

	// the Mac's remove: after the indicator, trailing-most
	advancedInOrder(t, "the Mac's remove", editor,
		"HStack(spacing: 8) { AdvancedSpeedCheckRowView(row: row)",
		`Button(action: { advancedSettingsStore.removeProvider(row) }) { Image(systemName: "trash")`)
}

// The speed check can be stopped (owner, 2026-12-07: ""speed check" testing
// button needs to turn into a "stop testing" when testing is running. There
// needs to be a way to stop testing."): while a test runs the Test button
// reads "Stop testing", in the secondary style, in its own place and size,
// and ends the test (ProviderSpeedCheckViewController.StopTest); idle it is
// the Test button as before. It is off, as before, only with nothing to test.
func TestSpeedCheckStopsTesting(t *testing.T) {
	store := advancedRead(t, advancedStore)
	if !strings.Contains(store, "func stopTest() { controller?.stopTest() }") {
		t.Error("the store's Stop testing is not the panel's")
	}

	editor := advancedRead(t, advancedEditor)
	speed := advancedSection(t, "AdvancedSettingsEditor", editor, "private func speedCheckSection(_ panel: AdvancedPanel) -> some View {", "speedCheckContent(panel)")
	advancedInOrder(t, "the Test button", speed,
		"let stops = panel.speedButton == SdkProviderSpeedButtonStop",
		"let off = panel.speedButton == SdkProviderSpeedButtonDisabled",
		"Button(action: { if stops { advancedSettingsStore.stopTest() } else { advancedSettingsStore.testConnectedProviders() } }) {",
		`if stops { Text("Stop testing") .foregroundColor(ThemePalette.inkColor) } else { Text("Test connected providers") .foregroundColor(themeManager.currentTheme.textColor) }`,
		// the same place and size either way
		".frame(maxWidth: .infinity, minHeight: 44)",
		// the secondary style while it stops: its fill and its edge
		".fill(stops ? ThemePalette.secondaryButtonColor : Color.clear)",
		"stops ? ThemePalette.secondaryButtonBorderColor : ThemePalette.accentMarkColor,",
		// off as the sdk says
		".disabled(off)",
		".opacity(off ? 0.5 : 1)")
	if strings.Contains(editor, `Text("Testing…")`) {
		t.Error("the Test button still reads Testing… while a test runs")
	}
	advancedInOrder(t, "Remove slow and legacy providers", editor,
		"Button(action: { advancedSettingsStore.removeSlowProviders() }) {",
		`Text("Remove slow and legacy providers")`,
		".disabled(!panel.speedHasSlowProviders)")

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
		"excludedLocationsSection(panel)",
		"fixedIpBackupSection(panel)",
		"} else { ProgressView()")
	advancedInOrder(t, "fixedIpBackupSection", editor,
		"private func fixedIpBackupSection(_ panel: AdvancedPanel) -> some View {",
		`section(Text("Fixed IP backup")) {`,
		`Text("Backup exit"), value: panel.fixedIpBackup.map { Text(verbatim: locationDisplayName($0)) } ?? Text("None"),`,
		".disabled(!panel.fixedIpBackupEnabled)",
		".opacity(panel.fixedIpBackupEnabled ? 1 : 0.5)",
		`note(reasonText(panel.fixedIpBackupReason) ?? Text("Used only if the fixed exit goes offline. Works with Fixed IP on."))`)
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

// The Advanced editor and the speed check draw the sdk's Advanced panel
// (AdvancedSettingsViewController; connect CODESTYLE, "SDK": each complex
// screen has one sdk view controller, and the apps only draw it). The app's
// own copies are gone: the separate subscriptions (the exit filter status,
// the speed check's view controller), the carrier fetch, the rows' indicator
// and tone rules, and the bounds and availability logic. The editor reads
// only the store's panel, and the store reads the panel only from the
// controller.
func TestAdvancedEditorReadsOnlyTheController(t *testing.T) {
	store := advancedRead(t, advancedStore)
	editor := advancedRead(t, advancedEditor)

	for _, gone := range []string{
		// the separate subscriptions
		"ExitFilterStatusChangeListener", "getExitFilterStatus()", "openProviderSpeedCheckViewController()",
		"ProviderSpeedCheckListener", "SdkProviderSpeedCheckViewController",
		// the carrier fetch
		"findProviderCarriers(", "FindProviderCarriersCallback", "func loadCarriers(", "carrierLoadRevision",
		// the bounds and the reads they came from
		"getMinProvidersLowerBound()", "getMaxProvidersUpperBound()", "minProvidersBounds", "...max(",
		// the local state writes the panel's actions replaced
		"setMinProviders(", "setMaxProviders(", "resetAdvancedToDefaults()", "try change(localState)",
		// the speed rows' own state and revisions
		"AdvancedSpeedCheckState", "speedCheckRevision", "SdkProviderSpeedResultList",
	} {
		if strings.Contains(store, gone) {
			t.Errorf("AdvancedSettingsStore still has %q", gone)
		}
	}
	for _, gone := range []string{
		// the rows' indicator and tone rules
		"AdvancedSpeedCheckLine", "AdvancedSpeedCheckIndicator", "var line:", "var indicator:",
		"case .waiting where running", "!running && row.state",
		// the speed check's own state
		"speedCheckRunning", "speedCheckConnected", "speedCheckRows", "speedCheckCanTest",
		// availability and bounds of the app's own
		"bounds.lowerBound", "bounds.upperBound", "SdkCanUseFixedIp",
		// the carrier fetch
		"Store.loadCarriers(", "connectViewModel.selectedProvider",
		// what the panel replaced
		"advancedSettingsStore.state", "advancedSettingsStore.exitFilterStatus", "advancedSettingsStore.carrierList",
		"providerPlaceLabel(",
	} {
		if strings.Contains(editor, gone) {
			t.Errorf("AdvancedSettingsEditor still has %q", gone)
		}
	}

	// the editor reads the store's panel, and acts through the store
	for _, use := range regexp.MustCompile(`advancedSettingsStore\.([a-zA-Z]+)`).FindAllStringSubmatch(editor, -1) {
		switch use[1] {
		case "panel", "stepMinProviders", "stepMaxProviders", "setResidentialOnly",
			"setUniqueIp", "requestNewAddress", "setCarrier", "setCarriersWanted", "reloadCarriers", "setFixedIpBackup",
			"setUseNearbyLocations", "setPostQuantumEncryption", "resetToDefaults",
			"testConnectedProviders", "stopTest", "removeProvider", "removeSlowProviders":
		default:
			t.Errorf("the editor reads advancedSettingsStore.%s, not the panel", use[1])
		}
	}
	// the store's panel comes only from the controller
	if n := strings.Count(store, "Self.panel(of: $0)"); n != 2 {
		t.Errorf("the store reads the panel from the controller %d times, expected its listener and its first snapshot", n)
	}
	if strings.Contains(store, "localState") {
		t.Error("the store still reads the local state: the panel's chips are the row's")
	}
}

// Which of the Advanced rows pick, and why one is greyed, are the sdk's
// (sdk 654649d9: CarrierEnabled and CarrierReason, FixedIpBackupEnabled and
// FixedIpBackupReason, AdvancedRowReason*): the editor greys each row as the
// snapshot says and shows its reason's words, Unique IP's under either row,
// and keeps no rule of its own, nor the drawer's Fixed IP switch. The carrier
// picker wants the carriers only while it shows (SetCarriersWanted), so the
// panel stays open for the drawer's Advanced row, whose chips are the
// snapshot's, with no api call.
func TestAdvancedRowsFromTheSdksReasons(t *testing.T) {
	editor := advancedRead(t, advancedEditor)
	// each reason's words (Unique IP's wins in the sdk); the backup row shows
	// its reason in place of its own note, as Android does
	advancedInOrder(t, "reasonText", editor,
		"private func reasonText(_ reason: String) -> Text? { switch reason {",
		`case SdkAdvancedRowReasonUniqueIp: return Text("Not used while Unique IP is on.")`,
		`case SdkAdvancedRowReasonFixedIpOff: return Text("Works with Fixed IP on.")`,
		"default: return nil")
	for _, want := range []string{
		".disabled(!panel.carrierEnabled) .opacity(panel.carrierEnabled ? 1 : 0.5) if let reason = reasonText(panel.carrierReason) { note(reason) }",
		".disabled(!panel.fixedIpBackupEnabled) .opacity(panel.fixedIpBackupEnabled ? 1 : 0.5) note(reasonText(panel.fixedIpBackupReason) ?? Text(\"Used only if the fixed exit goes offline. Works with Fixed IP on.\"))",
	} {
		if !strings.Contains(editor, want) {
			t.Errorf("the editor is not %s", want)
		}
	}
	// Unique IP's own button is there while its switch is on
	rows := strings.Replace(editor, "if panel.uniqueIp { newAddress(panel) }", "", 1)
	for _, gone := range []string{"fixedIpOn", "panel.uniqueIp ?", "panel.uniqueIp ||", "if panel.uniqueIp {", "fixedIpBackupAvailable"} {
		if strings.Contains(rows, gone) {
			t.Errorf("the editor still decides a row itself: %q", gone)
		}
	}
	for _, rel := range []string{"app/network/Main/Connect/ConnectView-iOS.swift", "app/network/Main/Connect/ConnectView-macOS.swift"} {
		if strings.Contains(advancedRead(t, rel), "fixedIpOn:") {
			t.Errorf("%s still hands the editor the drawer's Fixed IP switch", rel)
		}
	}
	advancedInOrder(t, "CarrierPicker", editor,
		"struct CarrierPicker: View {",
		".onAppear { advancedSettingsStore.setCarriersWanted(true) }",
		".onDisappear { advancedSettingsStore.setCarriersWanted(false) }")

	row := advancedRead(t, advancedRow)
	if !strings.Contains(row, "let chips = advancedSettingsStore.panel?.chips ?? []") {
		t.Error("the Advanced row's chips are not the panel's")
	}
	store := advancedRead(t, advancedStore)
	for _, gone := range []string{"follow(localState:", "getAdvancedSummary()", "rowChips", "storeQueue", "fixedIpBackupAvailable"} {
		if strings.Contains(store, gone) {
			t.Errorf("AdvancedSettingsStore still has %q", gone)
		}
	}
}

// The Advanced controller follows the connected providers and the device's
// other sources, so it is open only while someone can look, as the device
// stores' controllers are (DeviceStores): NetworkApp sets the store up with
// them, once the window shows (macOS) or the app comes to the front (iOS) and
// the connect commands queued so far have run, and suspends it when they
// reset, the window hidden or the app in the background. A sign-out resets
// it. A suspend closes the controller and keeps the panel drawn for the next
// setup; the carrier picker's want survives it, and the new controller gets
// it.
func TestAdvancedPanelOpenOnlyWhileShown(t *testing.T) {
	app := advancedRead(t, "app/network/NetworkApp.swift")

	// the scene: in front, the window shown, or neither
	advancedInOrder(t, "iOS scene phase", app,
		".onChange(of: scenePhase) { phase in setPresentationActive(phase == .active)")
	advancedInOrder(t, "macOS scene phase", app,
		".onChange(of: scenePhase) { phase in setMacPresentationActive(sceneActive: phase == .active)")
	advancedInOrder(t, "macOS window shown", app,
		"private func setMacPresentationActive(sceneActive: Bool) {",
		"presentationVisible: mainWindowVisible",
		"applyPresentationLifecycleTransition(transition)")
	advancedInOrder(t, "the presentation's transitions", app,
		"case .resume:", "updateConnectViewModel(deviceManager.device)",
		"case .suspend:", "updateConnectViewModel(deviceManager.device)")
	advancedInOrder(t, "ConnectViewModelUpdate.next", app,
		"guard hasDevice else { return .reset }",
		"guard presentationActive else { return .suspend }",
		"return presentsDevice ? .unchanged : .setup")

	// hidden or in the background: suspended with the device stores; signed
	// out: reset; shown or in front: set up with them
	advancedInOrder(t, "updateConnectViewModel", app,
		"case .reset: windowSetup.cancel() connectViewModel.reset() resetDeviceStores() advancedSettingsStore.reset()",
		"case .suspend: windowSetup.cancel() connectViewModel.suspend(api: deviceManager.api, device: device) resetDeviceStores()",
		"case .setup: if let device { deferSetup(device) }")
	advancedInOrder(t, "deferSetup", app,
		"private func deferSetup(_ device: SdkDeviceRemote) {",
		"windowSetup.schedule(",
		"setup: { setupConnectViewModel(device) setupDeviceStores(device) }")
	advancedInOrder(t, "setupDeviceStores", app,
		"private func setupDeviceStores(_ device: SdkDeviceRemote) {",
		"deviceStores.setup(device, localState: deviceManager.asyncLocalState?.getLocalState())",
		"advancedSettingsStore.setup(device) }")
	advancedInOrder(t, "resetDeviceStores", app,
		"private func resetDeviceStores() {",
		"deviceStores.reset()",
		"advancedSettingsStore.suspend() }")
	for call, want := range map[string]int{
		"advancedSettingsStore.setup(": 1, "advancedSettingsStore.suspend()": 1, "advancedSettingsStore.reset()": 1,
		"advancedSettingsStore.follow(": 0,
	} {
		if n := strings.Count(app, call); n != want {
			t.Errorf("NetworkApp calls %s %d times, expected %d", call, n, want)
		}
	}

	// a suspend closes the controller, and keeps the panel and the picker's
	// want; the next controller gets the want
	store := advancedRead(t, advancedStore)
	suspend := advancedBody(t, store, "func suspend() {")
	for _, kept := range []string{"panel = nil", "lastPanel = nil", "removing = []", "device = nil", "carriersWanted"} {
		if strings.Contains(suspend, kept) {
			t.Errorf("AdvancedSettingsStore.suspend touches %q, which the next setup draws from", kept)
		}
	}
	if strings.Contains(advancedBody(t, store, "func reset() {"), "carriersWanted") {
		t.Error("AdvancedSettingsStore.reset forgets the carrier picker's want, which only the picker sets")
	}
	advancedInOrder(t, "AdvancedSettingsStore.adopt", store,
		"private func adopt(_ controller: SdkAdvancedSettingsViewController) {",
		"if carriersWanted { controller.setCarriersWanted(true) }")
}

// Unique IP has a New address button (sdk RequestNewAddress), right under its
// switch and only while the switch is on. The sdk says whether it can be
// pressed and what came of it (NewAddressEnabled, NewAddressNote,
// AdvancedNewAddressNote*): the editor has words for every note, and keeps the
// room of the longest one, so the rows below stand still.
func TestAdvancedNewAddress(t *testing.T) {
	store := advancedRead(t, advancedStore)
	advancedInOrder(t, "AdvancedPanel's new address", store,
		"func requestNewAddress() { controller?.requestNewAddress() }",
		"newAddressEnabled: snapshot.newAddressEnabled, newAddressNote: snapshot.newAddressNote,")

	editor := advancedRead(t, advancedEditor)
	advancedInOrder(t, "exitTypeSection", editor,
		"isOn: panel.uniqueIp,",
		"if panel.uniqueIp { newAddress(panel) }",
		"switch panel.exitFilterStatus {")
	advancedInOrder(t, "newAddress", advancedBody(t, editor, "private func newAddress(_ panel: AdvancedPanel) -> some View {"),
		"Button(action: { advancedSettingsStore.requestNewAddress() }) {",
		`Text("New address")`,
		"minHeight: 44",
		".disabled(!panel.newAddressEnabled) .opacity(panel.newAddressEnabled ? 1 : 0.5)",
		"ForEach(Self.newAddressNotes, id: \\.self) { note in newAddressNote(note) .hidden() } newAddressNote(panel.newAddressNote)")
	advancedInOrder(t, "newAddressNote", advancedBody(t, editor, "private func newAddressNote(_ name: String) -> some View {"),
		"switch name {",
		`case SdkAdvancedNewAddressNoteNotConnected: note(Text("Works while you're connected to a location."))`,
		`case SdkAdvancedNewAddressNoteChanging: note(Text("Changing address…"))`,
		`case SdkAdvancedNewAddressNoteChanged: note(Text("Address changed."))`,
		`case SdkAdvancedNewAddressNoteUnconfirmed: note(Text("We couldn't confirm that the address changed."))`,
		`case SdkAdvancedNewAddressNoteRateLimited: status(Text("You can get a new address once a minute and up to 60 times a day. Try again later."))`,
		`case SdkAdvancedNewAddressNoteNoSupply: status(Text("No other unique IP is available in this location right now. This device keeps its current one."))`,
		`case SdkAdvancedNewAddressNoteFailed: status(Text("Couldn't change the address. Try again in a minute."))`,
		"default: EmptyView()")
	// every note with words keeps its room
	names := advancedSection(t, "the editor", editor, "private static let newAddressNotes = [", "]")
	if n := strings.Count(names, "SdkAdvancedNewAddressNote"); n != 7 {
		t.Errorf("the note's place is sized for %d notes, want 7", n)
	}
}

// The body of the function that `head` opens in normalized `source`, to its
// matching brace.
func advancedBody(t *testing.T, source string, head string) string {
	t.Helper()
	start := strings.Index(source, head)
	if start < 0 {
		t.Fatalf("missing %q", head)
	}
	depth := 0
	for i := start + len(head) - 1; i < len(source); i++ {
		switch source[i] {
		case '{':
			depth++
		case '}':
			depth--
			if depth == 0 {
				return source[start : i+1]
			}
		}
	}
	t.Fatalf("no end to %q", head)
	return ""
}

// A Swift file that names something of the sdk imports it: without the import
// it reads fine and does not compile. A name of the app's own that starts with
// Sdk needs none, and neither does a test of the app, which gets the names
// through the app it tests.
func TestSwiftFilesThatNameTheSdkImportIt(t *testing.T) {
	_, source, _, ok := runtime.Caller(0)
	if !ok {
		t.Fatal("cannot locate the Apple source")
	}
	root := filepath.Dir(source)
	named := regexp.MustCompile(`\bSdk[A-Z]\w*`)
	declared := regexp.MustCompile(`\b(?:struct|class|enum|protocol|actor|typealias|func|var|let|case) (Sdk[A-Z]\w*)`)
	imported := regexp.MustCompile(`\bimport URnetwork\w*Sdk\b`)
	text := regexp.MustCompile(`"(?:\\.|[^"\\])*"`)
	own := map[string]bool{}
	names := map[string][]string{}
	err := filepath.WalkDir(filepath.Join(root, "app"), func(path string, entry os.DirEntry, err error) error {
		if err != nil {
			return err
		}
		if entry.IsDir() {
			if name := entry.Name(); name == "networkTests" || name == "networkUITests" {
				return filepath.SkipDir
			}
			return nil
		}
		if filepath.Ext(path) != ".swift" {
			return nil
		}
		rel, err := filepath.Rel(root, path)
		if err != nil {
			return err
		}
		code := text.ReplaceAllString(advancedRead(t, rel), `""`)
		for _, declaration := range declared.FindAllStringSubmatch(code, -1) {
			own[declaration[1]] = true
		}
		if !imported.MatchString(code) {
			names[rel] = named.FindAllString(code, -1)
		}
		return nil
	})
	if err != nil {
		t.Fatal(err)
	}
	for rel, used := range names {
		for _, name := range used {
			if !own[name] {
				t.Errorf("%s names %s and does not import the sdk", rel, name)
				break
			}
		}
	}
}
