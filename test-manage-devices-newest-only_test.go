package main

import (
	"os"
	"path/filepath"
	"runtime"
	"strings"
	"testing"
)

// A network with more clients than an app can list has a device list of its
// newest devices alone, without its providers. The sdk says so
// (ManageDevicesSnapshot.NewestDevicesOnly, sdk
// api_list_page_no_extension_test.go), and the screen says it above the rows.
// Swift cannot be built here, so this reads the sources.
// Run: GOWORK=off go test -count=1 test-manage-devices-newest-only_test.go

func manageDevicesNewestOnlyRead(t *testing.T, name string) string {
	t.Helper()
	_, source, _, ok := runtime.Caller(0)
	if !ok {
		t.Fatal("cannot locate the source")
	}
	data, err := os.ReadFile(filepath.Join(filepath.Dir(source), "app/network/Main/Account/ManageDevices", name))
	if err != nil {
		t.Fatal(err)
	}
	return strings.Join(strings.Fields(string(data)), " ")
}

func TestManageDevicesSaysTheNewestDevicesOnly(t *testing.T) {
	if !strings.Contains(manageDevicesNewestOnlyRead(t, "ManageDevicesStore.swift"), "newestDevicesOnly = snapshot.newestDevicesOnly") {
		t.Error("the store does not take the sdk's field")
	}
	screen := manageDevicesNewestOnlyRead(t, "ManageDevicesView.swift")
	line := strings.Index(screen, "if state.newestDevicesOnly { Section { Text(\"You have too many devices and providers to list them all.")
	rows := strings.Index(screen, "ForEach(state.devices)")
	if line < 0 || rows < line {
		t.Errorf("the screen does not say it above the rows (line %d, rows %d)", line, rows)
	}
}
