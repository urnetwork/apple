package main

// What the app says about hosted proxies once the server reports them as part
// of Pro (sdk hosted_proxies_status.go): the Settings row that leads to them,
// the Pro features notice and the benefits line. Read off the sources, since
// this repository's Swift tests need Xcode.
// Run: GOWORK=off go test -count=1 test-hosted-proxies-pro_test.go

import (
	"encoding/json"
	"io/fs"
	"os"
	"path/filepath"
	"runtime"
	"strings"
	"testing"
)

const hostedProxiesBenefits = "UR Pro adds 10 TiB a month, the quality tier of providers, the browser extension, and hosted proxies: HTTPS, SOCKS, WireGuard and OpenVPN."

func hostedProxiesRoot(t *testing.T) string {
	t.Helper()
	_, source, _, ok := runtime.Caller(0)
	if !ok {
		t.Fatal("cannot locate the Apple source")
	}
	return filepath.Dir(source)
}

func hostedProxiesRead(t *testing.T, rel string) string {
	t.Helper()
	data, err := os.ReadFile(filepath.Join(hostedProxiesRoot(t), rel))
	if err != nil {
		t.Fatal(err)
	}
	return string(data)
}

// Swift with its comments blanked: line comments and (nested) block
// comments, outside string literals. Line breaks are kept.
func hostedProxiesCode(source string) string {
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

func hostedProxiesSwift(t *testing.T, rel string) string {
	t.Helper()
	return hostedProxiesCode(hostedProxiesRead(t, filepath.Join("app/network", rel)))
}

// Every Swift source of the app (app/network), comments blanked, by path.
func hostedProxiesAllSwift(t *testing.T) map[string]string {
	t.Helper()
	sources := map[string]string{}
	root := filepath.Join(hostedProxiesRoot(t), "app/network")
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
		sources[rel] = hostedProxiesCode(string(data))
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
func hostedProxiesBlock(t *testing.T, where, source, marker string) string {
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

func hostedProxiesInOrder(t *testing.T, where, source string, snippets ...string) {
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

// The row's words, its mark and its tap are the sdk's entry, on both forms: for
// an account that needs Pro the tap opens the app's own Get Pro and returns
// before the page, which sells Pro outside the store.
func TestTheHostedProxiesRowFollowsTheServer(t *testing.T) {
	for rel, opener := range map[string]string{
		"Main/Account/Settings/SettingsForm-iOS.swift":   "UIApplication.shared.open(CloudProxyLink.url",
		"Main/Account/Settings/SettingsForm-macOS.swift": "NSWorkspace.shared.open(CloudProxyLink.url)",
	} {
		hostedProxiesInOrder(t, rel, hostedProxiesSwift(t, rel),
			`Text("Use on a TV, console or router")`,
			"Text(proFeaturesNoticeStore.hostedProxiesEntry.note)",
			"Image(systemName: proFeaturesNoticeStore.hostedProxiesEntry.symbolName)",
			"if proFeaturesNoticeStore.hostedProxiesEntry.opensUpgrade {",
			"openUpgradeSheet()",
			"return",
			opener)
	}
	hostedProxiesInOrder(t, "AccountNavStackView", hostedProxiesSwift(t, "Main/Account/AccountNavStackView.swift"),
		"SettingsView(", "openUpgradeSheet: openUpgradeSheet,")

	link := hostedProxiesSwift(t, "Shared/Models/CloudProxyLink.swift")
	entry := hostedProxiesBlock(t, "HostedProxiesEntry", link, "enum HostedProxiesEntry: Equatable {")
	hostedProxiesInOrder(t, "HostedProxiesEntry", entry,
		"case SdkHostedProxiesEntrySite:", "self = .site",
		"case SdkHostedProxiesEntryUpgrade:", "self = .upgrade",
		"default:", "self = .unchanged",
		`String(localized: "Opens ur.io in your browser. WireGuard, OpenVPN and SOCKS need Pro; HTTPS doesn't.")`,
		`String(localized: "Opens ur.io in your browser.")`,
		`String(localized: "Get hosted proxies with UR Pro.")`)
}

// The notice's words are the sdk's prompt, with the date the server sent, on the
// main screen and above the device list.
func TestTheHostedProxiesNoticeFollowsTheServer(t *testing.T) {
	notice := hostedProxiesSwift(t, "Shared/ViewModels/ProFeaturesNotice.swift")
	hostedProxiesInOrder(t, "ProFeaturesPrompt", notice,
		"case SdkProFeaturesPromptStoppedGrace:", "self = .stoppedGrace(endTime: endTime)",
		"case SdkProFeaturesPromptHostedProxiesGrace:", "self = .hostedProxiesGrace(endTime: endTime)",
		"case SdkProFeaturesPromptHostedProxiesProRequired:", "self = .hostedProxiesProRequired",
		`Upgrade to keep using all of them. WireGuard can take up to 30 minutes to reconnect, and OpenVPN devices need to connect again.")`,
		`String(localized: "Your hosted proxies work until \(date). Keep them with UR Pro.")`,
		`String(localized: "Use hosted proxies again with UR Pro: HTTPS, SOCKS, WireGuard and OpenVPN.")`)
	hostedProxiesInOrder(t, "ProFeaturesNoticeStore", notice,
		"let hostedProxies = snapshot?.status?.hostedProxies",
		`ProFeaturesPrompt(snapshot?.mainPrompt ?? "", endTime: hostedProxies?.endTime ?? 0)`,
		`HostedProxiesEntry(hostedProxies?.entry ?? "")`,
		"hostedProxies?.partOfPro ?? false")
	hostedProxiesInOrder(t, "ManageDevicesStore", hostedProxiesSwift(t, "Main/Account/ManageDevices/ManageDevicesStore.swift"),
		`snapshot.proFeatures?.prompt ?? "",`, "endTime: snapshot.proFeatures?.hostedProxies?.endTime ?? 0")

	app := hostedProxiesSwift(t, "NetworkApp.swift")
	const partOfPro = `.environment(\.hostedProxiesPartOfPro, proFeaturesNoticeStore.hostedProxiesPartOfPro)`
	if windows, set := strings.Count(app, ".environmentObject(proFeaturesNoticeStore)"), strings.Count(app, partOfPro); windows != set {
		t.Errorf("NetworkApp: %d windows hold the notice's store and %d tell the benefits line", windows, set)
	}
}

// An App Store build's link to the proxies page says that a store's app opened
// it, so that the page sells nothing (store_app=1, ur.io's marker); the direct
// download's link is plain. The two forms open no other link to it.
func TestTheStoreBuildsMarkTheProxiesLink(t *testing.T) {
	link := hostedProxiesBlock(t, "CloudProxyLink", hostedProxiesSwift(t, "Shared/Models/CloudProxyLink.swift"), "enum CloudProxyLink {")
	hostedProxiesInOrder(t, "CloudProxyLink", link,
		"static let url = url(for: .current)",
		"case .appStore:", `URL(string: "https://ur.io/app/proxies?store_app=1")!`,
		"case .direct:", `URL(string: "https://ur.io/app/proxies")!`)
	for rel, code := range hostedProxiesAllSwift(t) {
		if strings.Contains(code, "app/proxies") && rel != "Shared/Models/CloudProxyLink.swift" {
			t.Errorf("%s has a proxies link of its own", rel)
		}
	}
}

// The App Store restricts pointing at a way to pay outside it, so the line for
// special proxy needs stands only inside the direct download's condition. It
// opens a mail to the support address, and no text of the app names the Embed
// plan.
func TestOnlyTheDirectDownloadAsksAboutProxyNeeds(t *testing.T) {
	const line = `(String(localized: "Special proxy needs? Tell us about your use case: \(SupportContact.email)"), SupportContact.emailUrl)`
	found := 0
	for rel, code := range hostedProxiesAllSwift(t) {
		found += strings.Count(code, "Special proxy needs?")
		if strings.Contains(code, "Special proxy needs?") && rel != "Shared/ViewModels/ProFeaturesNotice.swift" {
			t.Errorf("%s asks about special proxy needs", rel)
		}
		for _, old := range []string{"Embed plan", "ur.io/embed", "HostedProxiesEmbedAddress"} {
			if strings.Contains(code, old) {
				t.Errorf("%s names %s", rel, old)
			}
		}
	}
	if found != 1 {
		t.Errorf("the line for special proxy needs stands %d times, want 1", found)
	}
	notice := hostedProxiesSwift(t, "Shared/ViewModels/ProFeaturesNotice.swift")
	needs := hostedProxiesBlock(t, "ProFeaturesPrompt.proxyNeeds", notice, "var proxyNeeds: (line: String, url: URL)? {")
	hostedProxiesInOrder(t, "ProFeaturesPrompt.proxyNeeds", needs,
		"#if os(macOS) && DIRECT_DOWNLOAD", line, "#else", "return nil", "#endif")
}

// Every word the change shows is a key of the generated catalog, translated.
func TestTheHostedProxiesWordsAreInTheCatalog(t *testing.T) {
	var catalog struct {
		Strings map[string]struct {
			Localizations map[string]json.RawMessage `json:"localizations"`
		} `json:"strings"`
	}
	if err := json.Unmarshal([]byte(hostedProxiesRead(t, "app/network/Shared/Resources/Localizable.xcstrings")), &catalog); err != nil {
		t.Fatal(err)
	}
	for _, key := range []string{
		"Hosted proxies",
		"Get hosted proxies with UR Pro.",
		"Use hosted proxies again with UR Pro: HTTPS, SOCKS, WireGuard and OpenVPN.",
		"Your hosted proxies work until %@. Keep them with UR Pro.",
		"SOCKS, WireGuard and OpenVPN are part of Pro, so they no longer work on your proxies. HTTP and HTTPS are moving to Pro too: they work until %@. Upgrade to keep using all of them. WireGuard can take up to 30 minutes to reconnect, and OpenVPN devices need to connect again.",
		"Opens ur.io in your browser.",
		"Special proxy needs? Tell us about your use case: %@",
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
