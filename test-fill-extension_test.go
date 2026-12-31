package main

import (
	"encoding/json"
	"os"
	"path/filepath"
	"reflect"
	"regexp"
	"slices"
	"strings"
	"testing"
)

// Burner's AutoFill extension (app/fill), which fills passwords, passkeys,
// one-time codes and addresses in other apps. Two targets build it, one for each
// product family; these tests hold what keeps a login where it belongs.
// The build settings and the signatures are read by test-direct-bundle-ids_test.go
// and test-mac-permissions_test.go, so those two files stand beside this one:
// Run: GOWORK=off go test -count=1 -run '^TestTheFillExtension' test-fill-extension_test.go test-direct-bundle-ids_test.go test-mac-permissions_test.go

var fillTargets = []struct {
	target, app, id, settingKey, entitlements, iosEntitlements, group string
}{
	{"URnetworkFill", "URnetwork", "network.ur.fill", "CODE_SIGN_ENTITLEMENTS[sdk=macosx*]", "fill/fill-macOS.entitlements", "fill/fill.entitlements",
		"$(AppIdentifierPrefix)network.ur.fill"},
	{"URnetworkFillDirect", "URnetworkDirect", "com.bringyour.urnetwork.fill", "CODE_SIGN_ENTITLEMENTS", "fill/fill-direct.entitlements", "",
		"$(AppIdentifierPrefix)com.bringyour.urnetwork.fill"},
}

func fillRead(t *testing.T, elem ...string) string {
	t.Helper()
	data, err := os.ReadFile(filepath.Join(append([]string{repoRoot(t), "app"}, elem...)...))
	if err != nil {
		t.Fatal(err)
	}
	return string(data)
}

// The extension's own Swift files, and the one it shares with the app.
func fillSources(t *testing.T) map[string]string {
	t.Helper()
	files, err := filepath.Glob(filepath.Join(repoRoot(t), "app", "fill", "*.swift"))
	if err != nil || len(files) < 4 {
		t.Fatalf("the extension's sources weren't found: %v %v", files, err)
	}
	sources := map[string]string{"FillShared.swift": fillRead(t, "network", "Shared", "Sidecar", "Fill", "FillShared.swift")}
	for _, file := range files {
		sources[filepath.Base(file)] = fillRead(t, "fill", filepath.Base(file))
	}
	return sources
}

// The app and its extension name one keychain group and one app group, in each
// build, and nothing else has that keychain group.
func TestTheFillExtensionSharesOnlyWithItsApp(t *testing.T) {
	for _, part := range fillTargets {
		for _, configuration := range []string{"Debug", "Release"} {
			extension := targetBuildSettings(t, part.target, configuration)
			app := targetBuildSettings(t, part.app, configuration)
			if extension["PRODUCT_BUNDLE_IDENTIFIER"] != part.id || part.id != app["PRODUCT_BUNDLE_IDENTIFIER"]+".fill" {
				t.Errorf("%s %s has the bundle id %q, which the system refuses inside %q", part.target, configuration, extension["PRODUCT_BUNDLE_IDENTIFIER"], app["PRODUCT_BUNDLE_IDENTIFIER"])
			}
			if extension[part.settingKey] != part.entitlements {
				t.Errorf("%s %s is signed with %q", part.target, configuration, extension[part.settingKey])
			}
			if part.iosEntitlements != "" && extension["CODE_SIGN_ENTITLEMENTS"] != part.iosEntitlements {
				t.Errorf("%s %s is signed with %q on a phone", part.target, configuration, extension["CODE_SIGN_ENTITLEMENTS"])
			}
			for name, settings := range map[string]map[string]string{part.target: extension, part.app: app} {
				if settings["UR_FILL_KEYCHAIN_ACCESS_GROUP"] != part.group {
					t.Errorf("%s %s shares %q, not %q", name, configuration, settings["UR_FILL_KEYCHAIN_ACCESS_GROUP"], part.group)
				}
			}
			if extension["INFOPLIST_FILE"] != "fill/Info.plist" || extension["MARKETING_VERSION"] == "" || extension["CURRENT_PROJECT_VERSION"] == "" {
				t.Errorf("%s %s has the Info.plist %q, or no version", part.target, configuration, extension["INFOPLIST_FILE"])
			}
		}
	}
	for _, plist := range []string{"fill/Info.plist", "URnetwork-Info.plist"} {
		if got := readEntitlements(t, filepath.Join(repoRoot(t), "app", filepath.FromSlash(plist)))["URFillKeychainAccessGroup"]; got != "$(UR_FILL_KEYCHAIN_ACCESS_GROUP)" {
			t.Errorf("%s names the shared group %v", plist, got)
		}
	}
	files, err := filepath.Glob(filepath.Join(repoRoot(t), "app", "*", "*.entitlements"))
	if err != nil {
		t.Fatal(err)
	}
	holders := []string{}
	for _, file := range files {
		claims := readEntitlements(t, file)
		groups, _ := claims["keychain-access-groups"].([]any)
		shares := slices.ContainsFunc(groups, func(group any) bool { return strings.HasSuffix(group.(string), ".fill") })
		provides := claims["com.apple.developer.authentication-services.autofill-credential-provider"] == true
		if shares != provides {
			t.Errorf("%s has the shared keychain group: %t, and may fill: %t", filepath.Base(file), shares, provides)
		}
		if shares {
			holders = append(holders, filepath.Base(file))
		}
	}
	slices.Sort(holders)
	want := []string{"fill-direct.entitlements", "fill-macOS.entitlements", "fill.entitlements", "network-macOS-direct.entitlements", "network-macOS.entitlements", "network.entitlements"}
	if !slices.Equal(holders, want) {
		t.Errorf("%v have the shared keychain group, want %v", holders, want)
	}
	phone := readEntitlements(t, filepath.Join(repoRoot(t), "app", "fill", "fill.entitlements"))
	if !reflect.DeepEqual(phone, map[string]any{
		"com.apple.developer.authentication-services.autofill-credential-provider": true,
		"com.apple.security.application-groups":                                    []any{"group.network.ur"},
		"keychain-access-groups":                                                   []any{"$(AppIdentifierPrefix)network.ur.fill"},
	}) {
		t.Errorf("the extension claims %v on a phone", phone)
	}
}

