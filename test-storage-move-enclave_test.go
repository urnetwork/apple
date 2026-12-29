package main

import (
	"os"
	"path/filepath"
	"regexp"
	"runtime"
	"strings"
	"testing"
)

// A move that waits for its enclave has Unlock from the sdk's move, and the enclave alone knows when it can be pressed.
// The enclave is read once a minute, so its last reading can be from before it started again, and Unlock stood off for up
// to a minute after it came (DESIGN-UI ST13). The page has it read when the button comes, and only then. Read from the
// source, since no Xcode runs here.
// Run: GOWORK=off go test -count=1 test-storage-move-enclave_test.go

var storageMoveEnclaveComment = regexp.MustCompile(`(?m)(^|\s)//.*$`)

// A source of the storage's pages without its comments, each run of space as one.
func storageMoveEnclaveRead(t *testing.T, name string) string {
	t.Helper()
	_, source, _, ok := runtime.Caller(0)
	if !ok {
		t.Fatal("cannot locate Apple source")
	}
	data, err := os.ReadFile(filepath.Join(filepath.Dir(source), "app/network/Main/Sidecar/Storage", name))
	if err != nil {
		t.Fatal(err)
	}
	return strings.Join(strings.Fields(storageMoveEnclaveComment.ReplaceAllString(string(data), "")), " ")
}

func TestStorageMoveReadsItsEnclaveWhenUnlockComes(t *testing.T) {
	for _, one := range []struct{ file, what, want string }{
		{"StorageMoveView.swift", "whether the move offers Unlock",
			`private var offersUnlock: Bool { move.map { shown($0).contains { $0.act == .unlock } } ?? false }`},
		{"StorageMoveView.swift", "one reading for each time that Unlock comes",
			`.kitOnChange(of: offersUnlock) { offersUnlock in if offersUnlock { enclaveController?.refresh() } }`},
		{"StorageMoveView.swift", "what Unlock waits for", `case .unlock: return button.isEnabled && enclave?.canUnlock == true && enclaveController != nil`},
		{"StorageMoveView.swift", "the page's own enclave",
			`SidecarScreen(isPart: true, open: StorageEnclaveController.init) { enclave, enclaveController in`},
		{"StorageEnclaveController.swift", "the reading on its way to the sdk", `func refresh() { enclave.refresh() }`},
	} {
		if !strings.Contains(storageMoveEnclaveRead(t, one.file), one.want) {
			t.Errorf("%s doesn't have %s: %s", one.file, one.what, one.want)
		}
	}
}
