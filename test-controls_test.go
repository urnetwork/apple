// One look for each kind of control on iPhone, iPad and Mac (DESIGNSTYLE.md,
// "Controls: one look for each kind"). A screen draws a control with the kit's
// component; a bare platform control is named here with its reason.
//
//	go test ./test-controls_test.go
package main_test

import (
	"io/fs"
	"os"
	"path/filepath"
	"regexp"
	"strings"
	"testing"
)

const controlsKit = "Main/Sidecar/Kit/KitMarks.swift"
const controlsSizes = "Main/Sidecar/Kit/KitTokens.swift"

// by file and control: how many may stand bare, and why
var controlsExceptions = []struct {
	file, control string
	count         int
	reason        string
}{
	{"Main/Sidecar/Kit/KitControls.swift", "Toggle", 1, "a checked item of a system menu, which the system draws"},
	{"Main/Sidecar/Files/Document/FilePageTools.swift", "Toggle", 1, "a checked item of a system menu, which the system draws"},
}

var controlsForbidden = []struct {
	control string
	pattern *regexp.Regexp
}{
	{"the system's spinner", regexp.MustCompile(`\bProgressView\b(\s*\(\s*[^v\s]|\s*\(\s*\)|\s*\{)`)},
	{"the system's segmented control", regexp.MustCompile(`\.pickerStyle\(\.segmented\)`)},
	{"a radio group", regexp.MustCompile(`\.pickerStyle\(\.radioGroup\)`)},
	{"the system's slider", regexp.MustCompile(`\bSlider\(`)},
	{"the system's rounded field", regexp.MustCompile(`\.textFieldStyle\(\.roundedBorder\)`)},
	{"a radio ring or a drawn box", regexp.MustCompile(`"(largecircle\.fill\.circle|circle\.inset\.filled|checkmark\.square(\.fill)?)"`)},
}

var controlsComment = regexp.MustCompile(`(?m)^\s*//.*$|\s//[^"\n]*$`)

// The end of the bracket that opens at `from`.
func controlsClose(code string, from int) int {
	depth := 0
	for i := from; i < len(code); i++ {
		switch code[i] {
		case '(', '{', '[':
			depth++
		case ')', '}', ']':
			depth--
			if depth == 0 {
				return i + 1
			}
		}
	}
	return len(code)
}

var controlsNext = regexp.MustCompile(`^(\s*(\.[A-Za-z]+|label:)\s*|\s*#(if|else|endif)[^\n]*\n|\s*)`)

// A call with its closures and the modifiers chained to it.
func controlsStatement(code string, from int) string {
	i := from
	for i < len(code) {
		i += len(controlsNext.FindString(code[i:]))
		if i < len(code) && (code[i] == '(' || code[i] == '{') {
			i = controlsClose(code, i)
			continue
		}
		rest := strings.TrimLeft(code[i:], " \t\n")
		if !strings.HasPrefix(rest, ".") {
			break
		}
	}
	return code[from:i]
}

func TestControlsAreTheKits(t *testing.T) {
	root := "app/network"
	toggle := regexp.MustCompile(`\bToggle\s*(\(|\{)`)
	found := map[[2]string]int{}
	err := filepath.WalkDir(root, func(path string, entry fs.DirEntry, err error) error {
		if err != nil || entry.IsDir() || !strings.HasSuffix(path, ".swift") {
			return err
		}
		rel := filepath.ToSlash(strings.TrimPrefix(path, root+string(filepath.Separator)))
		if rel == controlsKit {
			return nil
		}
		data, err := os.ReadFile(path)
		if err != nil {
			return err
		}
		code := controlsComment.ReplaceAllString(string(data), "")
		// what a screen reader is given in a control's place is not drawn
		for {
			at := strings.Index(code, ".accessibilityRepresentation")
			if at < 0 {
				break
			}
			end := controlsClose(code, at+strings.Index(code[at:], "{"))
			code = code[:at] + code[end:]
		}
		for _, at := range toggle.FindAllStringIndex(code, -1) {
			statement := controlsStatement(code, at[0]+len("Toggle"))
			if !strings.Contains(statement, ".toggleStyle(UrSwitchToggleStyle(") && !strings.Contains(statement, ".toggleStyle(KitCheckBoxStyle(") {
				found[[2]string{rel, "Toggle"}]++
			}
		}
		for _, forbidden := range controlsForbidden {
			if n := len(forbidden.pattern.FindAllString(code, -1)); 0 < n {
				found[[2]string{rel, forbidden.control}] += n
			}
		}
		return nil
	})
	if err != nil {
		t.Fatal(err)
	}
	for _, exception := range controlsExceptions {
		key := [2]string{exception.file, exception.control}
		if found[key] != exception.count {
			t.Errorf("%s: %d bare %s, the exception (%s) is for %d", exception.file, found[key], exception.control, exception.reason, exception.count)
		}
		delete(found, key)
	}
	for key, n := range found {
		t.Errorf("%s: %s outside the kit, %d times", key[0], key[1], n)
	}
}

