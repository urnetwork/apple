package main

import (
	"os"
	"path/filepath"
	"regexp"
	"runtime"
	"strings"
	"testing"
)

// The claim dialogs' gas (owner, 2026-12-08: "Fix now, through the SDK"; gas:
// "Hold only if one claim can't be paid"). The sdk decides when a v1 or v2
// claim sheet shows the gas top-up and holds Claim, and what the top-up asks
// for (sdk sn_claim_gas.go, with its tests): SnClaimNeedsGas holds Claim only
// after a claim came back needs_gas or while a known balance is under one
// claim's 0.02 TAO, never on a balance that could not be read, whose claims
// the sdk's preflight decides one at a time; SnClaimGasTopUpTao asks for 0.02
// TAO for each claim still to send.
//
// Apple held Claim while (gasTao ?? 0) < 0.02 x the claimable epochs: a
// balance that could not be read held Claim, and two epochs held it until the
// key held 0.04 TAO, though the sdk sends them one at a time. The Swift cannot
// be compiled here, so these read it, comments dropped, and pin that the view
// model asks the sdk and keeps no reserve of its own.
// Run: GOWORK=off go test -count=1 test-v1-claim-gas_test.go

func v1GasRead(t *testing.T, rel string) string {
	t.Helper()
	_, source, _, ok := runtime.Caller(0)
	if !ok {
		t.Fatal("cannot locate the Apple source")
	}
	data, err := os.ReadFile(filepath.Join(filepath.Dir(source), rel))
	if err != nil {
		t.Fatal(err)
	}
	return v1GasCode(string(data))
}

// The Swift with its comment lines and trailing comments dropped, and its
// whitespace runs made one space, so prose can't satisfy a check.
func v1GasCode(source string) string {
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

const v1GasModel = "app/network/Main/Account/Earnings/EarningsViewModel.swift"

// The view model asks the sdk, with the balance as read, and keeps no reserve
// of its own.
func TestClaimGasViewModelAsksTheSdk(t *testing.T) {
	model := v1GasRead(t, v1GasModel)
	for _, call := range []string{
		"import URnetworkSdk",
		// v1: a claim of the sheet's came back needs_gas, or a known balance
		"var needsGas: Bool { SdkSnClaimNeedsGas(claimNeededGas, gasTao != nil, gasTao ?? 0) }",
		"return SnLedgerClaimFailure.code(of: message) == SnLedgerClaimFailure.needsGasCode",
		"var gasNeededTao: Double { SdkSnClaimGasTopUpTao(Int64(claimableClaims.count)) }",
		// v2
		"var ledgerNeedsGas: Bool { SdkSnClaimNeedsGas(ledgerClaimProgress.values.contains(.needsGas), gasTao != nil, gasTao ?? 0) }",
		"var ledgerGasNeededTao: Double { SdkSnClaimGasTopUpTao(Int64(ledgerClaimableAccounts.count)) }",
	} {
		if !strings.Contains(model, call) {
			t.Errorf("the view model does not ask the sdk: %s", call)
		}
	}
	for _, gone := range []string{"gasTaoPerClaim", "ledgerGasTaoPerClaim"} {
		if strings.Contains(model, gone) {
			t.Errorf("the view model keeps its own reserve, %s", gone)
		}
	}
	// no gas balance compared with a number of the app's own: an unknown
	// balance counted as 0 held Claim
	if match := regexp.MustCompile(`gasTao \?\? 0\) [<>]`).FindString(model); match != "" {
		t.Errorf("the view model compares the gas balance itself: %q", match)
	}
}

// Claim waits while the sdk says the gas key cannot pay for a claim, and the
// sheet shows the sdk's top-up. It waits too while a claim of either kind
// runs, in any window: the gas key sends one claim at a time, and the session
// is app-wide (EarningsSession.isAnyClaiming). And it waits for a claims read
// that started after the last v1 claim ended (owner, 2026-11-12): one from
// before can list the epochs it paid.
func TestV1ClaimWaitsForTheGasTopUp(t *testing.T) {
	model := v1GasRead(t, v1GasModel)
	if !strings.Contains(model, "var claimEnabled: Bool { claimsReadSinceClaim && !claimableClaims.isEmpty && !needsGas && !session.isAnyClaiming }") {
		t.Error("the v1 Claim does not wait for the top-up, for a claim in flight and for a read after the last claim")
	}
	sheet := v1GasRead(t, "app/network/Main/Account/Earnings/ClaimAlphaSheet.swift")
	for _, line := range []string{
		"needsGas: viewModel.needsGas,",
		"gasNeededTao: viewModel.gasNeededTao,",
		"enabled: viewModel.claimEnabled,",
		`Text("Send about \(String(format: "%.4f", gasNeededTao)) TAO to \(gasKey.mirrorSs58) to cover gas.")`,
	} {
		if !strings.Contains(sheet, line) {
			t.Errorf("the v1 sheet does not show the sdk's top-up: %s", line)
		}
	}
	ledger := v1GasRead(t, "app/network/Main/Account/Earnings/ClaimLedgerSheet.swift")
	for _, line := range []string{
		"needsGas: viewModel.ledgerNeedsGas,",
		"gasNeededTao: viewModel.ledgerGasNeededTao,",
		"enabled: viewModel.ledgerClaimEnabled,",
	} {
		if !strings.Contains(ledger, line) {
			t.Errorf("the v2 sheet does not show the sdk's top-up: %s", line)
		}
	}
}
