package main

import (
	"os"
	"path/filepath"
	"runtime"
	"strings"
	"testing"
)

// Work the app and its packet tunnel repeat though nothing changed (owner,
// 2026-12-18: "look for similar and adjacent issues on all apps"). The
// extension is killed at 50 MB, within half a second of a start, so what it
// is asked while a connection forms matters most. Swift cannot be compiled
// here, so this reads its sources with the comments blanked; the XCTests
// named with each test run the behavior on a Mac.
// Run: GOWORK=off go test -count=1 test-change-storms_test.go

func changeStormsCode(t *testing.T, rel string) string {
	t.Helper()
	_, source, _, ok := runtime.Caller(0)
	if !ok {
		t.Fatal("cannot locate the Apple source")
	}
	data, err := os.ReadFile(filepath.Join(filepath.Dir(source), "app", rel))
	if err != nil {
		t.Fatal(err)
	}
	return changeStormsBlankComments(string(data))
}

// Swift with its line and (nested) block comments blanked, outside string
// literals. Line breaks are kept.
func changeStormsBlankComments(source string) string {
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
		case blockDepth > 0:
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
			code.WriteByte(c)
			if c == '\\' && i+1 < len(source) {
				code.WriteByte(source[i+1])
				i++
			} else if c == '"' || c == '\n' {
				inString = false
			}
		case strings.HasPrefix(source[i:], "//"):
			inLineComment = true
			i++
		case strings.HasPrefix(source[i:], "/*"):
			blockDepth = 1
			i++
		default:
			inString = c == '"'
			code.WriteByte(c)
		}
	}
	return code.String()
}

// The brace-matched block that opens at the first '{' at or after marker.
func changeStormsBlock(t *testing.T, where, code, marker string) string {
	t.Helper()
	at := strings.Index(code, marker)
	if at < 0 {
		t.Fatalf("%s: no %q", where, marker)
	}
	open := strings.Index(code[at:], "{")
	if open < 0 {
		t.Fatalf("%s: no block after %q", where, marker)
	}
	open += at
	depth := 0
	for i := open; i < len(code); i++ {
		switch code[i] {
		case '{':
			depth++
		case '}':
			depth--
			if depth == 0 {
				return code[open : i+1]
			}
		}
	}
	t.Fatalf("%s: the block after %q does not close", where, marker)
	return ""
}

// Each needle occurs in code, each after the one before it.
func changeStormsInOrder(t *testing.T, where, code string, needles ...string) {
	t.Helper()
	from := 0
	for _, needle := range needles {
		at := strings.Index(code[from:], needle)
		if at < 0 {
			t.Errorf("%s is missing %q (after the needles before it)", where, needle)
			return
		}
		from += at + len(needle)
	}
}

func changeStormsNone(t *testing.T, where, code string, needles ...string) {
	t.Helper()
	for _, needle := range needles {
		if strings.Contains(code, needle) {
			t.Errorf("%s has %q", where, needle)
		}
	}
}

// The check of the tunnel 1 second after an rpc session comes up fails while
// no provider is found, and forces a reconcile, which adopts the running
// tunnel. The adoption asked the sdk to sync, which closes a live session and
// dials again (sdk TestDeviceRemoteConnectGridKeptAcrossRpcReconnect); the new
// session was checked 1 second later, and so on, so the extension served a new
// session about once a second until its first provider.
// VPNReconciliationSupportTests.adoptingTheTunnelKeepsALiveRpcSession runs the
// rule.
func TestAdoptingTheTunnelKeepsALiveRpcSession(t *testing.T) {
	const rel = "network/Shared/ViewModels/VPNManager.swift"
	manager := changeStormsCode(t, rel)
	adopt := changeStormsBlock(t, rel, manager, "private func adoptRunningTunnel(")
	if count := strings.Count(adopt, "device.sync()"); count != 1 {
		t.Errorf("%s syncs in %d places as it adopts a tunnel, not one", rel, count)
	}
	const condition = "if vpnAdoptionNeedsRpcSync("
	if !strings.Contains(adopt, condition) {
		t.Fatalf("%s syncs each time it adopts a tunnel, a live session too", rel)
	}
	changeStormsInOrder(t, rel, adopt, condition,
		"rpcConnected: device.getConnected(),",
		"sessionReplaced: sessionReplaced,",
		"sessionPredatesActivation: self.rpcSessionPredatesActivation")
	changeStormsInOrder(t, rel+"'s sync", changeStormsBlock(t, rel, adopt, condition),
		"self.rpcSessionPredatesActivation = false", "device.sync()")
	// a session from before the app came back to the front is made again,
	// once; a new one is not
	changeStormsInOrder(t, rel, changeStormsBlock(t, rel, manager, "func applicationDidBecomeActive() {"),
		"rpcSessionPredatesActivation = true", "vpnForegroundRetryAction(")
	session := changeStormsBlock(t, rel, manager, "private func applyRpcSession(")
	changeStormsInOrder(t, rel, changeStormsBlock(t, rel, session, "if remoteConnected {"),
		"self.rpcSessionPredatesActivation = false", "self.scheduleLiveHealthAudit(")

	const ruleRel = "network/Shared/ViewModels/VPNReconciliationSupport.swift"
	changeStormsInOrder(t, ruleRel,
		changeStormsBlock(t, ruleRel, changeStormsCode(t, ruleRel), "func vpnAdoptionNeedsRpcSync("),
		"!rpcConnected || sessionReplaced || sessionPredatesActivation")
}

// The health check after a start read five values over the rpc every 250 ms,
// while the window formed and for as long as no provider was found.
// VPNReconciliationSupportTests.theHealthCheck... run the delay.
func TestHealthCheckReadsTheExtensionApart(t *testing.T) {
	const rel = "network/Shared/ViewModels/VPNManager.swift"
	check := changeStormsBlock(t, rel, changeStormsCode(t, rel), "private func waitForRecoverableTunnelHealth(")
	changeStormsInOrder(t, rel, check,
		"let pollDelay = vpnHealthPollDelay(",
		"rpcConnected: snapshot.rpcConnected,",
		"deadline: nextDeadline,",
		"deadline: .now() + pollDelay")
	changeStormsNone(t, rel+"'s health check", check, "healthPollInterval")
}
