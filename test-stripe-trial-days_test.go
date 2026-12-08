// The free trial the direct-download build's plan cards promise (owner
// 2026-12-08: "Fix now, through the SDK"). GET /subscription/stripe/prices
// carried no trial, so the Stripe presentation passed trialDays nil: the
// yearly card promised no trial and the terms said "billed today", while
// Checkout and the payment sheet start the yearly subscription with a 14-day
// trial. The server now states the trial in the prices (yearly_trial_days)
// and the sdk reads it (StripeYearlyTrialDays: 0, so no trial words, while it
// is not known); the presentation draws that, and keeps no number of its own.
// Swift can't be compiled here, so this reads the sources; the Swift unit
// tests (PlanPresentationStripeTests) run the presentation.
package main

import (
	"os"
	"path/filepath"
	"runtime"
	"strings"
	"testing"
)

// A source file's text, by its path from the repository root.
func stripeTrialRead(t *testing.T, relPath string) string {
	t.Helper()
	_, sourcePath, _, ok := runtime.Caller(0)
	if !ok {
		t.Fatal("cannot locate the Apple source")
	}
	sourceBytes, err := os.ReadFile(filepath.Join(filepath.Dir(sourcePath), relPath))
	if err != nil {
		t.Fatal(err)
	}
	return string(sourceBytes)
}

// The Stripe prices carry the sdk's reading of the server's trial, and the
// presentation promises exactly that: a trial when the prices state one, none
// (the plain button and "billed today") when they state none.
func TestStripePlanCardsDrawTheServersTrial(t *testing.T) {
	source := stripeTrialRead(t, "app/network/Shared/Billing/PlanPresentation+Stripe.swift")
	for _, snippet := range []string{
		"var yearlyTrialDays: Int = 0",
		"yearlyTrialDays: SdkStripeYearlyTrialDays(result)",
		"trialDays: 0 < prices.yearlyTrialDays ? prices.yearlyTrialDays : nil,",
	} {
		if !strings.Contains(source, snippet) {
			t.Errorf("PlanPresentation+Stripe.swift: missing %q", snippet)
		}
	}
	// the presentation used to promise no trial whatever the server sells
	if strings.Contains(source, "trialDays: nil,") {
		t.Error("PlanPresentation+Stripe.swift: still passes trialDays nil, which promises no trial for a yearly plan that starts with one")
	}
}
