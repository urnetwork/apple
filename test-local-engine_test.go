package main

import (
	"archive/zip"
	"bytes"
	"crypto/sha256"
	"encoding/hex"
	"os"
	"os/exec"
	"path/filepath"
	"regexp"
	"runtime"
	"slices"
	"strings"
	"testing"
)

// The engine for AI models on the device itself is our own build, which engine.sh puts beside Package.swift from a folder,
// each file on its pin. These tests run the script with made-up files and their pins: nothing is fetched, and Xcode isn't
// used. What counts: a file that is missing or another ends it with a sentence, and the engine that was there before stays
// as it was; and neither the script nor the package names anybody else's engine.
// Run: GOWORK=off go test -count=1 test-local-engine_test.go

const localEngineFolder = "app/URnetworkLocalEngine"

func localEngineSource(t *testing.T, name string) string {
	t.Helper()
	_, source, _, ok := runtime.Caller(0)
	if !ok {
		t.Fatal("cannot locate the Apple source")
	}
	data, err := os.ReadFile(filepath.Join(filepath.Dir(source), localEngineFolder, name))
	if err != nil {
		t.Fatal(err)
	}
	return string(data)
}

// name's zip, which holds a framework with content, and its SHA-256
func localEngineZip(t *testing.T, name string, content string) ([]byte, string) {
	t.Helper()
	written := &bytes.Buffer{}
	writer := zip.NewWriter(written)
	for _, file := range []struct{ path, content string }{{"Info.plist", "<plist/>\n"}, {"library", content}} {
		entry, err := writer.Create(name + ".xcframework/" + file.path)
		if err != nil {
			t.Fatal(err)
		}
		if _, err := entry.Write([]byte(file.content)); err != nil {
			t.Fatal(err)
		}
	}
	if err := writer.Close(); err != nil {
		t.Fatal(err)
	}
	sum := sha256.Sum256(written.Bytes())
	return written.Bytes(), hex.EncodeToString(sum[:])
}

type localEngineHarness struct {
	t       *testing.T
	folder  string // a checkout's URnetworkLocalEngine
	release string // UR_ENGINE_FILES_DIR
	pins    map[string]string
}

func newLocalEngineHarness(t *testing.T, content string) *localEngineHarness {
	t.Helper()
	self := &localEngineHarness{t: t, folder: t.TempDir(), release: t.TempDir(), pins: map[string]string{}}
	self.put(content)
	return self
}

// Both zips in the release's folder, and the script with their pins.
func (self *localEngineHarness) put(content string) {
	self.t.Helper()
	if err := os.MkdirAll(filepath.Join(self.release, "apple"), 0o755); err != nil {
		self.t.Fatal(err)
	}
	script := localEngineSource(self.t, "engine.sh")
	for _, name := range []string{"CLiteRTLM", "CLiteRTLM_mac"} {
		data, pin := localEngineZip(self.t, name, content)
		self.pins[name] = pin
		if err := os.WriteFile(filepath.Join(self.release, "apple", name+".xcframework.zip"), data, 0o644); err != nil {
			self.t.Fatal(err)
		}
		line := regexp.MustCompile(`(?m)^(PINS=")?` + name + ` [^"\n]*`)
		if count := len(line.FindAllString(script, -1)); count != 1 {
			self.t.Fatalf("engine.sh has %d pins for %s", count, name)
		}
		script = line.ReplaceAllString(script, "${1}"+name+" "+pin)
	}
	if err := os.WriteFile(filepath.Join(self.folder, "engine.sh"), []byte(script), 0o755); err != nil {
		self.t.Fatal(err)
	}
}

func (self *localEngineHarness) run(release string) (int, string) {
	self.t.Helper()
	command := exec.Command("/bin/bash", filepath.Join(self.folder, "engine.sh"))
	command.Env = []string{"PATH=/usr/bin:/bin:/usr/sbin:/sbin", "TMPDIR=" + self.t.TempDir()}
	if release != "" {
		command.Env = append(command.Env, "UR_ENGINE_FILES_DIR="+release)
	}
	output, err := command.CombinedOutput()
	if err != nil && command.ProcessState == nil {
		self.t.Fatal(err)
	}
	return command.ProcessState.ExitCode(), string(output)
}

