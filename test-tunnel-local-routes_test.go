// The packet tunnel leaves the sdk's local destinations off the tunnel (sdk
// tunnel_local_routes.go: the private networks, link-local, multicast and the
// limited broadcast address on IPv4; link-local, unique local and multicast
// on IPv6), so the router, printers, casting and a NAS stay reachable while
// connected. Before, the provider excluded a literal list of the three
// private IPv4 networks, so link-local, multicast and broadcast went into the
// tunnel. These tests read the provider, run the route conversion it compiles
// against the real NetworkExtension, and keep the test fixtures equal to the
// sdk's list. From the workspace root:
//
//	GOMAXPROCS=2 go test -p 1 -parallel 1 -count=1 apple/test-tunnel-local-routes_test.go
//
// UR_TUNNEL_LOCAL_ROUTES_SOURCE_ROOT runs the same checks against another copy
// of the apple sources, such as a pre-fix export. URNETWORK_SDK_SOURCE names
// the sdk directory when it is not beside this repository.
package main

import (
	"context"
	"net/netip"
	"os"
	"os/exec"
	"path/filepath"
	"regexp"
	"runtime"
	"slices"
	"strings"
	"syscall"
	"testing"
	"time"
)

// The sdk's excluded routes, in the sdk's order.
var tunnelLocalRoutesExcludedIpv4 = []string{
	"10.0.0.0/8",
	"172.16.0.0/12",
	"192.168.0.0/16",
	"169.254.0.0/16",
	"224.0.0.0/4",
	"255.255.255.255/32",
}

var tunnelLocalRoutesExcludedIpv6 = []string{
	"fe80::/10",
	"fc00::/7",
	"ff00::/8",
}

// This checkout's apple directory, and the sources under test: the same
// directory unless the alternate source root is set.
func tunnelLocalRoutesRoots(t *testing.T) (string, string) {
	t.Helper()
	_, source, _, ok := runtime.Caller(0)
	if !ok {
		t.Fatal("cannot locate the tunnel local routes test source")
	}
	appleRoot := filepath.Dir(source)
	sourceRoot := appleRoot
	if alternate := os.Getenv("UR_TUNNEL_LOCAL_ROUTES_SOURCE_ROOT"); alternate != "" {
		sourceRoot = alternate
	}
	return appleRoot, sourceRoot
}

// Source text without its comments, so a check reads code only.
func tunnelLocalRoutesCode(t *testing.T, path string) string {
	t.Helper()
	data, err := os.ReadFile(path)
	if err != nil {
		t.Fatal(err)
	}
	code := regexp.MustCompile(`(?s)/\*.*?\*/`).ReplaceAllString(string(data), "")
	return regexp.MustCompile(`(?m)//.*$`).ReplaceAllString(code, "")
}

// One bounded command in its own process group, so a hung compiler or
// program cannot outlive the test.
func tunnelLocalRoutesRun(t *testing.T, stdin string, name string, args ...string) string {
	t.Helper()
	ctx, cancel := context.WithTimeout(context.Background(), 90*time.Second)
	defer cancel()
	command := exec.CommandContext(ctx, name, args...)
	command.SysProcAttr = &syscall.SysProcAttr{Setpgid: true}
	command.Cancel = func() error { return syscall.Kill(-command.Process.Pid, syscall.SIGTERM) }
	command.WaitDelay = 5 * time.Second
	command.Stdin = strings.NewReader(stdin)
	output, err := command.CombinedOutput()
	if err != nil {
		t.Fatalf("%s failed: %v\n%s", name, err, output)
	}
	return string(output)
}

