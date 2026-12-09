package main

import (
	"encoding/json"
	"io/fs"
	"os"
	"path/filepath"
	"regexp"
	"runtime"
	"strings"
	"testing"
)

// The identity key panel names its key plainly (owner, 2026-12-09: "Rename to
// "Identity key" now"). The panel and its share sheet show a fingerprint of
// this device's identity key, a classical Ed25519 key, but they were titled
// "Post Quantum Provider Identity", in every language. The title is the
// catalog key the Swift literal names, so this reads both:
//   - the panel, the share sheet and its share preview draw "Identity key";
//   - no Swift literal calls the identity post-quantum;
//   - the catalog translates "Identity key" into every language "Provider
//     Identities", the panel's other title, is in, and no translation says
//     post-quantum.
// Run: GOWORK=off go test -count=1 test-identity-key-title_test.go

// "quantum" in the catalog's languages, as their post-quantum strings spell it
var identityKeyTitleQuantum = regexp.MustCompile(`(?i)quant|kvant|kwant|kuant|cuánt|quânt|κβαντ|квант|كموم|کوانتوم|קוונט|क्वांटम|量子|양자|ควอนตัม|lượng tử`)

// a literal that calls the identity post-quantum
var identityKeyTitlePostQuantumIdentity = regexp.MustCompile(`(?i)"[^"\n]*post[ -]?quantum (provider )?identity[^"\n]*"`)

func identityKeyTitleRoot(t *testing.T) string {
	t.Helper()
	_, source, _, ok := runtime.Caller(0)
	if !ok {
		t.Fatal("cannot locate the Apple source")
	}
	return filepath.Dir(source)
}

// The Swift with its comments blanked, its string literals kept, and every run
// of white space one space.
func identityKeyTitleCode(source string) string {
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
		case 0 < blockDepth:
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
			if c == '\\' && i+1 < len(source) {
				code.WriteByte(c)
				code.WriteByte(source[i+1])
				i++
			} else {
				if c == '"' || c == '\n' {
					inString = false
				}
				code.WriteByte(c)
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
	return strings.Join(strings.Fields(code.String()), " ")
}

func identityKeyTitleRead(t *testing.T, rel string) string {
	t.Helper()
	data, err := os.ReadFile(filepath.Join(identityKeyTitleRoot(t), "app/network", rel))
	if err != nil {
		t.Fatal(err)
	}
	return identityKeyTitleCode(string(data))
}

func TestIdentityKeyTitleIsDrawn(t *testing.T) {
	cases := []struct {
		rel  string
		want []string
	}{
		{
			rel:  "Main/Account/PostQuantumIdentityPanel.swift",
			want: []string{`Text("Identity key")`},
		},
		{
			rel:  "Main/Account/PostQuantumIdentityShareSheet.swift",
			want: []string{`Text("Identity key")`, `preview: SharePreview(Text("Identity key"))`},
		},
	}
	for _, c := range cases {
		view := identityKeyTitleRead(t, c.rel)
		for _, want := range c.want {
			if !strings.Contains(view, want) {
				t.Errorf("%s does not draw the title (%s)", c.rel, want)
			}
		}
	}
}

func TestIdentityKeyTitleNoSwiftLiteralSaysPostQuantumIdentity(t *testing.T) {
	root := filepath.Join(identityKeyTitleRoot(t), "app")
	err := filepath.WalkDir(root, func(path string, entry fs.DirEntry, err error) error {
		if err != nil || entry.IsDir() || !strings.HasSuffix(path, ".swift") {
			return err
		}
		data, err := os.ReadFile(path)
		if err != nil {
			return err
		}
		if literal := identityKeyTitlePostQuantumIdentity.FindString(identityKeyTitleCode(string(data))); literal != "" {
			rel, _ := filepath.Rel(root, path)
			t.Errorf("%s calls the identity post-quantum: %s", rel, literal)
		}
		return nil
	})
	if err != nil {
		t.Fatal(err)
	}
}

func TestIdentityKeyTitleIsLocalized(t *testing.T) {
	data, err := os.ReadFile(filepath.Join(identityKeyTitleRoot(t), "app/network/Shared/Resources/Localizable.xcstrings"))
	if err != nil {
		t.Fatal(err)
	}
	var catalog struct {
		Strings map[string]struct {
			Localizations map[string]struct {
				StringUnit struct {
					State string `json:"state"`
					Value string `json:"value"`
				} `json:"stringUnit"`
			} `json:"localizations"`
		} `json:"strings"`
	}
	if err := json.Unmarshal(data, &catalog); err != nil {
		t.Fatal(err)
	}
	if _, ok := catalog.Strings["Post Quantum Provider Identity"]; ok {
		t.Error(`the catalog still has "Post Quantum Provider Identity"`)
	}
	entry, ok := catalog.Strings["Identity key"]
	if !ok {
		t.Fatal(`the catalog has no "Identity key"`)
	}
	identities, ok := catalog.Strings["Provider Identities"]
	if !ok || len(identities.Localizations) == 0 {
		t.Fatal(`the catalog has no "Provider Identities"`)
	}
	for locale := range identities.Localizations {
		unit := entry.Localizations[locale].StringUnit
		if unit.Value == "" || unit.State != "translated" {
			t.Errorf("%s: %q is not translated (%q, %q)", locale, "Identity key", unit.State, unit.Value)
		}
		if identityKeyTitleQuantum.MatchString(unit.Value) {
			t.Errorf("%s: %q says post-quantum: %s", locale, "Identity key", unit.Value)
		}
	}
	if value := entry.Localizations["en"].StringUnit.Value; value != "Identity key" {
		t.Errorf("en: %q", value)
	}
}
