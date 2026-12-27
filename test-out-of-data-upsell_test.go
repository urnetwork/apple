package main

import (
	"encoding/json"
	"os"
	"path/filepath"
	"regexp"
	"runtime"
	"strings"
	"testing"
)

// When the data runs out, Pro first, then data packs; and the data and plan
// alerts before it does (owner 2026-12-15, mmm SPEC D1 to D4 and D7). Swift
// cannot be compiled here without the sdk framework, so this reads the
// sources with the comments blanked, and the generated string catalog:
//   - D1: only the direct-download build (DIRECT_DOWNLOAD, the URnetworkDirect
//     target) links to https://ur.io/buy-data and says where codes are sold;
//     a store build does neither (owner, 2026-12-27);
//   - D2/D3: a refused start routes through the out-of-data upsell, which
//     issues the welcome offer with surface out_of_data, and data packs on Pro;
//   - D4: the alerts' notifications never ask for permission, and the
//     Settings switch turns off the notifications only;
//   - D7: the proxy row's new words;
//   - every new Swift literal is a catalog key with its translations.
// Run: GOWORK=off go test -count=1 test-out-of-data-upsell_test.go

func upsellScanRoot(t *testing.T) string {
	t.Helper()
	_, source, _, ok := runtime.Caller(0)
	if !ok {
		t.Fatal("cannot locate the Apple source")
	}
	return filepath.Dir(source)
}

func upsellScanRead(t *testing.T, rel string) string {
	t.Helper()
	data, err := os.ReadFile(filepath.Join(upsellScanRoot(t), rel))
	if err != nil {
		t.Fatal(err)
	}
	return string(data)
}

// Swift with its comments blanked: line comments and (nested) block
// comments, outside string literals. Line breaks are kept.
func upsellScanCode(source string) string {
	var code strings.Builder
	inLineComment := false
	blockDepth := 0
	inString := false
	for i := 0; i < len(source); i++ {
		c := source[i]
		switch {
		case inLineComment:
			if c == '\n' {
				inLineComment = false
				code.WriteByte(c)
			}
		case blockDepth > 0:
			if strings.HasPrefix(source[i:], "/*") {
				blockDepth++
				i++
			} else if strings.HasPrefix(source[i:], "*/") {
				blockDepth--
				i++
			} else if c == '\n' {
				code.WriteByte(c)
			}
		case inString:
			code.WriteByte(c)
			if c == '\\' && i+1 < len(source) {
				code.WriteByte(source[i+1])
				i++
			} else if c == '"' || c == '\n' {
				inString = false
			}
		default:
			if strings.HasPrefix(source[i:], "//") {
				inLineComment = true
				i++
			} else if strings.HasPrefix(source[i:], "/*") {
				blockDepth = 1
				i++
			} else {
				if c == '"' {
					inString = true
				}
				code.WriteByte(c)
			}
		}
	}
	return code.String()
}

func upsellScanSwift(t *testing.T, rel string) string {
	t.Helper()
	return upsellScanCode(upsellScanRead(t, filepath.Join("app", rel)))
}

// The brace-matched block that opens at the first '{' after marker.
func upsellScanBlock(t *testing.T, where, source, marker string) string {
	t.Helper()
	at := strings.Index(source, marker)
	if at < 0 {
		t.Fatalf("%s: no %q", where, marker)
	}
	open := strings.Index(source[at:], "{")
	if open < 0 {
		t.Fatalf("%s: no block after %q", where, marker)
	}
	open += at
	depth := 0
	for i := open; i < len(source); i++ {
		switch source[i] {
		case '{':
			depth++
		case '}':
			depth--
			if depth == 0 {
				return source[open : i+1]
			}
		}
	}
	t.Fatalf("%s: the block after %q does not close", where, marker)
	return ""
}

// Each needle occurs in text, each after the one before it.
func upsellScanInOrder(t *testing.T, where, text string, needles ...string) {
	t.Helper()
	from := 0
	for _, needle := range needles {
		at := strings.Index(text[from:], needle)
		if at < 0 {
			t.Errorf("%s is missing %q (after the needles before it)", where, needle)
			return
		}
		from += at + len(needle)
	}
}

func upsellScanNone(t *testing.T, where, text string, needles ...string) {
	t.Helper()
	for _, needle := range needles {
		if strings.Contains(text, needle) {
			t.Errorf("%s has %q", where, needle)
		}
	}
}

