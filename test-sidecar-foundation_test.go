package main

import (
	"bytes"
	"encoding/json"
	"fmt"
	"io/fs"
	"maps"
	"os"
	"path/filepath"
	"regexp"
	"runtime"
	"slices"
	"strconv"
	"strings"
	"testing"
)

// What the sidecar's screens share with the sdk, the other apps and their own
// string table, read from the source, since no Xcode runs here:
//
//   - every word a screen asks for is in Sidecar.xcstrings, whose missing key
//     would show as its id;
//   - the names the sdk's shell and host use for tabs, rows, taps and states
//     are the ones the app knows, where the sdk is beside this
//     repository;
//   - Info.plist has the scheme a plan's sign-in comes back to the phone on;
//   - the kit's rules are held to Android's own vectors, where android is;
//   - the sidecar's keychain store is made in one place, which hands it to the
//     sdk: its calls block, and the sdk makes them off the main actor;
//   - what a page does once a value changed, without the new value, reads the
//     view that has the change;
//   - the Mac's menu reads the Sidecar that the app itself runs, so it is whole
//     on a Mac that has no ur;
//   - a Mac without ur signs in to a service, a cloud and a plan: the app opens
//     the page, and may take its answer.
//
// Run: GOWORK=off go test -count=1 -v test-sidecar-foundation_test.go
// Without -v a test that had nothing beside it to compare with looks like one that passed.

func sidecarFoundationRoot(t *testing.T) string {
	t.Helper()
	_, source, _, ok := runtime.Caller(0)
	if !ok {
		t.Fatal("cannot locate Apple source")
	}
	return filepath.Dir(source)
}

func sidecarFoundationRead(t *testing.T, rel string) string {
	t.Helper()
	data, err := os.ReadFile(filepath.Join(sidecarFoundationRoot(t), rel))
	if err != nil {
		t.Fatal(err)
	}
	return string(data)
}

// A file of a repository beside this one, the sdk's from URNETWORK_SDK_SOURCE where that names it. Without it nothing is tested, and the test says so.
func sidecarFoundationBeside(t *testing.T, rel string) string {
	t.Helper()
	path := filepath.Join(sidecarFoundationRoot(t), "..", rel)
	if name, isSdk := strings.CutPrefix(rel, "sdk/"); isSdk && os.Getenv("URNETWORK_SDK_SOURCE") != "" {
		path = filepath.Join(os.Getenv("URNETWORK_SDK_SOURCE"), name)
	}
	data, err := os.ReadFile(path)
	if os.IsNotExist(err) {
		t.Skipf("NOT TESTED: %s is not beside this repository", rel)
	}
	if err != nil {
		t.Fatal(err)
	}
	return string(data)
}

// The app's swift sources, comments left out, by their path in the repository.
func sidecarFoundationSources(t *testing.T) map[string]string {
	t.Helper()
	root := sidecarFoundationRoot(t)
	comment := regexp.MustCompile(`(?m)^\s*//.*$`)
	sources := map[string]string{}
	err := filepath.WalkDir(filepath.Join(root, "app/network"), func(path string, entry fs.DirEntry, err error) error {
		if err != nil || entry.IsDir() || !strings.HasSuffix(path, ".swift") {
			return err
		}
		data, err := os.ReadFile(path)
		if err != nil {
			return err
		}
		rel, err := filepath.Rel(root, path)
		sources[filepath.ToSlash(rel)] = comment.ReplaceAllString(string(data), "")
		return err
	})
	if err != nil {
		t.Fatal(err)
	}
	return sources
}

// The words of the table, each as it stands there.
func sidecarFoundationWords(t *testing.T) map[string]json.RawMessage {
	t.Helper()
	catalog := struct {
		Strings map[string]json.RawMessage `json:"strings"`
	}{}
	if err := json.Unmarshal([]byte(sidecarFoundationRead(t, "app/network/Shared/Resources/Sidecar.xcstrings")), &catalog); err != nil {
		t.Fatal(err)
	}
	return catalog.Strings
}

// What a word fills in is a place of its format, such as %1$@. A key that doesn't declare it leaves its {name} for the
// person to read, and one that says its value twice without naming it takes a second one, which no call gives.
func TestSidecarWordsHaveAPlaceForWhatTheyFillIn(t *testing.T) {
	words := sidecarFoundationWords(t)
	if len(words) == 0 {
		t.Fatal("the table has no words")
	}
	named := regexp.MustCompile(`"value"\s*:\s*"(?:[^"\\]|\\.)*\{[a-z0-9_]+\}`)
	value := regexp.MustCompile(`"value"\s*:\s*"(?:[^"\\]|\\.)*"`)
	place := regexp.MustCompile(`%(?:\.\d+)?(?:@|lld|ld|lf|[sdf])`)
	for id, word := range words {
		for _, text := range value.FindAll(word, -1) {
			if 1 < len(place.FindAll([]byte(strings.ReplaceAll(string(text), "%%", "")), -1)) {
				t.Errorf("%q has two places that don't say which value they are for: %s", id, text)
			}
		}
		if named.Match(word) {
			t.Errorf("%q shows a {name} as it stands: declare its placeholders in the localizations repo", id)
		}
	}
}

func TestSidecarWordsAreInTheirTable(t *testing.T) {
	words := sidecarFoundationWords(t)
	// the first argument of a call, which may choose between two ids
	call := regexp.MustCompile(`sidecarText\(\s*([^,()]*)`)
	id := regexp.MustCompile(`"([a-z0-9_]+)"`)
	// a state's words are chosen by id, away from the call that reads them
	chosen := regexp.MustCompile(`"((?:sidecar_state|ur|set_up|waiting)_[a-z0-9_]+)"`)
	found := 0
	check := func(path string, id string) {
		found += 1
		if _, ok := words[id]; !ok {
			t.Errorf("%s uses %q, which Sidecar.xcstrings lacks: tag it for apple in the localizations repo", path, id)
		}
	}
	for path, source := range sidecarFoundationSources(t) {
		for _, match := range call.FindAllStringSubmatch(source, -1) {
			for _, word := range id.FindAllStringSubmatch(match[1], -1) {
				check(path, word[1])
			}
		}
		if strings.HasPrefix(path, "app/network/Shared/Sidecar/Core/") {
			for _, word := range chosen.FindAllStringSubmatch(source, -1) {
				check(path, word[1])
			}
		}
	}
	if found < 60 {
		t.Fatalf("the scan found only %d words: its patterns no longer match the source", found)
	}
}

// The arguments of a swift call, whose text begins after its first parenthesis.
func sidecarFoundationArguments(source string) []string {
	arguments := []string{}
	depth, begin, quoted := 0, 0, false
	for i := 0; i < len(source); i += 1 {
		switch c := source[i]; {
		case quoted && c == '\\':
			i += 1
		case c == '"':
			quoted = !quoted
		case quoted:
		case strings.IndexByte("([{", c) != -1:
			depth += 1
		case c == ',' && depth == 0:
			arguments = append(arguments, strings.TrimSpace(source[begin:i]))
			begin = i + 1
		case strings.IndexByte(")]}", c) != -1:
			depth -= 1
			if depth < 0 {
				return append(arguments, strings.TrimSpace(source[begin:i]))
			}
		}
	}
	return nil
}

// A number where a word has a place for a text ends the app, and a text where it has one
// for a number shows as any number. Swift's types say nothing of either.
func TestSidecarWordsAreFilledWithTheirKind(t *testing.T) {
	words := sidecarFoundationWords(t)
	call := regexp.MustCompile(`sidecarText\(`)
	id := regexp.MustCompile(`"([a-z0-9_]+)"`)
	english := regexp.MustCompile(`(?s)"en"\s*:\s*\{.*?"value"\s*:\s*"((?:[^"\\]|\\.)*)"`)
	place := regexp.MustCompile(`%(?:([1-9])\$)?(@|lld|ld|d)`)
	number := regexp.MustCompile(`^Int(?:64)?\([^()]*(?:\([^()]*\))?[^()]*\)$|^\d+$`)
	text := regexp.MustCompile(`^(?:"|sidecar[A-Z]\w*\(|burnerAddress\()|\.formatted\([^()]*\)$`)
	found := 0
	for path, source := range sidecarFoundationSources(t) {
		for _, at := range call.FindAllStringIndex(source, -1) {
			arguments := sidecarFoundationArguments(source[at[1]:])
			if len(arguments) < 2 {
				continue
			}
			for _, word := range id.FindAllStringSubmatch(arguments[0], -1) {
				value := english.FindSubmatch(words[word[1]])
				if value == nil {
					continue
				}
				for i, match := range place.FindAllStringSubmatch(strings.ReplaceAll(string(value[1]), "%%", ""), -1) {
					if match[1] != "" {
						i = int(match[1][0] - '1')
					}
					if len(arguments)-1 <= i {
						t.Errorf("%s gives %q no value %d", path, word[1], i+1)
						continue
					}
					found += 1
					argument := arguments[i+1]
					if match[2] == "@" && number.MatchString(argument) {
						t.Errorf("%s gives %q the number %s, which has a place for a text there", path, word[1], argument)
					}
					if match[2] != "@" && text.MatchString(argument) {
						t.Errorf("%s gives %q the text %s, which has a place for a number there", path, word[1], argument)
					}
				}
			}
		}
	}
	if found < 300 {
		t.Fatalf("the scan found only %d values: its patterns no longer match the source", found)
	}
}

