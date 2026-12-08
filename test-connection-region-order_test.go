package main

import (
	"os"
	"path/filepath"
	"runtime"
	"strings"
	"testing"
)

// The connection region picker's order is the sdk's (ConnectionRegionOrder:
// Other / Undisclosed first, then the regions by their names in the app's
// language, collated for it; sdk connection_region_order_test.go). Each app
// sorted its rows itself, with a different compare each (owner 2026-12-08:
// "Fix now, through the SDK"). Swift that cannot be compiled here, so this
// reads the source.
// Run: GOWORK=off go test -count=1 test-connection-region-order_test.go

func TestConnectionRegionRowsAreInTheSdksOrder(t *testing.T) {
	_, source, _, ok := runtime.Caller(0)
	if !ok {
		t.Fatal("cannot locate the Apple source")
	}
	data, err := os.ReadFile(filepath.Join(filepath.Dir(source), "app/network/Shared/ViewModels/ConnectionRegionStore.swift"))
	if err != nil {
		t.Fatal(err)
	}
	var lines []string
	for _, line := range strings.Split(string(data), "\n") {
		trimmed := strings.TrimSpace(line)
		if strings.HasPrefix(trimmed, "//") || strings.HasPrefix(trimmed, "*") || strings.HasPrefix(trimmed, "/*") {
			continue
		}
		lines = append(lines, line)
	}
	code := strings.Join(strings.Fields(strings.Join(lines, "\n")), " ")
	start := strings.Index(code, "func connectionRegionOptions(")
	if start < 0 {
		t.Fatal("ConnectionRegionStore.swift no longer has connectionRegionOptions")
	}
	end := strings.Index(code[start:], "struct ConnectionRegionResolvers")
	if end < 0 {
		t.Fatal("ConnectionRegionStore.swift: no ConnectionRegionResolvers after connectionRegionOptions")
	}
	options := code[start : start+end]
	if !strings.Contains(options, "SdkConnectionRegionOrder(sdkCodes, sdkNames, language)") {
		t.Error("the picker rows no longer take the sdk's order")
	}
	for _, copy := range []string{".sorted", "localizedCompare"} {
		if strings.Contains(options, copy) {
			t.Errorf("the picker rows still sort themselves (%s): the order is the sdk's", copy)
		}
	}
}
