package main

import (
	"encoding/json"
	"io/fs"
	"os"
	"path/filepath"
	"runtime"
	"slices"
	"strings"
	"testing"
)

// THE GET PRO SHEETS FOR THE NEXT APP BUILD (mmm reports/Converting free users
// to UR Pro.md, the plan row "Next app build"; the same changes on android,
// windows, linux, ur.io /app and the extension):
//   - no plan card carries a badge: the yearly card's "Save 33%"
//     (plan_save_percent) and its "Best value" fallback (best_value) are gone,
//     and the yearly card still leads with the amount billed;
//   - every Get Pro sheet and offer page says what Pro adds, in the benefits
//     sentence Android's Get Pro screens use (pro_benefits_tooltip; owner
//     2026-12-21, "Longer, with hosted proxies"); the out-of-data header keeps
//     its own approved line (out_of_data_free_body);
//   - the device list's Get Pro is its Pro features notice's, so its
//     paywall.shown names the SOCKS, WireGuard and OpenVPN gate
//     (proxy_protocol), not client_limit;
//   - the App Store's Get Pro sheets (Connect and Account) take the welcome
//     offer's redeem path, as the onboarding surfaces do, so an active offer
//     is no longer dropped.
// The device clock's two largest units are in test-device-clock-message_test.go.
//
// This reads the sources with the comments blanked, and the generated string
// catalog. Run: GOWORK=off go test -count=1 test-get-pro-next-build_test.go

func getProNextRoot(t *testing.T) string {
	t.Helper()
	_, source, _, ok := runtime.Caller(0)
	if !ok {
		t.Fatal("cannot locate the Apple source")
	}
	return filepath.Dir(source)
}

func getProNextRead(t *testing.T, rel string) string {
	t.Helper()
	data, err := os.ReadFile(filepath.Join(getProNextRoot(t), rel))
	if err != nil {
		t.Fatal(err)
	}
	return string(data)
}

