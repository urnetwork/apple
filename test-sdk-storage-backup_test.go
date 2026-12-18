package main

import (
	"context"
	"fmt"
	"io/fs"
	"os"
	"os/exec"
	"path/filepath"
	"regexp"
	"runtime"
	"strings"
	"syscall"
	"testing"
	"time"
)

// The sdk's storage stays out of backups (owner, 2026-12-18: "Yes, exclude
// from backup"). Every directory the apps hand the sdk as its storage (the
// app's and the tunnel's documents directory, the Mac app provider's
// directory) holds each network space's sign-in token (.auth_state) and the
// device's keys. Until 2026-12-18 nothing marked them, so iCloud backup, Finder
// and iTunes backups and Time Machine copied them, and a restore onto another
// device brought the first device's sign-in and keys with it. Android keeps
// the same storage out of backups and device transfer.
//
// The driver runs the production exclusion (SdkStorageBackup.swift) on a
// synthetic storage tree laid out as the sdk lays out its own, and reads each
// item's mark back from Foundation and from the extended attribute Time
// Machine reads. DeviceManager, PacketTunnelProvider and AppProviderHost need
// the SDK and NetworkExtension and no Xcode runs here, so that each storage
// root is marked before the sdk opens it is read from the source.
// UR_SDK_STORAGE_BACKUP_SOURCE_ROOT runs the same checks against another
// source tree (the tree before the fix fails them).
// Run: GOWORK=off go test -count=1 test-sdk-storage-backup_test.go

func sdkStorageBackupRoots(t *testing.T) (repository string, root string) {
	t.Helper()
	_, source, _, ok := runtime.Caller(0)
	if !ok {
		t.Fatal("cannot locate Apple source")
	}
	repository = filepath.Dir(source)
	root = repository
	if alternate := os.Getenv("UR_SDK_STORAGE_BACKUP_SOURCE_ROOT"); alternate != "" {
		root = alternate
	}
	return repository, root
}

func sdkStorageBackupRead(t *testing.T, rel string) string {
	t.Helper()
	_, root := sdkStorageBackupRoots(t)
	data, err := os.ReadFile(filepath.Join(root, rel))
	if err != nil {
		t.Fatalf("%s: %v", rel, err)
	}
	return string(data)
}

// Builds the driver against the production exclusion and runs `scenario` in a
// bounded process group of its own.
func runSdkStorageBackupScenario(t *testing.T, scenario string, checks int) {
	t.Helper()
	if runtime.GOOS != "darwin" {
		t.Fatal("the sdk storage backup checks need the Apple toolchain")
	}
	repository, root := sdkStorageBackupRoots(t)
	exclusion := filepath.Join(root, "app/network/Shared/SdkStorageBackup.swift")
	if _, err := os.Stat(exclusion); err != nil {
		t.Fatalf("no exclusion of the sdk storage from backups in %s: the sign-in token and device keys are backed up (%v)", root, err)
	}
	temporary := t.TempDir()
	run := func(name string, args ...string) (string, error) {
		ctx, cancel := context.WithTimeout(context.Background(), 120*time.Second)
		defer cancel()
		command := exec.CommandContext(ctx, name, args...)
		command.SysProcAttr = &syscall.SysProcAttr{Setpgid: true}
		command.Cancel = func() error { return syscall.Kill(-command.Process.Pid, syscall.SIGTERM) }
		command.WaitDelay = 5 * time.Second
		output, err := command.CombinedOutput()
		return string(output), err
	}
	binary := filepath.Join(temporary, "sdk-storage-backup")
	if output, err := run("/usr/bin/swiftc", "-swift-version", "5", "-j", "2", "-num-threads", "2",
		"-module-cache-path", filepath.Join(temporary, "module-cache"),
		exclusion,
		filepath.Join(repository, "tests/native/sdk-storage-backup/main.swift"),
		"-o", binary); err != nil {
		t.Fatalf("the driver did not build: %v\n%s", err, output)
	}
	output, err := run(binary, scenario)
	passed := fmt.Sprintf("sdk storage backup, %s: %d checks passed", scenario, checks)
	if err != nil || !strings.Contains(output, passed) {
		t.Fatalf("sdk storage backup checks of %s failed: %v\n%s", scenario, err, output)
	}
	t.Log(strings.TrimSpace(output))
}

// The storage an earlier build left, hidden files and every space directory
// included, is marked excluded from backup at the next launch.
func TestSdkStorageBackupMarksAnEarlierBuildsStorage(t *testing.T) {
	runSdkStorageBackupScenario(t, "earlier-build", 27)
}

// A file the sdk replaced by rename or added since is covered by its
// directory's mark, and gets its own mark again at the next launch.
func TestSdkStorageBackupMarksAgainAtTheNextLaunch(t *testing.T) {
	runSdkStorageBackupScenario(t, "next-launch", 30)
}