// On or off is always a switch, also in a form that a button saves: a check box
// only marks lines of a list, or is the person's yes to a text.
func TestControlsCheckBoxOnlyForListsAndYes(t *testing.T) {
	want := map[string]int{
		"Authenticate/CreateNetwork/CreateNetworkView.swift":               1, // the terms
		"Authenticate/CreateNetworkInstant/CreateNetworkInstantView.swift": 1, // the terms
		"Shared/Views/Stats/SplitRulesView.swift":                          1, // a rule's hosts
		"Shared/Views/Stats/DnsSettingsView.swift":                         1, // the suggested servers
	}
	root := "app/network"
	box := regexp.MustCompile(`\bKitCheckBox(Style)?\s*\(`)
	err := filepath.WalkDir(root, func(path string, entry fs.DirEntry, err error) error {
		if err != nil || entry.IsDir() || !strings.HasSuffix(path, ".swift") {
			return err
		}
		rel := filepath.ToSlash(strings.TrimPrefix(path, root+string(filepath.Separator)))
		if rel == controlsKit {
			return nil
		}
		data, err := os.ReadFile(path)
		if err != nil {
			return err
		}
		if n := len(box.FindAllString(controlsComment.ReplaceAllString(string(data), ""), -1)); n != want[rel] {
			t.Errorf("%s has %d check boxes, expected %d", rel, n, want[rel])
		}
		delete(want, rel)
		return nil
	})
	if err != nil {
		t.Fatal(err)
	}
	for rel := range want {
		t.Errorf("%s is gone", rel)
	}
}

// The switch is one style on every platform, a button and no tap gesture, so
// that the keyboard and a screen reader work it.
func TestControlsOneSwitch(t *testing.T) {
	read := func(path string) string {
		data, err := os.ReadFile("app/network/" + path)
		if err != nil {
			t.Fatal(err)
		}
		return controlsComment.ReplaceAllString(string(data), "")
	}
	style := read("Shared/Views/Components/UrSwitchToggle.swift")
	for _, want := range []string{"Button(action: turn)", "isBusy && isPressed", ".accessibilityRepresentation {", ".toggleStyle(.switch)"} {
		if !strings.Contains(style, want) {
			t.Errorf("the switch's style has no %q", want)
		}
	}
	if strings.Contains(style, "onTapGesture") || strings.Contains(read("Main/Sidecar/Kit/KitRow.swift"), "KitRowToggleStyle") {
		t.Error("a second switch, or a switch that only a tap turns")
	}
	marks := read(controlsKit)
	for _, want := range []string{
		"static let switchWidth: CGFloat = 40", "static let switchHeight: CGFloat = 20", "static let switchThumb: CGFloat = 12",
		"static let switchWidth: CGFloat = 44", "static let switchHeight: CGFloat = 24", "static let switchThumb: CGFloat = 16",
		"isOn ? ThemePalette.accentMarkColor : ThemePalette.controlOffColor",
		".fill(ThemePalette.switchThumbColor)",
	} {
		if !strings.Contains(marks+read(controlsSizes), want) {
			t.Errorf("the kit's marks have no %q", want)
		}
	}
	// the preview shows each control, on and off, usable and not
	at := strings.Index(marks, `#Preview("Controls")`)
	if at < 0 {
		t.Fatal("the kit has no preview of its controls")
	}
	for _, want := range []string{"KitSwitchMark(", "KitBoxMark(", "KitCheck(", "KitSegmented(", "KitSlider(", "KitSpinner(", ".kitFieldBox(", ".disabled(!isEnabled)"} {
		if !strings.Contains(marks[at:], want) {
			t.Errorf("the preview of the controls does not show %q", want)
		}
	}
}
