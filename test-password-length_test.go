package main

import (
	"os"
	"path/filepath"
	"runtime"
	"strings"
	"testing"
)

// A new password's length is the sdk's one rule, SdkPasswordLongEnough: 12
// characters counted as Unicode code points (owner 2026-12-08). The app
// counted grapheme clusters (password.count >= 12), the desktop apps UTF-8
// bytes, Android UTF-16 units.
// Run: GOWORK=off go test -count=1 test-password-length_test.go

func TestPasswordLengthIsTheSdks(t *testing.T) {
	_, source, _, _ := runtime.Caller(0)
	for _, rel := range []string{
		"app/network/Authenticate/CreateNetwork/CreateNetworkViewModel.swift",
		"app/network/Main/Account/Settings/AddAuthSheet.swift",
	} {
		data, err := os.ReadFile(filepath.Join(filepath.Dir(source), rel))
		if err != nil {
			t.Fatal(err)
		}
		code := string(data)
		if !strings.Contains(code, "SdkPasswordLongEnough(password)") {
			t.Errorf("%s does not check the password with SdkPasswordLongEnough", rel)
		}
		if strings.Contains(code, "password.count >=") || strings.Contains(code, "minPasswordLength") {
			t.Errorf("%s still counts the password itself", rel)
		}
	}
}