// The values of a go source's string constants whose names begin with prefix.
func sidecarFoundationGoValues(source string, prefix string) []string {
	constant := regexp.MustCompile(`(?m)^\s*(?:const\s+)?` + prefix + `[A-Z]\w*\s*(?:string\s*)?=\s*"([^"]*)"`)
	values := []string{}
	for _, match := range constant.FindAllStringSubmatch(source, -1) {
		if match[1] != "" {
			values = append(values, match[1])
		}
	}
	slices.Sort(values)
	return values
}

// The raw values of a swift enum's cases.
func sidecarFoundationSwiftCases(t *testing.T, source string, name string) []string {
	t.Helper()
	_, body, ok := strings.Cut(source, "enum "+name+": String")
	if !ok {
		t.Fatalf("no enum %s", name)
	}
	body, _, _ = strings.Cut(body, "\n}")
	// a switch's cases begin with a dot
	enumCase := regexp.MustCompile(`(?m)^    case (\w+)(?: = "([^"]+)")?$`)
	values := []string{}
	for _, match := range enumCase.FindAllStringSubmatch(body, -1) {
		if match[2] != "" {
			values = append(values, match[2])
		} else {
			values = append(values, match[1])
		}
	}
	slices.Sort(values)
	return values
}

func TestSidecarShellNamesAreTheSdks(t *testing.T) {
	sdk := sidecarFoundationBeside(t, "sdk/sidecar_shell_rules.go")
	for _, names := range []struct {
		prefix string
		file   string
		enum   string
	}{
		{"SidecarShellTab", "app/network/Shared/Sidecar/Shell/MainNavigationTab.swift", "MainNavigationTab"},
		{"SidecarShellTap", "app/network/Shared/Sidecar/Shell/SidecarShellScreen.swift", "SidecarTabTap"},
		{"SidecarShellWarning", "app/network/Shared/Sidecar/Shell/SidecarShellScreen.swift", "SidecarShellWarning"},
		{"SidecarShellGroup", "app/network/Main/Sidecar/Shell/SidecarSettingsRows.swift", "SidecarSettingsGroup"},
	} {
		want := sidecarFoundationGoValues(sdk, names.prefix)
		got := sidecarFoundationSwiftCases(t, sidecarFoundationRead(t, names.file), names.enum)
		if len(want) == 0 || !slices.Equal(want, got) {
			t.Errorf("%s has %q, and the sdk's %s names are %q", names.enum, got, names.prefix, want)
		}
	}
}

// Each row the sdk lists has a name, an icon and a page here: one that this app doesn't know is left out of the list.
func TestSidecarRowNamesAreTheSdks(t *testing.T) {
	// rows for pages of the other apps: Settings has blocked locations and balance codes here without the sdk's, and the
	// rest have no page
	others := []string{"provider", "blocked_locations", "pay_as_you_go", "balance_codes", "embed"}
	account := sidecarFoundationGoValues(sidecarFoundationBeside(t, "sdk/sidecar_account_rows_view_controller.go"), "SidecarAccountRow")
	account = slices.DeleteFunc(account, func(id string) bool { return slices.Contains(others, id) })
	got := sidecarFoundationSwiftCases(t, sidecarFoundationRead(t, "app/network/Main/Sidecar/Shell/SidecarAccountRows.swift"), "SidecarAccountRow")
	if len(account) == 0 || !slices.Equal(account, got) {
		t.Errorf("SidecarAccountRow has %q, and the sdk's rows for this app are %q", got, account)
	}

	// the shell names Account's own rows too, until every app reads the list above
	settings := sidecarFoundationGoValues(sidecarFoundationBeside(t, "sdk/sidecar_shell_rules.go"), "SidecarShellRow")
	settings = slices.DeleteFunc(settings, func(id string) bool {
		return slices.Contains(account, id) || slices.Contains(others, id)
	})
	got = sidecarFoundationSwiftCases(t, sidecarFoundationRead(t, "app/network/Main/Sidecar/Shell/SidecarSettingsRows.swift"), "SidecarSettingsRow")
	if len(settings) == 0 || !slices.Equal(settings, got) {
		t.Errorf("SidecarSettingsRow has %q, and the sdk's rows of Settings are %q", got, settings)
	}
}

func TestSidecarHostNamesAreTheSdks(t *testing.T) {
	source := sidecarFoundationRead(t, "app/network/Shared/Sidecar/Core/SidecarAppReading.swift")
	_, source, _ = strings.Cut(source, "enum SidecarAppName {")
	source, _, _ = strings.Cut(source, "\n}")
	declared := []string{}
	for _, match := range regexp.MustCompile(`static let \w+ = "([^"]+)"`).FindAllStringSubmatch(source, -1) {
		declared = append(declared, match[1])
	}
	slices.Sort(declared)
	want := sidecarFoundationGoValues(sidecarFoundationBeside(t, "sdk/sidecar_app_host.go"), "SidecarAppHost")
	// a Team that isn't paid for has its id from the core, where the server's refusals are
	want = append(want, sidecarFoundationGoValues(sidecarFoundationBeside(t, "sidecar/api_client.go"), "SidecarApiCodeTeam")...)
	slices.Sort(want)
	if len(want) == 0 || !slices.Equal(declared, want) {
		t.Errorf("the app knows the host's ids %q, and the sdk has %q", declared, want)
	}
}

// The reasons of a device that isn't in its network yet, which the host has from the set-up and the waiting page's sdk.
func TestSidecarEntryNamesAreTheSdks(t *testing.T) {
	source := sidecarFoundationRead(t, "app/network/Shared/Sidecar/Core/SidecarAppReading.swift")
	_, source, _ = strings.Cut(source, "enum SidecarEntryName {")
	source, _, _ = strings.Cut(source, "\n}")
	declared := map[string]string{}
	for _, match := range regexp.MustCompile(`static let (\w+) = "([^"]+)"`).FindAllStringSubmatch(source, -1) {
		declared[match[1]] = match[2]
	}
	waiting := sidecarFoundationBeside(t, "sdk/sidecar_waiting_view_controller.go")
	want := map[string]string{}
	for name, constant := range map[string][2]string{
		"startAsked":   {sidecarFoundationBeside(t, "sdk/sidecar_network_start.go"), "SidecarNetworkStartAsked"},
		"byDevice":     {waiting, "SidecarWaitingByDevice"},
		"byAdmin":      {waiting, "SidecarWaitingByAdmin"},
		"byCode":       {waiting, "SidecarWaitingByCode"},
		"byNobody":     {waiting, "SidecarWaitingByNobody"},
		"removed":      {waiting, "SidecarWaitingRemoved"},
		"restore":      {waiting, "SidecarWaitingRestore"},
		"restoreWords": {waiting, "SidecarWaitingRestoreWords"},
	} {
		value := regexp.MustCompile(`(?m)^\s*(?:const\s+)?` + constant[1] + `\s*=\s*"([^"]*)"`).FindStringSubmatch(constant[0])
		if value == nil {
			t.Errorf("the sdk has no %s", constant[1])
			continue
		}
		want[name] = value[1]
	}
	if !maps.Equal(declared, want) {
		t.Errorf("the app knows the reasons %q, and the sdk has %q", declared, want)
	}
	if by := sidecarFoundationGoValues(waiting, "SidecarWaitingBy"); len(by) != 4 {
		t.Errorf("the sdk names %q as those who let a device in, and the app has words for four", by)
	}
}

