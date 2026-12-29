package main

import (
	"os"
	"path/filepath"
	"regexp"
	"runtime"
	"strings"
	"testing"
)

// The search for a file says of how many repositories this device has put the names away, and Search more beside it looks
// in those too (DESIGN-COMPUTE 39.5). The line alone, "3 repos not searched on this phone: Search more", names a button
// that isn't there. Read from the source, since no Xcode runs here.
// Run: GOWORK=off go test -count=1 test-file-search-more_test.go

var fileSearchMoreComment = regexp.MustCompile(`(?m)(^|\s)//.*$`)

// A source of the file's screens without its comments, each run of space as one.
func fileSearchMoreRead(t *testing.T, name string) string {
	t.Helper()
	_, source, _, ok := runtime.Caller(0)
	if !ok {
		t.Fatal("cannot locate Apple source")
	}
	data, err := os.ReadFile(filepath.Join(filepath.Dir(source), "app/network/Main/Sidecar/Files", name))
	if err != nil {
		t.Fatal(err)
	}
	return strings.Join(strings.Fields(fileSearchMoreComment.ReplaceAllString(string(data), "")), " ")
}

func TestFileSearchMoreIsAButton(t *testing.T) {
	for _, one := range []struct{ file, what, want string }{
		{"FileEditorView.swift", "the line with its button, which waits while it is looked for",
			`if 0 < screen.awayCount { KitMessage( text: sidecarText("bot_file_repos_away_device", screen.awayCount), action: KitAction(label: sidecarText("bot_file_search_more"), isEnabled: screen.canSearchMore) { controller?.searchMore() },`},
		{"FileEditorView.swift", "the sdk's own line about it only once", `ForEach(screen.coverage.filter { $0 != screen.awayLine }, id: \.self) {`},
		{"FileEditorController.swift", "the press on its way to the sdk", `func searchMore() { editor.searchMore() }`},
		{"FileEditorController.swift", "how many the sdk says", `next.awayCount = view.awayCount`},
		{"FileEditorController.swift", "the sdk's line", `next.awayLine = view.awayLine`},
		{"FileEditorController.swift", "whether it can be pressed", `next.canSearchMore = view.canSearchMore`},
	} {
		if !strings.Contains(fileSearchMoreRead(t, one.file), one.want) {
			t.Errorf("%s doesn't have %s: %s", one.file, one.what, one.want)
		}
	}
}