func TestBuyDataLinksOnlyFromTheDirectDownload(t *testing.T) {
	rules := upsellScanSwift(t, "network/Shared/Billing/OutOfDataUpsell.swift")
	upsellScanInOrder(t, "OutOfDataUpsell", rules,
		`let buyDataURL = URL(string: "https://ur.io/buy-data")!`,
		"var buyDataLink: URL? {",
		"case .appStore:", "return nil",
		"case .direct:", "return buyDataURL")

	distribution := upsellScanSwift(t, "network/Shared/Billing/BillingDistribution.swift")
	upsellScanInOrder(t, "BillingDistribution", distribution, "#if DIRECT_DOWNLOAD", ".direct", "#else", ".appStore")

	// the DIRECT_DOWNLOAD flag is the URnetworkDirect target's alone
	project := upsellScanRead(t, "app/app.xcodeproj/project.pbxproj")
	if !strings.Contains(project, `SWIFT_ACTIVE_COMPILATION_CONDITIONS = "DIRECT_DOWNLOAD $(inherited)";`) {
		t.Error("no build configuration sets DIRECT_DOWNLOAD")
	}

	views := upsellScanSwift(t, "network/Shared/Views/OutOfDataUpsellViews.swift")
	packs := upsellScanBlock(t, "DataPackSheet.packs", views, "private var packs: some View {")
	upsellScanInOrder(t, "DataPackSheet.packs", packs,
		`Text("Data limit reached")`,
		`Text("You've used your plan's data. A data pack keeps you connected and stays valid for a year.")`,
		"if let buyDataLink = BillingDistribution.current.buyDataLink {",
		`text: "Buy data",`,
		"openURL(buyDataLink)",
		"if await openBuyData(buyDataLink) == .killSwitchBlocks {",
		"if buyDataStep == .killSwitchBlocks || killSwitchStoppedTap {",
		`Text("The kill switch is on, so this page can't load here. Turn it off in Settings, or open ur.io/buy-data on another device.")`,
		"} else if buyDataStep == .disconnectThenOpen {",
		`Text("You'll be disconnected so the page can load.")`,
		`text: "Redeem Balance Code",`,
		"} else {",
		`text: "Redeem Balance Code",`)
	// no link anywhere in the sheet, and nothing on where codes are sold
	upsellScanNone(t, "DataPackSheet.packs", packs, "https://", "Link(", "](http", "purchased at")
	// the redeem sheet says it where the build may lead to other billing alone
	redeem := upsellScanSwift(t, "network/Shared/Views/RedeemBalanceCodeSheet/RedeemBalanceCodeSheet.swift")
	const sold = `Text("Don't have a code? Data codes can be purchased at ur.io and emailed to you.")`
	place := upsellScanBlock(t, "RedeemBalanceCodeSheet", redeem, "if BillingDistribution.current.leadsToOtherBilling {")
	if strings.Count(redeem, sold) != 1 || strings.Count(place, sold) != 1 {
		t.Error("RedeemBalanceCodeSheet.swift says where codes are sold in a store build")
	}
	upsellScanInOrder(t, "BillingDistribution", distribution, "var leadsToOtherBilling: Bool { self == .direct }")

	// SPEC D3 addendum: a requested connection is dropped before the page
	// opens, and the sheet says so; ur.io is never exempted from the tunnel
	step := upsellScanBlock(t, "buyDataStep", rules, "func buyDataStep(")
	upsellScanInOrder(t, "buyDataStep", step,
		"let requested = connectAttempt(connectionStatus: connectionStatus) == .alreadyConnected",
		"if killSwitchOn && (requested || tunnelRunning) {",
		"return .killSwitchBlocks",
		"return requested ? .disconnectThenOpen : .open")
	model := upsellScanSwift(t, "network/Shared/ViewModels/ConnectViewModel.swift")
	around := upsellScanBlock(t, "ConnectViewModel.buyDataAroundConnection", model, "func buyDataAroundConnection(")
	upsellScanInOrder(t, "ConnectViewModel.buyDataAroundConnection", around,
		"let step = buyDataNextStep",
		"case .killSwitchBlocks:",
		"return step",
		"case .disconnectThenOpen:",
		"disconnect()",
		"_ = await connectCommandsSettled(within: buyDataDisconnectWait)",
		"open()")
	// SPEC P3: the wait is capped at 10 s, then the page opens anyway
	upsellScanInOrder(t, "ConnectViewModel.connectCommandsSettled(within:)", model,
		"var buyDataDisconnectWait: TimeInterval = OutOfDataUpsell.buyDataDisconnectWait",
		"func connectCommandsSettled(within seconds: TimeInterval) async -> Bool {",
		"await self.connectCommandsSettled()",
		"continuation.resume(returning: true)",
		"try? await Task.sleep(",
		"continuation.resume(returning: false)")
	upsellScanInOrder(t, "ConnectViewModel.buyDataNextStep", model,
		"var buyDataNextStep: BuyDataStep {",
		"tunnelRunning: tunnelConnected,",
		"killSwitchOn: killSwitchOn()")
	upsellScanNone(t, "ConnectViewModel.buyDataAroundConnection", around, "restoreConnect")
	presenter := upsellScanBlock(t, "OutOfDataUpsellPresenter", views, "struct OutOfDataUpsellPresenter: ViewModifier {")
	upsellScanInOrder(t, "OutOfDataUpsellPresenter", presenter,
		"DataPackSheet(",
		"buyDataStep: connectViewModel.buyDataNextStep,",
		"await connectViewModel.buyDataAroundConnection {",
		"openURL(url)")
}

