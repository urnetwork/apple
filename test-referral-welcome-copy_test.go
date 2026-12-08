package main

import (
	"io/fs"
	"os"
	"path/filepath"
	"runtime"
	"strings"
	"testing"
)

// The royal welcome, shown when a referral network is linked, names both
// bonuses from the sdk's referral terms: "you get +A GiB/day and your friend
// gets +B GiB/day" (coordinator, 2026-12-08, under the owner's "Fix now,
// through the SDK"). It said "you and your friend each get +N", one figure for
// two terms: the referred bonus the new network gets and the bonus per
// referral its friend gets. The new copy is the store's
// referral_royal_welcome_bonuses, whose source is the Text literal below.
//
// Swift cannot be built here, so this reads the sources, with comments
// blanked and white space collapsed.
// Run: GOWORK=off go test -count=1 test-referral-welcome-copy_test.go

func welcomeCopyRoot(t *testing.T) string {
	t.Helper()
	_, source, _, ok := runtime.Caller(0)
	if !ok {
		t.Fatal("cannot locate the Apple source")
	}
	return filepath.Dir(source)
}

// The Swift with its line and block comments blanked (string literals kept),
// every run of white space one space.
func welcomeCopyCode(source string) string {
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
			if strings.HasPrefix(source[i:], "*/") {
				blockDepth -= 1
				i++
			} else if strings.HasPrefix(source[i:], "/*") {
				blockDepth += 1
				i++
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
	return strings.Join(strings.Fields(code.String()), " ")
}

func welcomeCopyRead(t *testing.T, rel string) string {
	t.Helper()
	data, err := os.ReadFile(filepath.Join(welcomeCopyRoot(t), rel))
	if err != nil {
		t.Fatal(err)
	}
	return welcomeCopyCode(string(data))
}

// The welcome names the referred bonus (you) and the bonus per referral (your
// friend), and the sheet that shows it hands it both from the terms.
func TestRoyalWelcomeNamesBothBonuses(t *testing.T) {
	const royalty = "app/network/Shared/Views/ReferralRoyalty/ReferralRoyalty.swift"
	code := welcomeCopyRead(t, royalty)
	for _, want := range []string{
		"let referredBonusGiBPerDay: Int let bonusGiBPerDay: Int",
		`Text("Referral confirmed — you get +\(referredBonusGiBPerDay) GiB/day and your friend gets +\(bonusGiBPerDay) GiB/day of free data, for life.")`,
	} {
		if !strings.Contains(code, want) {
			t.Errorf("%s does not have %q", royalty, want)
		}
	}
	const sheet = "app/network/Main/Account/Referrals/UpdateReferralNetworkSheet/UpdateReferralNetworkSheet.swift"
	want := "RoyalWelcomeContent( referredBonusGiBPerDay: referralLinkViewModel.terms.referredBonusGiBPerDay, bonusGiBPerDay: referralLinkViewModel.terms.bonusGiBPerDay )"
	if !strings.Contains(welcomeCopyRead(t, sheet), want) {
		t.Errorf("%s does not have %q", sheet, want)
	}
}

// The "each get" copy is retired: no Swift source shows it.
func TestRoyalWelcomeEachCopyIsRetired(t *testing.T) {
	root := filepath.Join(welcomeCopyRoot(t), "app/network")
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
		if strings.Contains(welcomeCopyCode(string(data)), "you and your friend each get") {
			rel, _ := filepath.Rel(root, path)
			t.Errorf("%s still shows the \"each get\" royal welcome", rel)
		}
		return nil
	})
	if err != nil {
		t.Fatal(err)
	}
}