// The ids of the pages around a device's place in its network: each of the app's names is the sdk's constant of the same
// name, and none of the sdk's is missing, since a page says something else for an id it doesn't know.
func TestSidecarEntryPagesNamesAreTheSdks(t *testing.T) {
	for _, page := range []struct {
		swift  string
		enum   string
		sdk    string
		prefix string
		// constants of that prefix which the app has elsewhere, by how they go on
		others []string
	}{
		{"SetUp/SetUpScreen.swift", "SetUpName", "sdk/sidecar_set_up_view_controller.go", "SidecarSetUp", nil},
		{"SetUp/WaitingScreen.swift", "WaitingName", "sdk/sidecar_waiting_view_controller.go", "SidecarWaiting", []string{"By", "Restore"}},
		{"LostKeys/LostKeysScreen.swift", "LostKeysName", "sdk/sidecar_lost_keys_view_controller.go", "SidecarLostKeys", nil},
		{"LostKeys/TakeBackScreen.swift", "TakeBackName", "sdk/sidecar_take_back_view_controller.go", "SidecarTakeBack", nil},
		{"SignOut/SignOutScreen.swift", "SignOutStep", "sdk/sidecar_sign_out_view_controller.go", "SidecarSignOutStep", nil},
		{"SignOut/SignOutScreen.swift", "SignOutUnsaved", "sdk/sidecar_sign_out_view_controller.go", "SidecarSignOutUnsaved", nil},
		{"DeletedNetwork/DeletedNetworkScreen.swift", "DeletedNetworkName", "sdk/sidecar_deleted_network_view_controller.go", "SidecarDeletedNetwork", []string{"Unsaved"}},
		{"DeletedNetwork/DeletedNetworkScreen.swift", "DeletedNetworkUnsaved", "sdk/sidecar_deleted_network_view_controller.go", "SidecarDeletedNetworkUnsaved", nil},
	} {
		_, source, _ := strings.Cut(sidecarFoundationRead(t, "app/network/Main/Sidecar/"+page.swift), "enum "+page.enum+" {")
		source, _, _ = strings.Cut(source, "\n}")
		got := map[string]string{}
		for _, match := range regexp.MustCompile(`static let (\w+) = "([^"]+)"`).FindAllStringSubmatch(source, -1) {
			got[page.prefix+strings.ToUpper(match[1][:1])+match[1][1:]] = match[2]
		}
		want := map[string]string{}
		constant := regexp.MustCompile(`(?m)^\s*(` + page.prefix + `[A-Z]\w*)\s*=\s*"([^"]+)"`)
		for _, match := range constant.FindAllStringSubmatch(sidecarFoundationBeside(t, page.sdk), -1) {
			isOther := func(other string) bool { return strings.HasPrefix(match[1], page.prefix+other) }
			if !slices.ContainsFunc(page.others, isOther) {
				want[match[1]] = match[2]
			}
		}
		if len(want) == 0 || !maps.Equal(got, want) {
			t.Errorf("%s has %q, and the sdk has %q", page.enum, got, want)
		}
	}
}

// Why an act changed nothing: codes that several files of the sdk have, each by its name there without the prefix.
func TestSidecarRefusalCodesAreTheSdks(t *testing.T) {
	files, err := filepath.Glob(filepath.Join(sidecarFoundationRoot(t), "../sdk/sidecar*.go"))
	if err != nil {
		t.Fatal(err)
	}
	if len(files) == 0 {
		t.Skip("NOT TESTED: sdk is not beside this repository")
	}
	sdk := map[string]string{}
	constant := regexp.MustCompile(`(?m)^\s*(?:const )?(Sidecar[A-Z]\w*)\s*=\s*"([^"]+)"`)
	for _, file := range files {
		content, err := os.ReadFile(file)
		if err != nil {
			t.Fatal(err)
		}
		for _, match := range constant.FindAllStringSubmatch(string(content), -1) {
			sdk[match[1]] = match[2]
		}
	}
	for _, codes := range []struct {
		swift    string
		enum     string
		prefixes []string
	}{
		{"LostKeys/LostKeysScreen.swift", "LostKeysCode", []string{"SidecarCode", "SidecarError"}},
		{"SignOut/SignOutScreen.swift", "SignOutCode", []string{"SidecarSignOut"}},
	} {
		_, source, _ := strings.Cut(sidecarFoundationRead(t, "app/network/Main/Sidecar/"+codes.swift), "enum "+codes.enum+" {")
		source, _, _ = strings.Cut(source, "\n}")
		found := regexp.MustCompile(`static let (\w+) = "([^"]+)"`).FindAllStringSubmatch(source, -1)
		if len(found) == 0 {
			t.Errorf("%s has no codes", codes.enum)
		}
		for _, code := range found {
			name := strings.ToUpper(code[1][:1]) + code[1][1:]
			values := []string{}
			for _, prefix := range codes.prefixes {
				values = append(values, sdk[prefix+name])
			}
			if !slices.Contains(values, code[2]) {
				t.Errorf("%s.%s is %q, and the sdk has %q", codes.enum, code[1], code[2], values)
			}
		}
	}
}

// The storage bar's kinds and buttons are the sdk's, which has no list of them that the app is compiled against: a kind
// that isn't known here shows no bar. An older sdk beside this repository may have fewer.
func TestSidecarStorageBarNamesAreTheSdks(t *testing.T) {
	rules := sidecarFoundationBeside(t, "sdk/sidecar_shell_rules.go")
	// none is no bar, and provider is where one comes from; a kind whose names aren't known is said as another
	kinds := sidecarFoundationGoValues(sidecarFoundationBeside(t, "sdk/sidecar_storage_bar.go"), "sidecarStorageBar")
	kinds = slices.DeleteFunc(kinds, func(kind string) bool { return kind == "none" || kind == "provider" })
	_, said, _ := strings.Cut(rules, "saidKindId() string {")
	said, _, _ = strings.Cut(said, "\n}")
	for _, match := range regexp.MustCompile(`return "(\w+)"`).FindAllStringSubmatch(said, -1) {
		kinds = append(kinds, match[1])
	}
	_, bar, _ := strings.Cut(sidecarFoundationRead(t, "app/network/Shared/Sidecar/Shell/SidecarShellScreen.swift"), "struct SidecarMigrationBar: Equatable {")
	bar, _, _ = strings.Cut(bar, "\n}")
	bar = strings.ReplaceAll(bar, "\n    ", "\n")
	for name, want := range map[string][]string{"Kind": kinds, "Action": sidecarFoundationGoValues(rules, "SidecarShellBarAction")} {
		got := sidecarFoundationSwiftCases(t, bar, name)
		if len(want) == 0 {
			t.Errorf("the sdk's source has no %s of the bar; update this test", name)
		}
		for _, id := range want {
			if !slices.Contains(got, id) {
				t.Errorf("the sdk's bar has the %s %q, and SidecarMigrationBar.%s doesn't", name, id, name)
			}
		}
	}
	// what a plan offers is in no list of moves: the page has to look for it, as it does from Storage
	for path, code := range map[string]string{
		"app/network/Main/Sidecar/Shell/MigrationBar.swift":        "guard let page = bar.page else { return }",
		"app/network/Main/Sidecar/Shell/SidecarAccountRoute.swift": "kind == .offer ? .sidecar(.storage(.moveTo(.pro))) : AccountNavigationPath(screenId: screenId)",
	} {
		if !strings.Contains(sidecarFoundationRead(t, path), code) {
			t.Errorf("%s: the button of an offer opens the move's page without what it is to look for: no %s", path, code)
		}
	}
}

// The names that the sdk puts together itself: for a person on Pro, for who has no name, and where the storage comes from or
// goes to.
func sidecarFoundationComposed(source string) []string {
	names := []string{}
	for _, put := range []struct {
		call string
		ends []string
	}{
		{`\bword\("(\w+)"\)`, []string{"_pro"}},
		{`\bsay\("(\w+)", \w+, `, []string{"_unnamed", "_device", "_unnamed_device"}},
		{`\bsay\("(\w+)", \w+\)`, []string{"_urnetwork"}},
	} {
		for _, match := range regexp.MustCompile(put.call).FindAllStringSubmatch(source, -1) {
			for _, end := range put.ends {
				names = append(names, match[1]+end)
			}
		}
	}
	return names
}

// A line of the sdk that the app has no words for is left out, and with it what a yes does.
func TestSidecarStorageLinesAreTheSdks(t *testing.T) {
	words := sidecarFoundationWords(t)
	swift := ""
	for name, source := range sidecarFoundationSources(t) {
		if strings.Contains(name, "Sidecar/Storage/") {
			swift += source
		}
	}
	// what only a page in a browser gets, ur.io's
	browser := []string{"storage_home_offer_browser", "storage_move_blocked_reload", "storage_move_blocked_session", "storage_move_load", "storage_move_load_failed"}
	id := regexp.MustCompile(`"((?:account|compute|other_device|storage|takeout)_[a-z_]+)"`)
	for _, rel := range []string{"sdk/sidecar_storage_home.go", "sdk/sidecar_storage_move_words.go", "sdk/sidecar_storage_stays.go"} {
		source := sidecarFoundationBeside(t, rel)
		found := id.FindAllStringSubmatch(source, -1)
		if len(found) == 0 {
			t.Errorf("%s names no line", rel)
		}
		names := sidecarFoundationComposed(source)
		for _, match := range found {
			names = append(names, match[1])
		}
		for _, name := range names {
			_, ok := words[name]
			if !ok && !slices.Contains(browser, name) {
				t.Errorf("%s has the line %s, and Sidecar.xcstrings has no words for it", rel, name)
			}
			if ok && !strings.Contains(swift, `"`+name+`"`) {
				t.Errorf("%s has the line %s, and no Swift file of Storage draws it", rel, name)
			}
		}
	}
}

