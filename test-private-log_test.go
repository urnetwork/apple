package main

import (
	"io/fs"
	"os"
	"path/filepath"
	"regexp"
	"runtime"
	"slices"
	"strings"
	"testing"
)

// The app never logs whose it is: a wallet's address or its signature, the email
// or phone number of a sign-in, the token that names an account to the App
// Store, or an answer or a text that can hold one.
//
// Each value a log call of these sources prints has to be on their list below,
// so a new one is looked at before it is logged. Whether a value is there
// (`x != nil`) may be logged of any.
var privateLogSources = []struct {
	name string
	// files or folders
	sources []string
	allowed []string
}{
	{
		name: "wallets",
		sources: []string{
			"app/network/Shared/ViewModels/ConnectWalletProviderViewModel.swift",
			"app/network/Shared/Bittensor",
			"app/network/Main/Account/Earnings",
		},
		// which wallet, a code, the app's own reason, an error
		allowed: []string{
			"provider", "reason", "walletReturnSource", "errorCode", "failure.failure", "queryStringResult",
			"error", "error.localizedDescription", "err.localizedDescription",
			"error.code", "error.domain", "error.userInfo",
		},
	},
	{
		name: "sign-in, sign-up and settings",
		sources: []string{
			"app/network/Authenticate",
			"app/network/Main/Account/Settings",
			"app/network/Shared/ApiBrowserSignIn.swift",
			"app/network/Shared/BrowserSso.swift",
		},
		// which provider, a code or the app's own reason, an error
		allowed: []string{
			"provider.rawValue", "ssoReturn.provider.rawValue", "failure.logName", "SdkBrowserSignInErrorCodeOf(message)",
			"domain", "enabled", "error", "error.localizedDescription", `error?.localizedDescription ?? ""`,
			"err.localizedDescription",
		},
	},
	{
		name:    "App Store purchases",
		sources: []string{"app/network/Shared/ViewModels/AppStoreSubscriptionManager.swift"},
		allowed: []string{
			"storeProducts.count", "transaction.id", "transaction.productID", "transaction.purchaseDate", "error",
		},
	},
}

var privateLogCall = regexp.MustCompile(`(?:^|[^\w.])(?:print|debugPrint|dump|NSLog|os_log)\(|[lL]og(?:ger)?\.(?:debug|info|notice|warning|error|fault|trace|critical|log)\(`)

// The text from `start` up to the parenthesis that closes the one before it.
func privateLogArguments(source string, start int) string {
	depth := 1
	for i := start; i < len(source); i += 1 {
		switch source[i] {
		case '(':
			depth += 1
		case ')':
			depth -= 1
			if depth == 0 {
				return source[start:i]
			}
		}
	}
	return source[start:]
}

// The values the source's log calls print that aren't allowed, and how many log
// calls it has.
func privateLogValues(source string, allowed []string) (refused []string, calls int) {
	for _, match := range privateLogCall.FindAllStringIndex(source, -1) {
		line := source[strings.LastIndexByte(source[:match[1]], '\n')+1 : match[1]]
		if strings.HasPrefix(strings.TrimSpace(line), "//") {
			continue
		}
		calls += 1
		arguments := strings.TrimSpace(privateLogArguments(source, match[1]))
		values := []string{}
		if !strings.HasPrefix(arguments, `"`) {
			values = append(values, arguments)
		} else if after := arguments[strings.LastIndexByte(arguments, '"')+1:]; after != "" {
			// what follows the text, as a format's arguments
			values = append(values, strings.TrimLeft(after, ", "))
		}
		for rest := arguments; ; {
			i := strings.Index(rest, `\(`)
			if i < 0 {
				break
			}
			value := privateLogArguments(rest, i+2)
			rest = rest[i+2+len(value):]
			value, _, _ = strings.Cut(value, ", privacy:")
			values = append(values, strings.TrimSpace(value))
		}
		for _, value := range values {
			if !slices.Contains(allowed, value) && !strings.HasSuffix(value, " != nil") {
				refused = append(refused, value)
			}
		}
	}
	return refused, calls
}

func TestSourcesLogNoPrivateValue(t *testing.T) {
	_, source, _, ok := runtime.Caller(0)
	if !ok {
		t.Fatal("cannot locate the Apple source")
	}
	root := filepath.Dir(source)
	for _, group := range privateLogSources {
		t.Run(group.name, func(t *testing.T) {
			calls := 0
			for _, rel := range group.sources {
				files := 0
				err := filepath.WalkDir(filepath.Join(root, rel), func(path string, entry fs.DirEntry, err error) error {
					if err != nil || entry.IsDir() || filepath.Ext(path) != ".swift" {
						return err
					}
					data, err := os.ReadFile(path)
					if err != nil {
						return err
					}
					files += 1
					refused, n := privateLogValues(string(data), group.allowed)
					calls += n
					for _, value := range refused {
						t.Errorf("%s logs %q", strings.TrimPrefix(path, root+"/"), value)
					}
					return nil
				})
				if err != nil {
					t.Fatal(err)
				}
				if files == 0 {
					t.Errorf("no Swift source in %s", rel)
				}
			}
			if calls == 0 {
				t.Error("no log call was read")
			}
		})
	}
}

// The reading itself: what it refuses, and what it lets through.
func TestPrivateLogValuesAreRead(t *testing.T) {
	for _, c := range []struct {
		source  string
		refused string
	}{
		{`print("Raw response: \(responseString)")`, "responseString"},
		{`print("code \(errorCode) is \(failure.failure): \(errorMessage)")`, "errorMessage"},
		{`print(url)`, "url"},
		{`print("verify \(userAuth)")`, "userAuth"},
		{"logger.info(\n\"[wallet] \\(short(address), privacy: .public)\"\n)", "short(address)"},
		{`NSLog("[wallet] %@", address)`, "address"},
		{`print("code \(errorCode) (\(provider)): \(params["nonce"] != nil)")`, ""},
		{`print("no match")`, ""},
		{"// print(address)", ""},
	} {
		refused, _ := privateLogValues(c.source, []string{"provider", "errorCode", "failure.failure"})
		if strings.Join(refused, "|") != c.refused {
			t.Errorf("%s: refused %q, want %q", c.source, refused, c.refused)
		}
	}
}