func TestARefusedStartRoutesThroughTheUpsell(t *testing.T) {
	model := upsellScanSwift(t, "network/Shared/ViewModels/ConnectViewModel.swift")
	admit := upsellScanBlock(t, "ConnectViewModel.admitConnect", model, "private func admitConnect(")
	upsellScanInOrder(t, "ConnectViewModel.admitConnect", admit,
		"self?.upgradeOpenedByStartConnectBlock = true",
		"self?.openOutOfDataUpsell(.outOfData)")
	upsellScanNone(t, "ConnectViewModel.admitConnect", admit, "presentUpgradeSheet(.outOfData)")
	open := upsellScanBlock(t, "ConnectViewModel.openOutOfDataUpsell", model, "func openOutOfDataUpsell(")
	// with no signed-in screen to route it, the upgrade sheet as before
	upsellScanInOrder(t, "ConnectViewModel.openOutOfDataUpsell", open,
		"guard 0 < outOfDataUpsellPresenters else {",
		"presentUpgradeSheet(.outOfData)",
		"outOfDataUpsellRequest = OutOfDataUpsellRequest(reason: reason)")

	views := upsellScanSwift(t, "network/Shared/Views/OutOfDataUpsellViews.swift")
	route := upsellScanBlock(t, "OutOfDataUpsellPresenter.route", views, "private func route(")
	upsellScanInOrder(t, "OutOfDataUpsellPresenter.route", route,
		"if isPro {",
		"isPresentedDataPacks = true",
		"if OutOfDataUpsell.issuesOffer(",
		"Task { @MainActor in",
		"await balance.issueOnboardingOffer(surface: OutOfDataUpsell.offerSurface)",
		"WelcomeOfferSurface.sheetEnabled(",
		"== .welcome {", "welcomeOfferOutOfData = outOfData", "isPresentedWelcomeOffer = true",
		"} else {", "openUpgradeSheet(.outOfData, outOfData)")

	// SPEC P1: low data's Get Pro issues the offer too
	upsellScanNone(t, "OutOfDataUpsellPresenter.route", route, "if outOfData, OutOfDataUpsell.issuesOffer(")
	// a tap opens the plans at once: the only await is the offer's own, inside
	// the task beside the route
	if awaits := strings.Count(route, "await "); awaits != 1 {
		t.Errorf("OutOfDataUpsellPresenter.route waits %d times, want only the offer's own task to", awaits)
	}
	upsellScanNone(t, "OutOfDataUpsellPresenter.route", route, "withDeadline", "Task.sleep", "routing")

	rules := upsellScanSwift(t, "network/Shared/Billing/OutOfDataUpsell.swift")
	upsellScanInOrder(t, "OutOfDataUpsell", rules,
		`static let offerSurface = "out_of_data"`,
		"static let buyDataDisconnectWait: TimeInterval = 10")

	for _, tab := range []string{"network/iOS/Navigation/MainTabView.swift", "network/mac0S/Navigation/MainNavigationSplitView.swift"} {
		source := upsellScanSwift(t, tab)
		upsellScanInOrder(t, tab, source,
			"LowDataWarningAlert(openUpgrade: { connectViewModel.openOutOfDataUpsell(.lowData) })",
			".modifier(OutOfDataUpsellPresenter(",
			"connectViewModel.presentUpgradeSheet(entry, outOfDataUpsell: outOfData)",
			"openAccount: {")
	}
	presenter := upsellScanSwift(t, "network/Shared/Views/OutOfDataUpsellViews.swift")
	upsellScanInOrder(t, "OutOfDataUpsellPresenter", presenter,
		"struct OutOfDataUpsellPresenter: ViewModifier {",
		".onReceive(ProEndingRenewTaps.shared.$pending) { pending in",
		"guard pending, ProEndingRenewTaps.shared.consume() else { return }",
		"openAccount()")

	for _, view := range []string{"network/Main/Connect/ConnectView-iOS.swift", "network/Main/Connect/ConnectView-macOS.swift"} {
		source := upsellScanSwift(t, view)
		at := strings.Index(source, "ConnectActions(")
		if at < 0 {
			t.Fatalf("%s: no ConnectActions", view)
		}
		upsellScanInOrder(t, view, source[at:],
			"dataPlanAlert: dataPlanAlerts.alert(",
			"DataPlanAlertActions.perform(alert, connectViewModel: connectViewModel)",
			"dataPlanAlertsPreference.dismissToday(kind)",
			"connectViewModel.openOutOfDataUpsell(.outOfData)")
		upsellScanInOrder(t, view, source, "outOfDataUpsell: connectViewModel.upgradeIsOutOfDataUpsell,")
	}
}

