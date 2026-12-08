// The usage bar's used data is the sdk's rule (SdkUsedBalanceByteCount,
// never below 0; owner 2026-12-08: "Fix now, through the SDK"). The view
// model subtracted on its own, and the server samples the start, available
// and pending counts on their own, so the raw difference could go negative
// and print "-N B" (Windows Account showed it). Swift can't be compiled here,
// so this reads the source.
package main

import (
	"os"
	"path/filepath"
	"runtime"
	"strings"
	"testing"
)

func TestUsedBytesAreTheSdksRule(t *testing.T) {
	_, sourcePath, _, ok := runtime.Caller(0)
	if !ok {
		t.Fatal("cannot locate the Apple source")
	}
	sourceBytes, err := os.ReadFile(filepath.Join(filepath.Dir(sourcePath), "app/network/Shared/ViewModels/SubscriptionBalanceViewModel.swift"))
	if err != nil {
		t.Fatal(err)
	}
	source := string(sourceBytes)
	if !strings.Contains(source, "self.usedBalanceByteCount = Int(SdkUsedBalanceByteCount(result))") {
		t.Error("SubscriptionBalanceViewModel.swift: the used data is not the sdk's SdkUsedBalanceByteCount")
	}
	if strings.Contains(source, "Int(result.startBalanceByteCount) - self.availableByteCount") {
		t.Error("SubscriptionBalanceViewModel.swift: still subtracts the used data on its own")
	}
}