// Each app has its own extension inside, and the extension has the small library
// alone: the app's would take more memory than the system gives it.
func TestTheFillExtensionIsInBothAppsWithTheSmallLibrary(t *testing.T) {
	project := fillRead(t, "app.xcodeproj", "project.pbxproj")
	for _, part := range fillTargets {
		native := regexp.MustCompile(`(?s)/\* ` + part.target + ` \*/ = \{\n\t\t\tisa = PBXNativeTarget;.*?productType = "([^"]+)";`).FindStringSubmatch(project)
		if native == nil || native[1] != "com.apple.product-type.app-extension" {
			t.Fatalf("%s is no app extension", part.target)
		}
		products := regexp.MustCompile(`(?s)packageProductDependencies = \((.*?)\);`).FindStringSubmatch(native[0])
		if names := regexp.MustCompile(`/\* (\w+) \*/`).FindAllStringSubmatch(products[1], -1); len(names) != 1 || names[0][1] != "URnetworkFillSdk" {
			t.Errorf("%s is linked with %v, not with URnetworkFillSdk alone", part.target, names)
		}
		app := regexp.MustCompile(`(?s)/\* ` + part.app + ` \*/ = \{\n\t\t\tisa = PBXNativeTarget;.*?productType = `).FindString(project)
		phase := regexp.MustCompile(`([0-9A-F]{24}) /\* Embed Foundation Extensions \*/`).FindStringSubmatch(app)
		if phase == nil {
			t.Fatalf("%s embeds no app extension", part.app)
		}
		embedded := regexp.MustCompile(`(?s)` + phase[1] + ` /\* Embed Foundation Extensions \*/ = \{.*?files = \((.*?)\);`).FindStringSubmatch(project)
		if embedded == nil || !strings.Contains(embedded[1], "/* "+part.target+".appex in Embed Foundation Extensions */") {
			t.Errorf("%s doesn't embed %s", part.app, part.target)
		}
	}
	for name, source := range fillSources(t) {
		if regexp.MustCompile(`(?m)^\s*(@\w+ )?import (URnetworkSdk|URnetworkExtensionSdk)\b`).MatchString(source) {
			t.Errorf("%s imports the app's library", name)
		}
	}
}