// A button that the app doesn't know isn't drawn, and a storage in an enclave that waits for its person, in a state or for
// a reason without words, says nothing.
func TestSidecarStorageButtonsAndEnclaveAreTheSdks(t *testing.T) {
	names := func(rel, pattern string) []string {
		names := []string{}
		for _, match := range regexp.MustCompile(pattern).FindAllStringSubmatch(sidecarFoundationBeside(t, rel), -1) {
			names = append(names, match[1])
		}
		if len(names) == 0 {
			t.Errorf("%s has no %s; update this test", rel, pattern)
		}
		return names
	}
	lines := sidecarFoundationRead(t, "app/network/Main/Sidecar/Storage/StorageLines.swift")
	_, acts, _ := strings.Cut(lines, "init?(_ actionId: String) {")
	acts, _, _ = strings.Cut(acts, "\n    }")
	for _, name := range names("sdk/sidecar_storage_home.go", `(?m)^\s*(SidecarStorageAction\w+)\s*=\s*"\w+"`) {
		if !regexp.MustCompile(`\bSdk` + name + `\b`).MatchString(acts) {
			t.Errorf("a button of the storage's pages can be %s, and StorageAct doesn't know it", name)
		}
	}
	_, buttons, _ := strings.Cut(lines, "static func button(_ wordId: String) -> String? {")
	buttons, _, _ = strings.Cut(buttons, "\n    }")
	for _, word := range names("sdk/sidecar_storage_move_words.go", `\.button\(\w+, "(\w+)"`) {
		if !strings.Contains(buttons, `"`+word+`"`) {
			t.Errorf("a button of the storage's pages says %s, which StorageLineWords.button has no words for", word)
		}
	}
	notice := sidecarFoundationRead(t, "app/network/Main/Sidecar/Storage/StorageEnclaveNotice.swift")
	for _, name := range names("sdk/sidecar_storage_enclave_view_controller.go", `(?m)^\s*(SidecarStorageEnclave\w+)\s*=\s*"\w+"`) {
		if !regexp.MustCompile(`case [^:]*\bSdk` + name + `\b[^:]*:\s+return |stateId == Sdk` + name + ` \{\s+return `).MatchString(notice) {
			t.Errorf("a storage in an enclave can be %s, and StorageEnclaveWords has no sentence for it", name)
		}
	}
	for _, rel := range []string{"Storage/StorageView.swift", "Storage/StorageMoveView.swift", "Bot/Run/BotRunView.swift"} {
		if !strings.Contains(sidecarFoundationRead(t, "app/network/Main/Sidecar/"+rel), "StorageEnclaveNotice(") {
			t.Errorf("%s doesn't say that the storage's enclave waits", rel)
		}
	}
}

// What the sdk says of the storage, its copies, a device that stays listed, a published name's sign-in and the data that
// earlier sign-ins left: a state or a reason that the page doesn't know shows nothing, or another's sentence.
func TestSidecarPageStatesAreTheSdks(t *testing.T) {
	for _, page := range []struct {
		swift string
		begin string
		end   string
		sdk   string
		names string
		// which of them the page leaves to its default, by how they begin
		others []string
	}{
		{"Main/Sidecar/Storage/StorageWords.swift", "static func moving(_ moving: StorageScreen.Moving) -> String {", "\n    }",
			"sidecar_storage_rules.go", "SidecarStorageMoving", []string{"SidecarStorageMovingNow"}},
		{"Main/Sidecar/Storage/StorageCopiesView.swift", "private static func state(_ row: StorageCopiesScreen.Row) -> String? {", "\n    }",
			"sidecar_storage_copies_view_controller.go", "SidecarStorageCopy", []string{"SidecarStorageCopyAction", "SidecarStorageCopyGroup"}},
		{"Main/Sidecar/Bridge/BridgeSignInView.swift", "static func rules(_ reasonId: String) -> String {", "\n    }",
			"sidecar_bridge_sign_in_view_controller.go", "SidecarBridgeRules", []string{"SidecarBridgeRulesDevice"}},
		// a removal's two; the list's own are the page's, and a list in pages is never too long
		{"Main/Account/ManageDevices/ManageDevicesView.swift", "static func removal(_ state: ManageDevicesState) -> String? {", "\n    }",
			"manage_devices_view_controller.go", "ManageDevicesErrorRemove", nil},
		// "refused" and "unavailable" are what the default says
		{"Main/Sidecar/Cloud/CloudWords.swift", "static func error(_ errorId: String, text: String, cloudId: String) -> String {", "\n    }",
			"sidecar_cloud_view_rules.go", "SidecarCloudError", []string{"SidecarCloudErrorRefused", "SidecarCloudErrorUnavailable"}},
		{"Authenticate/LoginInitial/LeftData.swift", "import URnetworkSdk", "/// The button, with its question.",
			"sidecar_left_data_view_controller.go", "SidecarLeftData", []string{"SidecarLeftDataAsked"}},
	} {
		_, source, _ := strings.Cut(sidecarFoundationRead(t, "app/network/"+page.swift), page.begin)
		source, _, ended := strings.Cut(source, page.end)
		found := regexp.MustCompile(`(?m)^\s*(`+page.names+`\w+)\s*=\s*"\w+"`).FindAllStringSubmatch(sidecarFoundationBeside(t, "sdk/"+page.sdk), -1)
		if !ended || len(found) == 0 {
			t.Errorf("%s has no %q, or %s no %s*; update this test", page.swift, page.begin, page.sdk, page.names)
		}
		for _, match := range found {
			isOther := func(other string) bool { return strings.HasPrefix(match[1], other) }
			if !slices.ContainsFunc(page.others, isOther) && !regexp.MustCompile(`\bSdk`+match[1]+`\b`).MatchString(source) {
				t.Errorf("the sdk can say %s, and %s has no words for it", match[1], page.swift)
			}
		}
	}
	for path, codes := range map[string][]string{
		"Main/Sidecar/Storage/StorageCopiesView.swift":       {`if screen.isHolderLocked { lines.append(sidecarText("storage_copy_holder_locked", holder)) }`},
		"Main/Sidecar/Bridge/BridgeSignInView.swift":         {"BridgeSignInWords.rules(screen.rulesReasonId)"},
		"Main/Account/ManageDevices/ManageDevicesView.swift": {"ManageDevicesLabels.removal(state)"},
		"Authenticate/LoginInitial/LeftData.swift":           {"if screen.isUrs { isNamingUr = true }", `sidecarText("sign_out_own_ur", sidecarAddress("ur logout"))`},
		"Main/Sidecar/Storage/StorageCopiesController.swift": {"isHolderLocked: snapshot.holderLocked"},
		"Main/Sidecar/Bridge/BridgeSignInController.swift":   {"next.rulesReasonId = snapshot.rulesReasonId"},
	} {
		source := sidecarFoundationRead(t, "app/network/"+path)
		for _, code := range codes {
			if !strings.Contains(source, code) {
				t.Errorf("%s doesn't say it: no %s", path, code)
			}
		}
	}
	// a device with a storage of its own has a row that brings its files in, and no sentence that it can't. Why its storage
	// stands apart otherwise is said
	storage := sidecarFoundationRead(t, "app/network/Main/Sidecar/Storage/StorageWords.swift")
	for name, isSaid := range map[string]bool{
		"storage_apart_keeps_own": false, "storage_apart_outside": false,
		"storage_apart_signed_out": true, "storage_apart_further": true, "storage_apart_some_left": true,
	} {
		if has := strings.Contains(storage, `"`+name+`"`); has && !isSaid {
			t.Errorf("Storage says that this device's own files can't come in, which its row does (owner decision 1593): %s", name)
		} else if !has && isSaid {
			t.Errorf("Storage doesn't say why it stands apart: no %s", name)
		}
	}
}

