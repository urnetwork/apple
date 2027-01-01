// The welcome offer's App Store purchase carries the network's token wherever
// it can (owner 2026-12-08, "bind via signed-in check"). Apple's offer-code
// redeem sheet takes no appAccountToken, and customers whose code could not be
// used there bought the plain yearly trial in the sheet, which no network was
// credited for. AppStoreSubscriptionManager.redeemOffer now sends a customer
// to the sheet only through WelcomeOfferStorePurchase.forOffer (a code it can
// redeem, and the in-app sheet to redeem it in), and buys the yearly plan
// through purchase(product:), with the token, when it cannot or there is no
// window for the sheet: never the App Store's own redemption page. The sheet's
// call also throws when the customer closes it, so an error buys nothing. Swift
// can't be compiled here, so this reads the source;
// WelcomeOfferStorePurchaseTests runs the decision itself.
// Run: GOWORK=off go test -count=1 test-welcome-offer-token_test.go
package main

import (
	"os"
	"path/filepath"
	"runtime"
	"strings"
	"testing"
)

// The source of AppStoreSubscriptionManager.swift with its comment lines
// blanked, so prose can't satisfy a check.
func welcomeOfferTokenManagerCode(t *testing.T) string {
	t.Helper()
	_, sourcePath, _, ok := runtime.Caller(0)
	if !ok {
		t.Fatal("cannot locate the Apple source")
	}
	sourceBytes, err := os.ReadFile(filepath.Join(filepath.Dir(sourcePath), "app/network/Shared/ViewModels/AppStoreSubscriptionManager.swift"))
	if err != nil {
		t.Fatal(err)
	}
	lines := strings.Split(string(sourceBytes), "\n")
	for i, line := range lines {
		trimmed := strings.TrimSpace(line)
		if strings.HasPrefix(trimmed, "//") || strings.HasPrefix(trimmed, "/*") || strings.HasPrefix(trimmed, "*") {
			lines[i] = ""
		}
	}
	return strings.Join(lines, "\n")
}

// The text from the declaration that starts with `from` to the one that
// starts with `to`.
func welcomeOfferTokenSection(t *testing.T, code string, from string, to string) string {
	t.Helper()
	start := strings.Index(code, from)
	if start < 0 {
		t.Fatalf("AppStoreSubscriptionManager.swift has no %q", from)
	}
	end := strings.Index(code[start:], to)
	if end < 0 {
		t.Fatalf("AppStoreSubscriptionManager.swift has no %q after %q", to, from)
	}
	return code[start : start+end]
}

func TestWelcomeOfferRedeemSheetOnlyWithACodeItCanRedeem(t *testing.T) {
	code := welcomeOfferTokenManagerCode(t)
	decision := welcomeOfferTokenSection(t, code, "enum WelcomeOfferStorePurchase", "#if !DIRECT_DOWNLOAD")
	for _, snippet := range []string{
		"static func forOffer(code: String, redeemSheetAvailable: Bool) -> WelcomeOfferStorePurchase {",
		"let trimmedCode = code.trimmingCharacters(in: .whitespacesAndNewlines)",
		"guard !trimmedCode.isEmpty, redeemSheetAvailable else {\n            return .tokenPurchase\n        }",
		"return .redeemSheet(code: trimmedCode)",
		"if case .success(false) = shown {\n            return .tokenPurchase\n        }\n        return nil\n",
	} {
		if !strings.Contains(decision, snippet) {
			t.Errorf("WelcomeOfferStorePurchase: missing %q", snippet)
		}
	}

	// the tap's route also asks the sdk whether the offer is still unexpired
	// (test-store-purchase-gaps_test.go)
	redeemOffer := welcomeOfferTokenSection(t, code, "func redeemOffer(code: String, expiresAt: Date, yearly: Product?", "func purchase(product: Product")
	for _, snippet := range []string{
		"let route = WelcomeOfferStorePurchase.forOffer(\n            code: code,\n            expiresAt: expiresAt,\n            now: Date(),\n            redeemSheetAvailable: Self.redeemSheetAvailable()\n        )",
		"guard case .redeemSheet(let redeemCode) = route else {\n            await purchaseYearlyWithToken(yearly, onSuccess: onSuccess)\n            return\n        }",
		"redeemSheetShown = .success(try await Self.presentRedeemSheet())",
		"redeemSheetShown = .failure(error)",
		"if WelcomeOfferStorePurchase.afterRedeemSheet(redeemSheetShown) == .tokenPurchase {",
		"ClientEvents.shared.endPurchase(attempt) { $0.fail(\"redeem_sheet\", storeId: \"\") }\n            await purchaseYearlyWithToken(yearly, onSuccess: onSuccess)",
		"try? await purchase(product: yearly, onSuccess: onSuccess)",
		"try await AppStore.presentOfferCodeRedeemSheet(in: scene)",
		"if #available(macOS 15.0, *), let controller = NSApplication.shared.keyWindow?.contentViewController {\n            try await AppStore.presentOfferCodeRedeemSheet(from: controller)",
	} {
		if !strings.Contains(redeemOffer, snippet) {
			t.Errorf("redeemOffer: missing %q", snippet)
		}
	}
}

// Nothing sends the customer to a purchase outside the app's own call: not
// the App Store's redemption page, and not the StoreKit 1 sheet the redeem
// path fell back to without a window scene.
func TestWelcomeOfferNeverLeavesForATokenlessRedemption(t *testing.T) {
	code := welcomeOfferTokenManagerCode(t)
	for _, forbidden := range []string{
		"apps.apple.com/redeem",
		"presentCodeRedemptionSheet(",
		"NSWorkspace.shared.open(",
	} {
		if strings.Contains(code, forbidden) {
			t.Errorf("AppStoreSubscriptionManager.swift still has %q", forbidden)
		}
	}
	purchase := welcomeOfferTokenSection(t, code, "func purchase(product: Product", "private static func isUserCancellation(")
	if !strings.Contains(purchase, "purchaseOptions.insert(.appAccountToken(networkUUID))") {
		t.Error("purchase(product:) no longer carries the network's appAccountToken")
	}
}
