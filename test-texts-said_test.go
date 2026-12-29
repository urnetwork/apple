package main

import (
	"encoding/json"
	"io/fs"
	"os"
	"path/filepath"
	"regexp"
	"runtime"
	"slices"
	"strconv"
	"strings"
	"testing"
)

// Each text of the app's catalogs is said somewhere in what ships, unless the store has marked it stale. One that nothing
// names is a screen that lost its words, or a tag that should have gone with the last place that said it: say it where the
// design wants it, or add apple to `deprecated` in localizations/keys/<name>.yaml (DESIGN-UI ST13).
//
// The texts of the older screens are found by their English and the others by their id, so what counts is a string of the
// Swift source: the whole text, with an interpolation where the text has a specifier, or the id. An id that a lookup puts
// together stands for each id it can make. The texts of a limit (SidecarLimitText) are named by the core, whose list is
// read: URNETWORK_SDK_SOURCE names the sdk directory when it is not beside this repository, with the core beside it.
//
// Swift isn't built here, so this reads the sources.
// Run: GOWORK=off go test -count=1 test-texts-said_test.go

// What stands between two fixed parts of a text.
const textsSaidValue = "\x00"

// A string of a Swift source.
type textsSaidLiteral struct {
	// its fixed parts, with textsSaidValue for each interpolation
	text string
	// the function whose first argument it begins, "" for none
	call string
	// more is added to it with +
	added bool
}

