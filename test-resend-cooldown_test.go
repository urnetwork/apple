package main

import (
	"os"
	"path/filepath"
	"runtime"
	"strings"
	"testing"
)

// Resend stays off for the sdk's hold after a code was sent again, the same on
// every app (owner 2026-12-08): SdkDefaultVerifyResendSettings, 15 s. Android
// held it 30 s.
// Run: GOWORK=off go test -count=1 test-resend-cooldown_test.go

func TestResendHoldIsTheSdks(t *testing.T) {
	_, source, _, _ := runtime.Caller(0)
	data, err := os.ReadFile(filepath.Join(filepath.Dir(source), "app/network/Authenticate/CreateNetworkVerify/CreateNetworkVerifyViewModel.swift"))
	if err != nil {
		t.Fatal(err)
	}
	code := string(data)
	if !strings.Contains(code, "let delay = Int((SdkDefaultVerifyResendSettings()?.resendHoldMillis ?? 0) / 1000)") {
		t.Error("CreateNetworkVerifyViewModel.swift does not hold Resend for the sdk's time")
	}
	if strings.Contains(code, "let delay = 15") {
		t.Error("CreateNetworkVerifyViewModel.swift still holds Resend its own 15 s")
	}
}
