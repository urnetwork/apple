package main

import (
	"os"
	"path/filepath"
	"runtime"
	"strings"
	"testing"
)

// Out of balance, the connect controls are the out-of-data action (Get Pro,
// or on Pro the data packs; SPEC P17, never "Insufficient balance"), on every
// app (owner, 2026-12-08: a clear upgrade action, never a Connect out of
// balance). This app drew the upgrade only on the live contract
// status, which the device clears with the user's Disconnect, so a disconnected
// account out of balance saw an enabled Connect. The sdk decides it now: the
// connect snapshot's main control is the upgrade with nothing connected, out
// of balance (the start gate's latch included) or on the last balance read
// with nothing left, and the snapshot's out of balance keeps it beside a
// connection's Disconnect. Its rules are tested in the sdk. Swift cannot be
// compiled here, so this reads its sources with the comments blanked:
//   - the view model publishes the snapshot's upgrade with its display state,
//     and forgets it with the account;
//   - the connect actions draw it, with no rule of their own;
//   - both connect views hand it down.
// Run: GOWORK=off go test -count=1 test-out-of-balance-upgrade_test.go

func upgradeScanRoot(t *testing.T) string {
	t.Helper()
	_, source, _, ok := runtime.Caller(0)
	if !ok {
		t.Fatal("cannot locate the Apple source")
	}
	return filepath.Dir(source)
}

func upgradeScanRead(t *testing.T, rel string) string {
	t.Helper()
	data, err := os.ReadFile(filepath.Join(upgradeScanRoot(t), rel))
	if err != nil {
		t.Fatal(err)
	}
	return string(data)
}

// Swift with its comments blanked: line comments and (nested) block
// comments, outside string literals. Line breaks are kept.
func upgradeScanCode(source string) string {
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

func upgradeScanSwift(t *testing.T, rel string) string {
	t.Helper()
	return upgradeScanCode(upgradeScanRead(t, filepath.Join("app/network", rel)))
}

// The brace-matched block that opens at the first '{' after marker.
func upgradeScanBlock(t *testing.T, where, source, marker string) string {
	t.Helper()
	at := strings.Index(source, marker)
	if at < 0 {
		t.Fatalf("%s: no %q", where, marker)
	}
	open := strings.Index(source[at:], "{")
	if open < 0 {
		t.Fatalf("%s: no block after %q", where, marker)
	}
	open += at
	depth := 0
	for i := open; i < len(source); i++ {
		switch source[i] {
		case '{':
			depth++
		case '}':
			depth--
			if depth == 0 {
				return source[open : i+1]
			}
		}
	}
	t.Fatalf("%s: the block after %q does not close", where, marker)
	return ""
}

// Each needle occurs in text, each after the one before it.
func upgradeScanInOrder(t *testing.T, where, text string, needles ...string) {
	t.Helper()
	from := 0
	for _, needle := range needles {
		at := strings.Index(text[from:], needle)
		if at < 0 {
			t.Errorf("%s is missing %q (after the needles before it)", where, needle)
			return
		}
		from += at + len(needle)
	}
}

func upgradeScanNone(t *testing.T, where, text string, needles ...string) {
	t.Helper()
	for _, needle := range needles {
		if strings.Contains(text, needle) {
			t.Errorf("%s still has %q", where, needle)
		}
	}
}

func TestOutOfBalanceUpgradeIsTheSnapshots(t *testing.T) {
	model := upgradeScanSwift(t, "Shared/ViewModels/ConnectViewModel.swift")
	upgradeScanInOrder(t, "ConnectViewModel", model,
		"@Published private(set) var outOfBalanceUpgrade: Bool = false")
	read := upgradeScanBlock(t, "ConnectViewModel.readOutOfBalanceUpgrade", model, "private func readOutOfBalanceUpgrade() {")
	upgradeScanInOrder(t, "ConnectViewModel.readOutOfBalanceUpgrade", read,
		"connectViewController?.getSnapshot().map { snapshot in",
		"snapshot.outOfBalance || snapshot.mainControl?.action == SdkConnectMainActionUpgrade",
		"} ?? false",
		"outOfBalanceUpgrade = upgrade")
	upgradeScanInOrder(t, "ConnectViewModel.updateConnectionStatus",
		upgradeScanBlock(t, "updateConnectionStatus", model, "func updateConnectionStatus() {"),
		"readReportedDisplayState()", "readOutOfBalanceUpgrade()")
	upgradeScanInOrder(t, "ConnectViewModel.reset",
		upgradeScanBlock(t, "reset", model, "func reset() {"),
		"self.outOfBalanceUpgrade = false")

	actions := upgradeScanSwift(t, "Main/Connect/ConnectActions/ConnectActions.swift")
	upgradeScanInOrder(t, "ConnectActions", actions,
		"let outOfBalanceUpgrade: Bool",
		"gateActive: outOfBalanceUpgrade,",
		"if actionButtons.upgrade {",
		"text: OutOfDataUpsell.action(isPro: isPro, distribution: BillingDistribution.current).title,",
		"promptMoreDataFlow()")
	upgradeScanNone(t, "ConnectActions", actions,
		"contractStatus?.insufficientBalance", "insufficientBalanceGateActive(", "let contractStatus:",
		"\"Insufficient balance\"")

	for _, view := range []string{"Main/Connect/ConnectView-iOS.swift", "Main/Connect/ConnectView-macOS.swift"} {
		source := upgradeScanSwift(t, view)
		at := strings.Index(source, "ConnectActions(")
		if at < 0 {
			t.Fatalf("%s: no ConnectActions", view)
		}
		upgradeScanInOrder(t, view, source[at:], "outOfBalanceUpgrade: connectViewModel.outOfBalanceUpgrade,")
	}
}
