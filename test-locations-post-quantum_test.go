package main

import (
	"io/fs"
	"os"
	"path/filepath"
	"runtime"
	"strings"
	"testing"
)

// With post-quantum encryption on, the default since 2026-11-24, the location
// list holds only the locations with post-quantum supply, on every app. The
// rule lives in the sdk's LocationsViewController (its request asks with
// require_modern_provider, and a change of the setting asks again;
// locations_api_post_quantum_test.go). This app never opened the controller:
// it fetched the list through its own api calls, sending only the query, so it
// listed every location, the ones a post-quantum device can never connect to
// included (owner 2026-12-08: "Fix now, through the SDK").
//
// The device here is the network extension's, so the list opens on the api
// (Api.OpenLocationsViewController), and the app tells it the setting of the
// profile it connects with. Swift that cannot be compiled here, so this reads
// the sources:
//   - the store opens the controller on the api, tells it the setting before
//     the first request, and asks it for the query;
//   - the main screen tells the store the device manager's setting, the
//     current one and each change;
//   - no Swift source fetches or buckets the list itself any more.
// Run: GOWORK=off go test -count=1 test-locations-post-quantum_test.go

// The root of the apple repo.
func locationsPostQuantumRoot(t *testing.T) string {
	t.Helper()
	_, source, _, ok := runtime.Caller(0)
	if !ok {
		t.Fatal("cannot locate the Apple source")
	}
	return filepath.Dir(source)
}

// The code of a Swift source with its comments gone, every run of white space
// one space: a word in a comment is not code.
func locationsPostQuantumCode(source string) string {
	var lines []string
	for _, line := range strings.Split(source, "\n") {
		trimmed := strings.TrimSpace(line)
		if strings.HasPrefix(trimmed, "//") || strings.HasPrefix(trimmed, "*") || strings.HasPrefix(trimmed, "/*") {
			continue
		}
		if i := strings.Index(line, " // "); i >= 0 {
			line = line[:i]
		}
		lines = append(lines, line)
	}
	return strings.Join(strings.Fields(strings.Join(lines, "\n")), " ")
}

func locationsPostQuantumRead(t *testing.T, rel string) string {
	t.Helper()
	data, err := os.ReadFile(filepath.Join(locationsPostQuantumRoot(t), rel))
	if err != nil {
		t.Fatal(err)
	}
	return locationsPostQuantumCode(string(data))
}

// The text from `from` to the first `to` after it.
func locationsPostQuantumSection(t *testing.T, where, code, from, to string) string {
	t.Helper()
	start := strings.Index(code, from)
	if start < 0 {
		t.Fatalf("%s no longer has %q", where, from)
	}
	end := strings.Index(code[start:], to)
	if end < 0 {
		t.Fatalf("%s: no %q after %q", where, to, from)
	}
	return code[start : start+end+len(to)]
}

// Each part occurs after the one before it.
func locationsPostQuantumInOrder(t *testing.T, where, code string, parts ...string) {
	t.Helper()
	at := 0
	for _, part := range parts {
		i := strings.Index(code[at:], part)
		if i < 0 {
			t.Fatalf("%s: %q is missing, or not after %q", where, part, parts)
		}
		at += i + len(part)
	}
}

const locationsPostQuantumStore = "app/network/Shared/ViewModels/ProviderListStore.swift"

func TestLocationListOpensTheSdkControllerOnTheApi(t *testing.T) {
	service := locationsPostQuantumRead(t, "app/network/Shared/Services/UrApiService/UrApiService.swift")
	if !strings.Contains(service, "func openLocationsViewController() -> SdkLocationsViewController? { api?.openLocationsViewController() }") {
		t.Fatal("UrApiService no longer opens the sdk's location list on its api")
	}
	protocol := locationsPostQuantumRead(t, "app/network/Shared/Services/UrApiService/UrApiServiceProtocol.swift")
	if !strings.Contains(protocol, "func openLocationsViewController() -> SdkLocationsViewController?") {
		t.Fatal("UrApiServiceProtocol no longer offers the location list's opener")
	}

	store := locationsPostQuantumRead(t, locationsPostQuantumStore)
	open := locationsPostQuantumSection(t, locationsPostQuantumStore, store,
		"private func openViewController() -> SdkLocationsViewController? {", "self.viewController = viewController")
	// the setting before the listener and before any request
	locationsPostQuantumInOrder(t, "openViewController", open,
		"urApiService.openLocationsViewController()",
		"viewController.setPostQuantumEncryption(postQuantumEncryption)",
		"viewController.add(LocationsFeedListener",
	)
	filter := locationsPostQuantumSection(t, locationsPostQuantumStore, store,
		"func filterLocations(_ query: String) async -> Result<Void, Error> {", "waiters.append(continuation)")
	locationsPostQuantumInOrder(t, "filterLocations", filter,
		"openViewController()",
		"viewController.filterLocations(query)",
	)
	set := locationsPostQuantumSection(t, locationsPostQuantumStore, store,
		"func setPostQuantumEncryption(_ postQuantumEncryption: Bool) {", "}")
	if !strings.Contains(set, "viewController?.setPostQuantumEncryption(postQuantumEncryption)") {
		t.Fatal("a change of the setting no longer reaches an open controller")
	}
}

func TestMainScreenTellsTheLocationListThePostQuantumSetting(t *testing.T) {
	main := locationsPostQuantumRead(t, "app/network/Main/MainView.swift")
	if !strings.Contains(main, "ProviderListStore( urApiService: urApiService, postQuantumEncryption: SdkDefaultPostQuantumEncryption.boolValue )") {
		t.Fatal("the main location list no longer starts from the default profile's post-quantum setting")
	}
	receive := locationsPostQuantumSection(t, "MainView.swift", main,
		".onReceive(deviceManager.$postQuantumEncryption)", "}")
	if !strings.Contains(receive, "providerListStore.setPostQuantumEncryption(postQuantumEncryption)") {
		t.Fatal("the main screen no longer tells the location list the device manager's post-quantum setting")
	}
}

// The fetch, its filter and its buckets are the sdk's: no Swift source asks
// the api for the list or buckets an answer itself.
func TestNoSwiftSourceFetchesTheLocationListItself(t *testing.T) {
	root := filepath.Join(locationsPostQuantumRoot(t), "app")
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
		code := locationsPostQuantumCode(string(data))
		for _, copy := range []string{"SdkGetFilteredLocationsFromResult", "SdkFindLocationsArgs", ".findProviderLocations(", "getAllProviders(", "searchProviders("} {
			if strings.Contains(code, copy) {
				rel, _ := filepath.Rel(locationsPostQuantumRoot(t), path)
				t.Errorf("%s still has %q: the location list is the sdk controller's", rel, copy)
			}
		}
		return nil
	})
	if err != nil {
		t.Fatal(err)
	}
}