func TestTheAlertsNeverAskForPermission(t *testing.T) {
	for _, rel := range []string{
		"network/Shared/ViewModels/DataPlanAlerts.swift",
		"network/Shared/Views/OutOfDataUpsellViews.swift",
		"network/Shared/Billing/OutOfDataUpsell.swift",
	} {
		upsellScanNone(t, rel, upsellScanSwift(t, rel), "requestAuthorization")
	}
	alerts := upsellScanSwift(t, "network/Shared/ViewModels/DataPlanAlerts.swift")
	low := upsellScanBlock(t, "DataPlanAlertNotice.lowDataDue", alerts, "static func lowDataDue(")
	upsellScanInOrder(t, "DataPlanAlertNotice.lowDataDue", low,
		"guard DataPlanAlertsSetting.isEnabled(in: defaults) else {",
		"DataPlanAlertsSetting.lowDataPostedDayKey) != day else {",
		"guard permitted(settings.authorizationStatus) else {",
		"defaults.set(day, forKey: DataPlanAlertsSetting.lowDataPostedDayKey)")
	ending := upsellScanBlock(t, "DataPlanAlertNotice.applyProEnding", alerts, "static func applyProEnding(")
	upsellScanInOrder(t, "DataPlanAlertNotice.applyProEnding", ending,
		"guard let ending, proEndingNotifies(ending),",
		"let start = proEndingPromptStart(ending, cryptoTermEnd: nil) else {",
		"withdrawProEnding(defaults: defaults)",
		"guard DataPlanAlertsSetting.isEnabled(in: defaults) else {",
		"withdrawProEnding(defaults: defaults)",
		"let fireAt = max(now, start)",
		"guard permitted(settings.authorizationStatus) else {")
	upsellScanNone(t, "DataPlanAlerts.swift", alerts, "cancelProEnding", "date: .long")
	// SPEC P13: the switch off withdraws both, shown or still to come
	preference := upsellScanBlock(t, "DataPlanAlertsPreference.setEnabled", alerts, "func setEnabled(_ enabled: Bool) {")
	upsellScanInOrder(t, "DataPlanAlertsPreference.setEnabled", preference, "} else {", "DataPlanAlertNotice.withdrawAll(defaults: defaults)")
	all := upsellScanBlock(t, "DataPlanAlertNotice.withdrawAll", alerts, "static func withdrawAll(")
	upsellScanInOrder(t, "DataPlanAlertNotice.withdrawAll", all,
		"withdrawProEnding(defaults: defaults)",
		"center.getDeliveredNotifications { delivered in",
		"lowDataAlertIdentifiers(",
		"center.removeDeliveredNotifications(withIdentifiers: identifiers)")
	withdraw := upsellScanBlock(t, "DataPlanAlertNotice.withdrawProEnding", alerts, "static func withdrawProEnding(")
	upsellScanInOrder(t, "DataPlanAlertNotice.withdrawProEnding", withdraw,
		"center.removePendingNotificationRequests(withIdentifiers: [proEndingIdentifier])",
		"center.removeDeliveredNotifications(withIdentifiers: [proEndingIdentifier])")
	// SPEC P16: the medium date
	upsellScanInOrder(t, "DataPlanAlertNotice.proEndingTitle", alerts,
		"static func proEndingTitle(_ end: Date) -> String {",
		"DateFormatter.localizedString(from: end, dateStyle: .medium, timeStyle: .none)")
	// SPEC P11: the low-data alert is marked, and shows in front
	upsellScanInOrder(t, "DataPlanAlertNotice.lowDataDue", low,
		"content.userInfo = [kindKey: DataPlanAlertKind.lowData.rawValue]")
	delegate := upsellScanSwift(t, "network/AppDelegate.swift")
	present := upsellScanBlock(t, "AppDelegate.willPresent", delegate, "willPresent notification: UNNotification,")
	upsellScanInOrder(t, "AppDelegate.willPresent", present,
		"notification.request.identifier == DataPlanAlertNotice.proEndingIdentifier",
		"DataPlanAlertNotice.isLowDataAlert(notification.request.content.userInfo)",
		"completionHandler(shown ? [.banner, .list] : [])")
	// SPEC D4 addendum: a failed lookup counts as renewing; a crypto year's
	// banner reads its term, and none shows beside the crypto term notice;
	// a crypto year has no notification (cross-app rules)
	rules := upsellScanSwift(t, "network/Shared/Billing/OutOfDataUpsell.swift")
	notifies := upsellScanBlock(t, "proEndingNotifies", rules, "func proEndingNotifies(")
	upsellScanInOrder(t, "proEndingNotifies", notifies, "ending.notifies && !ending.crypto")
	// SPEC P5, P6, P7: unknown renews for every store; only a year; the
	// notification's stores
	renews := upsellScanBlock(t, "ProWindow.renews", rules, "static func renews(")
	upsellScanInOrder(t, "ProWindow.renews", renews,
		"if store.lowercased() == appleFamilyStore {",
		"if cancelAtPeriodEnd {",
		"return !autoRenewKnown || autoRenew")
	nonRenewing := upsellScanBlock(t, "nonRenewingProEnd", rules, "func nonRenewingProEnd(")
	upsellScanInOrder(t, "nonRenewingProEnd", nonRenewing,
		"let current = windows.filter { window in window.end.map { now < $0 } ?? true }",
		"!current.contains(where: { $0.renews || $0.inTrial })",
		"current.filter({ $0.end != nil }).max(by: { $0.end! < $1.end! })",
		"guard last.cadence.lowercased() != proWindowCadenceMonthly else {",
		"notifies: proEndingStoreNotifies(store: last.store, storeClass: last.storeClass)")
	upsellScanInOrder(t, "proEndingNotifyingStores", rules,
		`let proEndingNotifyingStores: Set<String> = ["manual", "google", "apple", "stripe", "gamma"]`)
	upsellScanInOrder(t, "ProWindowReading.windows", alerts,
		"store: detail.store,",
		"store: detail.store.lowercased(),",
		"cadence: detail.cadence,",
		"inTrial: detail.trial != nil")
	read := upsellScanBlock(t, "DataPlanAlertsModel.planRead", alerts, "func planRead(")
	upsellScanInOrder(t, "DataPlanAlertsModel.planRead", read,
		"let windows = await ProWindowReading.read(api: api)",
		"let ending = windows.flatMap { nonRenewingProEnd($0) }",
		"self.proEnding = ending",
		"self.applyNotification()")
	// SPEC P15: one renewal notice per screen; Connect has no crypto notice
	upsellScanInOrder(t, "DataPlanAlertsModel.alert", alerts,
		"cryptoTermNoticeOnScreen: Bool = false,",
		"cryptoTermEnd: cryptoTermEnd,",
		"cryptoTermNoticeShowing: cryptoTermNoticeOnScreen,")
	for _, view := range []string{"network/Main/Connect/ConnectView-iOS.swift", "network/Main/Connect/ConnectView-macOS.swift"} {
		upsellScanNone(t, view, upsellScanSwift(t, view), "cryptoTermNoticeOnScreen")
	}
	permitted := upsellScanBlock(t, "DataPlanAlertNotice.permitted", alerts, "private static func permitted(")
	upsellScanInOrder(t, "DataPlanAlertNotice.permitted", permitted, "case .authorized, .provisional:", "return true", "default:", "return false")

	// the switch is the notifications', never the banners'
	views := upsellScanSwift(t, "network/Shared/Views/OutOfDataUpsellViews.swift")
	banner := upsellScanBlock(t, "DataPlanAlertBanner", views, "struct DataPlanAlertBanner: View {")
	upsellScanNone(t, "DataPlanAlertBanner", banner, "DataPlanAlertsSetting", ".enabled")
	model := upsellScanSwift(t, "network/Shared/ViewModels/SubscriptionBalanceViewModel.swift")
	// the free plan gets D4's low-data notice only; Pro keeps the sdk's
	upsellScanInOrder(t, "SubscriptionBalanceViewModel", model,
		"if let warning = lowData.warning {",
		"if serverIsPro {",
		"self.lowDataWarningMessage = body",
		"LowDataWarningNotice.post(body: body)",
		"if !serverIsPro, lowDataAlertDue(",
		"DataPlanAlertNotice.lowDataDue(availableByteCount: Int(result.balanceByteCount))")
}

