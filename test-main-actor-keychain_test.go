package main

import (
	"io/fs"
	"os"
	"path/filepath"
	"reflect"
	"regexp"
	"runtime"
	"strconv"
	"strings"
	"testing"
)

// The tunnel's credentials in the app's keychain, the rpc session
// (RpcSessionStore), the shared restart credential (SharedTunnelJwtStore) and
// the secrets the tunnel profile no longer carries (TunnelProfileSecretStore),
// are read and written on one serial keychain queue, never on the main actor
// (factury crash/ios ROOT-CAUSES I2, the residual). A keychain call is an xpc
// round trip to securityd, which can block for seconds: securityd busy, a read
// before the first unlock, the macOS login keychain locked or being repaired.
// The main actor made them at every launch (the startup's rpc session read,
// the published device's restart credential seed and the profile refresh
// behind it), at each connect (the rpc session read, made and saved, the
// restart credential's write), at each rpc connection (the confirmed write),
// at each jwt refresh and at a sign-out (both clears), and froze the app while
// securityd answered, as the device rpc froze it at launch.
//
// Every call of a store now sits in a closure handed to the keychain queue
// (TunnelKeychain.perform, enqueue or performAndWait), whose answer lands on
// the main actor; only code that runs off the main actor (the device's
// bring-up) waits for one. One queue keeps the calls in the order they were
// made: a sign-out's clears before the next sign-in's reads.
//
// Read from the source, since VPNManager and DeviceManager need the SDK,
// NetworkExtension and SwiftUI: no root test can run them, and no Xcode runs
// here. The scan covers every app and widget source, not a list of call
// sites, so a new keychain call outside the queue anywhere fails it.
// test-tunnel-keychain_test.go runs the queue and the stores themselves.
// Run: GOWORK=off go test -count=1 test-main-actor-keychain_test.go

func keychainIoRead(t *testing.T, rel string) string {
	t.Helper()
	_, source, _, ok := runtime.Caller(0)
	if !ok {
		t.Fatal("cannot locate Apple source")
	}
	data, err := os.ReadFile(filepath.Join(filepath.Dir(source), rel))
	if err != nil {
		t.Fatal(err)
	}
	return string(data)
}

// The app's swift sources outside its tests, relative to the repository.
func keychainIoAppSources(t *testing.T) []string {
	t.Helper()
	_, source, _, ok := runtime.Caller(0)
	if !ok {
		t.Fatal("cannot locate Apple source")
	}
	repository := filepath.Dir(source)
	sources := []string{}
	for _, root := range []string{"app/network", "app/widgets"} {
		err := filepath.WalkDir(filepath.Join(repository, root), func(path string, entry fs.DirEntry, err error) error {
			if err != nil {
				return err
			}
			if entry.IsDir() || !strings.HasSuffix(path, ".swift") {
				return nil
			}
			rel, err := filepath.Rel(repository, path)
			if err != nil {
				return err
			}
			sources = append(sources, rel)
			return nil
		})
		if err != nil {
			t.Fatal(err)
		}
	}
	if !strings.Contains(strings.Join(sources, "\n"), keychainIoVpnManager) {
		t.Fatalf("the app sources found do not include %s: the walk is broken", keychainIoVpnManager)
	}
	return sources
}

const (
	keychainIoVpnManager    = "app/network/Shared/ViewModels/VPNManager.swift"
	keychainIoDeviceManager = "app/network/Shared/ViewModels/DeviceManager.swift"
	keychainIoTunnel        = "app/network/Shared/ViewModels/TunnelKeychain.swift"
	keychainIoNetworkApp    = "app/network/NetworkApp.swift"
	keychainIoBittensor     = "app/network/Main/Account/Earnings/BittensorKey/BittensorLocalKeyStore.swift"
	keychainIoSidecar       = "app/network/Shared/Sidecar/Core/SidecarKeychainStore.swift"
	keychainIoPresence      = "app/network/Shared/Sidecar/Core/SidecarPresenceKeys.swift"
	keychainIoFill          = "app/network/Shared/Sidecar/Fill/FillShared.swift"
)

