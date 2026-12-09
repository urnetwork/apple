// The App Store half of the owner's 2026-12-08 store decisions (factury
// support/pro-uncredited-1208), with the rules in the sdk:
//   - "Yes, credit every paid one": the app shows the welcome offer only while
//     the sdk says it can be redeemed (OnboardingOffer.isRedeemable: active
//     and not past its expiry on this clock), takes it off when it expires,
//     and at the tap opens Apple's offer-code sheet only for a code the sdk
//     still redeems (SdkWelcomeOfferAppleRedeemCode). An offer read active
//     stayed on screen past its expiry, and a tap opened the sheet for a code
//     the welcome offer's rules no longer covered: Apple charged, and the
//     server refused it.
//   - "Give family members Pro" and the paid offer codes: the launch scan's
//     record of reported entitlements is kept per sdk generation
//     (SdkPurchaseReportGeneration), so a family member's copy or an offer
//     code the server answered invalid before is reported once more.
//
// Swift can't be compiled here, so this reads the source with its comment
// lines blanked; WelcomeOfferStorePurchaseTests and PurchaseReporterTests run
// the decisions themselves.
// Run: GOWORK=off go test -count=1 test-store-purchase-gaps_test.go
package main

import (
	"os"
	"path/filepath"
	"runtime"
	"strings"
	"testing"
)

// The source of an app file with its comment lines blanked, so prose can't
// satisfy a check.
func storeGapsCode(t *testing.T, rel string) string {
	t.Helper()
	_, sourcePath, _, ok := runtime.Caller(0)
	if !ok {
		t.Fatal("cannot locate the Apple source")
	}
	sourceBytes, err := os.ReadFile(filepath.Join(filepath.Dir(sourcePath), "app/network", rel))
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
func storeGapsSection(t *testing.T, rel string, code string, from string, to string) string {
	t.Helper()
	start := strings.Index(code, from)
	if start < 0 {
		t.Fatalf("%s has no %q", rel, from)
	}
	end := strings.Index(code[start:], to)
	if end < 0 {
		t.Fatalf("%s has no %q after %q", rel, to, from)
	}
	return code[start : start+end]
}

func TestWelcomeOfferShownOnlyWhileTheSdkRedeemsIt(t *testing.T) {
	rel := "Shared/ViewModels/SubscriptionBalanceViewModel.swift"
	code := storeGapsCode(t, rel)
	applyOffer := storeGapsSection(t, rel, code, "private func applyOffer(_ offer: SdkOnboardingOffer?)", "func issueOnboardingOffer(")
	for _, snippet := range []string{
		"if let offer, offer.isRedeemable() {",
		"let seconds = offer.secondsUntilExpiry() + 1",
		"self?.applyOffer(offer)",
		"offerExpiry?.cancel()",
	} {
		if !strings.Contains(applyOffer, snippet) {
			t.Errorf("applyOffer: missing %q", snippet)
		}
	}
	if strings.Contains(applyOffer, "isActive()") {
		t.Error("applyOffer still decides the offer from the server's state alone (isActive)")
	}
}

func TestWelcomeOfferSheetOnlyForAnOfferTheSdkRedeemsAtTheTap(t *testing.T) {
	rel := "Shared/ViewModels/AppStoreSubscriptionManager.swift"
	code := storeGapsCode(t, rel)
	decision := storeGapsSection(t, rel, code, "enum WelcomeOfferStorePurchase", "#if !DIRECT_DOWNLOAD")
	for _, snippet := range []string{
		"static func forOffer(code: String, expiresAt: Date, now: Date, redeemSheetAvailable: Bool) -> WelcomeOfferStorePurchase {",
		"let redeemableCode = SdkWelcomeOfferAppleRedeemCode(code, unixMillis(expiresAt), unixMillis(now))",
		"return forOffer(code: redeemableCode, redeemSheetAvailable: redeemSheetAvailable)",
	} {
		if !strings.Contains(decision, snippet) {
			t.Errorf("WelcomeOfferStorePurchase: missing %q", snippet)
		}
	}
	redeemOffer := storeGapsSection(t, rel, code, "func redeemOffer(code: String, expiresAt: Date, yearly: Product?", "func purchase(product: Product")
	if !strings.Contains(redeemOffer, "let route = WelcomeOfferStorePurchase.forOffer(\n            code: code,\n            expiresAt: expiresAt,\n            now: Date(),\n            redeemSheetAvailable: Self.redeemSheetAvailable()\n        )") {
		t.Error("redeemOffer does not route the tap through the sdk's decision with the offer's expiry and the clock")
	}

	storeRel := "Shared/Billing/StoreKitSubscriptionStore.swift"
	store := storeGapsCode(t, storeRel)
	if !strings.Contains(store, "await manager.redeemOffer(\n            code: offer.appleOfferCode,\n            expiresAt: offer.expiresAt,") {
		t.Errorf("%s does not pass the shown offer's expiry to the tap's decision", storeRel)
	}
	stubRel := "Shared/Billing/DirectDownloadStoreKitStubs.swift"
	if !strings.Contains(storeGapsCode(t, stubRel), "func redeemOffer(code: String, expiresAt: Date, yearly: Product?, onSuccess: @escaping (() -> Void)) async {") {
		t.Errorf("%s does not match the manager's redeemOffer", stubRel)
	}
}

func TestEntitlementRecordIsKeptPerSdkGeneration(t *testing.T) {
	rel := "Shared/ViewModels/PurchaseReporter.swift"
	code := storeGapsCode(t, rel)
	for _, snippet := range []string{
		"static let reportedEntitlementsKey = PurchaseReporter.reportedEntitlementsRecordKey(generation: SdkPurchaseReportGeneration)",
		"nonisolated static func reportedEntitlementsRecordKey(generation: Int32) -> String {",
		"return generation <= 1 ? key : \"\\(key).generation\\(generation)\"",
		"for generation in Int32(1)..<SdkPurchaseReportGeneration {\n            defaults.removeObject(forKey: Self.reportedEntitlementsRecordKey(generation: generation))",
		"if noSession || (!force && reportedEntitlements.contains(transactionId)) {",
	} {
		if !strings.Contains(code, snippet) {
			t.Errorf("PurchaseReporter: missing %q", snippet)
		}
	}
	if strings.Contains(code, "static let reportedEntitlementsKey = \"ur.reportedEntitlementTransactionIds\"") {
		t.Error("PurchaseReporter keeps one record for every generation: entitlements the server refused before are never reported again")
	}
}
