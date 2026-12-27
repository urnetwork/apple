package main

import (
	"os"
	"path/filepath"
	"runtime"
	"strings"
	"testing"
)

// The verify step shows a translated line chosen by the sdk's kind,
// SdkVerifyRefusalKindForError (owner 2026-12-08), never the server's English:
// a refused code reads "There was a problem authenticating your verification
// code.", the session cap its own line, a code that was not checked why (too
// many tries, could not connect, busy: monitor alert 202, the lines ur.io's
// verify screen uses), any other failure this screen's line. The sign-in words
// rule showed the server's "Invalid code." here, and the text form of the kind
// read a 429, no answer and a 503 all as this screen's line.
// Run: GOWORK=off go test -count=1 test-verify-refusal-kind_test.go

func TestVerifyRefusalIsTheSdksKind(t *testing.T) {
	_, source, _, _ := runtime.Caller(0)
	read := func(rel string) string {
		data, err := os.ReadFile(filepath.Join(filepath.Dir(source), "app/network/Authenticate/CreateNetworkVerify", rel))
		if err != nil {
			t.Fatal(err)
		}
		return string(data)
	}
	model := read("CreateNetworkVerifyViewModel.swift")
	for _, want := range []string{
		`kind: SdkVerifyRefusalKindForError(nil, true, resultError.code, resultError.message)`,
		`?? SdkVerifyRefusalKindForError(error, false, "", "")`,
		"case SdkVerifyRefusalKindCode:\n        return String(localized: \"There was a problem authenticating your verification code.\")",
		"case SdkVerifyRefusalKindTooManyTries:\n        return String(localized: \"Too many tries. Please try again later.\")",
		"case SdkVerifyRefusalKindUnreachable:\n        return String(localized: \"Could not connect. Check your internet connection and try again.\")",
		"case SdkVerifyRefusalKindBusy:\n        return String(localized: \"The service is busy right now. Try again in a moment.\")",
	} {
		if !strings.Contains(model, want) {
			t.Errorf("CreateNetworkVerifyViewModel.swift has no %q", want)
		}
	}
	if strings.Contains(model, "SignInRefusedError(message: resultError.message)") {
		t.Error("CreateNetworkVerifyViewModel.swift still hands the screen the server's words")
	}
	if strings.Contains(model, "SdkVerifyRefusalKindFor(") || strings.Contains(model, "error.localizedDescription, false") {
		t.Error("CreateNetworkVerifyViewModel.swift still reads the verify kind from the error's text")
	}
	// each line the kinds use is in the string catalog
	catalog, err := os.ReadFile(filepath.Join(filepath.Dir(source), "app/network/Shared/Resources/Localizable.xcstrings"))
	if err != nil {
		t.Fatal(err)
	}
	for _, key := range []string{
		"Too many tries. Please try again later.",
		"Could not connect. Check your internet connection and try again.",
		"The service is busy right now. Try again in a moment.",
	} {
		if !strings.Contains(string(catalog), "\n    \""+key+"\" : {") {
			t.Errorf("Localizable.xcstrings has no %q", key)
		}
	}
	if !strings.Contains(read("CreateNetworkVerifyView.swift"), "viewModel.setOtpErrorMessage(verifyFailureText(error))") {
		t.Error("CreateNetworkVerifyView.swift does not show verifyFailureText")
	}
}

// An email or phone added to an account has the same code step, and its sheet
// words a failed verify the same way. It showed one English line for a wrong
// code, too many tries, no answer and a busy server alike, and the service
// handed it the server's words as an NSError, which names no kind. The line of
// any other failure is in the string catalog too.
func TestAddedSignInVerifyIsWordedAsTheVerifyStep(t *testing.T) {
	_, source, _, _ := runtime.Caller(0)
	read := func(rel string) string {
		data, err := os.ReadFile(filepath.Join(filepath.Dir(source), "app/network", rel))
		if err != nil {
			t.Fatal(err)
		}
		return string(data)
	}
	const service = "Shared/Services/UrApiService/UrApiService.swift"
	code := read(service)
	start := strings.Index(code, "func authVerify(_ args: SdkAuthVerifyArgs)")
	if start < 0 {
		t.Fatalf("%s has no authVerify", service)
	}
	verify := code[start:]
	if end := strings.Index(verify[1:], "\n    func "); 0 < end {
		verify = verify[:end+1]
	}
	if !strings.Contains(verify, "kind: SdkVerifyRefusalKindForError(nil, true, resultError.code, resultError.message)") {
		t.Errorf("%s authVerify does not throw the refusal's kind", service)
	}
	if strings.Contains(verify, "NSLocalizedDescriptionKey: resultError.message") {
		t.Errorf("%s authVerify still throws the refusal as an NSError", service)
	}
	const added = "Main/Account/Settings/AddedSignInVerifyModel.swift"
	if !strings.Contains(read(added), "return verifyFailureText(error)") {
		t.Errorf("%s does not word a failed verify with verifyFailureText", added)
	}
	const generic = "Something went wrong. Please try again later."
	const step = "Authenticate/CreateNetworkVerify/CreateNetworkVerifyViewModel.swift"
	if !strings.Contains(read(step), "default:\n        return String(localized: \""+generic+"\")") {
		t.Errorf("%s shows a line outside the string catalog for any other failure", step)
	}
	if !strings.Contains(read("Shared/Resources/Localizable.xcstrings"), "\n    \""+generic+"\" : {") {
		t.Errorf("Localizable.xcstrings has no %q", generic)
	}
}