// The code of a swift source: comments and the text of string literals are
// blanked, offsets and line breaks kept, so a call written in a comment or a
// string is not one, while one in a string's interpolation is.
func keychainIoCode(source string) string {
	code := []byte(source)
	n := len(code)
	blank := func(from int, to int) {
		for i := from; i < to && i < n; i += 1 {
			if code[i] != '\n' {
				code[i] = ' '
			}
		}
	}
	var scanCode func(i int, interpolation bool) int
	// From just past a literal's opening delimiter to just past its closing
	// one, blanking its text and scanning its interpolations as code.
	scanString := func(i int, hashes int, multiline bool) int {
		closing := strings.Repeat("#", hashes)
		if multiline {
			closing = `"""` + closing
		} else {
			closing = `"` + closing
		}
		escape := `\` + strings.Repeat("#", hashes)
		for i < n {
			if strings.HasPrefix(source[i:], closing) {
				blank(i, i+len(closing))
				return i + len(closing)
			}
			if !multiline && source[i] == '\n' {
				// not closed on its line: resume as code
				return i
			}
			if strings.HasPrefix(source[i:], escape) {
				j := i + len(escape)
				if j < n && source[j] == '(' {
					blank(i, j)
					i = scanCode(j+1, true)
					continue
				}
				blank(i, j+1)
				i = j + 1
				continue
			}
			blank(i, i+1)
			i += 1
		}
		return n
	}
	scanCode = func(i int, interpolation bool) int {
		depth := 0
		for i < n {
			switch {
			case strings.HasPrefix(source[i:], "//"):
				end := strings.IndexByte(source[i:], '\n')
				if end < 0 {
					end = n - i
				}
				blank(i, i+end)
				i += end
			case strings.HasPrefix(source[i:], "/*"):
				// block comments nest in Swift
				start := i
				nested := 0
				for i < n {
					if strings.HasPrefix(source[i:], "/*") {
						nested += 1
						i += 2
					} else if strings.HasPrefix(source[i:], "*/") {
						nested -= 1
						i += 2
						if nested == 0 {
							break
						}
					} else {
						i += 1
					}
				}
				blank(start, i)
			case source[i] == '#' || source[i] == '"':
				hashes := 0
				for i+hashes < n && source[i+hashes] == '#' {
					hashes += 1
				}
				if i+hashes < n && source[i+hashes] == '"' {
					open := i + hashes
					multiline := strings.HasPrefix(source[open:], `"""`)
					end := open + 1
					if multiline {
						end = open + 3
					}
					blank(i, end)
					i = scanString(end, hashes, multiline)
				} else {
					i += hashes
					if hashes == 0 {
						i += 1
					}
				}
			case interpolation && source[i] == '(':
				depth += 1
				i += 1
			case interpolation && source[i] == ')':
				if depth == 0 {
					return i + 1
				}
				depth -= 1
				i += 1
			default:
				i += 1
			}
		}
		return n
	}
	scanCode(0, false)
	return string(code)
}

// The body of the declaration `signature` starts in `code`, as [open, close)
// offsets from its opening brace through its closing one; fatal when it is
// missing, so a contract cannot pass on an empty body.
func keychainIoBody(t *testing.T, where string, code string, signature string) [2]int {
	t.Helper()
	body, ok := keychainIoFindBody(code, signature)
	if !ok {
		t.Fatalf("%s no longer has %q; update this contract", where, signature)
	}
	return body
}

func keychainIoFindBody(code string, signature string) ([2]int, bool) {
	at := strings.Index(code, signature)
	if at < 0 || !strings.HasSuffix(signature, "{") {
		return [2]int{}, false
	}
	open := at + len(signature) - 1
	depth := 0
	for i := open; i < len(code); i += 1 {
		switch code[i] {
		case '{':
			depth += 1
		case '}':
			depth -= 1
			if depth == 0 {
				return [2]int{open, i + 1}, true
			}
		}
	}
	return [2]int{}, false
}

func keychainIoWithin(body [2]int, offset int) bool {
	return body[0] <= offset && offset < body[1]
}

// The braces still open at `offset`, innermost last.
func keychainIoOpenBraces(code string, offset int) []int {
	open := []int{}
	for i := 0; i < offset; i += 1 {
		switch code[i] {
		case '{':
			open = append(open, i)
		case '}':
			if 0 < len(open) {
				open = open[:len(open)-1]
			}
		}
	}
	return open
}

func keychainIoLine(code string, offset int) int {
	return strings.Count(code[:offset], "\n") + 1
}

// A declaration whose body a brace opens: a function, an initializer or a
// computed property.
var keychainIoDeclaration = regexp.MustCompile(`func\s+([A-Za-z_][A-Za-z0-9_]*)|var\s+([A-Za-z_][A-Za-z0-9_]*)\s*:|\b(init)\s*[(<]`)

// The name of the declaration whose body `offset` is in, for a failure.
func keychainIoEnclosingFunc(code string, offset int) string {
	braces := keychainIoOpenBraces(code, offset)
	for i := len(braces) - 1; 0 <= i; i -= 1 {
		header := code[strings.LastIndexAny(code[:braces[i]], "{};")+1 : braces[i]]
		matches := keychainIoDeclaration.FindAllStringSubmatch(header, -1)
		if 0 < len(matches) {
			last := matches[len(matches)-1]
			for _, name := range last[1:] {
				if name != "" {
					return name
				}
			}
		}
	}
	return "(no declaration)"
}

// The stores' declarations: the only code that calls the keychain itself.
// Their own functions call each other directly; everyone else calls them on
// the keychain queue.
var keychainIoStores = []string{
	"enum RpcSessionStore {",
	"enum SharedTunnelJwtStore {",
	// the secrets the tunnel profile no longer carries (2026-12-17,
	// TunnelProfileSecrets.swift)
	"enum TunnelProfileSecretStore {",
}

// A call into a store. encode, decode and freshest touch no keychain; any
// other function, a new one too, is keychain i/o.
var keychainIoStoreCall = regexp.MustCompile(`\b(RpcSessionStore|SharedTunnelJwtStore|TunnelProfileSecretStore)\s*\.\s*([A-Za-z_][A-Za-z0-9_]*)\s*\(`)

var keychainIoPureStoreFuncs = map[string]bool{
	"encode":   true,
	"decode":   true,
	"freshest": true,
}

// A keychain call, as the Security framework names them.
var keychainIoSecItemCall = regexp.MustCompile(`\bSecItem(?:CopyMatching|Add|Update|Delete)\s*\(`)

// The opening of a closure the keychain queue runs: perform's work (its first
// closure, in parentheses or trailing), enqueue's and performAndWait's.
// perform's `then` closure, which runs on the main actor, opens after
// `perform({ ... })` or `then:`, which this does not match.
var keychainIoQueueClosure = regexp.MustCompile(`TunnelKeychain\s*\.\s*(?:perform|enqueue|performAndWait)\s*\(?\s*$`)

// A hop back to the main actor inside a closure on the keychain queue.
var keychainIoMainHop = regexp.MustCompile(`DispatchQueue\s*\.\s*main\b|\bMainActor\b|\bTask\s*[({@]`)

// Whether `offset` runs in a closure handed to the keychain queue, with no
// hop to the main actor between that closure's opening and it.
func keychainIoOnQueue(code string, offset int) bool {
	braces := keychainIoOpenBraces(code, offset)
	for i := len(braces) - 1; 0 <= i; i -= 1 {
		brace := braces[i]
		lookback := 160
		if brace < lookback {
			lookback = brace
		}
		if keychainIoQueueClosure.MatchString(code[brace-lookback : brace]) {
			return !keychainIoMainHop.MatchString(code[brace:offset])
		}
	}
	return false
}

// The cold relaunch harness, a DEBUG build's UI test of the keychain items
// across a relaunch (networkUITests): it reads and writes them synchronously
// at launch, by design, and never runs in a release build.
const keychainIoDebugHarness = "private enum ColdRelaunchIntegrationHarness {"

// Whether `offset` is compiled only in DEBUG builds: the innermost `#if` open
// there names DEBUG.
func keychainIoDebugOnly(code string, offset int) bool {
	lines := strings.Split(code[:offset], "\n")
	depth := 0
	for i := len(lines) - 1; 0 <= i; i -= 1 {
		line := strings.TrimSpace(lines[i])
		switch {
		case strings.HasPrefix(line, "#endif"):
			depth += 1
		case strings.HasPrefix(line, "#if"):
			if depth == 0 {
				return strings.Contains(line, "DEBUG") && !strings.Contains(line, "!DEBUG")
			}
			depth -= 1
		}
	}
	return false
}

// The payout key's store's keychain calls (BTEASY.md), the one keychain layer
// besides the tunnel's stores. The app calls the store on its own queue
// (TestNoPayoutKeyStoreCallOnTheMainActor).
const keychainIoWalletKeychain = "struct SystemBittensorKeychain: BittensorKeychain {"

// The sidecar's secrets are the sdk's to read and write, each on a goroutine of
// its own (test-sidecar-foundation_test.go holds the app to that).
const keychainIoSidecarKeychain = "struct SystemSidecarKeychain: SidecarKeychain {"

// The device's approval keys, the same: the sdk's to make, find, use and drop,
// on goroutines of its own, and a signature waits there for the person
// (TestTheApprovalKeysAreTheSdksToCall).
const keychainIoPresenceChip = "struct SecureEnclavePresenceChip: SidecarPresenceChip {"

// The keys that the app and its AutoFill extension share: in the app the sdk's
// to make, find and drop, on a goroutine of its own (SidecarFillHost). The
// extension uses them on its library's goroutines, and off the main actor.
const keychainIoFillKeys = "struct FillKeys {"

// No app code calls the keychain outside the keychain queue: every keychain
// call is in a store, and every call of a store's keychain functions is in a
// closure the keychain queue runs, so none runs on the main actor.
func TestNoKeychainCallOutsideTheKeychainQueue(t *testing.T) {
	offQueue := []string{}
	storesFound := map[string]bool{}
	for _, rel := range keychainIoAppSources(t) {
		source := keychainIoRead(t, rel)
		code := keychainIoCode(source)

		layers := [][2]int{}
		for _, store := range keychainIoStores {
			if body, ok := keychainIoFindBody(code, store); ok {
				layers = append(layers, body)
				storesFound[store] = true
				// a store isolated to the main actor would run its calls there
				// whoever calls it
				declaration := strings.LastIndex(code[:body[0]], "\n")
				if previous := strings.LastIndex(code[:declaration], "\n"); 0 <= previous &&
					strings.Contains(code[previous:body[0]], "@MainActor") {
					offQueue = append(offQueue, rel+": "+store+" is isolated to the main actor")
				}
			}
		}
		if rel == keychainIoBittensor {
			layers = append(layers, keychainIoBody(t, rel, code, keychainIoWalletKeychain))
		}
		if rel == keychainIoSidecar {
			layers = append(layers, keychainIoBody(t, rel, code, keychainIoSidecarKeychain))
		}
		if rel == keychainIoPresence {
			layers = append(layers, keychainIoBody(t, rel, code, keychainIoPresenceChip))
		}
		if rel == keychainIoFill {
			layers = append(layers, keychainIoBody(t, rel, code, keychainIoFillKeys))
		}
		exempt := [][2]int{}
		if rel == keychainIoNetworkApp {
			if body, ok := keychainIoFindBody(code, keychainIoDebugHarness); ok {
				if !keychainIoDebugOnly(code, body[0]) {
					t.Fatalf("%s: %s is no longer DEBUG only", rel, keychainIoDebugHarness)
				}
				exempt = append(exempt, body)
			}
		}
		inAny := func(bodies [][2]int, offset int) bool {
			for _, body := range bodies {
				if keychainIoWithin(body, offset) {
					return true
				}
			}
			return false
		}

		for _, call := range keychainIoSecItemCall.FindAllStringIndex(code, -1) {
			if !inAny(layers, call[0]) {
				offQueue = append(offQueue, rel+":"+strconv.Itoa(keychainIoLine(code, call[0]))+
					" ("+keychainIoEnclosingFunc(code, call[0])+"): "+code[call[0]:call[1]]+" outside the stores")
			}
		}
		for _, call := range keychainIoStoreCall.FindAllStringSubmatchIndex(code, -1) {
			function := code[call[4]:call[5]]
			if keychainIoPureStoreFuncs[function] || inAny(layers, call[0]) || inAny(exempt, call[0]) {
				continue
			}
			if !keychainIoOnQueue(code, call[0]) {
				offQueue = append(offQueue, rel+":"+strconv.Itoa(keychainIoLine(code, call[0]))+
					" ("+keychainIoEnclosingFunc(code, call[0])+"): "+code[call[0]:call[1]])
			}
		}
	}
	for _, store := range keychainIoStores {
		if !storesFound[store] {
			t.Fatalf("no app source declares %q; update this contract", store)
		}
	}
	if 0 < len(offQueue) {
		t.Fatalf("the keychain is called outside the keychain queue, where it waits on securityd on the main actor or out of order:\n%s",
			strings.Join(offQueue, "\n"))
	}
}

// The app hands the approval keys to the sdk and calls none of them itself: a
// call of its own would wait for the keychain, or for the person, on the main
// actor.
func TestTheApprovalKeysAreTheSdksToCall(t *testing.T) {
	uses := map[string][]string{}
	for _, rel := range keychainIoAppSources(t) {
		code := keychainIoCode(keychainIoRead(t, rel))
		if rel != keychainIoPresence {
			for _, use := range regexp.MustCompile(`SidecarPresenceKeys\b[.\w]*|SecureEnclavePresenceChip\b|\b(create|find|remove)PresenceKey\(|\bsign\(withPresenceKey`).FindAllString(code, -1) {
				uses[rel] = append(uses[rel], use)
			}
		}
	}
	want := map[string][]string{
		// the Mac's unlock has the chip too: the sdk calls it, and it asks on a queue of its own
		"app/network/Shared/Sidecar/Core/SidecarAppConnection.swift": {"SidecarPresenceKeys.signers", "SecureEnclavePresenceChip"},
		"app/network/Shared/Sidecar/Core/SidecarPersonUnlock.swift":  {"SidecarPresenceKeys.statusId"},
		"app/network/Main/Sidecar/Privacy/PrivacyView.swift":         {"SidecarPresenceKeys.isSupported"},
	}
	if !reflect.DeepEqual(uses, want) {
		t.Errorf("the app uses the approval keys as %q, want %q", uses, want)
	}
	if !strings.Contains(keychainIoRead(t, keychainIoPresence), "SdkNewSidecarPresenceKeySigners(SidecarPresenceKeys(") {
		t.Error("the approval keys don't go to the sdk")
	}
}

// The app hands the keys of its AutoFill extension to the sdk, and calls none
// of them itself.
func TestTheFillKeysAreTheSdksToCall(t *testing.T) {
	const host = "app/network/Shared/Sidecar/Core/SidecarFillHost.swift"
	for _, rel := range keychainIoAppSources(t) {
		code := keychainIoCode(keychainIoRead(t, rel))
		if rel == host || rel == keychainIoFill {
			continue
		}
		if uses := regexp.MustCompile(`\bFillKeys\b|\b(createUnlockKey|removeUnlockKey|unlockPoint|stampKey)\(`).FindAllString(code, -1); 0 < len(uses) {
			t.Errorf("%s uses the fill keys: %q", rel, uses)
		}
	}
	if !strings.Contains(keychainIoRead(t, host), "final class SidecarFillHost: NSObject, SdkSidecarFillHostProtocol {") {
		t.Error("the fill keys don't go to the sdk")
	}
}

// The functions that may wait for the keychain queue (performAndWait): the
// device's bring-up and the vpn manager's following of it, which run on the
// device work queue. The main actor never waits for it.
var keychainIoWaiters = map[string][]string{
	keychainIoDeviceManager: {"func run() -> DeviceBringUpOutcome {"},
	keychainIoVpnManager:    {"nonisolated static func start(_ device: SdkDeviceRemote, listeners: Listeners) -> Started {"},
}

var keychainIoWait = regexp.MustCompile(`\bTunnelKeychain\s*\.\s*performAndWait\b`)

// Only code off the main actor waits for the keychain queue, and the
// production paths that reach it run it off the main actor: the bring-up is
// handed to the device work queue, and follows the vpn device there.
func TestOnlyTheBringUpWaitsForTheKeychainQueue(t *testing.T) {
	waits := []string{}
	for _, rel := range keychainIoAppSources(t) {
		code := keychainIoCode(keychainIoRead(t, rel))
		bodies := [][2]int{}
		for _, waiter := range keychainIoWaiters[rel] {
			bodies = append(bodies, keychainIoBody(t, rel, code, waiter))
		}
		for _, wait := range keychainIoWait.FindAllStringIndex(code, -1) {
			inWaiter := false
			for _, body := range bodies {
				if keychainIoWithin(body, wait[0]) {
					inWaiter = true
				}
			}
			if !inWaiter {
				waits = append(waits, rel+":"+strconv.Itoa(keychainIoLine(code, wait[0]))+
					" ("+keychainIoEnclosingFunc(code, wait[0])+")")
			}
		}
	}
	if 0 < len(waits) {
		t.Fatalf("code that may run on the main actor waits for the keychain queue:\n%s", strings.Join(waits, "\n"))
	}

	deviceManager := keychainIoCode(keychainIoRead(t, keychainIoDeviceManager))
	if !strings.Contains(deviceManager, "readOnDeviceWorkQueue(deviceWorkQueue, bringUp.run)") {
		t.Fatal("the bring-up no longer runs on the device work queue")
	}
	// the bring-up's other run is the tests' seam, initDevice
	initDevice := keychainIoBody(t, keychainIoDeviceManager, deviceManager, "func initDevice(\n        clientJwt: String,\n        deviceSpec: String\n    ) -> Bool {")
	for _, run := range regexp.MustCompile(`\bbringUp\.run\(\)`).FindAllStringIndex(deviceManager, -1) {
		if !keychainIoWithin(initDevice, run[0]) {
			t.Fatalf("%s:%d runs the bring-up outside the device work queue", keychainIoDeviceManager, keychainIoLine(deviceManager, run[0]))
		}
	}
	bringUp := keychainIoBody(t, keychainIoDeviceManager, deviceManager, "func run() -> DeviceBringUpOutcome {")
	if !strings.Contains(deviceManager[bringUp[0]:bringUp[1]], "VPNDeviceFollow.start(device, listeners: $0)") {
		t.Fatal("the bring-up no longer follows the vpn device")
	}
	if declaration := strings.Index(deviceManager, "private struct DeviceBringUp: @unchecked Sendable {"); declaration < 0 ||
		strings.Contains(deviceManager[strings.LastIndex(deviceManager[:declaration-1], "\n")+1:declaration], "@MainActor") {
		t.Fatal("the bring-up is no longer a plain struct off the main actor")
	}
	vpnManager := keychainIoCode(keychainIoRead(t, keychainIoVpnManager))
	// the follow's other start is setDevice's, the tests' seam
	convenience := keychainIoBody(t, keychainIoVpnManager, vpnManager, "convenience init(device: SdkDeviceRemote, settings: VPNManagerSettings = VPNManagerSettings()) {")
	for _, start := range regexp.MustCompile(`\bVPNDeviceFollow\.start\(`).FindAllStringIndex(vpnManager, -1) {
		if !keychainIoWithin(convenience, start[0]) {
			t.Fatalf("%s:%d follows the vpn device outside the bring-up", keychainIoVpnManager, keychainIoLine(vpnManager, start[0]))
		}
	}
}

// The keychain queue is one serial queue, and its answers go back to the
// main actor.
func TestTheKeychainQueueIsSerialAndAnswersOnTheMainActor(t *testing.T) {
	code := keychainIoCode(keychainIoRead(t, keychainIoTunnel))
	queue := keychainIoBody(t, keychainIoTunnel, code, "enum TunnelKeychain {")
	declaration := regexp.MustCompile(`static let queue = DispatchQueue\(label: [^,)]*, qos: \.userInitiated\)`)
	if !declaration.MatchString(code[queue[0]:queue[1]]) || strings.Contains(code[queue[0]:queue[1]], ".concurrent") {
		t.Fatal("the keychain queue is not one serial queue")
	}
	if strings.HasSuffix(strings.TrimSpace(code[:strings.LastIndex(code[:queue[0]], "enum TunnelKeychain")]), "@MainActor") {
		t.Fatal("the keychain queue's calls are isolated to the main actor")
	}
	call := keychainIoBody(t, keychainIoTunnel, code, "private struct TunnelKeychainCall<Value>: @unchecked Sendable {")
	if !strings.Contains(code[call[0]:call[1]], "DispatchQueue.main.async {") {
		t.Fatal("an answer from the keychain queue does not land on the main actor")
	}
	// the stores' keychain functions take no main actor isolation, in
	// whichever source declares them
	storesFound := map[string]bool{}
	for _, rel := range keychainIoAppSources(t) {
		source := keychainIoCode(keychainIoRead(t, rel))
		for _, store := range keychainIoStores {
			body, ok := keychainIoFindBody(source, store)
			if !ok {
				continue
			}
			storesFound[store] = true
			if strings.Contains(source[body[0]:body[1]], "@MainActor") {
				t.Fatalf("%s isolates a function to the main actor", store)
			}
		}
	}
	for _, store := range keychainIoStores {
		if !storesFound[store] {
			t.Fatalf("no app source declares %q; update this contract", store)
		}
	}
}

// The vpn manager's rpc session lands on the main actor only while the start
// that asked for it is still the manager's, and a confirmation only for the
// session it confirmed; the pending timeout is armed for a session connected
// at once only when its confirmed write fails, as when that write ran on the
// main actor, and a session confirmed meanwhile has no deadline.
func TestRpcSessionLandsOnlyForItsStart(t *testing.T) {
	tunnel := keychainIoCode(keychainIoRead(t, keychainIoTunnel))
	keeper := keychainIoBody(t, keychainIoTunnel, tunnel, "final class RpcSessionKeeper {")
	keeperCode := tunnel[keeper[0]:keeper[1]]
	for _, expected := range []string{
		"guard let self, isCurrent() else {",
		"guard let self, self.session == session else {",
		"TunnelKeychain.enqueue { RpcSessionStore.clearPending(session) }",
	} {
		if !strings.Contains(keeperCode, expected) {
			t.Fatalf("the rpc session keeper no longer has %q", expected)
		}
	}
	if !strings.HasSuffix(tunnel[:keeper[0]], "@MainActor\nfinal class RpcSessionKeeper ") {
		t.Fatal("the rpc session keeper is not the main actor's")
	}

	vpnManager := keychainIoCode(keychainIoRead(t, keychainIoVpnManager))
	for _, removed := range []string{"currentRpcSession", "prepareRpcSession", "loadOrCreateRpcSession"} {
		if strings.Contains(vpnManager, removed) {
			t.Fatalf("the vpn manager still keeps its rpc session itself (%s)", removed)
		}
	}
	starts := strings.Count(vpnManager, "self.rpcSessions.prepare(isCurrent:")
	if starts != 2 || strings.Count(vpnManager, "tunnelInstance == self.tunnelInstance\n                }) { preparedRpcSession in") != 1 ||
		!strings.Contains(vpnManager, "self?.tunnelInstance == tunnelInstance\n                }) { [weak self] rpcSession in") {
		t.Fatal("a start's rpc session does not land only while the start is the manager's")
	}
	apply := keychainIoBody(t, keychainIoVpnManager, vpnManager, "private func applyRpcSession(_ session: RpcSession, device: SdkDeviceRemote, tunnelInstance: Int) {")
	applyCode := vpnManager[apply[0]:apply[1]]
	level := strings.Index(applyCode, "if device.getConnected() {\n            confirmSession(armPendingTimeout)\n        } else {\n            armPendingTimeout()\n        }")
	if level < 0 {
		t.Fatal("the level check no longer arms the pending timeout only when the confirmed write fails")
	}
	timeout := strings.Index(applyCode, "let timeoutWork = DispatchWorkItem {")
	confirmed := strings.Index(applyCode, "guard self.rpcSessions.state != .confirmed else { return }\n                if device.getConnected() {")
	if timeout < 0 || confirmed < timeout {
		t.Fatal("the pending timeout gives up a session confirmed after it was armed")
	}
}

const keychainIoBittensorSeam = "app/network/Main/Account/Earnings/BittensorKey/BittensorKeyFlowSeam.swift"

// A call into the payout key's store for the app, or the sdk flow that reads
// it as it is made.
var keychainIoPayoutStoreCall = regexp.MustCompile(`\bBittensorLocalKeyStore\s*\.\s*shared\s*\.\s*(?:needsBackup|forgetNetwork)\s*\(|\bSdkNewBittensorLocalKeyFlow\s*\(|\bneedsBackup\s*\(\s*networkId\s*\)`)

// The opening of a closure the payout key store's queue runs: one handed to
// it, or the read readOnDeviceWorkQueue runs there (not its answer's, which
// opens after `})`), or one the seam hands it (onStoreQueue).
var keychainIoPayoutQueueClosure = regexp.MustCompile(`(?:BittensorLocalKeyStore\s*\.\s*queue\s*\.\s*async\s*\(?|readOnDeviceWorkQueue\s*\(\s*BittensorLocalKeyStore\s*\.\s*queue\s*,|\bonStoreQueue\s*\(?)\s*$`)

// Whether `offset` runs in a closure the payout key store's queue runs, with
// no hop to the main actor between that closure's opening and it.
func keychainIoOnPayoutQueue(code string, offset int) bool {
	braces := keychainIoOpenBraces(code, offset)
	for i := len(braces) - 1; 0 <= i; i -= 1 {
		brace := braces[i]
		lookback := 160
		if brace < lookback {
			lookback = brace
		}
		if keychainIoPayoutQueueClosure.MatchString(code[brace-lookback : brace]) {
			return !keychainIoMainHop.MatchString(code[brace:offset])
		}
	}
	return false
}

// The sdk flow's calls that read the store on their caller's thread, which
// the seam makes only on the store's queue, after the calls made before them
// (a reload, the Key screen's opening, a reveal, a confirmation's start).
var keychainIoPayoutFlowRead = regexp.MustCompile(`\.(?:reload|openScreen|reveal|confirmKeep|confirmDelete)\(`)

// The app's calls into the payout key's store, a keychain read or write each,
// run on the store's queue, never on the main actor: needsBackup and
// forgetNetwork (the sign out's and the account deletion's confirmations, the
// sessions screen's, the account's deletion), and the sdk flow behind the
// Earnings card and the Key screen, which reads the store as it is made and
// for a reload, the screen's opening, a reveal and a confirmation's start
// (SdkBittensorKeyFlow makes it, and every call that changes it, there).
func TestNoPayoutKeyStoreCallOnTheMainActor(t *testing.T) {
	onMainActor := []string{}
	for _, rel := range keychainIoAppSources(t) {
		code := keychainIoCode(keychainIoRead(t, rel))
		exempt := [][2]int{}
		if rel == keychainIoBittensor {
			// the store's own functions make the flows they read through
			exempt = append(exempt, keychainIoBody(t, rel, code, "final class BittensorLocalKeyStore: NSObject, SdkBittensorLocalKeyStoreProtocol {"))
		}
		if signOut := strings.Index(code, "init(needsBackup: @escaping (String?) -> Bool = {"); 0 <= signOut {
			// the stored default, which request runs on the store's queue
			exempt = append(exempt, [2]int{signOut, signOut + strings.Index(code[signOut:], "\n")})
		}
		inExempt := func(offset int) bool {
			for _, body := range exempt {
				if keychainIoWithin(body, offset) {
					return true
				}
			}
			return false
		}
		for _, call := range keychainIoPayoutStoreCall.FindAllStringIndex(code, -1) {
			if !inExempt(call[0]) && !keychainIoOnPayoutQueue(code, call[0]) {
				onMainActor = append(onMainActor, rel+":"+strconv.Itoa(keychainIoLine(code, call[0]))+
					" ("+keychainIoEnclosingFunc(code, call[0])+"): "+strings.TrimSpace(code[call[0]:call[1]]))
			}
		}
		if rel == keychainIoBittensorSeam {
			seam := keychainIoBody(t, rel, code, "final class SdkBittensorKeyFlow: NSObject, BittensorKeyFlowing, SdkBittensorLocalKeyFlowListenerProtocol {")
			for _, call := range keychainIoPayoutFlowRead.FindAllStringIndex(code, -1) {
				if keychainIoWithin(seam, call[0]) && !keychainIoOnPayoutQueue(code, call[0]) {
					onMainActor = append(onMainActor, rel+":"+strconv.Itoa(keychainIoLine(code, call[0]))+
						" ("+keychainIoEnclosingFunc(code, call[0])+"): "+code[call[0]:call[1]])
				}
			}
			runner, ok := keychainIoFindBody(code, "private func onStoreQueue(_ call: @escaping (SdkBittensorLocalKeyFlow) -> Void) {")
			if !ok || !strings.Contains(code[runner[0]:runner[1]], "BittensorLocalKeyStore.queue.async {") {
				onMainActor = append(onMainActor, rel+": the seam has no runner on the store's queue (onStoreQueue)")
			}
		}
	}
	if 0 < len(onMainActor) {
		t.Fatalf("the payout key's store is called outside its queue, where its keychain calls wait on securityd on the main actor or out of order:\n%s",
			strings.Join(onMainActor, "\n"))
	}

	store := keychainIoCode(keychainIoRead(t, keychainIoBittensor))
	if !regexp.MustCompile(`static let queue = DispatchQueue\(label: [^,)]*, qos: \.userInitiated\)`).MatchString(store) || strings.Contains(store, ".concurrent") {
		t.Fatal("the payout key's store has no serial queue of its own")
	}
}
