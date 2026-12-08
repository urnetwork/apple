package main

import (
	"io/fs"
	"os"
	"path/filepath"
	"runtime"
	"strings"
	"testing"
)

// The sign-up form's optional referral code field is the sdk's
// ReferralCodeEntry (owner, 2026-12-08: "Fix now, through the SDK"). Each app
// kept its own copy of the field's rule (normalize, a 400 ms debounce, the
// check, its verdict, and which code network create carries), and Windows had
// drifted: it sent the code only once its own check had passed (audit item
// 19). The app now reports each edit to the sdk entry, draws its verdict, and
// network create carries the entry's CreateCode as it is when the create
// starts; ReferralCodeField's normalize, verdict, createCode and checkDelay
// rules, and the app's validate call, are gone.
//
// Swift cannot be built here, so this reads the sources, with comments
// blanked and white space collapsed.
// Run: GOWORK=off go test -count=1 test-referral-signup-code_test.go

func signupCodeRoot(t *testing.T) string {
	t.Helper()
	_, source, _, ok := runtime.Caller(0)
	if !ok {
		t.Fatal("cannot locate the Apple source")
	}
	return filepath.Dir(source)
}

// The Swift with its comments blanked (string literals kept), every run of
// white space one space.
func signupCodeCode(source string) string {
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

func signupCodeRead(t *testing.T, rel string) string {
	t.Helper()
	data, err := os.ReadFile(filepath.Join(signupCodeRoot(t), rel))
	if err != nil {
		t.Fatal(err)
	}
	return signupCodeCode(string(data))
}

func signupCodeRequire(t *testing.T, code, what string, wants ...string) {
	t.Helper()
	for _, want := range wants {
		if !strings.Contains(code, want) {
			t.Errorf("%s has no %q", what, want)
		}
	}
}

// The field reports every edit to the sdk entry, checks now on Return, draws
// the entry's verdict, and closes the entry with the form.
func TestReferralCodeFieldIsTheSdkEntry(t *testing.T) {
	const rel = "app/network/Shared/Views/ReferralCodeField/ReferralCodeField.swift"
	code := signupCodeRead(t, rel)
	signupCodeRequire(t, code, rel,
		"private let entry: SdkReferralCodeEntry?",
		`@Published var code: String = "" { didSet { entry?.setCode(code) } }`,
		"sub = entry?.add(ReferralCodeEntryChangeListener {",
		"deinit { sub?.close() entry?.close() }",
		"func checkNow() { entry?.checkNow() }",
		"onSubmit: { entry.checkNow() }",
		"verdict == SdkReferralCodeVerdictValid",
		`case SdkReferralCodeVerdictCheckFailed: return "Couldn't check this code. It will be checked when you create your network."`,
		`case SdkReferralCodeVerdictCapped: return "This code has been used up"`,
		`case SdkReferralCodeVerdictInvalid: return "This code is not valid"`,
	)
	// the app's own copy of the field's rule
	for _, own := range []string{
		"enum ReferralCodeField",
		"enum ReferralCodeVerdict",
		"trimmingCharacters",
		"uppercased()",
		"checkDelay",
		"Task.sleep",
		"shouldCheck",
		"validate(",
	} {
		if strings.Contains(code, own) {
			t.Errorf("%s keeps its own rule for the field (%s)", rel, own)
		}
	}
}

// What network create carries is the entry's CreateCode, read as the create
// starts: a code typed and sent within the debounce, or one whose check
// failed, goes along; an invalid or capped one does not (the sdk decides).
func TestCreateCarriesTheSdksCreateCode(t *testing.T) {
	const rel = "app/network/Shared/Views/ReferralCodeField/ReferralCodeField.swift"
	signupCodeRequire(t, signupCodeRead(t, rel), rel,
		"var createCode: String? { guard let createCode = entry?.getSnapshot()?.createCode, !createCode.isEmpty else { return nil } return createCode }",
	)
	const create = "app/network/Authenticate/CreateNetwork/CreateNetworkViewModel.swift"
	signupCodeRequire(t, signupCodeRead(t, create), create,
		"self.referralEntry = ReferralCodeEntry(entry: urApiService.newReferralCodeEntry())",
		"if let referralCode = referralEntry.createCode { args.referralCode = referralCode }",
	)
	const instant = "app/network/Authenticate/CreateNetworkInstant/CreateNetworkInstantViewModel.swift"
	signupCodeRequire(t, signupCodeRead(t, instant), instant,
		"self.referralEntry = ReferralCodeEntry(entry: urApiService.newReferralCodeEntry())",
		"referralCode: referralEntry.createCode,",
	)
	const service = "app/network/Shared/Services/UrApiService/UrApiService.swift"
	signupCodeRequire(t, signupCodeRead(t, service), service,
		"func newReferralCodeEntry() -> SdkReferralCodeEntry? { SdkNewReferralCodeEntry(api) }",
	)
}

// The app no longer checks codes itself: the sdk entry's check is the only one.
func TestNoAppReferralCodeCheck(t *testing.T) {
	root := filepath.Join(signupCodeRoot(t), "app/network")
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
		code := signupCodeCode(string(data))
		for _, own := range []string{"validateReferralCode", "SdkValidateReferralCodeArgs"} {
			if strings.Contains(code, own) {
				rel, _ := filepath.Rel(signupCodeRoot(t), path)
				t.Errorf("%s checks referral codes itself (%s)", rel, own)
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
