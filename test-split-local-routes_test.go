package main

import (
	"context"
	"os"
	"os/exec"
	"path/filepath"
	"regexp"
	"runtime"
	"slices"
	"strings"
	"testing"
	"time"
)

// The macOS split tunnel proxy decides which of an excluded app's flows the
// tunnel would capture. It kept its own copy of the local destinations
// (private networks, shared address space, link-local, multicast), beside the
// sdk's list (sdk tunnel_local_routes.go) that the packet tunnel excludes. The
// app now sends the sdk's list in the proxy's configuration, and the proxy
// classifies by it. This compiles the real classifier with swiftc and runs it
// against the sdk's list.
// Run: GOWORK=off go test -count=1 test-split-local-routes_test.go
//
// URNETWORK_SDK_SOURCE names the sdk directory when it is not beside this
// repository; without one the fixture below is used as is.

// The sdk's GetTunnelExcludedRoutesIpv4/Ipv6, in the sdk's order.
var splitLocalRoutesIpv4 = []string{
	"10.0.0.0/8", "172.16.0.0/12", "192.168.0.0/16", "100.64.0.0/10",
	"169.254.0.0/16", "224.0.0.0/4", "255.255.255.255/32",
}

var splitLocalRoutesIpv6 = []string{"fe80::/10", "fc00::/7", "ff00::/8"}

func splitLocalRoutesRoot(t *testing.T) string {
	t.Helper()
	_, source, _, ok := runtime.Caller(0)
	if !ok {
		t.Fatal("cannot locate the Apple source")
	}
	return filepath.Dir(source)
}

func TestSplitLocalRoutesFixtureIsTheSdksList(t *testing.T) {
	root := splitLocalRoutesRoot(t)
	sdk := os.Getenv("URNETWORK_SDK_SOURCE")
	if sdk == "" {
		sdk = filepath.Join(root, "..", "sdk")
	}
	data, err := os.ReadFile(filepath.Join(sdk, "tunnel_local_routes.go"))
	if err != nil {
		t.Skipf("no sdk source beside the repository: %v", err)
	}
	source := string(data)
	read := func(name string) []string {
		start := strings.Index(source, "var "+name+" = []netip.Prefix{")
		if start < 0 {
			t.Fatalf("the sdk has no %s", name)
		}
		end := strings.Index(source[start:], "\n}")
		var prefixes []string
		for _, match := range regexp.MustCompile(`MustParsePrefix\("([^"]+)"\)`).FindAllStringSubmatch(source[start:start+end], -1) {
			prefixes = append(prefixes, match[1])
		}
		return prefixes
	}
	if got := read("tunnelExcludedRoutesIpv4"); !slices.Equal(got, splitLocalRoutesIpv4) {
		t.Errorf("sdk ipv4 %v, fixture %v", got, splitLocalRoutesIpv4)
	}
	if got := read("tunnelExcludedRoutesIpv6"); !slices.Equal(got, splitLocalRoutesIpv6) {
		t.Errorf("sdk ipv6 %v, fixture %v", got, splitLocalRoutesIpv6)
	}
}

func TestSplitTunnelProxyClassifiesBySentLocalRoutes(t *testing.T) {
	if runtime.GOOS != "darwin" {
		t.Skip("swiftc needs macOS")
	}
	root := splitLocalRoutesRoot(t)
	temporary := t.TempDir()
	binary := filepath.Join(temporary, "split-local-routes")
	ctx, cancel := context.WithTimeout(context.Background(), 5*time.Minute)
	defer cancel()
	build := exec.CommandContext(ctx, "/usr/bin/swiftc",
		"-swift-version", "5", "-module-cache-path", filepath.Join(temporary, "module-cache"),
		filepath.Join(root, "app/network/Shared/SplitTunnel/SplitTunnelFlowDecision.swift"),
		filepath.Join(root, "app/network/Shared/SplitTunnel/SplitTunnelProxyConfiguration.swift"),
		filepath.Join(root, "tests/native/split-local-routes/main.swift"),
		"-o", binary,
	)
	if output, err := build.CombinedOutput(); err != nil {
		t.Fatalf("swiftc: %v\n%s", err, output)
	}
	output, err := exec.CommandContext(ctx, binary,
		strings.Join(splitLocalRoutesIpv4, ","), strings.Join(splitLocalRoutesIpv6, ",")).CombinedOutput()
	if err != nil || !strings.Contains(string(output), "PASS split local routes") {
		t.Fatalf("local routes: %v\n%s", err, output)
	}
}

// The app sends the sdk's list: the controller's plan carries it, and the
// proxy has no private range of its own.
func TestSplitTunnelProxyKeepsNoLocalListOfItsOwn(t *testing.T) {
	root := splitLocalRoutesRoot(t)
	read := func(rel string) string {
		data, err := os.ReadFile(filepath.Join(root, rel))
		if err != nil {
			t.Fatal(err)
		}
		return strings.Join(strings.Fields(string(data)), " ")
	}
	routes := read("app/network/Shared/SplitTunnel/SplitTunnelLocalRoutes.swift")
	for _, want := range []string{"SdkGetTunnelExcludedRoutesIpv4()", "SdkGetTunnelExcludedRoutesIpv6()"} {
		if !strings.Contains(routes, want) {
			t.Errorf("SplitTunnelLocalRoutes.swift lacks %q", want)
		}
	}
	controller := read("app/network/Shared/SplitTunnel/SplitTunnelProxyController.swift")
	if !strings.Contains(controller, "localRoutesIpv4: SplitTunnelLocalRoutes.ipv4, localRoutesIpv6: SplitTunnelLocalRoutes.ipv6") {
		t.Error("the controller's plan does not carry the sdk's local routes")
	}
	decision := read("app/network/Shared/SplitTunnel/SplitTunnelFlowDecision.swift")
	for _, banned := range []string{"case 0, 10, 127", "192 where", "172 where", "100 where", "0xfe && bytes[1] & 0xc0", "bytes[0] & 0xfe == 0xfc"} {
		if strings.Contains(decision, banned) {
			t.Errorf("SplitTunnelFlowDecision.swift still classifies by its own range %q", banned)
		}
	}
}