// The provider builds both families' excluded routes from the sdk's list,
// inside the block that runs only when the tunnel captures traffic, after the
// default route. No literal route list is left in the provider or in the
// route file. Fails on the pre-fix provider, which spelled out the three
// private IPv4 networks.
func TestTunnelLocalRoutesComeFromTheSdk(t *testing.T) {
	_, sourceRoot := tunnelLocalRoutesRoots(t)
	provider := tunnelLocalRoutesCode(t, filepath.Join(sourceRoot, "app/extension/PacketTunnelProvider.swift"))
	start := strings.Index(provider, "private func makeTunnelNetworkSettingsPlan(")
	end := strings.Index(provider, "networkSettings.ipv6Settings = ipv6Settings")
	if start < 0 || end < start {
		t.Fatal("PacketTunnelProvider.swift no longer has makeTunnelNetworkSettingsPlan; update this contract")
	}
	plan := provider[start:end]

	type family struct {
		settings      string
		includedRoute string
		sdkFunction   string
		parser        string
	}
	for _, f := range []family{
		{settings: "ipv4Settings", includedRoute: "ipv4Settings.includedRoutes = [NEIPv4Route.default()]", sdkFunction: "SdkGetTunnelExcludedRoutesIpv4()", parser: "parse: tunnelIpv4Routes"},
		{settings: "ipv6Settings", includedRoute: "ipv6Settings.includedRoutes = [NEIPv6Route.default()]", sdkFunction: "SdkGetTunnelExcludedRoutesIpv6()", parser: "parse: tunnelIpv6Routes"},
	} {
		assignments := regexp.MustCompile(`(?m)^[ \t]*`+regexp.QuoteMeta(f.settings)+`\.excludedRoutes = .*$`).FindAllStringIndex(plan, -1)
		if len(assignments) != 1 {
			t.Errorf("%s.excludedRoutes is assigned %d times in makeTunnelNetworkSettingsPlan, want 1", f.settings, len(assignments))
			continue
		}
		assignment := plan[assignments[0][0]:assignments[0][1]]
		if !strings.Contains(assignment, f.sdkFunction) || !strings.Contains(assignment, f.parser) {
			t.Errorf("%s.excludedRoutes is not the sdk's list through the route parser: %s", f.settings, strings.TrimSpace(assignment))
		}
		capture := strings.LastIndex(plan[:assignments[0][0]], "if capture {")
		included := strings.LastIndex(plan[:assignments[0][0]], f.includedRoute)
		if capture < 0 || included < capture || strings.Contains(plan[capture:assignments[0][0]], "\n        }") {
			t.Errorf("%s.excludedRoutes is not set after the default route inside the capture block", f.settings)
		}
	}
	for _, literal := range []string{"NEIPv4Route(destinationAddress:", "NEIPv6Route(destinationAddress:"} {
		if strings.Contains(provider, literal) {
			t.Errorf("PacketTunnelProvider.swift still builds a literal route (%s)", literal)
		}
	}

	routes := tunnelLocalRoutesCode(t, filepath.Join(sourceRoot, "app/extension/TunnelIpv6Routes.swift"))
	for _, match := range regexp.MustCompile(`"([^"\\]*)"`).FindAllStringSubmatch(routes, -1) {
		if _, err := netip.ParsePrefix(match[1]); err == nil {
			t.Errorf("TunnelIpv6Routes.swift spells a route of its own: %q", match[1])
		}
		if _, err := netip.ParseAddr(match[1]); err == nil {
			t.Errorf("TunnelIpv6Routes.swift spells an address of its own: %q", match[1])
		}
	}
}

