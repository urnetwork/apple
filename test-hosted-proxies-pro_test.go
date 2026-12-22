package main

// What the app says about hosted proxies once the server reports them as part
// of Pro (sdk hosted_proxies_status.go): the Settings row that leads to them,
// the Pro features notice and the benefits line. Read off the sources, since
// this repository's Swift tests need Xcode.

import (
	"encoding/json"
	"strings"
	"testing"
)

const hostedProxiesBenefits = "UR Pro adds 10 TiB a month, the quality tier of providers, the browser extension, and hosted proxies: HTTPS, SOCKS, WireGuard and OpenVPN."

// The row's words, its mark and its tap are the sdk's entry, on both forms: for
// an account that needs Pro the tap opens the app's own Get Pro and returns
// before the page, which sells Pro outside the store.
func TestTheHostedProxiesRowFollowsTheServer(t *testing.T) {
	for rel, opener := range map[string]string{
		"Main/Account/Settings/SettingsForm-iOS.swift":   "UIApplication.shared.open(CloudProxyLink.url",
		"Main/Account/Settings/SettingsForm-macOS.swift": "NSWorkspace.shared.open(CloudProxyLink.url)",
	} {
		getProNextInOrder(t, rel, getProNextSwift(t, rel),
			`Text("Use on a TV, console or router")`,
			"Text(proFeaturesNoticeStore.hostedProxiesEntry.note)",
			"Image(systemName: proFeaturesNoticeStore.hostedProxiesEntry.symbolName)",
			"if proFeaturesNoticeStore.hostedProxiesEntry.opensUpgrade {",
			"openUpgradeSheet()",
			"return",
			opener)
	}
	getProNextInOrder(t, "AccountNavStackView", getProNextSwift(t, "Main/Account/AccountNavStackView.swift"),
		"SettingsView(", "openUpgradeSheet: openUpgradeSheet,")

	link := getProNextSwift(t, "Shared/Models/CloudProxyLink.swift")
	entry := getProNextBlock(t, "HostedProxiesEntry", link, "enum HostedProxiesEntry: Equatable {")
	getProNextInOrder(t, "HostedProxiesEntry", entry,
		"case SdkHostedProxiesEntrySite:", "self = .site",
		"case SdkHostedProxiesEntryUpgrade:", "self = .upgrade",
		"default:", "self = .unchanged",
		`String(localized: "Opens ur.io in your browser. WireGuard, OpenVPN and SOCKS need Pro; HTTPS doesn't.")`,
		`String(localized: "Opens ur.io in your browser.")`,
		`String(localized: "Hosted proxies are part of Pro.")`)
}

// The notice's words are the sdk's prompt, with the date the server sent, on the
// main screen and above the device list.
func TestTheHostedProxiesNoticeFollowsTheServer(t *testing.T) {
	notice := getProNextSwift(t, "Shared/ViewModels/ProFeaturesNotice.swift")
	getProNextInOrder(t, "ProFeaturesPrompt", notice,
		"case SdkProFeaturesPromptStoppedGrace:", "self = .stoppedGrace(endTime: endTime)",
		"case SdkProFeaturesPromptHostedProxiesGrace:", "self = .hostedProxiesGrace(endTime: endTime)",
		"case SdkProFeaturesPromptHostedProxiesProRequired:", "self = .hostedProxiesProRequired",
		`Upgrade to keep using all of them. WireGuard can take up to 30 minutes to reconnect, and OpenVPN devices need to connect again.")`,
		`String(localized: "Hosted proxies are moving to Pro. Yours works until \(date).")`,
		`String(localized: "Hosted proxies are part of Pro. Upgrade to use them again.")`)
	getProNextInOrder(t, "ProFeaturesNoticeStore", notice,
		"let hostedProxies = snapshot?.status?.hostedProxies",
		`ProFeaturesPrompt(snapshot?.mainPrompt ?? "", endTime: hostedProxies?.endTime ?? 0)`,
		`HostedProxiesEntry(hostedProxies?.entry ?? "")`,
		"hostedProxies?.partOfPro ?? false")
	getProNextInOrder(t, "ManageDevicesStore", getProNextSwift(t, "Main/Account/ManageDevices/ManageDevicesStore.swift"),
		`snapshot.proFeatures?.prompt ?? "",`, "endTime: snapshot.proFeatures?.hostedProxies?.endTime ?? 0")

	app := getProNextSwift(t, "NetworkApp.swift")
	const partOfPro = `.environment(\.hostedProxiesPartOfPro, proFeaturesNoticeStore.hostedProxiesPartOfPro)`
	if windows, set := strings.Count(app, ".environmentObject(proFeaturesNoticeStore)"), strings.Count(app, partOfPro); windows != set {
		t.Errorf("NetworkApp: %d windows hold the notice's store and %d tell the benefits line", windows, set)
	}
}