// A Mac's app is a device of its own beside an ur in the terminal (owner decision 1231), so what it erases is its own: the
// question must not say that the terminal is signed out too, which only an app that shares ur's data can say.
func TestTheEraseOfAMacsAppLeavesTheTerminalAlone(t *testing.T) {
	left := sidecarFoundationRead(t, "app/network/Authenticate/LoginInitial/LeftData.swift")
	host := sidecarFoundationRead(t, "app/network/Shared/Sidecar/Core/SidecarAppConnection.swift")
	if !strings.Contains(host, "SdkSidecarAppHost") || strings.Contains(host, "SdkSidecarDaemon") {
		t.Fatal("the app's sidecar is no longer its own alone: say here what its erase does to ur")
	}
	if strings.Contains(left, "left_data_ur_too") {
		t.Error("the question says that ur in the terminal is signed out too, which the app's erase doesn't do")
	}
}

func TestSidecarKitVectorsAreAndroids(t *testing.T) {
	want := sidecarFoundationBeside(t, "android/app/app/src/test/resources/kit/kit-vectors.json")
	got := sidecarFoundationRead(t, "app/networkTests/Fixtures/kit-vectors.json")
	if !bytes.Equal([]byte(want), []byte(got)) {
		t.Error("app/networkTests/Fixtures/kit-vectors.json is not android's: copy it again and make KitRules pass it")
	}
}

// A plan's sign-in returns to an address of the sdk's own (A6: ChatGPT), whose scheme the app has to have.
func TestSidecarPlanSchemeIsInInfoPlist(t *testing.T) {
	plans := sidecarFoundationBeside(t, "sdk/sidecar_plans.go")
	scheme := regexp.MustCompile(`SidecarPlanAppScheme\s*=\s*"([^"]+)"`).FindStringSubmatch(plans)
	if scheme == nil {
		t.Skip("the sdk beside this repository has no scheme for a plan's sign-in")
	}
	if !strings.Contains(sidecarFoundationRead(t, "app/URnetwork-Info.plist"), "<string>"+scheme[1]+"</string>") {
		t.Errorf("URnetwork-Info.plist has no URL scheme %q", scheme[1])
	}
}

func TestSidecarKeychainStoreIsMadeForTheSdkAlone(t *testing.T) {
	made := []string{}
	for path, source := range sidecarFoundationSources(t) {
		for range strings.Count(source, "SidecarKeychainStore(") {
			made = append(made, path)
		}
	}
	slices.Sort(made)
	want := []string{
		"app/network/Shared/Sidecar/Core/SidecarAppConnection.swift",
		// for the AutoFill extension: the sdk's to call as well, one in the Keychain group of the two and one in the app's own
		"app/network/Shared/Sidecar/Core/SidecarFillHost.swift",
		"app/network/Shared/Sidecar/Core/SidecarFillHost.swift",
		// a Mac's sealed sign-in, whose sealer is the sdk's to call as well
		"app/network/Shared/ViewModels/LocalStateKeychainSealer.swift",
	}
	if !slices.Equal(made, want) {
		t.Errorf("the sidecar's keychain store is made in %q, want %q", made, want)
	}
}

// iOS 16's own onChange runs the closure from before the change, whose view still has the screen and the controller from
// before it. A closure that leaves out the new value has nothing else to read, so the pages use kitOnChange for it.
func TestSidecarPagesReadTheViewThatHasTheChange(t *testing.T) {
	old := regexp.MustCompile(`\.onChange\(of: .*\) \{\s*_ in`)
	for path, source := range sidecarFoundationSources(t) {
		if !strings.HasPrefix(path, "app/network/Main/Sidecar/") && !strings.HasPrefix(path, "app/network/Shared/Sidecar/") {
			continue
		}
		for _, found := range old.FindAllString(source, -1) {
			t.Errorf("%s: %s: kitOnChange runs the closure of the view that has the change", path, found)
		}
	}
}

// The Mac's menu shows the network's ports, the programs and what is left open from the Sidecar that the app runs
// itself. ur's daemon isn't asked, whether it is there or not: a Mac without ur would show none of them, and one with
// both would show the other's.
func TestMacMenuReadsTheAppsOwnSidecar(t *testing.T) {
	const store = "app/network/Shared/ViewModels/NetworkMenuStore.swift"
	sources := sidecarFoundationSources(t)
	if !regexp.MustCompile(`openNetworkMenuViewController\(\s*with: `).MatchString(sources[store]) {
		t.Errorf("%s doesn't open the menu with the app's own Sidecar", store)
	}
	// both places that follow the sign-in hand over the Sidecar that is open for it
	const app = "app/network/NetworkApp.swift"
	follows := regexp.MustCompile(`networkMenuStore\.follow\(\s*api: [^)]*\)`).FindAllString(sources[app], -1)
	if len(follows) == 0 {
		t.Errorf("%s doesn't tell the menu of a sign-in", app)
	}
	for _, follow := range follows {
		if !regexp.MustCompile(`ready: (sidecarShell\.host\.)?ready\)`).MatchString(follow) {
			t.Errorf("%s: the menu isn't given the app's Sidecar: %s", app, follow)
		}
	}
	for path, source := range sources {
		if strings.Contains(source, "openNetworkMenuViewController(withDaemon") {
			t.Errorf("%s: the menu asks ur's daemon", path)
		}
	}
	menu := sidecarFoundationBeside(t, "sdk/sidecar_network_menu_programs.go")
	if !strings.Contains(menu, "func (self *Api) OpenNetworkMenuViewControllerWithSidecar(") {
		t.Error("the sdk beside this repository opens no menu with a Sidecar")
	}
}

// A page to sign in to a service, a cloud or a plan is opened by the app on every system (SidecarConnectBrowser). On a Mac
// its answer comes to the core inside the app, on 127.0.0.1, which the sandbox lets only an app do that may be connected to.
// ur's daemon has no part in it, so there is no page opener to set (Sidecar.SetPageOpener).
func TestMacSignsInWithoutUr(t *testing.T) {
	connection := sidecarFoundationSources(t)["app/network/Shared/Sidecar/Core/SidecarAppConnection.swift"]
	before, _, found := strings.Cut(connection, "host.setConnect(SidecarConnectBrowser())")
	if !found {
		t.Fatal("the app doesn't open the pages of a sign-in")
	}
	if strings.Count(before, "\n        #if ") != strings.Count(before, "\n        #endif") {
		t.Error("the app opens the pages of a sign-in on some of its systems alone")
	}
	apps := 0
	project := sidecarFoundationRead(t, "app/app.xcodeproj/project.pbxproj")
	for _, settings := range regexp.MustCompile(`(?s)buildSettings = \{.*?\n\t\t\t\};`).FindAllString(project, -1) {
		if !strings.Contains(settings, `"network/network-macOS`) {
			continue
		}
		apps++
		if strings.Contains(settings, "ENABLE_APP_SANDBOX = YES;") && !strings.Contains(settings, "ENABLE_INCOMING_NETWORK_CONNECTIONS = YES;") {
			t.Error("a Mac app can't take a page's answer: its sandbox lets nothing connect to it")
		}
	}
	// the App Store's and the direct one, each for Debug and Release
	if apps != 4 {
		t.Errorf("read %d configurations of the Mac apps, want 4", apps)
	}
}

