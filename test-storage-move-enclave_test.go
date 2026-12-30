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
			`private var offersUnlock: Bool { move.map { shown($0).contains { $0.act == .unlockEnclave } } ?? false }`},
		{"StorageMoveView.swift", "one reading for each time that Unlock comes",
			`.kitOnChange(of: offersUnlock) { offersUnlock in if offersUnlock { enclave.controller?.refresh() } }`},
		{"StorageMoveView.swift", "what Unlock waits for", `let isLocked = button.act == .unlockEnclave && enclave.line?.canUnlock != true`},
		{"StorageMoveView.swift", "the page's own enclave",
			`SidecarScreen(isPart: true, open: StorageEnclaveController.init) { line, enclave in`},
		{"StorageMoveView.swift", "the page's own enclave, which reads it",
			`enclave: .init(line: line, controller: enclave)`},
		{"StorageEnclaveController.swift", "the reading on its way to the sdk", `func refresh() { enclave.refresh() }`},
	} {
		if !strings.Contains(storageMoveEnclaveRead(t, one.file), one.want) {
			t.Errorf("%s doesn't have %s: %s", one.file, one.what, one.want)
		}
	}
}

// Move storage stands where the storage has to leave a computer: on the card of an enclave that soon can't hold it, over
// Storage and over a session, and in the Delete sheet of a cloud machine that holds it. No move stands there yet, so the
// move's page has to look for a device that can take it (DESIGN-UI ST13, ST15, D-UI-11). Opened for nothing, it said
// "Nothing to move". A move that runs already is shown all the same.
func TestMoveStorageOffersTheDevicesThatCanTakeIt(t *testing.T) {
	for _, one := range []struct{ file, what, want string }{
		{"StorageView.swift", "the enclave's card over Storage", `onMachine: openMachine, onMove: openMoveOut`},
		{"StorageView.swift", "where that card leads", `openMoveOut: { open(.storage(.moveTo(.device))) },`},
		{"StorageView.swift", "Storage's way to a move", `openMove: { open(.storage(.moveTo($0))) },`},
		{"../Cloud/CloudArea.swift", "the Delete sheet of a cloud machine", `open(.cloud(.setup(purposeId: CloudWords.purpose(ofKind: kindId), machineId: machineId))) }, moveStorage: { open(.storage(.moveTo(.device))) }`},
		{"../Bot/Run/BotRunView.swift", "the enclave's card over a session", `onMove: { open(.account(.storage(.moveTo(.device)))) }`},
		{"StorageMoveController.swift", "the search for a device", `case .device: moving.lookForDevice()`},
	} {
		if !strings.Contains(storageMoveEnclaveRead(t, one.file), one.want) {
			t.Errorf("%s doesn't have %s: %s", one.file, one.what, one.want)
		}
	}
}

// The end of a cloud machine's setup offers Move storage where the machine is to hold the storage. The machine is only named
// by then, and no move is recorded on this device, so the page said "Nothing to move" and nothing ever moved. The search for
// a device has the new machine among its places, and the yes to it moves the storage (the sdk's LookForDevice, DESIGN-UI CL8).
func TestTheSetupOfAMachineMovesTheStorageToIt(t *testing.T) {
	const file, want = "../Cloud/CloudArea.swift", `machines: { open(.cloud(.machines(machineId: $0))) }, moveStorage: { open(.storage(.moveTo(.device))) }, back: open.back`
	if !strings.Contains(storageMoveEnclaveRead(t, file), want) {
		t.Errorf("%s opens the move's page without the search for a device: %s", file, want)
	}
}
