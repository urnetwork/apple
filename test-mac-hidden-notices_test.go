package main

import (
	"os"
	"path/filepath"
	"runtime"
	"strings"
	"testing"
)

// With the Mac's window closed, the out-of-data and too-many-devices notices
// keep following the device (owner, 2026-12-04), so they are posted and taken
// away as on Windows and Linux, and hiding the window still makes no device
// call on the main actor. Swift that cannot be compiled here, so this reads
// its sources.

func hiddenNoticesRead(t *testing.T, rel string) string {
	t.Helper()
	_, source, _, ok := runtime.Caller(0)
	if !ok {
		t.Fatal("cannot locate the Apple source")
	}
	data, err := os.ReadFile(filepath.Join(filepath.Dir(source), rel))
	if err != nil {
		t.Fatal(err)
	}
	return hiddenNoticesCode(string(data))
}

// The code of a Swift source with its comments gone, every run of white space
// one space: a word in a comment is not code.
func hiddenNoticesCode(source string) string {
	var lines []string
	for _, line := range strings.Split(source, "\n") {
		trimmed := strings.TrimSpace(line)
		if strings.HasPrefix(trimmed, "//") || strings.HasPrefix(trimmed, "*") || strings.HasPrefix(trimmed, "/*") {
			continue
		}
		if i := strings.Index(line, " // "); i >= 0 {
			line = line[:i]
		}
		lines = append(lines, line)
	}
	return strings.Join(strings.Fields(strings.Join(lines, "\n")), " ")
}

// The text from `from` to the first `to` after it.
func hiddenNoticesSection(t *testing.T, where, code, from, to string) string {
	t.Helper()
	start := strings.Index(code, from)
	if start < 0 {
		t.Fatalf("%s no longer has %q", where, from)
	}
	end := strings.Index(code[start:], to)
	if end < 0 {
		t.Fatalf("%s: no %q after %q", where, to, from)
	}
	return code[start : start+end+len(to)]
}

// Each part occurs after the one before it.
func hiddenNoticesInOrder(t *testing.T, where, code string, parts ...string) {
	t.Helper()
	from := 0
	for _, part := range parts {
		at := strings.Index(code[from:], part)
		if at < 0 {
			t.Errorf("%s: missing %q, or out of order", where, part)
			return
		}
		from += at + len(part)
	}
}

func TestMacNoticesFollowTheDeviceWithTheWindowClosed(t *testing.T) {
	model := hiddenNoticesRead(t, "app/network/Shared/ViewModels/ConnectViewModel.swift")

	// the suspend path adds them on the Mac, beside the device's other notice
	background := hiddenNoticesSection(t, "ConnectViewModel", model,
		"private func addBackgroundConnectionStateListener() {", "#endif }")
	hiddenNoticesInOrder(t, "addBackgroundConnectionStateListener", background,
		"#if os(macOS)", "addDevicePostQuantumUnavailableListener()", "addBackgroundNoticeListeners()", "#endif")

	// on the command queue: the main actor only hands the listeners over and
	// applies what the reads answered, unless something newer came first
	add := hiddenNoticesSection(t, "ConnectViewModel", model,
		"private func addBackgroundNoticeListeners() {", "self.evaluateClientLimit() } } } }")
	hiddenNoticesInOrder(t, "addBackgroundNoticeListeners", add,
		"let generation = deviceListenerGeneration",
		"let contractRevision = contractStatusRevision",
		"let clientLimitRevision = clientLimitReading.revision",
		"contractListener: makeContractStatusListener(),",
		"clientLimitListener: makeClientLimitStatusListener(),",
		"linkListener: makeDeviceLinkListener()",
		"connectCommandQueue.async { [weak self] in",
		"let listened = work.run()",
		"DispatchQueue.main.async {",
		"guard let self, self.deviceListenerGeneration == generation else {",
		"listened.close()",
		"self.contractListenerSub = listened.contractSub",
		"self.clientLimitListenerSub = listened.clientLimitSub",
		"self.deviceLinkListenerSub = listened.linkSub",
		"self.contractStatusRevision == contractRevision {",
		"self.applyContractStatus(listened.contractStatus)",
		"if self.clientLimitReading.noteRead(listened.clientLimitStatus, at: clientLimitRevision) {",
		"self.evaluateClientLimit()")
	if strings.Contains(add, "device.add(") || strings.Contains(add, "device.get") {
		t.Error("addBackgroundNoticeListeners calls the device on the main actor")
	}

	work := hiddenNoticesSection(t, "ConnectViewModel", model,
		"private struct BackgroundNoticeListenWork: @unchecked Sendable {", "} }")
	hiddenNoticesInOrder(t, "BackgroundNoticeListenWork", work,
		"let contractSub = device.add(contractListener)",
		"let clientLimitSub = device.add(clientLimitListener)",
		"let linkSub = device.add(linkListener)",
		"contractStatus: device.getContractStatus(),",
		"clientLimitStatus: device.getConnected() ? device.getClientLimitStatus() : nil")

	// the next setup, suspend or reset closes them with the window's
	closeListeners := hiddenNoticesSection(t, "ConnectViewModel", model,
		"private func closeListeners() {", "windowStatusListenerSub = nil")
	hiddenNoticesInOrder(t, "closeListeners", closeListeners,
		"deviceListenerGeneration += 1",
		"closeOnCommandQueue([tunnelListenerSub, contractListenerSub, clientLimitListenerSub, deviceLinkListenerSub,")
}
