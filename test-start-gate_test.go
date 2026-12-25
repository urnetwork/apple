package main

import (
	"os"
	"path/filepath"
	"runtime"
	"strings"
	"testing"
)

// The start-connect gate is the sdk's (connect_start_gate.go; owner,
// 2026-12-08: "Fix now, through the SDK"). This app read the live contract
// status, which the device clears with every destination change, the user's
// Disconnect included, so after a held, out-of-balance session was
// disconnected the next Connect started a tunnel that was held again; and a
// provider picked while held and connected was switched to (an "already
// connected" attempt was never refused), where the owner's rule is that it is
// a new connect, blocked with the upgrade prompt and the connection left as
// it is. The sdk now latches out of balance and decides every gesture (its
// tests pin the rules). Swift cannot be compiled here, so this reads its
// sources with the comments blanked:
//   - every connect entry point asks the sdk's gate, connected or not, and
//     decides nothing itself; Shortcuts and Siri ask it too;
//   - the app tells the gate what it reads, on each contract status, plan or
//     poll change and balance reading;
//   - a restore of a connection the app itself dropped is no gesture, and
//     skips it;
//   - no copy of the gate's decision, freshness, read or wait is left. The
//     widget extension, which runs without the SDK, keeps a stand-in.
// Run: GOWORK=off go test -count=1 test-start-gate_test.go

func startGateRoot(t *testing.T) string {
	t.Helper()
	_, source, _, ok := runtime.Caller(0)
	if !ok {
		t.Fatal("cannot locate the Apple source")
	}
	return filepath.Dir(source)
}

func startGateRead(t *testing.T, rel string) string {
	t.Helper()
	data, err := os.ReadFile(filepath.Join(startGateRoot(t), rel))
	if err != nil {
		t.Fatal(err)
	}
	return string(data)
}