func TestSettingsHaveTheSwitchesAndTheRow(t *testing.T) {
	for _, form := range []string{"network/Main/Account/Settings/SettingsForm-iOS.swift", "network/Main/Account/Settings/SettingsForm-macOS.swift"} {
		source := upsellScanSwift(t, form)
		upsellScanInOrder(t, form, source,
			`Text("Use on a TV, console or router")`,
			`Text(proFeaturesNoticeStore.hostedProxiesEntry.note)`)
		upsellScanInOrder(t, form, source, "DataPlanAlertsToggle()")
		upsellScanNone(t, form, source, "Use WireGuard / SOCKS / HTTPS proxy", "SOCKS and WireGuard need Pro.")
	}
	alerts := upsellScanSwift(t, "network/Main/Account/Settings/DataPlanAlertsToggle.swift")
	upsellScanInOrder(t, "DataPlanAlertsToggle", alerts,
		"preference.setEnabled($0)",
		`Text("Data and plan alerts")`,
		`Text("Notify me when today's free data is nearly used, or when a year of Pro is about to end.")`)
	setting := upsellScanSwift(t, "network/Shared/ViewModels/DataPlanAlerts.swift")
	upsellScanInOrder(t, "DataPlanAlertsSetting.isEnabled", setting,
		"defaults.object(forKey: enabledKey) as? Bool ?? true")
}

