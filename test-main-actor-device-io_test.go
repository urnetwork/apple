package main

import (
	"io/fs"
	"os"
	"path/filepath"
	"regexp"
	"runtime"
	"strconv"
	"strings"
	"testing"
)

// The device's bring-up does its local state i/o off the main actor
// (factury crash/ios ROOT-CAUSES I2, the residual): the startup kept the
// running tunnel's instance with a write that syncs to disk, and the publish
// read the stored jwt from the local state's files, both on the main actor,
// which waits on the disk then. The bring-up (DeviceBringUp.run, on the device
// work queue) makes the write, under its retirement fence, and reads the jwt;
// the main actor only applies what it read.
//
// The stored sign-in's other reads follow it: the jwt the manager shows again
// after a jwt refresh, a sign-out's teardown or a startup without a device
// (updateParsedJwt), and the stored authentication the startup decides on
// (initializeStoredAuthentication). The local state reads each under its auth
// lock, which a write holds while it syncs the file to disk, so each waited
// for that sync on the main actor. They run on the device work queue too, and
// what they read lands only while nothing newer was read, shown or started.
//
// Read from the source, since DeviceManager needs the SDK, SwiftUI and the
// rest of the app: no root test can run it, and no Xcode runs here. The scan
// for the reads covers every app source, not a list of call sites, so a new
// read on the main actor anywhere fails it.
// Run: GOWORK=off go test -count=1 test-main-actor-device-io_test.go

