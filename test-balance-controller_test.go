// The balance poll and its foreground read are the sdk's (owner 2026-12-08:
// every app onto the sdk's SubscriptionBalanceViewController; Apple first).
// The view model ran its own 30 s poll and started it only while the network
// was not Pro (setActive: `if !isPolling && !isPro { startBackgroundPolling() }`),
// so a Pro network never read its balance on a return to the foreground: a
// plan bought or lapsed on the web stayed stale on iOS and macOS until Account
// opened or the app relaunched. Android, Windows, Linux and the sdk's
// controller all read again on the foreground. Now the controller runs for the
// session: its background poll and the rule that stops it, its read on every
// foreground (Pro or not), the reads a screen waits for (RefreshThen) and the
// purchase confirmation; the view model applies what it reads. The sdk's Go
// tests pin the controller (TestForegroundRefetchesForAProNetworkWithBalance,
// TestRefreshThen*, TestPlanPurchaseConfirmation*,
// TestCancelPurchaseConfirmationEndsItWithoutGivingUp). Swift can't be
// compiled here, so this reads the sources; the Swift unit tests
// (PurchaseConfirmationTests) run the view model on a fake controller.
package main

import (
	"os"
	"path/filepath"
	"runtime"
	"strings"
	"testing"
)

// A source file's text, by its path from the repository root, with its line
// comments blanked so prose can't satisfy a check.
func balanceControllerCode(t *testing.T, relPath string) string {
	t.Helper()
	_, sourcePath, _, ok := runtime.Caller(0)
	if !ok {
		t.Fatal("cannot locate the Apple source")
	}
	sourceBytes, err := os.ReadFile(filepath.Join(filepath.Dir(sourcePath), relPath))
	if err != nil {
		t.Fatal(err)
	}
	lines := strings.Split(string(sourceBytes), "\n")
	for i, line := range lines {
		if strings.HasPrefix(strings.TrimSpace(line), "//") {
			lines[i] = ""
		}
	}
	return strings.Join(lines, "\n")
}

// The text from the first startMarker to the first endMarker after it.
func balanceControllerBetween(t *testing.T, source string, startMarker string, endMarker string) string {
	t.Helper()
	fromIndex := strings.Index(source, startMarker)
	if fromIndex < 0 {
		t.Fatalf("missing %q", startMarker)
	}
	toIndex := strings.Index(source[fromIndex:], endMarker)
	if toIndex < 0 {
		t.Fatalf("missing %q after %q", endMarker, startMarker)
	}
	return source[fromIndex : fromIndex+toIndex]
}

const balanceControllerModel = "app/network/Shared/ViewModels/SubscriptionBalanceViewModel.swift"

// The view model's poll is gone; the app's activity goes to the controller,
// whatever the plan.
func TestTheBalancePollIsTheSdkControllers(t *testing.T) {
	model := balanceControllerCode(t, balanceControllerModel)
	for _, unwanted := range []string{
		"startBackgroundPolling",
		"backgroundPollingTimer",
		"Timer.scheduledTimer",
		"isSupporterWithBalance",
		"func updateIsPro(",
		"!isPro",
		"urApiService.fetchSubscriptionBalance(",
		"PurchaseConfirming",
	} {
		if strings.Contains(model, unwanted) {
			t.Errorf("SubscriptionBalanceViewModel.swift: still has %q", unwanted)
		}
	}

	activity := balanceControllerBetween(t, model, "func setActive(_ nextActive: Bool) {", "\n    }\n")
	if !strings.Contains(activity, "balanceController.setForeground(active)") {
		t.Error("setActive does not hand the app's activity to the sdk's controller")
	}
	if strings.Contains(activity, "isPro") {
		t.Error("setActive still decides by the plan whether the balance is read")
	}

	for _, snippet := range []string{
		// the session's poll: paused until active, started with the session
		"balanceController.setForeground(active)\n        balanceController.start()",
		// what it reads is applied, and its failures reach the plan decision
		"balanceController.onBalance = { [weak self] result in\n            self?.applyBalance(result)",
		"balanceController.onFetchFailed = { [weak self] message in\n            self?.balanceFetchFailed(message)",
		"balanceController.onConfirmationStateChanged = { [weak self] state in\n            self?.purchaseConfirmationStateChanged(state)",
		// a screen that waits on a read asks the controller
		"_ = await balanceController.refresh()",
		// the storefront goes with the controller's reads
		"balanceController.setStorefrontCountry(country)",
		// a plan purchase's confirmation, ended without stopping the session poll
		"balanceController.startPlanPurchaseConfirmation()",
		"balanceController.clearPurchaseConfirmation()",
		"balanceController.cancelPurchaseConfirmation()",
	} {
		if !strings.Contains(model, snippet) {
			t.Errorf("SubscriptionBalanceViewModel.swift: missing %q", snippet)
		}
	}

	// the adapter over the sdk's controller
	for _, snippet := range []string{
		"controller.refreshThen(SubscriptionBalanceRefreshCallback { ok in",
		"controller?.setForeground(foreground)",
		"controller?.startPlanPurchaseConfirmation()",
		"controller?.cancelPurchaseConfirmation()",
		"let result = controller?.getSubscriptionBalanceResult()",
	} {
		if !strings.Contains(model, snippet) {
			t.Errorf("SdkSubscriptionBalance: missing %q", snippet)
		}
	}

	main := balanceControllerCode(t, "app/network/Main/MainView.swift")
	if !strings.Contains(main, "balanceController: SdkSubscriptionBalance(api: api),") {
		t.Error("MainView does not give the view model the sdk's controller")
	}
	if strings.Contains(main, "updateIsPro(") {
		t.Error("MainView still switches the balance poll by the plan")
	}
}