func TestTheEventsAreTheContracts(t *testing.T) {
	events := upsellScanSwift(t, "network/Shared/Services/ClientEvents.swift")
	upsellScanInOrder(t, "ClientEvents", events,
		`Self.namedEvent("alert.\(kind.rawValue).shown", props: [:])`,
		`Self.namedEvent("upsell.out_of_data.shown", props: Self.upsellProps(offer))`,
		`Self.namedEvent("upsell.out_of_data.tapped", props: Self.upsellProps(offer))`,
		`["plan": OutOfDataUpsell.eventPlan(offer), "offer": offer.rawValue]`)
	rules := upsellScanSwift(t, "network/Shared/Billing/OutOfDataUpsell.swift")
	upsellScanInOrder(t, "OutOfDataOffer", rules,
		"case welcome", "case trial", "case data")
	upsellScanInOrder(t, "DataPlanAlertKind", rules,
		`case lowData = "data_low"`, `case proEnding = "pro_ending"`)
}

// Every literal the change shows is a key of the generated catalog, with a
// translation in each language the app ships.
func TestTheNewWordsAreInTheCatalog(t *testing.T) {
	var catalog struct {
		Strings map[string]struct {
			Localizations map[string]struct {
				StringUnit struct {
					Value string `json:"value"`
				} `json:"stringUnit"`
			} `json:"localizations"`
		} `json:"strings"`
	}
	if err := json.Unmarshal([]byte(upsellScanRead(t, "app/network/Shared/Resources/Localizable.xcstrings")), &catalog); err != nil {
		t.Fatal(err)
	}
	keys := []string{
		"You've used today's free data",
		"UR Pro adds 10 TiB a month, the quality tier of providers, and WireGuard, OpenVPN and SOCKS profiles.",
		"You've used your plan's data. A data pack keeps you connected and stays valid for a year.",
		"Buy data",
		"You'll be disconnected so the page can load.",
		"The kill switch is on, so this page can't load here. Turn it off in Settings, or open ur.io/buy-data on another device.",
		"Most of today's free data is used",
		"%@ left. Free data refreshes in %@. UR Pro adds 10 TiB a month.",
		"%@ left. Free data refreshes in %@.",
		"Your year of Pro ends %@",
		"It doesn't renew on its own. Renew to keep Pro.",
		"Data and plan alerts",
		"Notify me when today's free data is nearly used, or when a year of Pro is about to end.",
		"Use on a TV, console or router",
		"Opens ur.io in your browser. WireGuard, OpenVPN and SOCKS need Pro; HTTPS doesn't.",
		"Data limit reached",
		"Redeem Balance Code",
		"Don't have a code? Data codes can be purchased at ur.io and emailed to you.",
		"Renew",
		"Get Pro",
	}
	for _, key := range keys {
		entry, ok := catalog.Strings[key]
		if !ok {
			t.Errorf("%q is not in the catalog", key)
			continue
		}
		for _, locale := range []string{"ar", "de", "es", "fr", "ja", "ru", "zh-Hans"} {
			if entry.Localizations[locale].StringUnit.Value == "" {
				t.Errorf("%q has no %s translation", key, locale)
			}
		}
	}
	// the two placeholders are positional in every translation
	positional := regexp.MustCompile(`%1\$@[\s\S]*%2\$@|%2\$@[\s\S]*%1\$@`)
	for _, key := range []string{
		"%@ left. Free data refreshes in %@. UR Pro adds 10 TiB a month.",
		"%@ left. Free data refreshes in %@.",
	} {
		for locale, unit := range catalog.Strings[key].Localizations {
			if !positional.MatchString(unit.StringUnit.Value) {
				t.Errorf("%q (%s) is not positional: %q", key, locale, unit.StringUnit.Value)
			}
		}
	}

	// and the Swift literals are those keys, byte for byte
	alerts := upsellScanSwift(t, "network/Shared/ViewModels/DataPlanAlerts.swift")
	upsellScanInOrder(t, "DataPlanAlertNotice", alerts,
		`String(localized: "Most of today's free data is used")`,
		`String(localized: "\(remaining) left. Free data refreshes in \(time). UR Pro adds 10 TiB a month.")`,
		`String(localized: "\(remaining) left. Free data refreshes in \(time).")`,
		`String(localized: "Your year of Pro ends \(date)")`,
		`String(localized: "It doesn't renew on its own. Renew to keep Pro.")`)
	// owner decision 12 (2026-12-16): the notification has its own body, with
	// no Pro line; the banner the tap opens keeps it
	due := upsellScanBlock(t, "DataPlanAlertNotice.lowDataDue", alerts, "static func lowDataDue(")
	upsellScanInOrder(t, "DataPlanAlertNotice.lowDataDue", due,
		"let body = lowDataNotificationBody(availableByteCount: availableByteCount, now: now)",
		"content.body = body")
	upsellScanNone(t, "DataPlanAlertNotice.lowDataDue", due, "lowDataBody(")
	views := upsellScanSwift(t, "network/Shared/Views/OutOfDataUpsellViews.swift")
	upsellScanInOrder(t, "OutOfDataUpsellViews", views,
		"return DataPlanAlertNotice.lowDataBody(availableByteCount: availableByteCount)")
	upsellScanInOrder(t, "OutOfDataFreeHeader", views,
		`Text("You've used today's free data")`,
		`Text("UR Pro adds 10 TiB a month, the quality tier of providers, and WireGuard, OpenVPN and SOCKS profiles.")`)
}

