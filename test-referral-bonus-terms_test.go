package main

import (
	"io/fs"
	"os"
	"path/filepath"
	"runtime"
	"strings"
	"testing"
)

// The referral celebrations print the server's referral bonus, from the sdk's
// referral snapshot (ReferralLinkViewModel.terms; owner, 2026-12-08: "Fix now,
// through the SDK"). Apple hard-coded it, referralBonusGiBPerDay = 3, in the
// gold snackbar for new referrals (iOS and macOS), the crowning overlay and the
// royal welcome after a referral network is linked, so a server with other
// terms read +3 there and its own figure everywhere else. The friends-joined
// lines print the bonus per referral; the royal welcome, shown to the referred
// network, the referred bonus. The app's copy of the display defaults
// (ReferralTerms.default) goes with the constants: the sdk carries them.
//
// Swift cannot be built here, so this reads the sources, with comments
// blanked and white space collapsed.
// Run: GOWORK=off go test -count=1 test-referral-bonus-terms_test.go

func bonusTermsRoot(t *testing.T) string {
	t.Helper()
	_, source, _, ok := runtime.Caller(0)
	if !ok {
		t.Fatal("cannot locate the Apple source")
	}
	return filepath.Dir(source)
}

// The Swift with its comments blanked (string literals kept), every run of
// white space one space.
func bonusTermsCode(source string) string {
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
		case 0 < blockDepth:
			if c == '*' && i+1 < len(source) && source[i+1] == '/' {
				blockDepth--
				i++
			} else if c == '/' && i+1 < len(source) && source[i+1] == '*' {
				blockDepth++
				i++
			}
		case inString:
			code.WriteByte(c)
			if c == '\\' && i+1 < len(source) {
				i++
				code.WriteByte(source[i])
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
	return strings.Join(strings.Fields(code.String()), " ")
}

func bonusTermsRead(t *testing.T, rel string) string {
	t.Helper()
	data, err := os.ReadFile(filepath.Join(bonusTermsRoot(t), rel))
	if err != nil {
		t.Fatal(err)
	}
	return bonusTermsCode(string(data))
}

func bonusTermsRequire(t *testing.T, code, what string, wants ...string) {
	t.Helper()
	for _, want := range wants {
		if !strings.Contains(code, want) {
			t.Errorf("%s has no %q", what, want)
		}
	}
}

// Each celebration prints the terms' bonus.
func TestReferralCelebrationsPrintTheServersBonus(t *testing.T) {
	for _, rel := range []string{
		"app/network/iOS/Navigation/MainTabView.swift",
		"app/network/mac0S/Navigation/MainNavigationSplitView.swift",
	} {
		bonusTermsRequire(t, bonusTermsRead(t, rel), rel,
			`String(localized: "%1$lld friends joined with your code! +%2$lld GiB/day each, for life."), celebration.joined, referralLinkViewModel.terms.bonusGiBPerDay )`,
		)
	}
	const royalty = "app/network/Shared/Views/ReferralRoyalty/ReferralRoyalty.swift"
	bonusTermsRequire(t, bonusTermsRead(t, royalty), royalty,
		"let referredBonusGiBPerDay: Int",
		`Text("Referral confirmed — you get +\(referredBonusGiBPerDay) GiB/day and your friend gets +\(bonusGiBPerDay) GiB/day of free data, for life.")`,
		"joinedCount, referralLinkViewModel.terms.bonusGiBPerDay )",
	)
	const sheet = "app/network/Main/Account/Referrals/UpdateReferralNetworkSheet/UpdateReferralNetworkSheet.swift"
	bonusTermsRequire(t, bonusTermsRead(t, sheet), sheet,
		"RoyalWelcomeContent( referredBonusGiBPerDay: referralLinkViewModel.terms.referredBonusGiBPerDay, bonusGiBPerDay: referralLinkViewModel.terms.bonusGiBPerDay )",
	)
}

// No hard-coded referral terms are left in the app: the constants and the
// app's copy of the display defaults are gone.
func TestNoHardCodedReferralTerms(t *testing.T) {
	root := filepath.Join(bonusTermsRoot(t), "app/network")
	checked := 0
	err := filepath.WalkDir(root, func(path string, entry fs.DirEntry, err error) error {
		if err != nil {
			return err
		}
		if entry.IsDir() || !strings.HasSuffix(path, ".swift") {
			return nil
		}
		data, err := os.ReadFile(path)
		if err != nil {
			return err
		}
		checked += 1
		code := bonusTermsCode(string(data))
		for _, own := range []string{"referralBonusGiBPerDay", "referralMaxReferrals", "ReferralTerms = .default", "static let `default` = ReferralTerms("} {
			if strings.Contains(code, own) {
				rel, _ := filepath.Rel(bonusTermsRoot(t), path)
				t.Errorf("%s keeps a hard-coded referral term (%s)", rel, own)
			}
		}
		return nil
	})
	if err != nil {
		t.Fatal(err)
	}
	if checked < 100 {
		t.Fatalf("read only %d Swift files under app/network", checked)
	}
}
