package main

import (
	"io/fs"
	"os"
	"path/filepath"
	"regexp"
	"runtime"
	"strings"
	"testing"
)

// Every sign-in path chooses its words by the sdk's one rule,
// SdkSignInErrorText (owner, 2026-12-08: "Fix now, through the SDK"): the
// server's words for a refusal, else the screen's generic line, never a call's
// own error. The app applied the rule (SignInRefusalText) on single sign-on
// only. A wrong password showed "There was an error authenticating" in place
// of the server's words, as did a refused verify code, an instant account
// refusal and a refused auth code, and the recovery phrase screen showed the
// call's error as Go wrote it.
//
// Swift cannot be built here, so this reads the sources, with comments and
// the contents of string literals blanked and white space collapsed.
// Run: GOWORK=off go test -count=1 test-sign-in-error-words_test.go

func signInWordsRoot(t *testing.T) string {
	t.Helper()
	_, source, _, ok := runtime.Caller(0)
	if !ok {
		t.Fatal("cannot locate the Apple source")
	}
	return filepath.Dir(source)
}

// The Swift with its comments blanked and the contents of its string literals
// blanked (the quotes are kept), every run of white space one space.
func signInWordsCode(source string) string {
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

func signInWordsRead(t *testing.T, rel string) string {
	t.Helper()
	data, err := os.ReadFile(filepath.Join(signInWordsRoot(t), rel))
	if err != nil {
		t.Fatal(err)
	}
	return signInWordsCode(string(data))
}

// The rule is the sdk's, for a refusal and for a call that failed alike.
func TestSignInErrorWordsAreTheSdks(t *testing.T) {
	const rel = "app/network/Shared/SignInRefusal.swift"
	code := signInWordsRead(t, rel)
	for _, want := range []string{
		`if let refused = error as? SignInRefusedError { words = SdkSignInErrorText("", refused.message) }`,
		`else if case NetworkCreateError.refused(let message) = error { words = SdkSignInErrorText("", message) }`,
		`else { words = SdkSignInErrorText(error.localizedDescription, "") }`,
		`?? SessionLimitReachedError.message(for: error) ?? signInErrorWords(for: error) ?? signInCallFailureText(for: error) ?? generic`,
	} {
		if !strings.Contains(code, want) {
			t.Errorf("%s has no %q", rel, want)
		}
	}
}

// A refusal reaches the screens as SignInRefusedError, carrying the server's
// message, on the password, verify and auth code paths.
func TestSignInRefusalsCarryTheServersMessage(t *testing.T) {
	// the verify step words the sdk's kind instead (test-verify-refusal-kind_test.go)
	for _, rel := range []string{
		"app/network/Authenticate/LoginPassword/LoginPasswordViewModel.swift",
	} {
		code := signInWordsRead(t, rel)
		if !strings.Contains(code, "continuation.resume(throwing: SignInRefusedError(message: resultError.message))") {
			t.Errorf("%s does not throw the refusal as SignInRefusedError", rel)
		}
		if strings.Contains(code, "NSLocalizedDescriptionKey: resultError.message") {
			t.Errorf("%s still throws the refusal as an NSError", rel)
		}
	}
	const service = "app/network/Shared/Services/UrApiService/UrApiService.swift"
	code := signInWordsRead(t, service)
	at := strings.Index(code, "func authCodeLogin(_ args: SdkAuthCodeLoginArgs)")
	if at < 0 {
		t.Fatalf("%s has no authCodeLogin", service)
	}
	codeLogin := code[at:]
	if end := strings.Index(codeLogin[1:], " func "); 0 < end {
		codeLogin = codeLogin[:end+1]
	}
	if !strings.Contains(codeLogin, "continuation.resume(throwing: SignInRefusedError(message: resultError.message))") {
		t.Errorf("%s authCodeLogin does not throw the refusal as SignInRefusedError", service)
	}
}

// Each path's screen shows signInFailureText with its own generic line.
func TestSignInScreensShowTheSdksWords(t *testing.T) {
	cases := []struct {
		rel  string
		want string
	}{
		{
			rel:  "app/network/Authenticate/LoginPassword/LoginPasswordView.swift",
			want: "viewModel.setErrorMessage(signInFailureText(error, generic: snackbarErrorMessage))",
		},
		{
			rel:  "app/network/Authenticate/LoginSeedphrase/LoginSeedphraseView.swift",
			want: `viewModel.errorMessage = signInFailureText(error, generic: "")`,
		},
		{
			rel:  "app/network/Authenticate/CreateNetworkInstant/CreateNetworkInstantViewModel.swift",
			want: `errorMessage = signInFailureText(error, generic: "")`,
		},
		{
			rel:  "app/network/Authenticate/LoginAuthCode/LoginAuthCodeViewModel.swift",
			want: "self.refusalWords = signInErrorWords(for: error)",
		},
		{
			rel:  "app/network/Authenticate/LoginAuthCode/LoginAuthCodeView.swift",
			want: "if viewModel.loginFailed, let words = viewModel.refusalWords { return LocalizedStringKey(words) }",
		},
	}
	for _, c := range cases {
		if code := signInWordsRead(t, c.rel); !strings.Contains(code, c.want) {
			t.Errorf("%s has no %q", c.rel, c.want)
		}
	}
}

// No sign-in screen shows an error's own description: a call's error is Go's
// words.
func TestSignInScreensShowNoErrorDescription(t *testing.T) {
	shown := regexp.MustCompile(`(errorMessage|ErrorMessage\()\s*=?\s*error\.localizedDescription`)
	root := filepath.Join(signInWordsRoot(t), "app/network/Authenticate")
	err := filepath.WalkDir(root, func(path string, entry fs.DirEntry, err error) error {
		if err != nil {
			return err
		}
		if entry.IsDir() || !strings.HasSuffix(path, ".swift") {
			return nil
		}
		data, err := os.ReadFile(path)
		if err != nil {
			return err
		}
		if match := shown.FindString(signInWordsCode(string(data))); match != "" {
			rel, _ := filepath.Rel(signInWordsRoot(t), path)
			t.Errorf("%s shows an error's own description: %s", rel, match)
		}
		return nil
	})
	if err != nil {
		t.Fatal(err)
	}
}

// Support inbox 10236 (monitor alert 229): the api refused a password sign-in
// with its attempt limit, a 429 with Retry-After shared by the email step, the
// password step and the reset, and every sign-in screen showed its generic
// line, since a failed call had no words of its own. A failed call is worded
// by the sdk's kind of its error (SdkSignInFailureKindForError): too many
// tries for a 429, could not connect for no answer, busy for a 503, in the
// verify step's lines, and the reset screen's failed send the same way.
func TestSignInFailureTextReadsTheSdksSignInKind(t *testing.T) {
	const rel = "app/network/Shared/SignInRefusal.swift"
	code := signInWordsRead(t, rel)
	for _, want := range []string{
		`func signInCallFailureText(for error: Error) -> String? { switch SdkSignInFailureKindForError(error) {`,
		`case SdkSignInFailureKindTooManyTries: return String(localized: "`,
		`case SdkSignInFailureKindUnreachable: return String(localized: "`,
		`case SdkSignInFailureKindBusy: return String(localized: "`,
		`?? signInCallFailureText(for: error) ?? generic`,
	} {
		if !strings.Contains(code, want) {
			t.Errorf("%s has no %q", rel, want)
		}
	}
	reset := signInWordsRead(t, "app/network/Authenticate/ResetPassword/ResetPasswordView.swift")
	if !strings.Contains(reset, `viewModel.setErrorMessage(signInCallFailureText(for: error) ?? "`) {
		t.Errorf("the reset screen's failed send is not worded by its kind")
	}
}