// A storage root the sdk has not made yet is made and marked before the sdk's
// first write.
func TestSdkStorageBackupMarksANewRoot(t *testing.T) {
	runSdkStorageBackupScenario(t, "first-launch", 4)
}

// An sdk constructor that takes a storage directory. The no-storage manager
// keeps nothing.
var sdkStorageConstructor = regexp.MustCompile(`\bSdkNew(?:NetworkSpaceManager|NetworkSpaceManagerWithApiAlt|AppProvider)\(`)

// Every storage root a production target hands the sdk is marked excluded
// from backup before the sdk opens it, and there is no other.
func TestSdkStorageRootsAreExcludedBeforeTheSdkOpensThem(t *testing.T) {
	_, root := sdkStorageBackupRoots(t)
	// each root's file, and what it must do in this order
	ordered := map[string][]string{
		// the app, iOS and macOS, App Store and direct download
		"app/network/Shared/ViewModels/DeviceManager.swift": {
			"func run() -> Prepared {",
			"SdkStorageBackup.exclude(directoryPath: storagePath)",
			"SdkNewNetworkSpaceManager(storagePath)",
		},
		// the tunnel: the app extension and the direct-download system extension
		"app/extension/PacketTunnelProvider.swift": {
			"let documentsPath = FileManager.default.urls(",
			"SdkStorageBackup.exclude(directoryPath: documentsPath)",
			"SdkNewNetworkSpaceManager(documentsPath)",
		},
		// the Mac app provider
		"app/network/Shared/AppProvider/AppProviderHost.swift": {
			"guard let storagePath = Self.storagePath(),",
			"SdkNewAppProvider(\n                storagePath,",
			"private static func storagePath() -> String? {",
			"try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)",
			"SdkStorageBackup.exclude(directoryPath: directory.path)",
			"return directory.path",
		},
	}

	found := map[string]int{}
	walked := 0
	for _, dir := range []string{"app/network", "app/extension", "app/widgets", "app/splittunnel", "app/URnetworkLaunchHelper"} {
		err := filepath.WalkDir(filepath.Join(root, dir), func(path string, entry fs.DirEntry, err error) error {
			if err != nil {
				return err
			}
			if entry.IsDir() || !strings.HasSuffix(path, ".swift") {
				return nil
			}
			rel, err := filepath.Rel(root, path)
			if err != nil {
				return err
			}
			walked += 1
			source := sdkStorageBackupRead(t, rel)
			for _, line := range strings.Split(source, "\n") {
				if code, _, _ := strings.Cut(line, "//"); sdkStorageConstructor.MatchString(code) {
					found[rel] += 1
				}
			}
			return nil
		})
		if err != nil {
			t.Fatal(err)
		}
	}
	if walked < 100 {
		t.Fatalf("walked %d app sources: the walk is broken", walked)
	}
	for rel, count := range found {
		if _, ok := ordered[rel]; !ok || count != 1 {
			t.Errorf("%s hands the sdk a storage directory %d times, not marked excluded from backup here", rel, count)
		}
	}
	for rel, steps := range ordered {
		if found[rel] != 1 {
			t.Errorf("%s no longer opens sdk storage: update this test with where it moved", rel)
			continue
		}
		source := sdkStorageBackupRead(t, rel)
		at := 0
		for _, step := range steps {
			next := strings.Index(source[at:], step)
			if next < 0 {
				t.Errorf("%s: no %q after the steps before it: its storage is not marked excluded from backup before the sdk opens it", rel, step)
				break
			}
			at += next + len(step)
		}
	}
}

// The tunnel targets build the exclusion in: the app extension (URnetworkVPN)
// and the direct-download system extension (URnetworkVPNSystem), whose
// folders hold only the extension's sources.
func TestSdkStorageBackupBuiltIntoEveryTunnel(t *testing.T) {
	project := sdkStorageBackupRead(t, "app/app.xcodeproj/project.pbxproj")
	phases := map[string]string{
		"URnetworkVPN":       "D1B95A7D2CEBE76400542E0E /* Sources */ = {",
		"URnetworkVPNSystem": "A1D000242F0D000100000024 /* Sources */ = {",
	}
	for target, phase := range phases {
		start := strings.Index(project, phase)
		if start < 0 {
			t.Errorf("%s: no sources phase %q", target, phase)
			continue
		}
		end := strings.Index(project[start:], "};")
		if end < 0 || !strings.Contains(project[start:start+end], "network/Shared/SdkStorageBackup.swift in Sources") {
			t.Errorf("%s does not build SdkStorageBackup.swift: its storage is not marked excluded from backup", target)
		}
	}
}