// The kit's values are the tables of mmm/DESIGNSTYLE.md "Type, spacing and
// shape": the finger's set on iPhone and iPad, the pointer's on a Mac.
func TestSidecarKitValuesAreTheTables(t *testing.T) {
	tokens := sidecarFoundationRead(t, "app/network/Main/Sidecar/Kit/KitTokens.swift")
	theme := sidecarFoundationRead(t, "app/network/Shared/Theme/ThemeManager.swift")
	text := sidecarFoundationRead(t, "app/network/Main/Sidecar/Kit/KitCodeText.swift")
	for _, want := range []string{
		"hairline: CGFloat = 1\n", "xs: CGFloat = 4\n", " s: CGFloat = 8\n", " m: CGFloat = 12\n",
		" l: CGFloat = 16\n", "xl: CGFloat = 24\n", "xxl: CGFloat = 32\n", "edge = l\n",
		"target: CGFloat = 32\n", "button: CGFloat = 36\n", "row: CGFloat = 48\n",
		"target: CGFloat = 44\n", "button: CGFloat = 48\n", "row: CGFloat = 56\n",
		"icon: CGFloat = 24\n", "avatar: CGFloat = 40\n", "dot: CGFloat = 8\n", "track: CGFloat = 6\n",
		"segment: CGFloat = 2\n", "group: CGFloat = 12\n", "small: CGFloat = 8\n",
		"dialog: CGFloat = 440\n", "dialogWide: CGFloat = 560\n", "disabledOpacity = 0.38\n",
		"hoverWash = 0.08\n", "pressedWash = 0.12\n",
		"leading: CGFloat = 3\n", "codeLeading: CGFloat = 4\n", "codeLeading: CGFloat = 6\n",
		"var kitHeadingFont: Font { secondaryTitleFont }",
		"Font.custom(\"PPNeueMontreal-Regular\", size: 11, relativeTo: .caption)",
		"Font.custom(\"PPNeueMontreal-Regular\", size: 12, relativeTo: .caption)",
		// a button's words: the bar's face and size, held below
		"var kitButtonFont: Font { toolbarTitleFont }",
		// 13 on a Mac and 15 on a phone, both growing with the text size
		".system(.body, design: .monospaced)", ".system(.subheadline, design: .monospaced)",
	} {
		if !strings.Contains(tokens, want) {
			t.Errorf("KitTokens.swift lacks %q", want)
		}
	}
	// the theme's two sets: heading, figure, body, detail and the bar's title
	for _, size := range []struct {
		name   string
		values []string
	}{
		{"titleCondensedFont", []string{"32", "32"}},
		{"secondaryTitleFont", []string{"24", "20"}},
		{"bodyFont", []string{"16", "14"}},
		{"secondaryBodyFont", []string{"14", "12"}},
		{"bodyBoldFont", []string{"16", "14"}},
		{"secondaryBodyBoldFont", []string{"14", "12"}},
		{"toolbarTitleFont", []string{"24", "24"}},
	} {
		found := regexp.MustCompile(`(?m)^\s*`+size.name+`: Font\.custom\("[^"]+", size: (\d+)\)`).FindAllStringSubmatch(theme, -1)
		values := []string{}
		for _, match := range found {
			values = append(values, match[1])
		}
		if !slices.Equal(values, size.values) {
			t.Errorf("Theme.%s is %v, the table has %v", size.name, values, size.values)
		}
	}
	// the system's text views draw the same faces and sizes
	for _, want := range []string{
		"case .body: return face(16)", "case .detail: return face(14)",
		"case .body: return face(14)", "case .detail: return face(12)",
		"forTextStyle: .subheadline", "NSFont.preferredFont(forTextStyle: .body)",
	} {
		if !strings.Contains(text, want) {
			t.Errorf("KitCodeText.swift lacks %q", want)
		}
	}
	// a primary and a secondary button take it
	if !strings.Contains(sidecarFoundationRead(t, "app/network/Shared/Views/Components/UrButton.swift"), ".font(themeManager.currentTheme.kitButtonFont)") {
		t.Error("the kit's filled and outlined buttons take the button's words")
	}
	// what names no type of its own on a page or a sheet has the body face
	screen := sidecarFoundationRead(t, "app/network/Main/Sidecar/Kit/KitScreen.swift")
	if strings.Count(screen, ".kitType()") != 2 {
		t.Error("a kit page and a kit sheet each set the kit's type")
	}
}

// A size, a face, a radius or a color of a sidecar screen's own. The groups
// are what a screen may not write.
var sidecarStyleStrays = []struct {
	kind    string
	pattern *regexp.Regexp
}{
	{"font", regexp.MustCompile(
		`\.font\(\.|Font\.(system|custom|largeTitle|title[23]?|headline|subheadline|body|callout|footnote|caption2?)\b` +
			`|\.system\(size|\.custom\(|(UI|NS)Font(\(|\.(system|monospaced|preferred))|[^.]\.preferredFont\(` +
			`|[tT]heme\.(bodyFont\w*|secondaryBodyFont|title\w*Font|secondaryTitleFont|toolbarTitleFont)\b`)},
	{"weight", regexp.MustCompile(`\.fontWeight\([^)]*\.(bold|medium|heavy|semibold|light|black)\b|\.weight\(\.|\.bold\(\)`)},
	{"space", regexp.MustCompile(
		`\.padding\(\)|\.padding\(\.[a-zA-Z]+\)|\.padding\([^()]*\b[1-9]\d*\b` +
			`|(spacing|Spacing|minLength): *-?[1-9]` +
			`|(HStack|VStack|LazyVStack|LazyHStack)(\(alignment: *\.\w+\))? *\{`)},
	{"size", regexp.MustCompile(
		`\b(width|height|minWidth|minHeight|idealWidth|idealHeight|maxWidth|maxHeight|lineWidth): *([2-9]|[1-9]\d)` +
			`|(CGFloat|Double) = ([2-9]|[1-9]\d)`)},
	// an action has one of the kit's three weights
	{"button", regexp.MustCompile(`\bUrButton\(|\.buttonStyle\(\.(bordered|borderedProminent|borderless)\)`)},
	{"radius", regexp.MustCompile(`(cornerRadius|radius)(: *|\()[1-9]`)},
	{"color", regexp.MustCompile(
		`Color\.(red|green|gray|blue|white|black|orange|yellow|pink|purple|primary|secondary|accentColor)\b` +
			`|(foregroundColor|foregroundStyle|fill|background|tint|stroke)\(\.(red|green|gray|blue|white|black|orange|yellow|pink|purple|primary|secondary)\b` +
			`|\bColor\((hex|red|white|\.)|\bColor\("|(UI|NS)Color\.|\.opacity\(0?\.\d`)},
}

// What may stand, by file under Main/Sidecar and a part of its line, and why.
var sidecarStyleExceptions = []struct {
	file   string
	line   string
	reason string
}{
	// what a person made keeps its own look: documents, grids, pictures
	{"Files/Document/", "UIFont", "a document's own type"},
	{"Files/Document/", "NSFont", "a document's own type"},
	{"Files/Document/FileGridView.swift", "words.bold()", "the cell is bold in the file"},
	{"Files/Document/FileGridView.swift", "rowHeight: CGFloat", "a sheet's own row, which grows with the text"},
	{"Files/Document/FileGridView.swift", "letter: CGFloat", "a sheet's own letter width, to size its columns"},
	{"Files/Document/FileGridView.swift", "56", "the column of a sheet's row numbers"},
	{"Files/Document/FileGridView.swift", "lineWidth: 2", "the mark around the cell in hand"},
	{"Files/Document/FileGridView.swift", "opacity(0.12)", "the selection's wash over the cells"},
	{"Files/Document/FilePageSelection.swift", "opacity(0.28)", "the selection's wash over the words"},
	{"Files/Document/FilePageView.swift", "maxWidth: 760", "the paper's readable width"},
	{"Files/Document/FilePageView.swift", "width: 3", "a quotation's bar in the document"},
	{"Files/Document/FilePageView.swift", "step: CGFloat", "a list level's step in the document"},
	{"Files/Document/FilePageView.swift", "columnWidth: CGFloat", "a table's column in the document"},
	{"Files/Document/FilePageOver.swift", "width: 2", "the caret"},
	{"Files/Document/FilePageOver.swift", "round: CGFloat", "a selection's handle"},
	{"Files/Document/FilePdfView.swift", "width: 280", "a field over a PDF's own page"},
	{"Files/Document/FilePdfView.swift", "height: 180", "the box a signature is drawn in"},
	{"Files/Document/FilePdfView.swift", "size: CGFloat = 160", "a signature's width on the page"},
	{"Files/Document/FilePictureView.swift", "width: 16", "the pen widths, drawn as they draw"},
	{"Files/Document/FilePictureView.swift", "width: 20", "a pen's color"},
	{"Files/Document/FilePictureView.swift", "lineWidth: 2 /", "a frame drawn on the picture"},
	{"Burner/Mail/MailBlockView.swift", ".bold()", "the message's own bold and headings"},
	// the system's own control, and marks
	{"Kit/KitControls.swift", ".font(.subheadline)", "measures the system's segmented control, in its own type"},
	{"Kit/KitCodeText.swift", "UIFont", "the one place that makes the kit's faces for the system's text views"},
	{"Kit/KitCodeText.swift", "NSFont", "the one place that makes the kit's faces for the system's text views"},
	{"Kit/KitCodeText.swift", "side: CGFloat", "the arrow that says a line goes on"},
	{"Kit/KitCodeText.swift", "gap: CGFloat", "the arrow that says a line goes on"},
	// shapes that stand for what isn't there yet, and a field's own room
	{"Kit/KitStates.swift", "Height: CGFloat", "a skeleton's bar, as high as a line's words"},
	{"Shell/SidecarAccountRows.swift", "height: CGFloat = 12", "a skeleton's bar, as high as a line's words"},
	{"Burner/BurnerField.swift", "linesHeight: CGFloat", "a field of several lines, which scrolls"},
	// shapes with a reason of their own
	{"Bot/Agents/BotFeedView.swift", "mentionCount", "how many rows stand before the list scrolls, a count"},
	{"Bot/Programs/BotProgramGraph.swift", "leastCell", "a graph's cell, wide enough for its words, more with larger text"},
	{"Bot/Run/BotField.swift", "lineHeight", "the line of the field, to stop its growing at six"},
	{"Burner/Compose/ComposeFields.swift", "labelWidth", "the column of From, To and Cc, wider with larger text"},
	{"Burner/Compose/ComposeFields.swift", "minHeight: CGFloat", "the room a message is written in"},
	{"Burner/Compose/ComposeView.swift", "maxHeight: 120", "the addresses' share, so there is room to write"},
	{"Burner/QuickLogin/QuickLoginWindow.swift", "NSSize(width", "a window's size"},
	{"Burner/Senders/CleanupView.swift", "distance: CGFloat", "how far a swipe goes before it counts"},
	{"Burner/Senders/CleanupView.swift", "edge: CGFloat", "the system's own swipe back"},
	{"ComputeBalance/ComputeSpendView.swift", "height: CGFloat", "a chart's height"},
	{"ComputeBalance/ComputeSpendView.swift", "least: CGFloat", "a chart's least bar, so a day of nothing shows"},
	{"Kit/KitScrollPart.swift", "step: CGFloat", "two lines of what is read, growing with the text"},
	{"Kit/KitScrollPart.swift", "twoLines: CGFloat", "two lines of what is read, growing with the text"},
	{"Files/Document/FileGridView.swift", "width: 4", "the mark of a cell whose value is old"},
	{"Files/Document/FileGridView.swift", "width: 2)", "the field over the cell in hand"},
	{"Files/Document/FilePageKeys.swift", "NSTextContainer", "a text system that only moves a caret, never drawn"},
	{"Files/Document/FilePdfView.swift", "width: 3", "the pen's width on the page"},
	{"Kit/KitRow.swift", "fontPercent", "a percent of text size, not a size"},
	{"Shell/IconPathDrawing.swift", "CGRect", "a unit circle, scaled where it is drawn"},
	{"Shell/MainNavigationTabLabel.swift", "width: Double = 32", "the tab bar's image, as the shipped tabs draw theirs"},
	{"Shell/SidecarAccountRows.swift", "width: 88", "a skeleton's bar where an amount will be"},
	{"Team/TeamAddSheet.swift", "size: CGFloat = 240", "a QR code's size"},
	{"Kit/KitControls.swift", "UrButton(", "the kit's button is drawn here"},
	// windows and sheets on a Mac open at a size of their own
	{"", ".frame(minWidth:", "a window's or a sheet's least size"},
}