func mainActorIoRead(t *testing.T, rel string) string {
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

// The part of text from `from` up to the first `to` after it; fatal when
// either is missing, so a contract cannot pass on an empty slice.
func mainActorIoBetween(t *testing.T, where, text, from, to string) string {
	t.Helper()
	start := strings.Index(text, from)
	if start < 0 {
		t.Fatalf("%s no longer has %q", where, from)
	}
	part := text[start:]
	end := strings.Index(part[len(from):], to)
	if end < 0 {
		t.Fatalf("%s has nothing after %q up to %q", where, from, to)
	}
	return part[:len(from)+end]
}

const mainActorIoDeviceManager = "app/network/Shared/ViewModels/DeviceManager.swift"

// The startup restores the running tunnel's instance in the bring-up, not on
// the main actor where it parses it.
func TestStartupKeepsTheTunnelInstanceOffTheMainActor(t *testing.T) {
	source := mainActorIoRead(t, mainActorIoDeviceManager)

	// the main actor's part of the startup, up to the tests' own seam
	startup := mainActorIoBetween(t, mainActorIoDeviceManager, source,
		"let finishInitialization = {", "guard let initializeDevice else {")
	if strings.Contains(startup, "setInstanceId(") {
		t.Fatal("the startup writes the tunnel's instance on the main actor: the write syncs to disk")
	}
	bringUpCall := mainActorIoBetween(t, mainActorIoDeviceManager, source,
		"guard let initializeDevice else {", "admitted:")
	if !strings.Contains(bringUpCall, "activeTunnelInstanceId: activeTunnelInstanceId") {
		t.Fatal("the startup does not hand the tunnel's instance to the bring-up")
	}

	run := mainActorIoBetween(t, mainActorIoDeviceManager, source,
		"func run() -> DeviceBringUpOutcome {", "let newDevice = SdkNewDeviceRemoteWithDefaults(")
	restore := strings.Index(run, "restoreActiveTunnelInstanceId(")
	snapshot := strings.Index(run, "getAuthStateSnapshot()")
	if restore < 0 || snapshot < 0 || snapshot < restore {
		t.Fatal("the bring-up does not keep the tunnel's instance before it reads the instance it builds the device for")
	}
	if !strings.Contains(run[restore:], "retirement: retirement") {
		t.Fatal("the bring-up keeps the tunnel's instance outside its retirement fence: a retired one would write after a sign-out")
	}
	restoreFunc := mainActorIoBetween(t, mainActorIoDeviceManager, source,
		"static func restoreActiveTunnelInstanceId(", "\n    }\n")
	if !strings.Contains(restoreFunc, "retirement.unlessRetired({ try localState.setInstanceId(instanceId) })") {
		t.Fatal("the restore does not write under the retirement fence")
	}
}

// The publish applies the jwt the bring-up read, and reads no local state
// file itself.
func TestDevicePublishReadsNoJwtFileOnTheMainActor(t *testing.T) {
	source := mainActorIoRead(t, mainActorIoDeviceManager)

	publish := mainActorIoBetween(t, mainActorIoDeviceManager, source,
		"private func publishDevice(_ built: DeviceBringUpResult", "\n    }\n")
	for _, read := range []string{"updateParsedJwt()", "parseByJwt(", "getByJwt()", "getLocalState()"} {
		if strings.Contains(publish, read) {
			t.Fatalf("the publish on the main actor reads the local state (%s)", read)
		}
	}
	if !strings.Contains(publish, "applyParsedJwt(built.parsedJwt, storedByJwt: built.storedByJwt)") {
		t.Fatal("the publish does not apply the jwt the bring-up read")
	}

	run := mainActorIoBetween(t, mainActorIoDeviceManager, source,
		"func run() -> DeviceBringUpOutcome {", "return .built(DeviceBringUpResult(")
	if !strings.Contains(run, "localState.parseByJwt()") || !strings.Contains(run, "localState.getByJwt()") {
		t.Fatal("the bring-up does not read the stored jwt")
	}
}

// The local state's reads of the stored sign-in, each of which reads its file
// under the local state's auth lock: the auth snapshot (also a space's), the
// stored jwt parsed, and the stored jwt itself, read from a local state. The
// api's getByJwt answers its own copy in memory and is not one.
var mainActorIoAuthRead = regexp.MustCompile(`\.getAuthStateSnapshot\(|\.parseByJwt\(|(?:localState|getLocalState\(\)\??|LocalState\(\)\??)\.getByJwt\(`)

// The readers that run off the main actor, on the device work queue, by the
// file that has them: the bring-up, and the stored sign-in's reads the main
// actor hands there (StoredSignInRead.swift). Only in their bodies may a read
// of the stored sign-in's files appear. A reader renamed or gone only makes
// the scan stricter: its reads count as the main actor's.
var mainActorIoOffMainReaders = map[string][]string{
	mainActorIoDeviceManager: {
		"func run() -> DeviceBringUpOutcome {",
	},
	mainActorIoStoredSignInRead: {
		"static func read(_ localState: SdkLocalState) -> StoredJwtRead {",
		"static func read(_ localState: SdkLocalState) -> StoredAuthenticationRead {",
	},
}

const mainActorIoStoredSignInRead = "app/network/Shared/ViewModels/StoredSignInRead.swift"

// A call of a stored sign-in reader, which runs only as the read a
// readOnDeviceWorkQueue hands to the device work queue.
var mainActorIoStoredSignInReaderCall = regexp.MustCompile(`\b(?:StoredJwtRead|StoredAuthenticationRead)\.read\(`)

// The index just past the string literal that opens at `start` (a quote),
// its interpolations, and the strings within them, included.
func mainActorIoSkipString(text string, start int) int {
	if strings.HasPrefix(text[start:], `"""`) {
		end := strings.Index(text[start+3:], `"""`)
		if end < 0 {
			return len(text)
		}
		return start + 3 + end + 3
	}
	i := start + 1
	for i < len(text) {
		switch text[i] {
		case '\\':
			if i+1 < len(text) && text[i+1] == '(' {
				// an interpolation: to its closing parenthesis
				depth := 1
				i += 2
				for i < len(text) && 0 < depth {
					switch text[i] {
					case '"':
						i = mainActorIoSkipString(text, i)
						continue
					case '(':
						depth += 1
					case ')':
						depth -= 1
					}
					i += 1
				}
				continue
			}
			i += 2
		case '"':
			return i + 1
		case '\n':
			// not a single line string after all; resume after it
			return i
		default:
			i += 1
		}
	}
	return i
}

// The bodies of the declarations each of `signatures` starts in `text`, as
// [start, end) offsets from the opening brace through the matching closing
// one, skipping comments and string literals. Fatal when a signature or its
// body is missing, so a contract cannot pass on an empty body.
func mainActorIoBodies(t *testing.T, where, text string, signatures []string) [][2]int {
	t.Helper()
	bodies := [][2]int{}
	for _, signature := range signatures {
		at := strings.Index(text, signature)
		if at < 0 {
			t.Fatalf("%s no longer has %q; update this contract", where, signature)
		}
		open := at + strings.LastIndex(signature, "{")
		if !strings.HasSuffix(signature, "{") || open < at {
			t.Fatalf("signature %q does not open its body", signature)
		}
		depth := 0
		end := -1
		for i := open; i < len(text) && end < 0; {
			switch {
			case strings.HasPrefix(text[i:], "//"):
				next := strings.IndexByte(text[i:], '\n')
				if next < 0 {
					i = len(text)
				} else {
					i += next
				}
			case strings.HasPrefix(text[i:], "/*"):
				// block comments nest in Swift
				nested := 0
				for i < len(text) {
					if strings.HasPrefix(text[i:], "/*") {
						nested += 1
						i += 2
					} else if strings.HasPrefix(text[i:], "*/") {
						nested -= 1
						i += 2
						if nested == 0 {
							break
						}
					} else {
						i += 1
					}
				}
			case text[i] == '"':
				i = mainActorIoSkipString(text, i)
			case text[i] == '{':
				depth += 1
				i += 1
			case text[i] == '}':
				depth -= 1
				i += 1
				if depth == 0 {
					end = i
				}
			default:
				i += 1
			}
		}
		if end < 0 {
			t.Fatalf("%s: the body of %q does not close", where, signature)
		}
		bodies = append(bodies, [2]int{open, end})
	}
	return bodies
}

// The name of the function declared last before `offset`, for a failure.
func mainActorIoEnclosingFunc(text string, offset int) string {
	at := strings.LastIndex(text[:offset], "func ")
	if at < 0 {
		return "(no function)"
	}
	name := text[at+len("func "):]
	if end := strings.IndexAny(name, "(<"); 0 <= end {
		name = name[:end]
	}
	return name
}

// The app's swift sources outside its tests, relative to the repository.
func mainActorIoAppSources(t *testing.T) []string {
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
	if !strings.Contains(strings.Join(sources, "\n"), mainActorIoDeviceManager) {
		t.Fatalf("the app sources found do not include %s: the walk is broken", mainActorIoDeviceManager)
	}
	return sources
}

// No app code on the main actor reads the stored sign-in's files: every read
// of the auth snapshot or the stored jwt is in a reader on the device work
// queue. DeviceManager is the main actor's, and so are the app's view models
// and views; a read anywhere else in them waited on the local state's auth
// lock, which a write holds through its sync to disk.
func TestNoMainActorCodeReadsTheStoredSignInFiles(t *testing.T) {
	onMainActor := []string{}
	for _, rel := range mainActorIoAppSources(t) {
		source := mainActorIoRead(t, rel)
		readers := []string{}
		for _, reader := range mainActorIoOffMainReaders[rel] {
			if strings.Contains(source, reader) {
				readers = append(readers, reader)
			}
		}
		bodies := mainActorIoBodies(t, rel, source, readers)
		for _, read := range mainActorIoAuthRead.FindAllStringIndex(source, -1) {
			offMain := false
			for _, body := range bodies {
				if body[0] <= read[0] && read[1] <= body[1] {
					offMain = true
				}
			}
			if !offMain {
				line := strings.Count(source[:read[0]], "\n") + 1
				onMainActor = append(onMainActor, rel+":"+strconv.Itoa(line)+" ("+mainActorIoEnclosingFunc(source, read[0])+"): "+source[read[0]:read[1]])
			}
		}
		for _, call := range mainActorIoStoredSignInReaderCall.FindAllStringIndex(source, -1) {
			lineStart := strings.LastIndex(source[:call[0]], "\n") + 1
			if !strings.Contains(source[lineStart:call[0]], "readOnDeviceWorkQueue(") {
				line := strings.Count(source[:call[0]], "\n") + 1
				onMainActor = append(onMainActor, rel+":"+strconv.Itoa(line)+" ("+mainActorIoEnclosingFunc(source, call[0])+"): "+
					source[call[0]:call[1]]+" outside a read handed to the device work queue")
			}
		}
	}
	if 0 < len(onMainActor) {
		t.Fatalf("the main actor reads the stored sign-in's files, which wait on the local state's auth lock:\n%s",
			strings.Join(onMainActor, "\n"))
	}
}

// The jwt the manager shows is read on the device work queue and shown on
// the main actor only while nothing newer was read or shown since the read
// started: not over a published device's own read (publishDevice), a later
// read, or another space. A read of the jwt a sign-out's teardown wiped never
// loses to one started before it.
func TestStoredJwtReadShowsOnlyTheNewest(t *testing.T) {
	source := mainActorIoRead(t, mainActorIoDeviceManager)

	update := mainActorIoBetween(t, mainActorIoDeviceManager, source,
		"private func updateParsedJwt() {", "\n    }\n")
	if !strings.Contains(update, "readOnDeviceWorkQueue(deviceWorkQueue,") ||
		!strings.Contains(update, "StoredJwtRead.read(") {
		t.Fatal("the stored jwt is not read on the device work queue")
	}
	revision := strings.Index(update, "storedJwtRevision += 1")
	read := strings.Index(update, "readOnDeviceWorkQueue(")
	if revision < 0 || read < revision {
		t.Fatal("a read does not advance the revision as it starts: an older read in flight would land over it")
	}
	if !strings.Contains(update[read:], "self.storedJwtRevision == revision") {
		t.Fatal("a read lands without checking that nothing newer was read or shown since it started")
	}

	apply := mainActorIoBetween(t, mainActorIoDeviceManager, source,
		"private func applyParsedJwt(_ parsedJwt: SdkByJwt?, storedByJwt: String) {", "\n    }\n")
	if !strings.Contains(apply, "storedJwtRevision += 1") {
		t.Fatal("a jwt shown (a published device's own read) does not retire the reads in flight")
	}

	space := mainActorIoBetween(t, mainActorIoDeviceManager, source,
		"@Published private(set) var networkSpace: SdkNetworkSpace? {", "\n    }\n")
	if !strings.Contains(space, "storedJwtRevision += 1") {
		t.Fatal("a space's reads in flight land after the space was replaced")
	}
}

// The startup reads the stored authentication on the device work queue, and
// decides on it (sign-in, retry, or the device's bring-up) only while that
// startup still owns the sign-in in its space: a logout, an accepted login,
// another space or a newer startup retires it meanwhile, as before the read
// left the main actor.
func TestStoredAuthenticationStartupReadsOffTheMainActor(t *testing.T) {
	source := mainActorIoRead(t, mainActorIoDeviceManager)

	startup := mainActorIoBetween(t, mainActorIoDeviceManager, source,
		"func initializeStoredAuthentication(", "\n    }\n")
	read := strings.Index(startup, "readOnDeviceWorkQueue(deviceWorkQueue,")
	if read < 0 || !strings.Contains(startup, "StoredAuthenticationRead.read(") {
		t.Fatal("the startup does not read the stored authentication on the device work queue")
	}
	landed := startup[read:]
	guards := strings.Index(landed, "guard let self, self.storedAuthenticationStartupOwner === owner,")
	if guards < 0 ||
		!strings.Contains(landed[guards:], "self.networkSpace === networkSpace") ||
		!strings.Contains(landed[guards:], "!self.isLoggingOut") {
		t.Fatal("the startup decides on its read without checking it still owns the sign-in in its space")
	}
	// each outcome decides as the main actor decided when it read the
	// snapshot itself: an unreadable store or a sign-in without its client
	// credential is retried with the session kept, an empty store signs in,
	// and a client credential brings its device up
	// (test-stored-sign-in-read_test.go pins the outcomes)
	for _, outcome := range []struct {
		match     string
		decisions []string
	}{
		{"case .unavailable, .incomplete:", []string{"self.failStoredAuthenticationStartup()"}},
		{"case .empty:", []string{"self.retireStoredAuthenticationStartup()", "self.markInitializedWithoutDevice()"}},
		{"case .client(let clientJwt):", []string{"self.initDeviceFromStoredAuthentication(", "clientJwt: clientJwt,", "owner: owner,"}},
	} {
		at := strings.Index(landed, outcome.match)
		if at < 0 || at < guards {
			t.Fatalf("the startup does not decide %q after the read lands, under its owner's check", outcome.match)
		}
		decided := landed[at+len(outcome.match):]
		if next := strings.Index(decided, "case ."); 0 <= next {
			decided = decided[:next]
		}
		last := -1
		for _, decision := range outcome.decisions {
			next := strings.Index(decided, decision)
			if next < 0 || next < last {
				t.Fatalf("the startup's %q does not decide %s, in order, as it did on the main actor", outcome.match, strings.Join(outcome.decisions, " then "))
			}
			last = next
		}
	}
	// the main actor's part before the read: the space and its local state,
	// with no read of the files
	if strings.Contains(startup[:read], "getAuthStateSnapshot") {
		t.Fatal("the startup reads the auth snapshot on the main actor")
	}
}
