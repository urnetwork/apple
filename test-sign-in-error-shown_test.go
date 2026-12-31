package main

import (
	"os"
	"strings"
	"testing"
)

// Why a sign-in didn't work stands under the sign-in buttons. On a small
// iPhone those fill the screen, so the line came outside it, nobody saw it and
// VoiceOver said nothing. The page moves to the line when it comes, and says it.
//
// Swift cannot be built here, so this reads the source.
// Run: GOWORK=off go test -count=1 test-sign-in-error-shown_test.go
func TestTheSignInErrorComesIntoView(t *testing.T) {
	data, err := os.ReadFile("app/network/Authenticate/LoginInitial/LoginInitialView.swift")
	if err != nil {
		t.Fatal(err)
	}
	var lines []string
	for _, line := range strings.Split(string(data), "\n") {
		if !strings.HasPrefix(strings.TrimSpace(line), "//") {
			lines = append(lines, line)
		}
	}
	code := strings.Join(strings.Fields(strings.Join(lines, "\n")), " ")
	for _, want := range []string{
		"UrInlineErrorText(message: loginErrorMessage) .id(LoginErrorInView.line)",
		".modifier(LoginErrorInView(message: viewModel.loginErrorMessage))",
		"page.scrollTo(Self.line)",
		"KitAnnouncement.say(message)",
	} {
		if !strings.Contains(code, want) {
			t.Errorf("the sign-in page lacks %q", want)
		}
	}
	// a line said elsewhere on the page would have no way into view
	if n := strings.Count(code, "UrInlineErrorText("); n != 1 {
		t.Errorf("the sign-in page has %d error lines, want 1", n)
	}
}
