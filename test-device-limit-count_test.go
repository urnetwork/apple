package main

import (
	"encoding/json"
	"fmt"
	"io/fs"
	"os"
	"path/filepath"
	"regexp"
	"runtime"
	"strings"
	"testing"
)

// THE DEVICE LIMIT NOTICE SAYS HOW MANY (owner 2026-12-21, English and merge
// approved; localizations key client_limit_upgrade_message_count).
//
// A free plan held at its device limit was told it "connects a limited number
// of devices at once". It now says how many: "Your free plan connects 4
// devices at once. Upgrade to UR Pro to connect more, or disconnect URnetwork
// on another device." The number is the free plan's connected-device limit,
// config/all/pro.yml free.concurrent_clients (4, decision 1511). The sdk's client limit status
// does not carry it, so the app keeps it in one constant,
// ClientLimitNotice.freePlanDeviceLimit.
//
// Every surface of the notice reads ClientLimitNotice.body: the connect
// screen's notice, the sign-in refusal's alert and device list, and the local
// notification. Only the free plan sees the count: a Pro network (2,000
// devices) at its limit gets the sdk's remove_client prompt and keeps its own
// words, with no count and no upgrade.
//
// The catalog key is the Swift literal with an Int interpolated, so it reads
// %lld; an Int32 would read %d and miss the key.
//
// Swift cannot be built here, so this reads the sources, with comments
// blanked. Run: GOWORK=off go test -count=1 test-device-limit-count_test.go

const (
	deviceLimitCountNotice = "app/network/Shared/ViewModels/ClientLimitNotice.swift"
	deviceLimitCountKey    = "Your free plan connects %lld devices at once. Upgrade to UR Pro to connect more, or disconnect URnetwork on another device."
	deviceLimitCountCall   = `String(localized: "Your free plan connects \(count) devices at once. Upgrade to UR Pro to connect more, or disconnect URnetwork on another device.")`
	deviceLimitCountOld    = "Your free plan connects a limited number of devices at once."
	deviceLimitCountPro    = `String(localized: "Your plan's limit of devices connected at once is reached. Sign out of URnetwork on a device you no longer use, then try again.")`
	deviceLimitCountFree   = 4
)

func deviceLimitCountRoot(t *testing.T) string {
	t.Helper()
	_, source, _, ok := runtime.Caller(0)
	if !ok {
		t.Fatal("cannot locate the Apple source")
	}
	return filepath.Dir(source)
}

func deviceLimitCountReadRaw(t *testing.T, rel string) string {
	t.Helper()
	data, err := os.ReadFile(filepath.Join(deviceLimitCountRoot(t), rel))
	if err != nil {
		t.Fatal(err)
	}
	return string(data)
}

