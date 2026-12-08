package main

import (
	"os"
	"path/filepath"
	"runtime"
	"strings"
	"testing"
)

// "Connecting this device…" after a removal added this device again is the
// sdk's, timed (owner, 2026-12-08: "Fix now, through the SDK"):
// ManageDevicesSnapshot.ConnectingThisDevice is set with each add retry and
// cleared 10 s later, one rule for every app (sdk
// manage_devices_connecting_test.go). This store timed it itself from the
// snapshot's AddRetryCount, and Windows and Linux showed it until the sheet
// closed. Swift cannot be built here, so this reads the sources with their
// comments and the contents of their strings blanked:
//   - the state copies the snapshot's connectingThisDevice, and the store's
//     connecting is that;
//   - the store keeps no timer and no add retry comparison of its own;
//   - the screen draws the store's connecting.
// Run: GOWORK=off go test -count=1 test-manage-devices-connecting_test.go

func manageDevicesConnectingRead(t *testing.T, rel string) string {
	t.Helper()
	_, source, _, ok := runtime.Caller(0)
	if !ok {
		t.Fatal("cannot locate the Apple source")
	}
	data, err := os.ReadFile(filepath.Join(filepath.Dir(source), "app/network", rel))
	if err != nil {
		t.Fatal(err)
	}
	return strings.Join(strings.Fields(manageDevicesConnectingCode(string(data))), " ")
}

// Swift with its comments blanked, line and (nested) block, and the contents
// of its string literals blanked, the quotes kept.
func manageDevicesConnectingCode(source string) string {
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
			if strings.HasPrefix(source[i:], "/*") {
				blockDepth++
				i++
			} else if strings.HasPrefix(source[i:], "*/") {
				blockDepth--
				i++
			} else if c == '\n' {
				code.WriteByte(c)
			}
		case inString:
			if c == '\\' && i+1 < len(source) {
				code.WriteString("  ")
				i++
			} else if c == '"' || c == '\n' {
				inString = false
				code.WriteByte(c)
			} else {
				code.WriteByte(' ')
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
	return code.String()
}

func TestManageDevicesConnectingIsTheSdks(t *testing.T) {
	store := manageDevicesConnectingRead(t, "Main/Account/ManageDevices/ManageDevicesStore.swift")
	for _, want := range []string{
		"connectingThisDevice = snapshot.connectingThisDevice",
		"var connecting: Bool { state.connectingThisDevice }",
	} {
		if !strings.Contains(store, want) {
			t.Errorf("the store does not draw the sdk's connecting (%s)", want)
		}
	}
	// its own clock: a 10 s work item started when the add retry count rose
	for _, own := range []string{
		"DispatchWorkItem",
		"asyncAfter",
		"addRetryCount",
		"showConnecting",
		"connecting = true",
	} {
		if strings.Contains(store, own) {
			t.Errorf("the store times the connecting line itself (%s)", own)
		}
	}
	view := manageDevicesConnectingRead(t, "Main/Account/ManageDevices/ManageDevicesView.swift")
	if !strings.Contains(view, "if store.connecting {") {
		t.Error("the screen no longer draws the store's connecting")
	}
}