// SPEC P17: the out-of-data title is the free plan's day of data or the plan's
// data limit, in the notification and the status line; never "Insufficient
// balance".
func TestTheOutOfDataTitleIsThePlans(t *testing.T) {
	notice := upsellScanSwift(t, "network/Shared/ViewModels/InsufficientBalanceNotice.swift")
	title := upsellScanBlock(t, "InsufficientBalanceNotice.title", notice, "static func title(dataLimit: Bool) -> String {")
	upsellScanInOrder(t, "InsufficientBalanceNotice.title", title,
		`dataLimit ? String(localized: "Data limit reached") : String(localized: "You've used today's free data")`)
	upsellScanNone(t, "InsufficientBalanceNotice", notice, "Insufficient balance")
	indicator := upsellScanSwift(t, "network/Main/Connect/ConnectButton/StatusIndicator/ConnectStatusIndicator.swift")
	status := upsellScanBlock(t, "ConnectStatusIndicator.statusMsg", indicator, "var statusMsg: String {")
	upsellScanInOrder(t, "ConnectStatusIndicator.statusMsg", status,
		"contractStatus?.insufficientBalance == true && currentPlan == .none",
		`return String(localized: "You've used today's free data")`,
		`return String(localized: "Data limit reached")`)
	upsellScanNone(t, "ConnectStatusIndicator.statusMsg", status, "Insufficient balance")
	// the action button: Get Pro, or on Pro the build's D3 action
	actions := upsellScanSwift(t, "network/Main/Connect/ConnectActions/ConnectActions.swift")
	upsellScanInOrder(t, "ConnectActions", actions,
		"if actionButtons.upgrade {",
		"text: OutOfDataUpsell.action(isPro: isPro, distribution: BillingDistribution.current).title,",
		"accessibilityIdentifier: \"acceptance.insufficientBalance.upgrade\"")
	rules := upsellScanSwift(t, "network/Shared/Billing/OutOfDataUpsell.swift")
	action := upsellScanBlock(t, "OutOfDataUpsell.action", rules, "static func action(isPro: Bool, distribution: BillingDistribution) -> OutOfDataAction {")
	upsellScanInOrder(t, "OutOfDataUpsell.action", action,
		"guard isPro else {", "return .getPro",
		"return distribution.buyDataLink != nil ? .buyData : .redeemBalanceCode")
	upsellScanInOrder(t, "OutOfDataAction.title", rules,
		"case .getPro:", `return "Get Pro"`,
		"case .buyData:", `return "Buy data"`,
		"case .redeemBalanceCode:", `return "Redeem Balance Code"`)
	intent := upsellScanSwift(t, "network/Shared/Intents/ConnectIntent.swift")
	upsellScanInOrder(t, "ConnectIntent", intent,
		"if admission == StartGateValues.blocked {",
		"WidgetSnapshotStore.loadBalance()?.isPro == false",
		`? "You've used today's free data"`,
		`: "Data limit reached"`)
	for rel, source := range map[string]string{"ConnectActions.swift": actions, "ConnectIntent.swift": intent} {
		upsellScanNone(t, rel, source, `"Insufficient balance"`)
	}
}