// A sidecar screen takes its sizes, faces, radii and colors from the kit.
// Previews are not screens.
func TestSidecarScreensTakeTheirStyleFromTheKit(t *testing.T) {
	const under = "app/network/Main/Sidecar/"
	preview := regexp.MustCompile(`(?s)#if DEBUG\n#Preview.*?#endif`)
	used := make([]bool, len(sidecarStyleExceptions))
	sources := sidecarFoundationSources(t)
	for _, path := range slices.Sorted(maps.Keys(sources)) {
		name, ok := strings.CutPrefix(path, under)
		if !ok || name == "Kit/KitTokens.swift" {
			continue
		}
		for _, line := range strings.Split(preview.ReplaceAllString(sources[path], ""), "\n") {
			line, _, _ = strings.Cut(line, " // ")
			for _, stray := range sidecarStyleStrays {
				if !stray.pattern.MatchString(line) {
					continue
				}
				allowed := false
				for i, exception := range sidecarStyleExceptions {
					if strings.HasPrefix(name, exception.file) && strings.Contains(line, exception.line) {
						allowed, used[i] = true, true
					}
				}
				if !allowed {
					t.Errorf("%s: a %s that is not the kit's: %s", name, stray.kind, strings.TrimSpace(line))
				}
			}
		}
	}
	for i, exception := range sidecarStyleExceptions {
		if !used[i] {
			t.Errorf("the exception %q %q (%s) names nothing now", exception.file, exception.line, exception.reason)
		}
	}
}

// What a screen from before the sidecar may not write. It draws with the
// theme's faces and keeps the system's default stacks, so these are narrower
// than a sidecar screen's: a face of its own, a number for a space, a radius,
// a weight or a color.
var olderStyleStrays = []struct {
	kind    string
	pattern *regexp.Regexp
}{
	// a symbol of 18 and more is a mark, sized like a picture
	{"font", regexp.MustCompile(
		`\.font\(\.(largeTitle|title[23]?|headline|subheadline|body|callout|footnote|caption2?)\b` +
			`|Font\.(custom|largeTitle|title[23]?|headline|subheadline|body|callout|footnote|caption2?)\b` +
			`|\.system\(size: *([0-9]|1[0-7])\b|\.system\(size: *[^0-9 ]|\.system\(\.|\.custom\(|(UI|NS)Font(\(|\.(system|monospaced|preferred))|[^.]\.preferredFont\(`)},
	{"weight", regexp.MustCompile(`\.fontWeight\([^)]*\.(bold|medium|heavy|semibold|light|black)\b|\.bold\(\)`)},
	{"space", regexp.MustCompile(`\.padding\([^()-]*\b[1-9]\d*\b|(spacing|Spacing|minLength): *[1-9]`)},
	{"radius", regexp.MustCompile(`cornerRadius(: *|\()[1-9]`)},
	{"color", regexp.MustCompile(
		`Color\.(red|green|gray|blue|white|black|orange|yellow|pink|purple)\b` +
			`|(foregroundColor|foregroundStyle|fill|background|tint|stroke)\(\.(red|green|gray|blue|white|black|orange|yellow|pink|purple)\b` +
			`|\bColor\((hex|red|white|\.)|\bColor\("`)},
}

// What may stand in them, by file under app/network and a part of its line
// ("" for all of the file's lines of that kind), and why.
var olderStyleExceptions = []struct {
	file   string
	kind   string
	line   string
	reason string
}{
	{"Authenticate/AccountSignIn.swift", "space", ".padding(.bottom, 50)", "room above the snackbar"},
	{"ContentView.swift", "space", ".padding(.bottom, 50)", "room above the snackbar"},
	{"iOS/Navigation/MainTabView.swift", "space", ".padding(.bottom, 50)", "room above the tab bar"},
	{"ContentView.swift", "font", ".system(size: 1)", "a hidden value for tests"},
	{"Authenticate/LoginInitial/LoginInitialView.swift", "font", "LoginStackMetrics.tileIcon", "a tile's mark"},
	{"Authenticate/LoginInitial/LoginInitialView.swift", "color", ".background(.white)", "wallet and provider tiles are white"},
	{"Authenticate/SsoSignInButton.swift", "color", "", "the providers' marks"},
	{"BittensorKey/BittensorKeyScreen.swift", "font", "monospacedSystemFont", "the system text view's own code face"},
	{"Main/Account/ImportExtendersView.swift", "color", "", "over the camera's picture"},
	{"Main/Account/Sessions/SessionsView.swift", "color", "", "the sdk's country color, white on it"},
	{"Main/Account/Settings/AddAuthSheet.swift", "color", "#ab9ff2", "the wallet's brand"},
	{"Shared/Views/SolanaSignMessageSheet.swift", "color", "#ab9ff2", "the wallet's brand"},
	{"Main/Account/ShareExtendersView.swift", "color", "", "a QR code is black on white"},
	{"Shared/Views/CryptoPay/CryptoInvoiceView.swift", "color", "Color.white", "a QR code is black on white"},
	{"ConnectCanvasConnectingStateViewModel.swift", "color", "NSColor.black", "a fallback of a color conversion, never drawn"},
	{"Main/Connect/ConnectStatsSections.swift", "font", "preferredFont", "measures a line, draws nothing"},
	{"Main/Connect/ConnectStatsSections.swift", "color", "SdkGetColorHex", "the sdk's country color"},
	{"Main/Connect/ConnectStatsSections.swift", "radius", "Skeleton(width: 6", "a dot's skeleton, round"},
	{"Shared/Views/Stats/TransportDistributionBar.swift", "radius", "Skeleton(width: 6", "a dot's skeleton, round"},
	{"Shared/Views/Stats/TransportDistributionBar.swift", "font", "systemFont(ofSize", "measures a line, draws nothing"},
	{"Main/Connect/NetworkPeersSection.swift", "color", "SdkGetColorHex", "the sdk's country color"},
	{"Main/Connect/ConnectView-iOS.swift", "radius", "cornerRadius: 2", "the drawer's handle, round"},
	{"Main/Connect/ConnectView-iOS.swift", "color", "floatingShadow", "the drawer's shadow"},
	{"NetworkApp.swift", "font", "UIFont(name:", "the bars' titles, in the guide's faces"},
	{"NetworkApp.swift", "font", ".font(.headline)", "the system's own menu"},
	{"Shared/Extensions/Color.swift", "color", "", "the colors are defined here"},
	{"Shared/Views/AccountMenu.swift", "color", "proGold", "the Pro plan's own gold"},
	{"Shared/Views/Connect/ConnectPillStack.swift", "font", "size * 0.85", "an icon sized with its pill"},
	{"Shared/Views/Connect/ProviderGlobeView.swift", "color", "", "the globe's grid and the sdk's dots"},
	{"Shared/Views/Connect/ProviderLocationsView.swift", "color", "colorHex", "the sdk's ring color"},
	{"Shared/Views/ExtenderRings.swift", "color", "colorHex", "the sdk's ring color"},
	{"Shared/Views/Stats/ExtenderPanel.swift", "color", "colorHex", "the sdk's ring color"},
	{"Shared/Views/Stats/DnsSettingsView.swift", "color", "SdkGetColorHex", "the sdk's country color"},
	{"Shared/Views/CryptoPay/PaymentMethodRowView.swift", "color", "colorScheme == .dark", "a payment brand's mark"},
	{"Shared/Views/Introduction/GoldPlanDress.swift", "color", "", "the gold plan's own dress"},
	{"Shared/Views/Introduction/IntroTraveller.swift", "color", "layerAlpha", "an illustration"},
	{"Shared/Views/Introduction/ReferralGoldPanel.swift", "color", "", "the referral panel's own golds and green"},
	{"Shared/Views/ReferralRoyalty/ReferralRoyalty.swift", "color", "", "the referral panel's own golds"},
	{"Shared/Views/ProCelebration/ProSpriteFlight.swift", "color", "", "the celebration's own colors"},
	{"Shared/Views/Widgets/QuickConnectAndWidgetsView.swift", "color", "Color(red:", "a picture of the system's widget tile"},
}

