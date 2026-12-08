// The per-month equivalent of a StoreKit price is the sdk's rule
// (SdkComputePriceEquivalent: yearly / 12 rounded up at the currency's minor
// unit), and the rule needs that currency's exponent. The App Store
// presentation passed 2 for every currency, so a yen price was rounded up at
// the hundredth of a yen and the yen format then rounded it down: ¥3,700 a
// year read ¥308 a month instead of ¥309 (owner 2026-12-08: "Fix now, through
// the SDK"). It takes the store currency's exponent now, from the platform's
// currency data, as Android does (Currency.defaultFractionDigits). Swift can't
// be compiled here, so this reads the source; PlanPriceMinorUnitTests runs it.
package main

import (
	"os"
	"path/filepath"
	"runtime"
	"strings"
	"testing"
)

func TestStorePricesTakeTheirCurrencysExponent(t *testing.T) {
	_, sourcePath, _, ok := runtime.Caller(0)
	if !ok {
		t.Fatal("cannot locate the Apple source")
	}
	sourceBytes, err := os.ReadFile(filepath.Join(filepath.Dir(sourcePath), "app/network/Shared/Views/PlanPresentation+Store.swift"))
	if err != nil {
		t.Fatal(err)
	}
	source := string(sourceBytes)
	start := strings.Index(source, "SdkComputePriceEquivalent(")
	if start < 0 {
		t.Fatal("PlanPresentation+Store.swift: no SdkComputePriceEquivalent call")
	}
	end := strings.Index(source[start:], ") {")
	call := strings.Join(strings.Fields(source[start:start+end]), "")
	if !strings.HasSuffix(call, ",minorUnitDigits") {
		t.Errorf("PlanPresentation+Store.swift: the equivalent's exponent is not the currency's: %s", call)
	}
	for _, snippet := range []string{
		"let minorUnitDigits = PlanPrice.minorUnitDigits(currencyCode: yearlyPrice.currencyCode)",
		"Decimal(computed.monthlyEquivalentMinor) / pow(Decimal(10), minorUnitDigits)",
		"formatter.currencyCode = currencyCode\n        return max(0, formatter.maximumFractionDigits)",
	} {
		if !strings.Contains(source, snippet) {
			t.Errorf("PlanPresentation+Store.swift: missing %q", snippet)
		}
	}
	if strings.Contains(source, "Decimal(computed.monthlyEquivalentMinor) / 100") {
		t.Error("PlanPresentation+Store.swift: still reads the equivalent in hundredths")
	}
}