// SPEC P20 and connect CODESTYLE "API and connect calls bypass the tunnel": the
// app's sdk sockets are bound to the physical interface from launch, before the
// space dials, and nothing makes the tunnel take bound sockets too
// (includeAllNetworks, enforceRoutes), which would put them back in it. The
// tunnel's own connections are the provider process's, never its tunnel's.
func TestTheAppsApiCallsLeaveOutsideTheTunnel(t *testing.T) {
	app := upsellScanSwift(t, "network/NetworkApp.swift")
	upsellScanInOrder(t, "NetworkApp.init", app,
		"if startupMode.allowsStartupInitialization && !hostsUnitTests {",
		"ApiEgressBinding.shared.start()",
		"let deviceManager = DeviceManager(startupMode: startupMode")
	egress := upsellScanSwift(t, "network/Shared/Services/ApiEgress.swift")
	upsellScanInOrder(t, "ApiEgress", egress,
		"let apiEgressPhysicalTypes: [NWInterface.InterfaceType] = [.wifi, .wiredEthernet, .cellular]",
		"SdkSetEgressInterfaceIndex(index, index)",
		"SdkNetworkChanged()",
		"let observer = TunnelStatusObserver()",
		"let monitor = NWPathMonitor()",
		"guard index != boundIndex else {",
		"bind(index)")
	// parity 2026-12-15: bound only while this app's own tunnel is up, never
	// while URnetwork's VPN is off (another VPN is never stepped around)
	up := upsellScanBlock(t, "apiEgressTunnelUp", egress, "func apiEgressTunnelUp(_ tunnelStatus: String) -> Bool? {")
	upsellScanInOrder(t, "apiEgressTunnelUp", up,
		"case SdkAppProviderTunnelStatusConnecting,",
		"SdkAppProviderTunnelStatusConnected,",
		"return true",
		"case SdkAppProviderTunnelStatusDisconnected,",
		"SdkAppProviderTunnelStatusInvalid:",
		"return false",
		"default:",
		"return nil")
	apply := upsellScanBlock(t, "ApiEgressBinding.apply", egress, "private func apply() {")
	upsellScanInOrder(t, "ApiEgressBinding.apply", apply, "let index = tunnelUp ? physicalIndex : 0")
	upsellScanInOrder(t, "ApiEgressBinding", egress, "private var tunnelUp = false")
	setting := regexp.MustCompile(`\b(includeAllNetworks|enforceRoutes)\s*=\s*true\b`)
	root := filepath.Join(upsellScanRoot(t), "app")
	err := filepath.WalkDir(root, func(path string, entry os.DirEntry, err error) error {
		if err != nil {
			return err
		}
		if entry.IsDir() || !strings.HasSuffix(path, ".swift") {
			return nil
		}
		rel, _ := filepath.Rel(upsellScanRoot(t), path)
		if strings.Contains(rel, "Tests/") {
			return nil
		}
		code := upsellScanCode(upsellScanRead(t, rel))
		if setting.MatchString(code) {
			t.Errorf("%s: sets %s, which would route the app's bound API sockets into the tunnel", rel, setting.FindString(code))
		}
		if strings.HasPrefix(rel, "app/extension/") && strings.Contains(code, "ApiEgressBinding") {
			t.Errorf("%s: the tunnel's own sockets are already outside it; the binding is the app's", rel)
		}
		return nil
	})
	if err != nil {
		t.Fatal(err)
	}
}