// The route file compiled against the real NetworkExtension turns each of the
// sdk's routes into the NEIPv4Route or NEIPv6Route the tunnel installs, drops
// anything that is not a canonical network prefix, and leaves local addresses
// off the tunnel while public ones, the shared address space and the tunnel's
// own resolvers stay on it.
func TestTunnelLocalRoutesBecomeNetworkExtensionRoutes(t *testing.T) {
	if runtime.GOOS != "darwin" {
		t.Fatal("the route conversion checks require the Apple SDK")
	}
	_, sourceRoot := tunnelLocalRoutesRoots(t)
	temporary := t.TempDir()
	main := `import Foundation
import NetworkExtension

// Lines in: "4 <route>", "6 <route>" or "a <address>". Lines out: what the
// route file makes of each, the address answers against every route kept.
var routesIpv4: [TunnelIpv4Route] = []
var routesIpv6: [TunnelIpv6Route] = []
while let line = readLine() {
    let parts = line.split(separator: " ", maxSplits: 1).map(String.init)
    let value = parts.count == 2 ? parts[1] : ""
    switch parts.first {
    case "4":
        let parsed = tunnelIpv4Routes([value])
        routesIpv4 += parsed
        print("4 \(value) -> " + (parsed.first.map { "\($0.neRoute.destinationAddress) \($0.neRoute.destinationSubnetMask)" } ?? "dropped"))
    case "6":
        let parsed = tunnelIpv6Routes([value])
        routesIpv6 += parsed
        print("6 \(value) -> " + (parsed.first.map { "\($0.neRoute.destinationAddress) \($0.neRoute.destinationNetworkPrefixLength.intValue)" } ?? "dropped"))
    case "a":
        let excluded = routesIpv4.contains { tunnelIpv4RouteContains($0, value) } || routesIpv6.contains { tunnelIpv6RouteContains($0, value) }
        print("a \(value) -> " + (excluded ? "excluded" : "captured"))
    default:
        print("? \(line)")
    }
}
`
	if err := os.WriteFile(filepath.Join(temporary, "main.swift"), []byte(main), 0600); err != nil {
		t.Fatal(err)
	}
	program := filepath.Join(temporary, "tunnel-local-routes")
	tunnelLocalRoutesRun(t, "", "/usr/bin/swiftc", "-swift-version", "5", "-j", "2", "-num-threads", "2",
		"-module-cache-path", filepath.Join(temporary, "module-cache"),
		filepath.Join(sourceRoot, "app/extension/TunnelIpv6Routes.swift"),
		filepath.Join(temporary, "main.swift"), "-o", program)

	wantRouteAnswers := map[string]string{
		"4 10.0.0.0/8":         "10.0.0.0 255.0.0.0",
		"4 172.16.0.0/12":      "172.16.0.0 255.240.0.0",
		"4 192.168.0.0/16":     "192.168.0.0 255.255.0.0",
		"4 169.254.0.0/16":     "169.254.0.0 255.255.0.0",
		"4 224.0.0.0/4":        "224.0.0.0 240.0.0.0",
		"4 255.255.255.255/32": "255.255.255.255 255.255.255.255",
		"6 fe80::/10":          "fe80:: 10",
		"6 fc00::/7":           "fc00:: 7",
		"6 ff00::/8":           "ff00:: 8",
	}
	inputs := []string{}
	for _, route := range tunnelLocalRoutesExcludedIpv4 {
		inputs = append(inputs, "4 "+route)
	}
	for _, route := range tunnelLocalRoutesExcludedIpv6 {
		inputs = append(inputs, "6 "+route)
	}
	// not canonical network prefixes, or loopback, which iOS refuses: dropped
	for _, route := range []string{"10.0.0.1/8", "10.0.0.0/33", "10.0.0.0", "10.0.0.0/+8", "10.0.0.0/08", "010.0.0.0/8", "10.0.0/8", "fe80::/10", "127.0.0.0/8"} {
		inputs = append(inputs, "4 "+route)
		wantRouteAnswers["4 "+route] = "dropped"
	}
	for _, route := range []string{"fe80::1/10", "fe80::/129", "fe80::", "fe80::%en0/10", "10.0.0.0/8", "FE80::/10", "fe80:0::/10", "::1/128"} {
		inputs = append(inputs, "6 "+route)
		wantRouteAnswers["6 "+route] = "dropped"
	}
	wantAddrAnswers := map[string]string{
		"10.1.2.3": "excluded", "172.31.255.254": "excluded", "192.168.1.1": "excluded",
		"169.254.1.1": "excluded", "169.254.169.254": "excluded", "224.0.0.251": "excluded",
		"239.255.255.250": "excluded", "255.255.255.255": "excluded",
		"fe80::1": "excluded", "fd00:7572:6e65:1234::abcd": "excluded", "ff02::fb": "excluded", "ff05::c": "excluded",
		"65.49.70.65": "captured", "1.1.1.1": "captured", "100.64.0.1": "captured", "169.255.0.1": "captured",
		"172.32.0.1": "captured", "223.255.255.255": "captured", "255.255.255.254": "captured", "127.0.0.1": "captured",
		"2001:db8::65:49:70:65": "captured", "2606:4700:4700::1111": "captured", "fec0::1": "captured", "::1": "captured",
	}
	addrs := []string{}
	for addr := range wantAddrAnswers {
		addrs = append(addrs, addr)
	}
	slices.Sort(addrs)
	for _, addr := range addrs {
		inputs = append(inputs, "a "+addr)
	}

	output := tunnelLocalRoutesRun(t, strings.Join(inputs, "\n")+"\n", program)
	lines := strings.Split(strings.TrimSpace(output), "\n")
	if len(lines) != len(inputs) {
		t.Fatalf("%d answers for %d inputs:\n%s", len(lines), len(inputs), output)
	}
	for i, line := range lines {
		input, answer, ok := strings.Cut(line, " -> ")
		if !ok || input != inputs[i] {
			t.Fatalf("answer %d is %q for input %q", i, line, inputs[i])
		}
		want := wantRouteAnswers[input]
		if strings.HasPrefix(input, "a ") {
			want = wantAddrAnswers[strings.TrimPrefix(input, "a ")]
		}
		if answer != want {
			t.Errorf("%s -> %s, want %s", input, answer, want)
		}
	}
}