// What the extension tells the system that it can do.
func TestTheFillExtensionSaysWhatItProvides(t *testing.T) {
	info := readEntitlements(t, filepath.Join(repoRoot(t), "app", "fill", "Info.plist"))
	extension, _ := info["NSExtension"].(map[string]any)
	if extension["NSExtensionPointIdentifier"] != "com.apple.authentication-services-credential-provider-ui" ||
		extension["NSExtensionPrincipalClass"] != "$(PRODUCT_MODULE_NAME).FillViewController" {
		t.Errorf("the extension is %v", extension)
	}
	attributes, _ := extension["NSExtensionAttributes"].(map[string]any)
	want := map[string]any{
		"ProvidesPasswords": true, "ProvidesPasskeys": true, "ProvidesOneTimeCodes": true, "ProvidesTextToInsert": true,
		"SupportsSavePasswordCredentials": true, "SupportsGeneratePasswordCredentials": true,
	}
	if got := attributes["ASCredentialProviderExtensionCapabilities"]; !reflect.DeepEqual(got, want) {
		t.Errorf("the extension provides %v, want %v", got, want)
	}
	if attributes["ASCredentialProviderExtensionShowsConfigurationUI"] != true {
		t.Error("the system shows nothing once the person turned the extension on")
	}
}

// Nothing fills before the person unlocks: what the system asks for without a
// page is always answered with "the person has to be asked", and the key takes no
// earlier unlock for this one.
func TestTheFillExtensionFillsNothingUnasked(t *testing.T) {
	sources := fillSources(t)
	controller := sources["FillViewController.swift"]
	unasked := regexp.MustCompile(`(?s)override func provideCredentialWithoutUserInteraction\([^{]*\{(.*?)\n    \}`).FindAllStringSubmatch(controller, -1)
	if len(unasked) != 2 {
		t.Fatalf("%d ways to fill without a page, want the system's 2", len(unasked))
	}
	for _, body := range unasked {
		if strings.TrimSpace(body[1]) != "fail(.userInteractionRequired)" {
			t.Errorf("a login may fill without a page: %s", strings.TrimSpace(body[1]))
		}
	}
	if !strings.Contains(sources["FillKey.swift"], "touchIDAuthenticationAllowableReuseDuration = 0") {
		t.Error("an unlock of the device may count for a login")
	}
	shared := sources["FillShared.swift"]
	for _, held := range []string{"kSecAttrTokenIDSecureEnclave", ".userPresence", "kSecAttrAccessibleWhenPasscodeSetThisDeviceOnly"} {
		if !strings.Contains(shared, held) {
			t.Errorf("the key that opens the logins has no %s", held)
		}
	}
	if strings.Contains(shared, "kSecAttrSynchronizable as String: true") {
		t.Error("a key leaves this device")
	}
}

// The extension writes no login anywhere but into the sealed folder: no log, no
// clipboard, no preferences, no network.
func TestTheFillExtensionTellsNobody(t *testing.T) {
	forbidden := regexp.MustCompile(`\b(print|debugPrint|dump|NSLog|os_log|Logger|UserDefaults|UIPasteboard|NSPasteboard|URLSession|NWConnection|FileManager\.default\.createFile|write\(to)\b`)
	comment := regexp.MustCompile(`(?m)//.*$`)
	for name, source := range fillSources(t) {
		if found := forbidden.FindAllString(comment.ReplaceAllString(source, ""), -1); 0 < len(found) {
			t.Errorf("%s uses %q", name, found)
		}
	}
}

// Every word that the extension asks for is in its table, and every word there
// is asked for. localizations' `npm run gen:apple` writes the table.
func TestTheFillExtensionHasItsWords(t *testing.T) {
	asked := map[string]bool{}
	for _, source := range fillSources(t) {
		for _, id := range regexp.MustCompile(`fillText\("([a-z0-9_]+)"`).FindAllStringSubmatch(source, -1) {
			asked[id[1]] = true
		}
	}
	if len(asked) < 30 {
		t.Fatalf("CONTROL FAILED: found %d words", len(asked))
	}
	catalog := struct {
		Strings map[string]struct {
			Localizations map[string]json.RawMessage `json:"localizations"`
		} `json:"strings"`
	}{}
	if err := json.Unmarshal([]byte(fillRead(t, "fill", "Fill.xcstrings")), &catalog); err != nil {
		t.Fatal(err)
	}
	for id := range asked {
		if catalog.Strings[id].Localizations["en"] == nil {
			t.Errorf("the extension's table has no %s", id)
		}
	}
	for id := range catalog.Strings {
		if !asked[id] {
			t.Errorf("the extension never says %s", id)
		}
	}
}