// Swift with its comments blanked: line comments and (nested) block
// comments, outside string literals. Line breaks are kept.
func getProNextCode(source string) string {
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

func getProNextSwift(t *testing.T, rel string) string {
	t.Helper()
	return getProNextCode(getProNextRead(t, filepath.Join("app/network", rel)))
}

// Every Swift source of the app (app/network), comments blanked, by path.
func getProNextAllSwift(t *testing.T) map[string]string {
	t.Helper()
	sources := map[string]string{}
	root := filepath.Join(getProNextRoot(t), "app/network")
	err := filepath.WalkDir(root, func(path string, entry fs.DirEntry, err error) error {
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
		rel, _ := filepath.Rel(root, path)
		sources[rel] = getProNextCode(string(data))
		return nil
	})
	if err != nil {
		t.Fatal(err)
	}
	if len(sources) == 0 {
		t.Fatal("no Swift sources under app/network")
	}
	return sources
}

// The brace-matched block that opens at the first '{' after marker.
func getProNextBlock(t *testing.T, where, source, marker string) string {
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
	t.Fatalf("%s: unbalanced block after %q", where, marker)
	return ""
}

// The parenthesized call that opens at the first '(' after marker.
func getProNextCall(t *testing.T, where, source, marker string) string {
	t.Helper()
	at := strings.Index(source, marker)
	if at < 0 {
		t.Fatalf("%s: no %q", where, marker)
	}
	open := strings.Index(source[at:], "(")
	if open < 0 {
		t.Fatalf("%s: no call after %q", where, marker)
	}
	open += at
	depth := 0
	for i := open; i < len(source); i++ {
		switch source[i] {
		case '(':
			depth++
		case ')':
			depth--
			if depth == 0 {
				return source[open : i+1]
			}
		}
	}
	t.Fatalf("%s: unbalanced call after %q", where, marker)
	return ""
}

func getProNextInOrder(t *testing.T, where, source string, snippets ...string) {
	t.Helper()
	at := 0
	for _, snippet := range snippets {
		next := strings.Index(source[at:], snippet)
		if next < 0 {
			t.Errorf("%s: missing, or out of order: %q", where, snippet)
			return
		}
		at += next + len(snippet)
	}
}

// pro_benefits_tooltip: the benefits line on every Get Pro sheet
const getProNextBenefits = "UR Pro adds 10 TiB a month, the quality tier of providers, WireGuard, OpenVPN and SOCKS profiles, and more hosted proxies."

// out_of_data_free_body: the out-of-data header's own line, never a sheet's
const getProNextOutOfDataBody = "UR Pro adds 10 TiB a month, the quality tier of providers, and WireGuard, OpenVPN and SOCKS profiles."

// What Pro adds once hosted proxies are part of it.
const getProNextHostedProxiesBenefits = "UR Pro adds 10 TiB a month, the quality tier of providers, the browser extension, and hosted proxies: HTTPS, SOCKS, WireGuard and OpenVPN."

// No plan card shows a saving or "Best value": the literals, the pill and the
// presentation's pill are gone from the app; the yearly card leads with the
// amount billed and its per-month equivalent is the line under it.
func TestNoPlanCardCarriesASavingBadge(t *testing.T) {
	sources := getProNextAllSwift(t)
	for rel, code := range sources {
		for _, banned := range []string{`"Save %lld%%"`, `"Best value"`, "BestValuePill", "yearlyPill"} {
			if strings.Contains(code, banned) {
				t.Errorf("%s still has %s: the owner removed the yearly badge from every plan surface", rel, banned)
			}
		}
	}
	// the badge's " pill: " argument, on the surfaces that could draw a plan
	// card: these, and any view that builds the card or the plan picker (the
	// connect screen's pill stack has pills of its own)
	surfaces := []string{"Shared/Views/ProductOptionCard.swift", "Shared/Views/SubscriptionPlanPicker.swift",
		"Shared/Views/PlanPresentation.swift", "Shared/Views/UpgradeSubscriptionSheet.swift",
		"Shared/Views/OutOfDataUpsellViews.swift", "Shared/Views/Introduction/IntroductionOfferView.swift"}
	for rel, code := range sources {
		if !slices.Contains(surfaces, rel) && (strings.Contains(code, "ProductOptionCard(") || strings.Contains(code, "SubscriptionPlanPicker(")) {
			surfaces = append(surfaces, rel)
		}
	}
	for _, rel := range surfaces {
		code, ok := sources[rel]
		if !ok {
			t.Errorf("plan surface %s is gone: update this test", rel)
		} else if strings.Contains(code, " pill: ") {
			t.Errorf("%s still has %q: the owner removed the yearly badge from every plan surface", rel, " pill: ")
		}
	}
	presentation := getProNextSwift(t, "Shared/Views/PlanPresentation.swift")
	title := getProNextBlock(t, "PlanPresentation.yearlyTitle", presentation, "var yearlyTitle: String {")
	getProNextInOrder(t, "PlanPresentation.yearlyTitle", title,
		`return String(format: String(localized: "%@/year"), yearly.display)`)
	lines := getProNextBlock(t, "PlanPresentation.yearlyLines", presentation, "func yearlyLines(oneTime: Bool) -> [String] {")
	getProNextInOrder(t, "PlanPresentation.yearlyLines", lines,
		`String(localized: "≈ %@/month · billed once a year")`,
		"yearly.format(equivalent.monthlyEquivalent)")
	card := getProNextSwift(t, "Shared/Views/ProductOptionCard.swift")
	if strings.Contains(card, ".overlay(alignment: .topTrailing)") {
		t.Error("ProductOptionCard: the yearly card still has an overlay where the badge was")
	}
}

// What Pro adds, in the Get Pro sheets' benefits sentence (pro_benefits_tooltip,
// as on Android), under the title of every Get Pro sheet and offer page; where
// the out-of-data header heads the sheet, the header's own line
// (out_of_data_free_body) says it instead, so those surfaces show it once.
func TestEveryGetProSheetSaysWhatProAdds(t *testing.T) {
	literal := "Text(\"" + getProNextBenefits + "\")"
	outOfDataLiteral := "Text(\"" + getProNextOutOfDataBody + "\")"
	found, outOfDataFound := 0, 0
	for rel, code := range getProNextAllSwift(t) {
		if n := strings.Count(code, literal); n > 0 {
			found += n
			if rel != "Shared/Views/OutOfDataUpsellViews.swift" {
				t.Errorf("%s: the benefits sentence belongs to ProBenefitsText alone", rel)
			}
		}
		if n := strings.Count(code, outOfDataLiteral); n > 0 {
			outOfDataFound += n
			if rel != "Shared/Views/OutOfDataUpsellViews.swift" {
				t.Errorf("%s: the out-of-data line belongs to OutOfDataFreeHeader alone", rel)
			}
		}
	}
	if found != 1 {
		t.Errorf("the benefits sentence is in %d places, want 1 (ProBenefitsText)", found)
	}
	if outOfDataFound != 1 {
		t.Errorf("the out-of-data line is in %d places, want 1 (OutOfDataFreeHeader)", outOfDataFound)
	}

	views := getProNextSwift(t, "Shared/Views/OutOfDataUpsellViews.swift")
	benefits := getProNextBlock(t, "ProBenefitsText", views, "struct ProBenefitsText: View {")
	getProNextInOrder(t, "ProBenefitsText", benefits,
		`@Environment(\.hostedProxiesPartOfPro) private var hostedProxiesPartOfPro`,
		`.accessibilityIdentifier("acceptance.getPro.benefits")`,
		"if hostedProxiesPartOfPro {",
		"return Text(\""+getProNextHostedProxiesBenefits+"\")",
		"return "+literal)
	if strings.Contains(benefits, getProNextOutOfDataBody) {
		t.Error("ProBenefitsText: a Get Pro sheet says the out-of-data line, not the benefits sentence")
	}
	header := getProNextBlock(t, "OutOfDataFreeHeader", views, "struct OutOfDataFreeHeader: View {")
	getProNextInOrder(t, "OutOfDataFreeHeader", header,
		`Text("You've used today's free data")`,
		outOfDataLiteral)
	if strings.Contains(header, "ProBenefitsText()") || strings.Contains(header, getProNextBenefits) {
		t.Error("OutOfDataFreeHeader: the out-of-data header keeps its own line (out_of_data_free_body)")
	}

	sheet := getProNextSwift(t, "Shared/Views/UpgradeSubscriptionSheet.swift")
	getProNextInOrder(t, "UpgradeSubscriptionSheet", sheet,
		`Text("Get Pro")`,
		"if outOfDataUpsell {",
		"OutOfDataFreeHeader()",
		"} else {",
		"ProBenefitsText()",
		"SubscriptionPlanPicker(")

	offer := getProNextSwift(t, "Shared/Views/Introduction/IntroductionOfferView.swift")
	getProNextInOrder(t, "IntroductionOfferView", offer,
		"if outOfDataHeader {",
		"OutOfDataFreeHeader()",
		"Text(PlanPresentation.percentOffHeadline(offer.percentOff))",
		`Text("Get Pro")`,
		"if !outOfDataHeader {",
		"ProBenefitsText()",
		"ProductOptionCard(")

	// the catalog, generated from the store, has the sentence, translated
	var catalog struct {
		Strings map[string]struct {
			Localizations map[string]json.RawMessage `json:"localizations"`
		} `json:"strings"`
	}
	if err := json.Unmarshal([]byte(getProNextRead(t, "app/network/Shared/Resources/Localizable.xcstrings")), &catalog); err != nil {
		t.Fatal(err)
	}
	entry, ok := catalog.Strings[getProNextBenefits]
	if !ok {
		t.Fatalf("Localizable.xcstrings has no %q", getProNextBenefits)
	}
	for _, locale := range []string{"de", "es", "fa", "ja", "ru", "zh-Hans"} {
		if _, ok := entry.Localizations[locale]; !ok {
			t.Errorf("Localizable.xcstrings %q has no %s", getProNextBenefits, locale)
		}
	}
}

// The device list's only Get Pro is its Pro features notice's (SOCKS,
// WireGuard and OpenVPN proxies), however the list opened, so its
// paywall.shown names proxy_protocol. client_limit is the client limit
// notice's Get Pro alone.
func TestTheDeviceListGetProIsTheProxyProtocolGate(t *testing.T) {
	list := getProNextSwift(t, "Main/Account/ManageDevices/ManageDevicesView.swift")
	notice := getProNextBlock(t, "ManageDevicesView.proFeaturesNotice", list, "private func proFeaturesNotice(_ prompt: ProFeaturesPrompt) -> some View {")
	getProNextInOrder(t, "ManageDevicesView.proFeaturesNotice", notice, "if let openUpgrade {", `text: "Get Pro"`, "action: openUpgrade")
	if n := strings.Count(list, "action: openUpgrade"); n != 1 {
		t.Errorf("ManageDevicesView: the upgrade is wired %d times, want 1 (the Pro features notice)", n)
	}

	const proxyProtocol = "openUpgradeSheet(.featureGate(SdkPaywallFeatureProxyProtocol))"
	for _, rel := range []string{"iOS/Navigation/MainTabView.swift", "mac0S/Navigation/MainNavigationSplitView.swift"} {
		code := getProNextSwift(t, rel)
		account := getProNextCall(t, rel, code, "AccountNavStackView(")
		getProNextInOrder(t, rel, account, "openUpgradeSheet: { "+proxyProtocol+" }")
	}
	ios := getProNextSwift(t, "Main/Connect/ConnectView-iOS.swift")
	getProNextInOrder(t, "ConnectView-iOS", getProNextBlock(t, "ConnectView-iOS", ios, "if opensUpgradeAfterManageDevices {"), proxyProtocol)
	mac := getProNextSwift(t, "Main/Connect/ConnectView-macOS.swift")
	getProNextInOrder(t, "ConnectView-macOS", getProNextBlock(t, "ConnectView-macOS", mac, "if opensUpgradeAfterManageDevices {"),
		"connectViewModel.presentUpgradeSheet(.featureGate(SdkPaywallFeatureProxyProtocol))")

	for rel, code := range getProNextAllSwift(t) {
		n := strings.Count(code, "SdkPaywallFeatureClientLimit")
		if rel == "Main/Connect/ConnectActions/ConnectActions.swift" {
			if n != 1 {
				t.Errorf("%s: client_limit %d times, want once (the client limit notice's Get Pro)", rel, n)
			}
			upgrade := getProNextBlock(t, rel, code, "private func clientLimitUpgradeButton(_ hold: ClientLimitHold) -> some View {")
			getProNextInOrder(t, rel, upgrade, "openUpgradeSheet(.featureGate(SdkPaywallFeatureClientLimit))")
		} else if n > 0 {
			t.Errorf("%s: client_limit is the client limit notice's alone", rel)
		}
	}
}

// Get Pro from Connect and Account takes the welcome offer's redeem path on
// the App Store, as the onboarding surfaces do: without it the sheet dropped
// an active offer, and a user holding one bought at the full price. The
// direct-download build keeps the plain purchase, which carries its coupon.
func TestTheAppStoreGetProSheetsRedeemTheOffer(t *testing.T) {
	billing := getProNextSwift(t, "Shared/Billing/OnboardingBilling.swift")
	rule := getProNextBlock(t, "WelcomeOfferSurface.sheetRedeemsOffer", billing, "static func sheetRedeemsOffer(distribution: BillingDistribution) -> Bool {")
	getProNextInOrder(t, "WelcomeOfferSurface.sheetRedeemsOffer", rule,
		"case .appStore:", "return true",
		"case .direct:", "return false")

	const gate = "redeemOffer: WelcomeOfferSurface.sheetRedeemsOffer(distribution: .current)"
	sheets := 0
	for rel, code := range getProNextAllSwift(t) {
		at := 0
		for {
			next := strings.Index(code[at:], "UpgradeSubscriptionSheet(\n")
			if next < 0 {
				break
			}
			at += next
			call := getProNextCall(t, rel, code[at:], "UpgradeSubscriptionSheet(")
			at += len(call)
			sheets++
			getProNextInOrder(t, rel, call, "yearlyTrialDays: subscriptionManager.yearlyTrialDays,", gate, "? { offer in", "Task {", ": nil,")
			switch rel {
			case "Main/Connect/ConnectView-iOS.swift":
				// the iOS sheet buys through the StoreKit manager itself, as
				// StoreKitSubscriptionStore.redeemOffer does
				getProNextInOrder(t, rel, call,
					"await subscriptionManager.redeemOffer(",
					"code: offer.appleOfferCode,",
					"expiresAt: offer.expiresAt,",
					"yearly: subscriptionManager.yearlySubscription,",
					"subscriptionBalanceViewModel.startPolling()")
			default:
				getProNextInOrder(t, rel, call,
					"await subscriptionStore.redeemOffer(offer, onSuccess: {",
					"subscriptionBalanceViewModel.startPolling()")
			}
		}
	}
	if sheets != 3 {
		t.Errorf("found %d upgrade sheets, want 3 (Connect on iOS and macOS, Account)", sheets)
	}

	// the sheet sends a tap on the yearly plan with an active offer down the path
	sheet := getProNextSwift(t, "Shared/Views/UpgradeSubscriptionSheet.swift")
	buy := getProNextBlock(t, "UpgradeSubscriptionSheet.buyByCard", sheet, "private func buyByCard(_ option: PaymentOption) {")
	getProNextInOrder(t, "UpgradeSubscriptionSheet.buyByCard", buy,
		"if option == .yearly,",
		"let offer = presentation.offer,",
		"let redeemOffer {",
		"redeemOffer(offer)",
		"return")
}