// What both frameworks hold, "" for one that isn't there, and everything in build/.
func (self *localEngineHarness) there() (contents []string, names []string) {
	self.t.Helper()
	for _, name := range []string{"CLiteRTLM", "CLiteRTLM_mac"} {
		data, _ := os.ReadFile(filepath.Join(self.folder, "build", name+".xcframework", "library"))
		contents = append(contents, string(data))
	}
	entries, _ := os.ReadDir(filepath.Join(self.folder, "build"))
	for _, entry := range entries {
		names = append(names, entry.Name())
	}
	return contents, names
}

func TestLocalEngineComesFromTheFolderOnItsPins(t *testing.T) {
	harness := newLocalEngineHarness(t, "first")
	if code, output := harness.run(harness.release); code != 0 {
		t.Fatalf("engine.sh ended with %d: %s", code, output)
	}
	contents, names := harness.there()
	if !slices.Equal(contents, []string{"first", "first"}) || !slices.Equal(names, []string{"CLiteRTLM.xcframework", "CLiteRTLM_mac.xcframework", "made"}) {
		t.Errorf("build/ has %q with %q", names, contents)
	}
	// it is kept on the same pins, without the folder
	if code, output := harness.run(""); code != 0 || !strings.Contains(output, "there already") {
		t.Errorf("the engine that is there wasn't kept: %d %s", code, output)
	}
	// new pins take their own files
	harness.put("second")
	if code, output := harness.run(harness.release); code != 0 {
		t.Fatalf("engine.sh ended with %d: %s", code, output)
	}
	if contents, _ := harness.there(); !slices.Equal(contents, []string{"second", "second"}) {
		t.Errorf("after new pins build/ has %q", contents)
	}
}

func TestLocalEngineRefusesAMissingOrAnotherFile(t *testing.T) {
	for _, c := range []struct {
		name   string
		change func(harness *localEngineHarness, file string) error
		folder bool
		says   string
	}{
		{"no folder named", func(*localEngineHarness, string) error { return nil }, false, "The engine for local models is missing: name the folder"},
		{"no file", func(_ *localEngineHarness, file string) error { return os.Remove(file) }, true, "The engine for local models is missing: there is no "},
		{"an empty file", func(_ *localEngineHarness, file string) error { return os.WriteFile(file, nil, 0o644) }, true, "The engine for local models is missing: there is no "},
		{"another file", func(harness *localEngineHarness, file string) error {
			data, _ := localEngineZip(harness.t, "CLiteRTLM_mac", "another")
			return os.WriteFile(file, data, 0o644)
		}, true, "isn't the engine that this app was made for"},
	} {
		// an engine of older pins is there, and has to stay whole
		harness := newLocalEngineHarness(t, "older")
		if code, output := harness.run(harness.release); code != 0 {
			t.Fatalf("engine.sh ended with %d: %s", code, output)
		}
		harness.put("newer")
		if err := c.change(harness, filepath.Join(harness.release, "apple", "CLiteRTLM_mac.xcframework.zip")); err != nil {
			t.Fatal(err)
		}
		release := ""
		if c.folder {
			release = harness.release
		}
		code, output := harness.run(release)
		if code == 0 || !strings.Contains(output, c.says) {
			t.Errorf("%s: engine.sh ended with %d: %s", c.name, code, output)
		}
		contents, names := harness.there()
		if !slices.Equal(contents, []string{"older", "older"}) || len(names) != 3 {
			t.Errorf("%s: build/ has %q with %q", c.name, names, contents)
		}
	}
}

func TestLocalEngineIsNobodyElses(t *testing.T) {
	script, manifest := localEngineSource(t, "engine.sh"), localEngineSource(t, "Package.swift")
	for name, text := range map[string]string{"engine.sh": script, "Package.swift": manifest} {
		if strings.Contains(text, "google-ai-edge") {
			t.Errorf("%s takes the engine from its publisher", name)
		}
	}
	for _, name := range []string{"CLiteRTLM", "CLiteRTLM_mac"} {
		if !strings.Contains(manifest, `path: "build/`+name+`.xcframework"`) {
			t.Errorf("Package.swift doesn't take %s from where engine.sh puts it", name)
		}
	}
	if address := regexp.MustCompile(`(?m)^ADDRESS=(.*)$`).FindStringSubmatch(script); address == nil || address[1] != "" && !strings.HasPrefix(address[1], "https://github.com/urnetwork/litert-lm/releases/download/") {
		t.Errorf("engine.sh fetches from %q", address)
	}
}
