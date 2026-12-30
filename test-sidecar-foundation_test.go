package main

import (
	"bytes"
	"encoding/json"
	"io/fs"
	"maps"
	"os"
	"path/filepath"
	"regexp"
	"runtime"
	"slices"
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
	// a device with a storage of its own has a row that brings its files in, and no sentence that it can't
	if strings.Contains(sidecarFoundationRead(t, "app/network/Main/Sidecar/Storage/StorageWords.swift"), "storage_apart_") {
		t.Error("Storage says that this device's own files can't come in, which its row does (owner decision 1593)")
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