// The test fixtures (this file's and the Swift tests') equal the sdk's list,
// read from the sdk beside this repository. Skipped without one.
func TestTunnelLocalRoutesFixturesAgreeWithTheSdk(t *testing.T) {
	appleRoot, sourceRoot := tunnelLocalRoutesRoots(t)
	sdkFile := filepath.Join(filepath.Dir(appleRoot), "sdk", "tunnel_local_routes.go")
	if dir := os.Getenv("URNETWORK_SDK_SOURCE"); dir != "" {
		sdkFile = filepath.Join(dir, "tunnel_local_routes.go")
	}
	if _, err := os.Stat(sdkFile); err != nil {
		t.Skipf("no sdk tunnel_local_routes.go beside this repository (set URNETWORK_SDK_SOURCE): %v", err)
	}
	sdk := tunnelLocalRoutesCode(t, sdkFile)
	sdkRoutes := func(name string) []string {
		block := regexp.MustCompile(`(?s)var ` + name + ` = \[\]netip\.Prefix\{(.*?)\n\}`).FindStringSubmatch(sdk)
		if block == nil {
			t.Fatalf("%s has no %s; update this contract", sdkFile, name)
		}
		routes := []string{}
		for _, match := range regexp.MustCompile(`netip\.MustParsePrefix\("([^"]+)"\)`).FindAllStringSubmatch(block[1], -1) {
			routes = append(routes, match[1])
		}
		return routes
	}
	swiftTests := tunnelLocalRoutesCode(t, filepath.Join(sourceRoot, "app/networkTests/TunnelIpv6RoutesTests.swift"))
	swiftRoutes := func(name string) []string {
		block := regexp.MustCompile(`(?s)static let ` + name + ` = \[(.*?)\]`).FindStringSubmatch(swiftTests)
		if block == nil {
			t.Fatalf("TunnelIpv6RoutesTests.swift has no %s fixture; update this contract", name)
		}
		routes := []string{}
		for _, match := range regexp.MustCompile(`"([^"]+)"`).FindAllStringSubmatch(block[1], -1) {
			routes = append(routes, match[1])
		}
		return routes
	}
	type family struct {
		sdkName   string
		swiftName string
		goFixture []string
	}
	for _, f := range []family{
		{sdkName: "tunnelExcludedRoutesIpv4", swiftName: "sdkExcludedRoutesIpv4", goFixture: tunnelLocalRoutesExcludedIpv4},
		{sdkName: "tunnelExcludedRoutesIpv6", swiftName: "sdkExcludedRoutesIpv6", goFixture: tunnelLocalRoutesExcludedIpv6},
	} {
		want := sdkRoutes(f.sdkName)
		if !slices.Equal(f.goFixture, want) {
			t.Errorf("this test's %s fixture is %v, the sdk's list is %v", f.sdkName, f.goFixture, want)
		}
		if got := swiftRoutes(f.swiftName); !slices.Equal(got, want) {
			t.Errorf("TunnelIpv6RoutesTests.swift's %s is %v, the sdk's list is %v", f.swiftName, got, want)
		}
	}
}
