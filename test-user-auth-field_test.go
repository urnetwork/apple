package main

import (
	"io/fs"
	"os"
	"path/filepath"
	"runtime"
	"strings"
	"testing"
)

// The login's email or phone field reads the sdk's one rule,
// SdkClassifyUserAuth, on every app (owner, 2026-12-08: "Fix now, through
// the SDK"). The app kept its own rule in ValidationUtils: an email regex
// that needs a top-level domain of 2 letters or more, and a phone regex
// beside the sdk's IsInvalidUserAuthPhone. Android, Windows and Linux each
// kept another.
//
// Swift cannot be built here, so this reads the sources, with comments and
// the contents of string literals blanked and white space collapsed.
// Run: GOWORK=off go test -count=1 test-user-auth-field_test.go

func userAuthFieldRoot(t *testing.T) string {
	t.Helper()
	_, source, _, ok := runtime.Caller(0)
	if !ok {
		t.Fatal("cannot locate the Apple source")
	}
	return filepath.Dir(source)
}

// The Swift with its comments blanked and the contents of its string literals
// blanked (the quotes are kept), every run of white space one space.
func userAuthFieldCode(source string) string {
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
			if c == '\\' && i+1 < len(source) {
				i++
			} else if c == '"' || c == '\n' {
				inString = false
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

func userAuthFieldRead(t *testing.T, rel string) string {
	t.Helper()
	data, err := os.ReadFile(filepath.Join(userAuthFieldRoot(t), rel))
	if err != nil {
		t.Fatal(err)
	}
	return userAuthFieldCode(string(data))
}

// The app's Swift, by path from the repo root.
func userAuthFieldSources(t *testing.T) map[string]string {
	t.Helper()
	root := userAuthFieldRoot(t)
	sources := map[string]string{}
	err := filepath.WalkDir(filepath.Join(root, "app"), func(path string, entry fs.DirEntry, err error) error {
		if err != nil {
			return err
		}
		if entry.IsDir() {
			if entry.Name() == "build" {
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
		rel, err := filepath.Rel(root, path)
		if err != nil {
			return err
		}
		sources[filepath.ToSlash(rel)] = userAuthFieldCode(string(data))
		return nil
	})
	if err != nil {
		t.Fatal(err)
	}
	if len(sources) < 100 {
		t.Fatalf("read %d Swift sources, expected the whole app", len(sources))
	}
	return sources
}

// The app keeps no email or phone rule of its own.
func TestUserAuthFieldNoAppRule(t *testing.T) {
	if _, err := os.Stat(filepath.Join(userAuthFieldRoot(t), "app/network/Shared/Utilities/ValidationUtils.swift")); err == nil {
		t.Errorf("app/network/Shared/Utilities/ValidationUtils.swift still holds the app's own email and phone rule")
	}
	for rel, code := range userAuthFieldSources(t) {
		for _, own := range []string{"ValidationUtils", "isValidEmail", "isValidPhone", "isValidUserAuth", "isInvalidPhone", "SdkIsInvalidUserAuthPhone", "SdkIsValidUserAuthPhone"} {
			if strings.Contains(code, own) {
				t.Errorf("%s still has %q", rel, own)
			}
		}
	}
}

// The field reads SdkClassifyUserAuth as it changes; Get started is enabled by
// its canContinue, and shows the format message instead of sending when it
// says so.
func TestUserAuthFieldReadsSdkClassification(t *testing.T) {
	const viewModel = "app/network/Authenticate/LoginInitial/LoginInitialViewModel.swift"
	code := userAuthFieldRead(t, viewModel)
	for _, want := range []string{
		`@Published var userAuth: String = "" { didSet { let classification = SdkClassifyUserAuth(userAuth) canContinue = classification?.canContinue ?? false continueShowsPhoneFormat = classification?.continueShowsPhoneFormat ?? false`,
		`if !canContinue || continueShowsPhoneFormat { return .failure(`,
	} {
		if !strings.Contains(code, want) {
			t.Errorf("%s has no %q", viewModel, want)
		}
	}

	const view = "app/network/Authenticate/LoginInitial/LoginInitialView.swift"
	code = userAuthFieldRead(t, view)
	for _, want := range []string{
		"canContinue: viewModel.canContinue,",
		"enabled: canContinue && !isLoginActionInFlight,",
		"if viewModel.continueShowsPhoneFormat { viewModel.setLoginErrorMessage(String(localized:",
	} {
		if !strings.Contains(code, want) {
			t.Errorf("%s has no %q", view, want)
		}
	}
}

// "You've got mail" or "Check your phone" reads the same rule.
func TestUserAuthFieldIsEmailReadsSdk(t *testing.T) {
	const rel = "app/network/Shared/Extensions/String.swift"
	code := userAuthFieldRead(t, rel)
	if !strings.Contains(code, "func isEmail() -> Bool { return SdkClassifyUserAuth(self)?.kind == SdkUserAuthKindEmail }") {
		t.Errorf("%s isEmail does not read SdkClassifyUserAuth", rel)
	}
	if !strings.Contains(code, "import URnetworkSdk") {
		t.Errorf("%s does not import URnetworkSdk", rel)
	}
}