// The strings of a Swift source, those inside an interpolation too, and none of a comment.
func textsSaidLiterals(source string) []textsSaidLiteral {
	literals := []textsSaidLiteral{}
	var code func(at int, nested bool) int

	// text reads a string from its opening, after the pounds of a raw one.
	text := func(at int, pounds string) int {
		quote := `"`
		if strings.HasPrefix(source[at:], `"""`) {
			quote = `"""`
		}
		before := strings.TrimRight(source[:at-len(pounds)], " \t\r\n")
		at += len(quote)
		escape := `\` + pounds
		var said strings.Builder
		for at < len(source) {
			rest := source[at:]
			switch {
			case strings.HasPrefix(rest, quote+pounds):
				at += len(quote) + len(pounds)
				literal := textsSaidLiteral{text: said.String()}
				if quote == `"""` {
					literal.text = textsSaidDedented(literal.text)
				}
				if name, ok := strings.CutSuffix(before, "("); ok {
					literal.call = textsSaidLastName.FindString(name)
				}
				after := strings.TrimLeft(source[at:], " \t\r\n")
				literal.added = strings.HasPrefix(after, "+") && !strings.HasPrefix(after, "+=")
				literals = append(literals, literal)
				return at
			case strings.HasPrefix(rest, escape+"("):
				said.WriteString(textsSaidValue)
				at = code(at+len(escape)+1, true)
			case strings.HasPrefix(rest, escape+"u{"):
				digits, _, _ := strings.Cut(rest[len(escape)+2:], "}")
				if point, err := strconv.ParseInt(digits, 16, 32); err == nil {
					said.WriteRune(rune(point))
				}
				at += len(escape) + 2 + len(digits) + 1
			case strings.HasPrefix(rest, escape+"\n"):
				// the line goes on in the next one
				at += len(escape) + 1
				at += len(source[at:]) - len(strings.TrimLeft(source[at:], " \t"))
			case strings.HasPrefix(rest, escape) && len(escape) < len(rest):
				one := rest[len(escape)]
				if at := strings.IndexByte("ntr0", one); 0 <= at {
					one = "\n\t\r\x00"[at]
				}
				said.WriteByte(one)
				at += len(escape) + 1
			case quote == `"` && rest[0] == '\n':
				// no string: a quote in something this doesn't read
				return at
			default:
				said.WriteByte(rest[0])
				at++
			}
		}
		return at
	}

	// code reads up to the end, or past the ) that ends an interpolation.
	code = func(at int, nested bool) int {
		depth := 0
		for at < len(source) {
			rest := source[at:]
			switch {
			case strings.HasPrefix(rest, "//"):
				if end := strings.IndexByte(rest, '\n'); 0 <= end {
					at += end
				} else {
					at = len(source)
				}
			case strings.HasPrefix(rest, "/*"):
				at += 2
				for level := 1; at < len(source) && 0 < level; {
					switch {
					case strings.HasPrefix(source[at:], "/*"):
						level++
						at += 2
					case strings.HasPrefix(source[at:], "*/"):
						level--
						at += 2
					default:
						at++
					}
				}
			case rest[0] == '"':
				at = text(at, "")
			case rest[0] == '#':
				pounds := rest[:len(rest)-len(strings.TrimLeft(rest, "#"))]
				at += len(pounds)
				if strings.HasPrefix(source[at:], `"`) {
					at = text(at, pounds)
				}
			case nested && rest[0] == '(':
				depth++
				at++
			case nested && rest[0] == ')':
				at++
				if depth == 0 {
					return at
				}
				depth--
			default:
				at++
			}
		}
		return at
	}
	code(0, false)
	return literals
}

var textsSaidLastName = regexp.MustCompile(`\w+$`)

// A string of several lines without its first break, its last one and the indentation of the closing quotes.
func textsSaidDedented(text string) string {
	lines := strings.Split(strings.TrimPrefix(text, "\n"), "\n")
	indent := lines[len(lines)-1]
	for i, line := range lines {
		lines[i] = strings.TrimPrefix(line, indent)
	}
	return strings.Join(lines[:len(lines)-1], "\n")
}

// What a source says: the texts and ids it names, and the ids that its lookups put together.
type textsSaid struct {
	whole    map[string]bool
	composed []*regexp.Regexp
}

// The functions that look a text up by its id.
var textsSaidLookups = []string{"sidecarText", "words"}

var textsSaidIdStart = regexp.MustCompile(`^[a-z0-9]+_[a-z0-9_]*$`)

func (self *textsSaid) add(source string) {
	for _, literal := range textsSaidLiterals(source) {
		self.whole[literal.text] = true
		start, rest, interpolated := strings.Cut(literal.text, textsSaidValue)
		if !interpolated && !literal.added || !slices.Contains(textsSaidLookups, literal.call) || !textsSaidIdStart.MatchString(start) {
			continue
		}
		pattern := regexp.QuoteMeta(start) + `\w+`
		if interpolated {
			for _, part := range strings.Split(rest, textsSaidValue) {
				pattern += regexp.QuoteMeta(part) + `\w+`
			}
			if !literal.added {
				pattern = strings.TrimSuffix(pattern, `\w+`)
			}
		}
		self.composed = append(self.composed, regexp.MustCompile(`^`+pattern+`$`))
	}
}

func (self *textsSaid) saysId(id string) bool {
	return self.whole[id] || slices.ContainsFunc(self.composed, func(one *regexp.Regexp) bool { return one.MatchString(id) })
}

var textsSaidSpecifier = regexp.MustCompile(`%(?:\d+\$)?(?:\.\d+)?(?:lld|llu|lf|ld|lu|[@dfux])|\$\{\w+\}`)

func (self *textsSaid) saysText(text string) bool {
	return self.whole[text] || self.whole[strings.ReplaceAll(textsSaidSpecifier.ReplaceAllString(text, textsSaidValue), "%%", "%")]
}

// The live texts of a catalog.
func textsSaidCatalog(t *testing.T, path string) []string {
	t.Helper()
	data, err := os.ReadFile(path)
	if err != nil {
		t.Fatal(err)
	}
	texts := []string{}
	if strings.HasSuffix(path, ".strings") {
		for _, line := range regexp.MustCompile(`(?m)^("(?:\\.|[^"\\])*") = "`).FindAllStringSubmatch(string(data), -1) {
			text, err := strconv.Unquote(line[1])
			if err != nil {
				t.Fatalf("%s: %v", line[1], err)
			}
			texts = append(texts, text)
		}
		return texts
	}
	var catalog struct {
		Strings map[string]struct{ ExtractionState string }
	}
	if err := json.Unmarshal(data, &catalog); err != nil {
		t.Fatal(err)
	}
	for text, entry := range catalog.Strings {
		if entry.ExtractionState != "stale" {
			texts = append(texts, text)
		}
	}
	slices.Sort(texts)
	return texts
}

// The ids of the texts that a limit's refusal names, nil where the core isn't here to read.
func textsSaidLimitIds(t *testing.T, root string) []string {
	t.Helper()
	sdk := os.Getenv("URNETWORK_SDK_SOURCE")
	if sdk == "" {
		sdk = filepath.Join(root, "..", "sdk")
	}
	data, err := os.ReadFile(filepath.Join(sdk, "..", "sidecar", "quota_refusal_text.go"))
	if err != nil {
		t.Logf("NOT TESTED: the texts of a limit, with no core beside the sdk (set URNETWORK_SDK_SOURCE): %v", err)
		return nil
	}
	ids := []string{}
	for _, found := range regexp.MustCompile(`"(limit_\w+)"`).FindAllStringSubmatch(string(data), -1) {
		ids = append(ids, found[1])
	}
	if len(ids) == 0 {
		t.Fatal("the core names no text of a limit: its list isn't read as it is written")
	}
	return ids
}

// The store's own test holds the tags of the sentences that the owner approved for the free trial's question on the phones,
// and no phone shows it yet. They wait for the sdk's TrialQuestionViewController here: nothing does once the app opens it.
func textsSaidWaiting(t *testing.T, root string) []string {
	t.Helper()
	store := filepath.Join(root, "..", "localizations")
	data, err := os.ReadFile(filepath.Join(store, "gen", "one-free-trial-strings.test.mjs"))
	if err != nil {
		t.Skipf("NOT TESTED: no store beside this repository: %v", err)
	}
	_, list, _ := strings.Cut(string(data), "const approved = {\n")
	list, _, _ = strings.Cut(list, "\n};")
	waiting := []string{}
	for _, found := range regexp.MustCompile(`(?m)^\t(\w+):`).FindAllStringSubmatch(list, -1) {
		key, err := os.ReadFile(filepath.Join(store, "keys", found[1]+".yaml"))
		if err != nil {
			t.Fatal(err)
		}
		_, source, _ := strings.Cut(string(key), "\nsource: ")
		source, _, _ = strings.Cut(source, "\n")
		text := ""
		if err := json.Unmarshal([]byte(source), &text); err != nil {
			t.Fatalf("%s: %v", found[1], err)
		}
		waiting = append(waiting, text)
	}
	if len(waiting) == 0 {
		t.Fatal("the store's test of the free trial's sentences isn't read as it is written")
	}
	return waiting
}

func TestEveryTextIsSaid(t *testing.T) {
	_, self, _, ok := runtime.Caller(0)
	if !ok {
		t.Fatal("cannot locate the Apple source")
	}
	root := filepath.Dir(self)
	app := filepath.Join(root, "app")

	said := &textsSaid{whole: map[string]bool{}}
	limitsAreTheSdks := false
	waiting := textsSaidWaiting(t, root)
	err := filepath.WalkDir(app, func(path string, entry fs.DirEntry, err error) error {
		if err != nil {
			return err
		}
		if entry.IsDir() {
			// a text that only a test names is on no screen
			if strings.HasSuffix(entry.Name(), "Tests") {
				return filepath.SkipDir
			}
			return nil
		}
		if filepath.Ext(path) != ".swift" {
			return nil
		}
		source, err := os.ReadFile(path)
		if err != nil {
			return err
		}
		said.add(string(source))
		limitsAreTheSdks = limitsAreTheSdks || strings.Contains(string(source), "[limit.factKey, help]")
		if strings.Contains(string(source), "TrialQuestionViewController") {
			waiting = nil
		}
		return nil
	})
	if err != nil {
		t.Fatal(err)
	}
	if !limitsAreTheSdks {
		t.Error("LimitWords doesn't look up the texts that the sdk names any more: this test must not take them for said")
	}
	limits := textsSaidLimitIds(t, root)

	for _, catalog := range []struct {
		path string
		byId bool
		// a catalog with fewer isn't read as it is written
		atLeast int
	}{
		{"network/Shared/Resources/Localizable.xcstrings", false, 1000},
		{"network/Shared/Resources/Advanced.xcstrings", false, 1},
		{"network/Shared/Resources/en.lproj/AppShortcuts.strings", false, 1},
		{"network/Shared/Resources/Sidecar.xcstrings", true, 1000},
		{"fill/Fill.xcstrings", true, 10},
	} {
		texts := textsSaidCatalog(t, filepath.Join(app, catalog.path))
		if len(texts) < catalog.atLeast {
			t.Fatalf("%s has %d texts: it isn't read as it is written", catalog.path, len(texts))
		}
		for _, text := range texts {
			if catalog.byId && strings.HasPrefix(text, "limit_") {
				if limits != nil && !slices.Contains(limits, text) {
					t.Errorf("%s: no limit of the core names %s", catalog.path, text)
				}
				continue
			}
			if !catalog.byId && slices.Contains(waiting, text) && !said.saysText(text) {
				t.Logf("%q waits for the free trial's question", text)
				continue
			}
			if catalog.byId && !said.saysId(text) || !catalog.byId && !said.saysText(text) {
				t.Errorf("%s: nothing says %q", catalog.path, text)
			}
		}
	}
}

func TestTextsSaidScannerRules(t *testing.T) {
	source := `
Text("Whole") // Text("A comment")
/* Text("A block") /* one inside */ Text("Still the block") */
Text("\(count) hosts of \(name(of: "inner (", 1))!")
String(format: "%@ peak", rate)
sidecarText("an_id"); label = found ? "first_id" : "second_id"
sidecarText("way_\(id)")
sidecarText("page_\(id)_title")
Words.words("note_" + note.id)
print("log_" + reason)
print("other_\(reason)")
Text("A quote \" and a \\ and a \u{2019}")
pattern(#"%(\d+)"\"#, "After the raw one")
Text("""
    Two lines, \
    of one
      and more
    """)
// "
Text("100%")
`
	said := &textsSaid{whole: map[string]bool{}}
	said.add(source)
	for _, one := range []struct {
		text string
		byId bool
		want bool
	}{
		{"Whole", false, true},
		{"A comment", false, false},
		{"A block", false, false},
		{"Still the block", false, false},
		{"%lld hosts of %@!", false, true},
		{"%1$lld hosts of %2$@!", false, true},
		{"%lld hosts of nobody!", false, false},
		{"inner (", false, true},
		{"%@ peak", false, true},
		{"A quote \" and a \\ and a \u2019", false, true},
		{"%(\\d+)\"\\", false, true},
		{"After the raw one", false, true},
		{"Two lines, of one\n  and more", false, true},
		{"100%%", false, true},
		{"an_id", true, true},
		{"first_id", true, true},
		{"second_id", true, true},
		{"third_id", true, false},
		{"way_read", true, true},
		{"way_", true, false},
		{"page_a_title", true, true},
		{"page_a_line", true, false},
		{"note_a_b", true, true},
		// what is written to a log looks nothing up
		{"log_a", true, false},
		{"other_a", true, false},
	} {
		got := said.saysText(one.text)
		if one.byId {
			got = said.saysId(one.text)
		}
		if got != one.want {
			t.Errorf("%q is said: %v, want %v", one.text, got, one.want)
		}
	}
}

// The texts that nothing said until 2026-12-29, where the design has them (DESIGN-UI ST13).
func TestTextsSaidInTheirPlace(t *testing.T) {
	_, self, _, ok := runtime.Caller(0)
	if !ok {
		t.Fatal("cannot locate the source")
	}
	sources := filepath.Join(filepath.Dir(self), "app/network")
	for _, place := range []struct{ what, file, code string }{
		{
			"who claimed the name",
			"Main/Sidecar/Names/NameWords.swift",
			`return screen.handle.isEmpty ? sidecarText("name_claimed_with_x") : sidecarText("name_claimed_with_x_handle", sidecarAddress(screen.handle))`,
		},
		{
			"a list of devices that was cut",
			"Main/Sidecar/Team/TeamOwnRoleWords.swift",
			`if turnOn.hasMoreDevices { return sidecarText("team_own_roles_turn_on_more") }`,
		},
		{
			"a program's file that isn't where it was put",
			"Main/Sidecar/Bot/Programs/BotArchiveView.swift",
			`placeProblem = sidecarText("file_not_saved_there")`,
		},
		{
			"and a link's",
			"Main/Sidecar/Files/Links/FileLinkSheets.swift",
			`placeProblem = sidecarText("file_not_saved_there")`,
		},
		{
			"a text that no code holds",
			"Main/Account/ShareExtendersView.swift",
			`isTooLarge = image == nil && !text.isEmpty`,
		},
		{
			"which is said in its place",
			"Main/Account/ShareExtendersView.swift",
			`if isTooLarge { Text("The share code is too large for a QR code. Copy the share text instead.")`,
		},
	} {
		source, err := os.ReadFile(filepath.Join(sources, place.file))
		if err != nil {
			t.Error(err)
			continue
		}
		if code := strings.Join(strings.Fields(string(source)), " "); !strings.Contains(code, place.code) {
			t.Errorf("%s: %s has no %s", place.what, place.file, place.code)
		}
	}
}
