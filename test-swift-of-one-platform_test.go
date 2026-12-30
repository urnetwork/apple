package main

import (
	"context"
	"os"
	"os/exec"
	"path/filepath"
	"runtime"
	"strings"
	"syscall"
	"testing"
	"time"
)

// Production Swift that no other check here gave to a compiler, and that kept
// the app from building for days: each is compiled against a small stand-in for
// the sdk and run (tests/native/<name>). No Xcode runs.
// UR_SWIFT_SOURCE_ROOT runs the same checks against another source tree.
// Run: GOWORK=off go test -count=1 test-swift-of-one-platform_test.go

// Compiles `source` (after `edit`) with tests/native/<name>/main.swift, and runs it.
func runSwiftOfOnePlatform(t *testing.T, name, source string, edit func(string) string) {
	t.Helper()
	if runtime.GOOS != "darwin" {
		t.Fatal("this needs the Apple toolchain")
	}
	_, here, _, ok := runtime.Caller(0)
	if !ok {
		t.Fatal("cannot locate the Apple source")
	}
	root := filepath.Dir(here)
	fixtures := filepath.Join(root, "tests/native", name)
	if alternate := os.Getenv("UR_SWIFT_SOURCE_ROOT"); alternate != "" {
		root = alternate
	}
	data, err := os.ReadFile(filepath.Join(root, "app/network", source))
	if err != nil {
		t.Fatal(err)
	}
	temporary := t.TempDir()
	production := filepath.Join(temporary, filepath.Base(source))
	if err := os.WriteFile(production, []byte(edit(string(data))), 0o600); err != nil {
		t.Fatal(err)
	}
	run := func(program string, args ...string) string {
		t.Helper()
		ctx, cancel := context.WithTimeout(context.Background(), 300*time.Second)
		defer cancel()
		command := exec.CommandContext(ctx, program, args...)
		command.SysProcAttr = &syscall.SysProcAttr{Setpgid: true}
		command.Cancel = func() error { return syscall.Kill(-command.Process.Pid, syscall.SIGTERM) }
		command.WaitDelay = 5 * time.Second
		output, err := command.CombinedOutput()
		if err != nil {
			t.Fatalf("%s: %v\n%s", filepath.Base(program), err, output)
		}
		return string(output)
	}
	common := []string{"-swift-version", "5", "-j", "2", "-num-threads", "2", "-module-cache-path", filepath.Join(temporary, "module-cache")}
	run("/usr/bin/swiftc", append(common, "-emit-library", "-emit-module", "-module-name", "URnetworkSdk",
		"-emit-module-path", filepath.Join(temporary, "URnetworkSdk.swiftmodule"),
		filepath.Join(fixtures, "URnetworkSdk.swift"), "-o", filepath.Join(temporary, "libURnetworkSdk.dylib"))...)
	binary := filepath.Join(temporary, "check")
	run("/usr/bin/swiftc", append(common, production, filepath.Join(fixtures, "main.swift"),
		"-I", temporary, "-L", temporary, "-lURnetworkSdk", "-Xlinker", "-rpath", "-Xlinker", temporary, "-o", binary)...)
	if output := run(binary); !strings.Contains(output, "all right") {
		t.Errorf("%s:\n%s", name, output)
	}
}

// Only a build for the iPhone compiles GivenFolderFiles.swift, and it didn't:
// the file's own closure went on to another closure that may not keep it. Here
// it is compiled for the Mac, whose file coordination is the same, and does its
// work on a folder: reads, makes, replaces and deletes, and never leaves it.
func TestGivenFolderFilesCompileAndStayInTheirFolder(t *testing.T) {
	runSwiftOfOnePlatform(t, "given-folders", "Shared/Sidecar/Core/GivenFolderFiles.swift", func(source string) string {
		const phone = "#if os(iOS)"
		if strings.Count(source, phone) != 1 {
			t.Fatalf("GivenFolderFiles.swift doesn't have one %q", phone)
		}
		return strings.Replace(source, phone, "#if os(macOS)", 1)
	})
}

// A Team without sign-in keys has the empty set of them. Its initializer
// returned without making one, which no compiler takes. The values alone are
// compiled here, not the views under them.
func TestATeamWithoutSignInKeysHasTheEmptySet(t *testing.T) {
	runSwiftOfOnePlatform(t, "team-sign-in-keys", "Main/Sidecar/Team/TeamSignInKeys.swift", func(source string) string {
		values, _, found := strings.Cut(source, "\nenum TeamSignInKeyWords {")
		if !found {
			t.Fatal("TeamSignInKeys.swift has no enum TeamSignInKeyWords after its values")
		}
		return values
	})
}