// An App Store build's link to the proxies page says that a store's app opened
// it, so that the page sells nothing (store_app=1, ur.io's marker); the direct
// download's link is plain. The two forms open no other link to it.
func TestTheStoreBuildsMarkTheProxiesLink(t *testing.T) {
	link := getProNextBlock(t, "CloudProxyLink", getProNextSwift(t, "Shared/Models/CloudProxyLink.swift"), "enum CloudProxyLink {")
	getProNextInOrder(t, "CloudProxyLink", link,
		"static let url = url(for: .current)",
		"case .appStore:", `URL(string: "https://ur.io/app/proxies?store_app=1")!`,
		"case .direct:", `URL(string: "https://ur.io/app/proxies")!`)
	for rel, code := range getProNextAllSwift(t) {
		if strings.Contains(code, "app/proxies") && rel != "Shared/Models/CloudProxyLink.swift" {
			t.Errorf("%s has a proxies link of its own", rel)
		}
	}
}

// The App Store restricts pointing at a way to pay outside it, so the Embed plan
// is named only inside the direct download's condition.
func TestOnlyTheDirectDownloadNamesTheEmbedPlan(t *testing.T) {
	const line = `String(localized: "Running many proxies? Ask about the Embed plan: \(address)")`
	found := 0
	for rel, code := range getProNextAllSwift(t) {
		found += strings.Count(code, "Embed plan")
		if strings.Contains(code, "Embed plan") && rel != "Shared/ViewModels/ProFeaturesNotice.swift" {
			t.Errorf("%s names the Embed plan", rel)
		}
	}
	if found != 1 {
		t.Errorf("the Embed plan is named %d times, want 1", found)
	}
	notice := getProNextSwift(t, "Shared/ViewModels/ProFeaturesNotice.swift")
	embed := getProNextBlock(t, "ProFeaturesPrompt.embedPlan", notice, "var embedPlan: (line: String, url: URL)? {")
	getProNextInOrder(t, "ProFeaturesPrompt.embedPlan", embed,
		"#if os(macOS) && DIRECT_DOWNLOAD", "SdkHostedProxiesEmbedAddress", line, "#else", "return nil", "#endif")
}

// Every word the change shows is a key of the generated catalog, translated.
func TestTheHostedProxiesWordsAreInTheCatalog(t *testing.T) {
	var catalog struct {
		Strings map[string]struct {
			Localizations map[string]json.RawMessage `json:"localizations"`
		} `json:"strings"`
	}
	if err := json.Unmarshal([]byte(getProNextRead(t, "app/network/Shared/Resources/Localizable.xcstrings")), &catalog); err != nil {
		t.Fatal(err)
	}
	for _, key := range []string{
		"Hosted proxies",
		"Hosted proxies are part of Pro.",
		"Hosted proxies are part of Pro. Upgrade to use them again.",
		"Hosted proxies are moving to Pro. Yours works until %@.",
		"SOCKS, WireGuard and OpenVPN are part of Pro, so they no longer work on your proxies. HTTP and HTTPS are moving to Pro too: they work until %@. Upgrade to keep using all of them. WireGuard can take up to 30 minutes to reconnect, and OpenVPN devices need to connect again.",
		"Opens ur.io in your browser.",
		"Running many proxies? Ask about the Embed plan: %@",
		hostedProxiesBenefits,
	} {
		entry, ok := catalog.Strings[key]
		if !ok {
			t.Errorf("Localizable.xcstrings has no %q", key)
			continue
		}
		for _, locale := range []string{"de", "es", "fa", "ja", "ru", "zh-Hans"} {
			if _, ok := entry.Localizations[locale]; !ok {
				t.Errorf("Localizable.xcstrings %q has no %s", key, locale)
			}
		}
	}
}
