// What a balance code's redeem did (owner 2026-12-08: "Fix now, through the
// SDK"). The redeem sheet ran its own flow: redeem, then on a refusal or a
// lost answer read the redeemed list and match the code with its own
// ASCII-only normalization. It confirmed a data code this network already
// held as a fresh redeem with its bytes, showed "Invalid balance code" for a
// transport failure, and called another network's gift invalid, since it
// classified with no list. The sdk runs the flow now
// (Api.RedeemBalanceCodeAndClassify: the redeem, the list when it did not
// credit, and the rule BalanceCodeRedeemClassificationFor, all pinned by the
// sdk's Go tests), and the sheet draws its outcome. Swift can't be compiled
// here, so this reads the sources; the Swift unit tests
// (BalanceCodeRedeemConfirmationTests) run the view model on the outcomes.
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
func redeemOutcomeCode(t *testing.T, relPath string) string {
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

// The sheet redeems through the sdk and draws its outcome; its own flow is gone.
func TestRedeemSheetDrawsTheSdksOutcome(t *testing.T) {
	model := redeemOutcomeCode(t, "app/network/Shared/Views/RedeemBalanceCodeSheet/RedeemBalanceCodeSheetViewModel.swift")
	for _, snippet := range []string{
		"classification = try await api.redeemBalanceCodeAndClassify(code)",
		"case SdkBalanceCodeRedeemOutcomeRedeemed:",
		"return .success(RedeemedBalanceCode(classification: classification))",
		"case SdkBalanceCodeRedeemOutcomeInvalid:\n                self.redeemState = .invalid",
		"self.notRedeemedMessage = message\n                self.redeemState = .notChecked",
		"SdkIsBalanceCodeFormatValid(code)",
		"case SdkBalanceCodeRedeemOutcomeAlreadyRedeemed:\n                return String(localized: \"This balance code has already been redeemed. If you redeemed it earlier, the data is already on your balance.\")",
		"return String(localized: \"We couldn't reach the server — check your connection. If you were charged, the code may already be applied; check your balance before trying again.\")",
	} {
		if !strings.Contains(model, snippet) {
			t.Errorf("RedeemBalanceCodeSheetViewModel.swift: missing %q", snippet)
		}
	}
	for _, unwanted := range []string{
		// the redeem-then-list sequence and its matching
		"api.redeemBalanceCode(",
		"getRedeemedBalanceCodes",
		"redeemedEarlier",
		"normalizedSecret",
		"SdkClassifyBalanceCodeRedeem",
		"init(listed:",
	} {
		if strings.Contains(model, unwanted) {
			t.Errorf("RedeemBalanceCodeSheetViewModel.swift: still has %q", unwanted)
		}
	}

	sheet := redeemOutcomeCode(t, "app/network/Shared/Views/RedeemBalanceCodeSheet/RedeemBalanceCodeSheet.swift")
	if !strings.Contains(sheet, "if let notRedeemedMessage = viewModel.notRedeemedMessage {") {
		t.Error("RedeemBalanceCodeSheet.swift: the line for a code not redeemed now is not drawn")
	}

	service := redeemOutcomeCode(t, "app/network/Shared/Services/UrApiService/UrApiService.swift")
	for _, snippet := range []string{
		"func redeemBalanceCodeAndClassify(_ code: String) async throws -> SdkBalanceCodeRedeemClassification {",
		"api.redeemBalanceCodeAndClassify(code, callback: callback)",
	} {
		if !strings.Contains(service, snippet) {
			t.Errorf("UrApiService.swift: missing %q", snippet)
		}
	}
	if strings.Contains(service, "api.redeemBalanceCode(") {
		t.Error("UrApiService.swift: still redeems without the sdk's classification")
	}
}

// The sheet's two new lines are in the catalog, translated.
func TestRedeemOutcomeLinesAreInTheCatalog(t *testing.T) {
	catalog := redeemOutcomeCode(t, "app/network/Shared/Resources/Localizable.xcstrings")
	for _, key := range []string{
		`"This balance code has already been redeemed. If you redeemed it earlier, the data is already on your balance." : {`,
		`"We couldn't reach the server — check your connection. If you were charged, the code may already be applied; check your balance before trying again." : {`,
	} {
		if !strings.Contains(catalog, key) {
			t.Errorf("Localizable.xcstrings: missing %s", key)
		}
	}
}

// A code another network redeemed (the sdk's redeemed_elsewhere: in practice
// a gift someone else used) has its own line, in the catalog and translated.
// It read as "already redeemed", whose line says the data is on this
// balance.
func TestRedeemSheetWordsAnotherNetworksCode(t *testing.T) {
	model := redeemOutcomeCode(t, "app/network/Shared/Views/RedeemBalanceCodeSheet/RedeemBalanceCodeSheetViewModel.swift")
	start := strings.Index(model, "case SdkBalanceCodeRedeemOutcomeRedeemedElsewhere:")
	if start < 0 {
		t.Fatal("RedeemBalanceCodeSheetViewModel.swift: another network's code has no line of its own")
	}
	// the case runs to the next case or the default
	body := model[start+len("case "):]
	if end := strings.Index(body, "case "); 0 <= end {
		body = body[:end]
	}
	if end := strings.Index(body, "default:"); 0 <= end {
		body = body[:end]
	}
	if !strings.Contains(body, `return String(localized: "This code has already been redeemed by another account.")`) {
		t.Errorf("RedeemBalanceCodeSheetViewModel.swift: another network's code reads %q", body)
	}

	catalog := redeemOutcomeCode(t, "app/network/Shared/Resources/Localizable.xcstrings")
	key := `"This code has already been redeemed by another account." : {`
	at := strings.Index(catalog, key)
	if at < 0 {
		t.Fatalf("Localizable.xcstrings: missing %s", key)
	}
	// the key's own block ends where its 4-space closing brace is
	block := catalog[at:]
	if end := strings.Index(block, "\n    },"); 0 <= end {
		block = block[:end]
	}
	for _, locale := range []string{`"de" : {`, `"ja" : {`, `"ar" : {`} {
		if !strings.Contains(block, locale) {
			t.Errorf("Localizable.xcstrings: %s has no %s", key, locale)
		}
	}
}
