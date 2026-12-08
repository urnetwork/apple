package main

import (
	"io/fs"
	"os"
	"path/filepath"
	"runtime"
	"strings"
	"testing"
)

// The post quantum identity screens draw the sdk's hash forms (owner,
// 2026-12-08: "Fix now, through the SDK"): PostQuantumIdentityViewController's
// rows (GetOwnIdentity, GetProviderIdentityRows) carry the canonical hash, the
// row's display form and the grouped form, one rule for every app (sdk
// post_quantum_identity_row_test.go). Each app grouped the hash itself, and
// Windows grouped a provider's raw key instead. Swift cannot be built here, so
// this reads the sources with their comments and the contents of their strings
// blanked:
//   - the store reads the sdk's rows, own and providers, and takes both forms
//     from them; it no longer groups a hash or hashes a key;
//   - the panel and the identities list draw the display form, the share sheet
//     the grouped form, and a copy still takes the canonical hash;
//   - no Swift source keeps formatIdentityKeyHashForDisplay or ForShare.
// Run: GOWORK=off go test -count=1 test-pq-identity-display_test.go

func pqIdentityDisplayRoot(t *testing.T) string {
	t.Helper()
	_, source, _, ok := runtime.Caller(0)
	if !ok {
		t.Fatal("cannot locate the Apple source")
	}
	return filepath.Dir(source)
}

func pqIdentityDisplayRead(t *testing.T, rel string) string {
	t.Helper()
	data, err := os.ReadFile(filepath.Join(pqIdentityDisplayRoot(t), "app/network", rel))
	if err != nil {
		t.Fatal(err)
	}
	return strings.Join(strings.Fields(pqIdentityDisplayCode(string(data))), " ")
}

// Swift with its comments blanked, line and (nested) block, and the contents
// of its string literals blanked, the quotes kept.
func pqIdentityDisplayCode(source string) string {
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
			if strings.HasPrefix(source[i:], "/*") {
				blockDepth++
				i++
			} else if strings.HasPrefix(source[i:], "*/") {
				blockDepth--
				i++
			} else if c == '\n' {
				code.WriteByte(c)
			}
		case inString:
			if c == '\\' && i+1 < len(source) {
				code.WriteString("  ")
				i++
			} else if c == '"' || c == '\n' {
				inString = false
				code.WriteByte(c)
			} else {
				code.WriteByte(' ')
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
	return code.String()
}

func TestPqIdentityStoreReadsTheSdkRows(t *testing.T) {
	store := pqIdentityDisplayRead(t, "Shared/ViewModels/PostQuantumIdentityStore.swift")
	for _, want := range []string{
		"vc.getOwnIdentity()",
		"vc.getProviderIdentityRows()",
		"displayHash: own.displayHash, groupedHash: own.groupedHash,",
		"displayHash: identity.displayHash, groupedHash: identity.groupedHash,",
	} {
		if !strings.Contains(store, want) {
			t.Errorf("the store does not take the sdk row's hash forms (%s)", want)
		}
	}
	for _, own := range []string{
		"func formatIdentityKeyHashForDisplay",
		"func formatIdentityKeyHashForShare",
		"offsetBy: 4",
		"getPublicKeyHash()",
	} {
		if strings.Contains(store, own) {
			t.Errorf("the store groups or hashes itself (%s)", own)
		}
	}
}

func TestPqIdentityViewsDrawTheSdkForms(t *testing.T) {
	cases := []struct {
		rel  string
		want []string
	}{
		{
			rel:  "Main/Account/PostQuantumIdentityPanel.swift",
			want: []string{"Text(ownRow.displayHash)", "copy(ownRow.publicKeyHash,"},
		},
		{
			rel:  "Main/Account/ProviderIdentitiesView.swift",
			want: []string{"Text(row.displayHash)"},
		},
		{
			rel:  "Main/Account/PostQuantumIdentityShareSheet.swift",
			want: []string{"Text(row.groupedHash)"},
		},
	}
	for _, c := range cases {
		view := pqIdentityDisplayRead(t, c.rel)
		for _, want := range c.want {
			if !strings.Contains(view, want) {
				t.Errorf("%s does not draw the sdk's form (%s)", c.rel, want)
			}
		}
	}
}

func TestPqIdentityNoGroupingCopyLeft(t *testing.T) {
	root := filepath.Join(pqIdentityDisplayRoot(t), "app")
	err := filepath.WalkDir(root, func(path string, entry fs.DirEntry, err error) error {
		if err != nil || entry.IsDir() || !strings.HasSuffix(path, ".swift") {
			return err
		}
		data, err := os.ReadFile(path)
		if err != nil {
			return err
		}
		if code := pqIdentityDisplayCode(string(data)); strings.Contains(code, "formatIdentityKeyHashFor") {
			rel, _ := filepath.Rel(root, path)
			t.Errorf("%s keeps a copy of the hash grouping (formatIdentityKeyHashFor...)", rel)
		}
		return nil
	})
	if err != nil {
		t.Fatal(err)
	}
}
