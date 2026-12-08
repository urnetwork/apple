package main

import (
	"os"
	"path/filepath"
	"runtime"
	"strings"
	"testing"
)

// The verify step shows a translated line chosen by the sdk's kind,
// SdkVerifyRefusalKindFor (owner 2026-12-08), never the server's English: a
// refused code reads "There was a problem authenticating your verification
// code.", the session cap its own line, any other failure this screen's line.
// The sign-in words rule showed the server's "Invalid code." here.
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
		`kind: SdkVerifyRefusalKindFor("", true, resultError.code, resultError.message)`,
		`?? SdkVerifyRefusalKindFor(error.localizedDescription, false, "", "")`,
		"if kind == SdkVerifyRefusalKindCode {",
		`return String(localized: "There was a problem authenticating your verification code.")`,
	} {
		if !strings.Contains(model, want) {
			t.Errorf("CreateNetworkVerifyViewModel.swift has no %q", want)
		}
	}
	if strings.Contains(model, "SignInRefusedError(message: resultError.message)") {
		t.Error("CreateNetworkVerifyViewModel.swift still hands the screen the server's words")
	}
	if !strings.Contains(read("CreateNetworkVerifyView.swift"), "viewModel.setOtpErrorMessage(verifyFailureText(error))") {
		t.Error("CreateNetworkVerifyView.swift does not show verifyFailureText")
	}
}