// The code of a Swift source with its comments gone, every run of white space
// one space: a word in a comment is not code.
func deviceLimitCountCode(source string) string {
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

func deviceLimitCountRead(t *testing.T, rel string) string {
	t.Helper()
	return deviceLimitCountCode(deviceLimitCountReadRaw(t, rel))
}

// The text from `from` to the first `to` after it.
func deviceLimitCountSection(t *testing.T, where, code, from, to string) string {
	t.Helper()
	start := strings.Index(code, from)
	if start < 0 {
		t.Fatalf("%s has no %q", where, from)
	}
	end := strings.Index(code[start+len(from):], to)
	if end < 0 {
		t.Fatalf("%s: no %q after %q", where, to, from)
	}
	return code[start : start+len(from)+end+len(to)]
}

// Each part occurs after the one before it.
func deviceLimitCountInOrder(t *testing.T, where, code string, parts ...string) {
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

// The free plan's words are the count key with the free plan's limit, 4, as
// an Int; the Pro words stay as they were.
func TestDeviceLimitNoticeUsesTheCountKeyWithTheFreePlanLimit(t *testing.T) {
	raw := deviceLimitCountReadRaw(t, deviceLimitCountNotice)
	code := deviceLimitCountCode(raw)

	constant := fmt.Sprintf("static let freePlanDeviceLimit: Int = %d", deviceLimitCountFree)
	if !strings.Contains(code, constant) {
		t.Errorf("ClientLimitNotice has no %q", constant)
	}
	// the constant's comment names where the number comes from
	at := strings.Index(raw, "static let freePlanDeviceLimit")
	if at < 0 {
		t.Fatal("ClientLimitNotice has no freePlanDeviceLimit")
	}
	comment := raw[:at]
	if i := strings.LastIndex(comment, "\n\n"); i >= 0 {
		comment = comment[i:]
	}
	for _, name := range []string{"config/all/pro.yml", "free.concurrent_clients"} {
		if !strings.Contains(comment, name) {
			t.Errorf("freePlanDeviceLimit's comment does not name %s", name)
		}
	}

	body := deviceLimitCountSection(t, "ClientLimitNotice", code,
		"static func body(offersUpgrade: Bool) -> String {", "static func apply(")
	deviceLimitCountInOrder(t, "ClientLimitNotice.body", body,
		"if offersUpgrade {",
		"let count: Int = freePlanDeviceLimit",
		"return "+deviceLimitCountCall,
		"}",
		"return "+deviceLimitCountPro)

	// the notification's body is the same words
	deviceLimitCountInOrder(t, "ClientLimitNotice.deliver", code,
		"private static func deliver(",
		"content.body = body(offersUpgrade: offersUpgrade)")

	// a Pro network's hold or refusal is remove_client: no count, no upgrade
	deviceLimitCountInOrder(t, "ClientLimitHold", code,
		"struct ClientLimitHold: Equatable {",
		"var offersUpgrade: Bool {",
		"prompt != SdkClientLimitPromptRemoveClient")
	deviceManager := deviceLimitCountRead(t, "app/network/Shared/ViewModels/DeviceManager.swift")
	deviceLimitCountInOrder(t, "NetworkClientLimitError", deviceManager,
		"struct NetworkClientLimitError: LocalizedError {",
		"var errorDescription: String? {",
		"ClientLimitNotice.body(offersUpgrade: offersUpgrade)")
	deviceLimitCountInOrder(t, "DeviceManager sign-in refusal", deviceManager,
		"case SdkClientLimitPromptUpgrade, SdkClientLimitPromptRemoveClient:",
		"NetworkClientLimitError( offersUpgrade: resultError.clientLimitPrompt == SdkClientLimitPromptUpgrade )")
}

// Every surface reads ClientLimitNotice.body, and no Swift source still says
// "a limited number of devices" or spells the free plan's words itself.
func TestEveryDeviceLimitSurfaceReadsTheNoticeBody(t *testing.T) {
	for rel, calls := range map[string][]string{
		// the connect screen's notice
		"app/network/Main/Connect/ConnectActions/ConnectActions.swift": {
			"Text(ClientLimitNotice.body(offersUpgrade: hold.offersUpgrade))",
		},
		// the sign-in refusal's alert, then its device list
		"app/network/ContentView.swift": {
			"Text(verbatim: ClientLimitNotice.body(offersUpgrade: limit.offersUpgrade))",
			"message: signInRetryMessage ?? ClientLimitNotice.body(offersUpgrade: limit.offersUpgrade)",
		},
	} {
		deviceLimitCountInOrder(t, rel, deviceLimitCountRead(t, rel), calls...)
	}

	root := deviceLimitCountRoot(t)
	err := filepath.WalkDir(filepath.Join(root, "app"), func(path string, entry fs.DirEntry, err error) error {
		if err != nil {
			return err
		}
		if entry.IsDir() {
			if entry.Name() == "build" || entry.Name() == "DerivedData" || strings.HasSuffix(entry.Name(), ".xcarchive") {
				return filepath.SkipDir
			}
			return nil
		}
		if !strings.HasSuffix(path, ".swift") {
			return nil
		}
		data, err := os.ReadFile(path)
		if err != nil {
			return err
		}
		rel, _ := filepath.Rel(root, path)
		code := deviceLimitCountCode(string(data))
		if strings.Contains(code, deviceLimitCountOld) {
			t.Errorf("%s still says %q", rel, deviceLimitCountOld)
		}
		if rel != deviceLimitCountNotice && strings.Contains(code, "Your free plan connects") {
			t.Errorf("%s spells the free plan's device limit words itself; read ClientLimitNotice.body", rel)
		}
		return nil
	})
	if err != nil {
		t.Fatal(err)
	}
}

// The catalog has the key, plural in English, and with the free plan's limit
// it reads the approved sentence.
func TestDeviceLimitCountKeyIsInTheCatalog(t *testing.T) {
	type stringUnit struct {
		Value string `json:"value"`
	}
	type form struct {
		StringUnit stringUnit `json:"stringUnit"`
	}
	type localization struct {
		Variations struct {
			Plural map[string]form `json:"plural"`
		} `json:"variations"`
	}
	var catalog struct {
		Strings map[string]struct {
			Localizations map[string]localization `json:"localizations"`
		} `json:"strings"`
	}
	if err := json.Unmarshal([]byte(deviceLimitCountReadRaw(t, "app/network/Shared/Resources/Localizable.xcstrings")), &catalog); err != nil {
		t.Fatal(err)
	}
	entry, ok := catalog.Strings[deviceLimitCountKey]
	if !ok {
		t.Fatalf("Localizable.xcstrings has no %q: regenerate it from the localizations store", deviceLimitCountKey)
	}
	en := entry.Localizations["en"].Variations.Plural
	want := map[string]string{
		"one":   "Your free plan connects %lld device at once. Upgrade to UR Pro to connect more, or disconnect URnetwork on another device.",
		"other": deviceLimitCountKey,
	}
	for category, value := range want {
		if got := en[category].StringUnit.Value; got != value {
			t.Errorf("en %s is %q, want %q", category, got, value)
		}
	}
	// English's plural for 4 is other
	shown := strings.Replace(en["other"].StringUnit.Value, "%lld", fmt.Sprint(deviceLimitCountFree), 1)
	if shown != "Your free plan connects 4 devices at once. Upgrade to UR Pro to connect more, or disconnect URnetwork on another device." {
		t.Errorf("with the free plan's limit the notice reads %q", shown)
	}
	for _, locale := range []string{"ar", "de", "ja", "ru", "zh-Hans"} {
		plural := entry.Localizations[locale].Variations.Plural
		if len(plural) == 0 || plural["other"].StringUnit.Value == "" {
			t.Errorf("Localizable.xcstrings %q has no %s plural", deviceLimitCountKey, locale)
			continue
		}
		if !strings.Contains(plural["other"].StringUnit.Value, "%lld") {
			t.Errorf("%s other has no %%lld: %q", locale, plural["other"].StringUnit.Value)
		}
	}

	// and the store beside this checkout, when there is one, says the same
	data, err := os.ReadFile(filepath.Join(deviceLimitCountRoot(t), "..", "localizations", "keys", "client_limit_upgrade_message_count.yaml"))
	if err != nil {
		t.Logf("no localizations store beside this checkout (%v): the catalog alone checked", err)
		return
	}
	source := regexp.MustCompile(`(?m)^source: "(.*)"$`).FindStringSubmatch(string(data))
	if source == nil || source[1] != deviceLimitCountKey {
		t.Errorf("localizations client_limit_upgrade_message_count source is not %q", deviceLimitCountKey)
	}
	if !regexp.MustCompile(`(?m)^  - apple$`).Match(data) {
		t.Error("localizations client_limit_upgrade_message_count is not tagged apple")
	}
}

// The constant is pro.yml's free.concurrent_clients, when the config
// checkout is beside this one.
func TestFreePlanDeviceLimitIsTheConfig(t *testing.T) {
	data, err := os.ReadFile(filepath.Join(deviceLimitCountRoot(t), "..", "config", "all", "pro.yml"))
	if err != nil {
		t.Skipf("no config checkout beside this one (%v)", err)
	}
	free := regexp.MustCompile(`(?m)^free:\n((?:[ #].*\n|\n)*)`).FindSubmatch(data)
	if free == nil {
		t.Fatal("pro.yml has no free plan")
	}
	limit := regexp.MustCompile(`(?m)^  concurrent_clients: (\d+)\s*(?:#.*)?$`).FindSubmatch(free[1])
	if limit == nil {
		t.Fatal("pro.yml's free plan has no concurrent_clients")
	}
	if string(limit[1]) != fmt.Sprint(deviceLimitCountFree) {
		t.Errorf("pro.yml free.concurrent_clients is %s; ClientLimitNotice.freePlanDeviceLimit and this test say %d", limit[1], deviceLimitCountFree)
	}
}