// The screens from before the sidecar take their faces, spaces, radii and
// colors from the theme and the kit. The widgets are targets of their own, with
// their own theme.
func TestOlderScreensTakeTheirStyleFromTheTheme(t *testing.T) {
	preview := regexp.MustCompile(`(?s)#if DEBUG\n#Preview.*?#endif|\n#Preview.*`)
	used := make([]bool, len(olderStyleExceptions))
	sources := sidecarFoundationSources(t)
	for _, path := range slices.Sorted(maps.Keys(sources)) {
		name := strings.TrimPrefix(path, "app/network/")
		if slices.ContainsFunc([]string{"Main/Sidecar/", "Shared/Theme/", "Shared/Widgets/", "Shared/TransportDelay/", "Preview Content/"}, func(under string) bool {
			return strings.HasPrefix(name, under)
		}) {
			continue
		}
		for _, line := range strings.Split(preview.ReplaceAllString(sources[path], ""), "\n") {
			line, _, _ = strings.Cut(line, " // ")
			for _, stray := range olderStyleStrays {
				if !stray.pattern.MatchString(line) {
					continue
				}
				allowed := false
				for i, exception := range olderStyleExceptions {
					if strings.HasSuffix(name, exception.file) && stray.kind == exception.kind && strings.Contains(line, exception.line) {
						allowed, used[i] = true, true
					}
				}
				if !allowed {
					t.Errorf("%s: a %s that is not the theme's: %s", name, stray.kind, strings.TrimSpace(line))
				}
			}
		}
	}
	for i, exception := range olderStyleExceptions {
		if !used[i] {
			t.Errorf("the exception %q %q (%s) names nothing now", exception.file, exception.line, exception.reason)
		}
	}
}

// The palettes of mmm/DESIGNSTYLE.md "Colour palettes": the five ramps, the two
// grey ladders and the mixed roles.
var sidecarGuideColors = strings.Fields(`
	E5F2FD D6E6F4 A4C4F4 638BFC 2A60FF 0039DE 1000CD 1B119A 1A1460
	FAE7FF F5CEFF ED8FFF E974FE DC40F5 C320D9 A417B4 721778 4B0151
	FFE5E1 FFCEC7 FFABA0 FF6C58 F8523B E5351D C12914 7B2215 421006
	F9FFCF EFF7BB E9F37D E6EA23 D7DC00 BFC300 9B9E00 797C00 444600
	D6FFC8 B0FF97 87FB67 53F12A 31D70B 21AC04 1B8308 185710 063102
	101010 151515 1C1C1C 242424 2A2A2A 2B2B2B FFFFFF 989898 5A5A5A
	DCDFE4 E4E7EB E9EBEF F1F3F7 C9CCD1 A9AEB6 4A4D52 5C6066
	A0221A 245785 F5C242 734A00 FFC400 6A5100 4F5C00 9C7000
	FFE082 F5B93C FFD76A`)

// The colors the app defines that the guide's tables don't have. Every one is
// drawn only by screens from before the sidecar, or is a fill or a state the
// guide names elsewhere.
var sidecarOtherColors = map[string]string{
	"33384A": "the chosen segment or chip", "C9D5F2": "and in light",
	// the guide's role table and "Dark and light themes"
	"C8C8C8": "the drawer's handle", "6B7280": "a provider not added",
	"000000": "the notice pill and the scrim",
	"2152E6": "a filled button's hover", "1A47CC": "a filled button's press",
	"0136CE": "the owner's dark hover of the filled #0039DE", "0234C5": "and its press",
	// older screens: plan/finish/style-apple.md has each with the role it should be
	"F8F8F8": "UrWhite's dark value and a wallet logo's tile",
	"FFE38A": "referral gold", "241A05": "referral gold's ink",
}

// Every color of the theme, of the Color extension and of the asset catalog is
// one of the guide's, so a new shade fails here until it stands there.
func TestSidecarPaletteIsTheGuides(t *testing.T) {
	found := map[string]string{}
	literal := regexp.MustCompile(`Color\(hex: (?:0x|"#?)([0-9A-Fa-f]{6})\b`)
	for _, path := range []string{"app/network/Shared/Theme/ThemeManager.swift", "app/network/Shared/Extensions/Color.swift"} {
		for _, match := range literal.FindAllStringSubmatch(sidecarFoundationRead(t, path), -1) {
			found[strings.ToUpper(match[1])] = path
		}
	}
	sets, err := filepath.Glob(filepath.Join(sidecarFoundationRoot(t), "app/network/*/*.xcassets/*.colorset/Contents.json"))
	if err != nil {
		t.Fatal(err)
	}
	more, err := filepath.Glob(filepath.Join(sidecarFoundationRoot(t), "app/network/*.xcassets/*.colorset/Contents.json"))
	if err != nil {
		t.Fatal(err)
	}
	component := regexp.MustCompile(`"(red|green|blue)"\s*:\s*"(0x[0-9A-Fa-f]{2}|[0-9.]+)"`)
	for _, path := range append(sets, more...) {
		data, err := os.ReadFile(path)
		if err != nil {
			t.Fatal(err)
		}
		values := map[string]int{}
		order := 0
		for _, match := range component.FindAllStringSubmatch(string(data), -1) {
			var value float64
			if digits, ok := strings.CutPrefix(match[2], "0x"); ok {
				parsed, _ := strconv.ParseInt(digits, 16, 32)
				value = float64(parsed)
			} else {
				value, _ = strconv.ParseFloat(match[2], 64)
				if strings.Contains(match[2], ".") {
					value *= 255
				}
			}
			values[match[1]] = int(value + 0.5)
			if order++; order%3 == 0 {
				found[fmt.Sprintf("%02X%02X%02X", values["red"], values["green"], values["blue"])] = path
			}
		}
	}
	if len(found) < 20 {
		t.Fatalf("only %d colors were read", len(found))
	}
	for _, value := range slices.Sorted(maps.Keys(found)) {
		if _, other := sidecarOtherColors[value]; !other && !slices.Contains(sidecarGuideColors, value) {
			t.Errorf("#%s is not of the guide's palettes: %s", value, found[value])
		}
	}
	// the roles the sidecar's surfaces and marks take
	theme := strings.Join(strings.Fields(sidecarFoundationRead(t, "app/network/Shared/Theme/ThemeManager.swift")), " ")
	for name, values := range map[string][2]string{
		"sheetColor": {"151515", "E9EBEF"}, "panelColor": {"2A2A2A", "DCDFE4"},
		"sheetPanelColor": {"2A2A2A", "E9EBEF"}, "pressedSurfaceColor": {"2A2A2A", "F1F3F7"},
		"connectShapeHoverColor": {"242424", "F1F3F7"}, "connectFailedColor": {"FF6C58", "E5351D"},
		"textMutedColor": {"989898", "4A4D52"}, "faintDecorationColor": {"5A5A5A", "5C6066"},
	} {
		want := fmt.Sprintf("static let %s = Color( dark: Color(hex: 0x%s), light: Color(hex: 0x%s) )", name, values[0], values[1])
		if !strings.Contains(theme, want) {
			t.Errorf("ThemePalette.%s is not #%s and #%s", name, values[0], values[1])
		}
	}
}
