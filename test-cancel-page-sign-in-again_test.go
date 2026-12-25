package main

import (
	"os"
	"path/filepath"
	"runtime"
	"strings"
	"testing"
)

// Delete account's Cancel subscription says to sign in again when the network
// credential stops the Stripe billing portal (owner 2026-12-17).
//
// The portal needs the network credential. When the server rejects it (a
// 401), or the api no longer holds it (dropped after a renewal the server
// rejected: not_sent), the sdk's AccountDeletionViewController.CancelPage
// answers sign_in_again (sdk AccountDeletionCancelPageErrorSignInAgain): no
// portal opens until the person signs in again.
//
// The root cause on main: cancelPage read every answer but a page as nil, and
// the sheet said "Couldn't open the subscription portal. Please try again.",
// a retry that never works.
//
// Swift cannot be built here, so this reads the sources, with comments
// blanked. Run: GOWORK=off go test -count=1 test-cancel-page-sign-in-again_test.go

func cancelPageSignInAgainRoot(t *testing.T) string {
	t.Helper()
	_, source, _, ok := runtime.Caller(0)
	if !ok {
		t.Fatal("cannot locate the Apple source")
	}
	return filepath.Dir(source)
}

// The Swift source at rel (from the repo root), its comments blanked and every
// run of white space one space. String literals are kept.
func cancelPageSignInAgainSwift(t *testing.T, rel string) string {
	t.Helper()
	data, err := os.ReadFile(filepath.Join(cancelPageSignInAgainRoot(t), rel))
	if err != nil {
		t.Fatal(err)
	}
	source := string(data)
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
			if c == '*' && i+1 < len(source) && source[i+1] == '/' {
				blockDepth--
				i++
			} else if c == '/' && i+1 < len(source) && source[i+1] == '*' {
				blockDepth++
				i++
			}
		case inString:
			code.WriteByte(c)
			if c == '\\' && i+1 < len(source) {
				i++
				code.WriteByte(source[i])
			} else if c == '"' || c == '\n' {
				inString = false
			}
		case c == '/' && i+1 < len(source) && source[i+1] == '/':
			inLineComment = true
			i++
		case c == '/' && i+1 < len(source) && source[i+1] == '*':
			blockDepth++
			i++
		case c == '"':
			inString = true
			code.WriteByte(c)
		default:
			code.WriteByte(c)
		}
	}
	return strings.Join(strings.Fields(code.String()), " ")
}

func cancelPageSignInAgainRequire(t *testing.T, rel string, code string, wants ...string) {
	t.Helper()
	for _, want := range wants {
		if !strings.Contains(code, strings.Join(strings.Fields(want), " ")) {
			t.Errorf("%s has no %q", rel, want)
		}
	}
}

func cancelPageSignInAgainCount(code string, part string) int {
	return strings.Count(code, strings.Join(strings.Fields(part), " "))
}

// The body of the function in code that starts at signature, up to the next
// function.
func cancelPageSignInAgainFunc(t *testing.T, rel string, code string, signature string) string {
	t.Helper()
	at := strings.Index(code, signature)
	if at < 0 {
		t.Fatalf("%s has no %q; update this test", rel, signature)
	}
	body := code[at+len(signature):]
	if end := strings.Index(body, " func "); 0 <= end {
		body = body[:end]
	}
	return body
}

const (
	cancelPageSignInAgainModel = "app/network/Main/Account/Settings/SettingsViewModel.swift"
	cancelPageSignInAgainView  = "app/network/Main/Account/Settings/SettingsView.swift"
)

func TestCancelPageSignInAgainSaysSignInAgain(t *testing.T) {
	model := cancelPageSignInAgainSwift(t, cancelPageSignInAgainModel)
	of := cancelPageSignInAgainFunc(t, cancelPageSignInAgainModel, model, `static func of(url: String, errorId: String) -> SubscriptionCancelPage {`)
	cancelPageSignInAgainRequire(t, cancelPageSignInAgainModel, of,
		`if errorId == SdkAccountDeletionCancelPageErrorNone, !url.isEmpty, let page = URL(string: url) { return .opened(page) }`,
		`if errorId == SdkAccountDeletionCancelPageErrorSignInAgain { return .failed(String(localized: "Sign in again, then try once more.")) }`,
		`return unavailable`,
	)
	cancelPageSignInAgainRequire(t, cancelPageSignInAgainModel, model,
		`static var unavailable: SubscriptionCancelPage { .failed(String(localized: "Couldn't open the subscription portal. Please try again.")) }`,
		`continuation.resume(returning: SubscriptionCancelPage.of(url: url, errorId: errorId))`,
	)

	view := cancelPageSignInAgainSwift(t, cancelPageSignInAgainView)
	open := cancelPageSignInAgainFunc(t, cancelPageSignInAgainView, view, `private func openCancelPage(_ store: String) {`)
	cancelPageSignInAgainRequire(t, cancelPageSignInAgainView, open,
		`case .failed(let line): snackbarManager.showSnackbar(message: line)`,
	)
	if strings.Contains(open, `"Couldn't open the subscription portal. Please try again."`) {
		t.Errorf("%s: Cancel subscription still reads the portal's line whatever the controller answered", cancelPageSignInAgainView)
	}
}