// Swift with its comments blanked: line comments and (nested) block
// comments, outside string literals. Line breaks are kept.
func startGateCode(source string) string {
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

func startGateSwift(t *testing.T, rel string) string {
	t.Helper()
	return startGateCode(startGateRead(t, filepath.Join("app/network", rel)))
}

// The brace-matched block that opens at the first '{' after marker.
func startGateBlock(t *testing.T, where, source, marker string) string {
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
func startGateInOrder(t *testing.T, where, text string, needles ...string) {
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

func startGateNone(t *testing.T, where, text string, needles ...string) {
	t.Helper()
	for _, needle := range needles {
		if strings.Contains(text, needle) {
			t.Errorf("%s still has %q", where, needle)
		}
	}
}

// The view model asks the sdk's gate for every connect entry point, whether
// or not a connection is requested, and acts on its answer.
func TestStartGateEveryEntryPointAsksTheSdk(t *testing.T) {
	model := startGateSwift(t, "Shared/ViewModels/ConnectViewModel.swift")
	admit := startGateBlock(t, "ConnectViewModel.admitConnect", model, "private func admitConnect(")
	startGateInOrder(t, "ConnectViewModel.admitConnect", admit,
		"if startConnectTask != nil {",
		"guard let gate = startGate() else {",
		"feedStartGate(gate)",
		"let admission = gate.admitConnect(gesture) { answered in",
		"answer.resume(answered)",
		"case StartGateValues.admitted:", "apply(true)",
		"case StartGateValues.blocked:", "apply(false)",
		"startConnectTask = Task { @MainActor [weak self] in",
		"let answered = await answer.value()")
	startGateNone(t, "ConnectViewModel.admitConnect", admit,
		"insufficientBalance", "loadCachedBalance", "connectAttempt", "alreadyConnected", "isPro")
	for marker, gesture := range map[string]string{
		"func connect(_ provider: SdkConnectLocation) {": "admitConnect(gesture: StartGateValues.gestureLocation, target: provider)",
		"func connect() {": "admitConnect(gesture: StartGateValues.gestureConnectButton, target: selectedProvider)",
		"func connect(onUpgrade: @escaping () -> Void) {": "admitConnect(gesture: StartGateValues.gestureTray, target: selectedProvider, onUpgrade: onUpgrade)",
		"func connectBestAvailable() {":                   "admitConnect(gesture: StartGateValues.gestureLocation, target: nil)",
	} {
		startGateInOrder(t, marker, startGateBlock(t, marker, model, marker), gesture)
	}
	// a disconnect or a sign out ends a start that waits, in the sdk too
	startGateInOrder(t, "ConnectViewModel.cancelStartConnect",
		startGateBlock(t, "cancelStartConnect", model, "private func cancelStartConnect() {"),
		"startConnectTask?.cancel()", "startGate()?.cancelStartWait()")
	// the gate is the device's network space's
	startGateInOrder(t, "ConnectViewModel.startGate", model,
		"lazy var startGate: () -> StartGate? = { [weak self] in",
		"self?.device?.getNetworkSpace()?.getConnectStartGate()",
		"return SdkStartGate(gate)")
	startGateInOrder(t, "SdkStartGate", model,
		"final class SdkStartGate: StartGate {",
		"gate.admitConnect(gesture, callback: StartGateAnswerCallback(onAnswer))",
		"gate.cancelStartWait()",
		"gate.setContractInsufficientBalance(insufficientBalance)",
		"gate.setAccountPro(pro)",
		"gate.setConfirmingPurchase(confirmingPurchase)",
		"gate.setAccountBalance(")

	intent := startGateSwift(t, "Shared/Intents/ConnectIntent.swift")
	startGateInOrder(t, "ConnectIntent", intent,
		"let admission = await Self.admit(device: device)",
		"if admission == StartGateValues.blocked {",
		"connectViewController.connect(location)")
	// the traffic is held while the gate reads (owner 2026-12-18): the hold is
	// told of the wait before it, and of the answer after it
	startGateInOrder(t, "ConnectIntent.admit", startGateBlock(t, "ConnectIntent.admit", intent, "private static func admit("),
		"device.getNetworkSpace()?.getConnectStartGate()",
		"gate.setContractInsufficientBalance(",
		"SdkStartGate(gate).admitConnect(StartGateValues.gestureTray)",
		"await hold(.waiting)",
		"let answered = await answer.value()",
		"await hold(.answered(admitted: answered == StartGateValues.admitted))",
		"return answered")
}

// The app tells the gate what it reads; a restore of a connection the app
// dropped is no gesture.
func TestStartGateTheAppFeedsIt(t *testing.T) {
	model := startGateSwift(t, "Shared/ViewModels/ConnectViewModel.swift")
	feed := startGateBlock(t, "ConnectViewModel.feedStartGate", model, "private func feedStartGate(")
	startGateInOrder(t, "ConnectViewModel.feedStartGate", feed,
		"gate.tell(",
		"insufficientBalance: contractStatus?.insufficientBalance == true,",
		"pro: insufficientBalancePlan == .supporter,",
		"confirmingPurchase: insufficientBalancePolling,",
		"balance: loadCachedBalance(),")
	startGateInOrder(t, "applyContractStatus", startGateBlock(t, "applyContractStatus", model, "private func applyContractStatus("),
		"self.contractStatus = status", "feedStartGate()", "evaluateInsufficientBalance()")
	startGateInOrder(t, "updateInsufficientBalanceGuards", startGateBlock(t, "updateInsufficientBalanceGuards", model, "func updateInsufficientBalanceGuards("),
		"insufficientBalancePolling = isPollingSubscriptionBalance", "feedStartGate()")
	startGateInOrder(t, "balanceReadingChanged", startGateBlock(t, "balanceReadingChanged", model, "func balanceReadingChanged() {"),
		"feedStartGate()", "evaluateBalanceRecovery()")
	restore := startGateBlock(t, "restoreConnect", model, "func restoreConnect(onDevice device: SdkDeviceRemote?) {")
	startGateInOrder(t, "restoreConnect", restore, "!signingOut", "connectSelected()")
	startGateNone(t, "restoreConnect", restore, "admitConnect(")
}

// No copy of the gate is left in the app: its decision, its freshness, its
// read and the guards it decided on. The widget extension's stand-in stays,
// as it runs without the SDK.
func TestStartGateNoAppCopyRemains(t *testing.T) {
	policy := startGateSwift(t, "Shared/ViewModels/InsufficientBalancePolicy.swift")
	startGateNone(t, "InsufficientBalancePolicy.swift", policy,
		"struct StartConnectGuards", "func startConnectDecision(", "func immediateStartConnectDecision(",
		"func resolveStartConnect(", "startConnectBalanceMaxAge", "startConnectBalanceFetchTimeout",
		"func freshStartConnectBalance(", "func accountBalanceExhausted(")
	startGateInOrder(t, "the widget's stand-in", policy, "func quickConnectDecision(")
	root := filepath.Join(startGateRoot(t), "app")
	scanned := 0
	err := filepath.Walk(root, func(path string, info os.FileInfo, err error) error {
		if err != nil || info.IsDir() || !strings.HasSuffix(path, ".swift") {
			return err
		}
		scanned++
		data, err := os.ReadFile(path)
		if err != nil {
			return err
		}
		code := startGateCode(string(data))
		rel, _ := filepath.Rel(root, path)
		startGateNone(t, rel, code, "StartConnectBalanceFetch", "resolveStartConnect(", "immediateStartConnectDecision(",
			"startConnectDecision(", "StartConnectGuards(", "fetchBalance")
		return nil
	})
	if err != nil {
		t.Fatal(err)
	}
	if scanned < 100 {
		t.Errorf("scanned %d Swift files; the tree moved", scanned)
	}
}
