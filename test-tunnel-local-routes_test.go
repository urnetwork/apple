// The packet tunnel leaves the sdk's local destinations off the tunnel (sdk
// tunnel_local_routes.go: the private networks, the shared address space,
// link-local, multicast and the limited broadcast address on IPv4;
// link-local, unique local and multicast on IPv6), so the router, printers,
// casting and a NAS stay reachable while connected. Before, the provider
// excluded a literal list of the three private IPv4 networks, so link-local,
// multicast and broadcast went into the tunnel.
//
// These tests read the provider, and build the tunnel's
// NEPacketTunnelNetworkSettings with the real builder
// (app/extension/TunnelNetworkSettingsBuilder.swift, compiled against the
// real NetworkExtension) for every mode the tunnel has, from the sdk's own
// list, and read back what the settings object holds. From the workspace
// root:
//
//	GOMAXPROCS=2 go test -p 1 -parallel 1 -count=1 apple/test-tunnel-local-routes_test.go
//
// UR_TUNNEL_LOCAL_ROUTES_SOURCE_ROOT runs the same checks against another copy
// of the apple sources, such as a pre-fix export. URNETWORK_SDK_SOURCE names
// the sdk directory when it is not beside this repository; without one the
// tests build from this file's copy of the sdk's list, which
// TestTunnelLocalRoutesFixturesAgreeWithTheSdk holds to the sdk, and so do
// build.sh and the nightly, with the sdk's tools/localroutescopy.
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
	"strconv"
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
	"100.64.0.0/10",
	"169.254.0.0/16",
	"224.0.0.0/4",
	"255.255.255.255/32",
}

var tunnelLocalRoutesExcludedIpv6 = []string{
	"fe80::/10",
	"fc00::/7",
	"ff00::/8",
}

// The tunnel's DNS stand-ins, the addresses the sdk hands the platform by
// default (connect's DefaultDnsUpgradeMaskAddress and
// DefaultDnsUpgradeMaskAddressIpv6). The tunnel's UpgradeMux answers them, so
// a query sent to them goes to the tunnel resolver.
var tunnelLocalRoutesDnsStandIns = []string{"65.49.70.65", "2001:db8::65:49:70:65"}

// A probe address in every excluded range: the ranges' own protocol
// addresses (the router's, the cloud metadata address, the mdns, llmnr and
// ssdp groups, the broadcast address, a carrier nat's).
var tunnelLocalRoutesLocalProbes = []string{
	"10.0.0.1",
	"172.16.0.1", "172.31.255.254",
	"192.168.1.1",
	"100.64.0.1", "100.127.255.254",
	"169.254.1.1", "169.254.169.254",
	"224.0.0.251", "224.0.0.252", "239.255.255.250",
	"255.255.255.255",
	"fe80::1",
	"fc00::1", "fd00::1",
	"ff02::fb", "ff02::1:3",
}

// Destinations the default routes still capture: documentation addresses for
// the public internet, the neighbors of the excluded ranges, and the tunnel's
// DNS stand-ins.
var tunnelLocalRoutesCapturedProbes = []string{
	"192.0.2.1", "198.51.100.1", "203.0.113.1",
	"100.63.255.255", "100.128.0.0", "169.255.0.1", "172.32.0.1", "223.255.255.255", "255.255.255.254",
	"2001:db8::1", "2001:db8:ffff::1", "fec0::1",
	"65.49.70.65", "2001:db8::65:49:70:65",
}

// One way the tunnel runs, as the provider sees it. `capture` is the sdk's
// DeviceLocal.TunnelCapturesTraffic for the mode (a connect intended, a
// destination, or the kill switch; sdk device_local_tunnel_capture_test.go
// pins it), `dnsClaimed` the sdk's GetTunnelDnsClaimed (a destination whose
// resolver runs, or the kill switch holding traffic with no exit; sdk
// dns_tunnel_claimed_test.go pins it), and `excludedApps` the macOS split-tunnel
// proxy's excluded apps. Per-app split tunnel exists only on macOS: iOS
// leaves per-app VPN to managed devices, and its split rules match addresses
// in the sdk's packet path, not routes.
type tunnelLocalRoutesMode struct {
	name         string
	capture      bool
	dnsClaimed   bool
	excludedApps []string
}

// Every mode. The kill switch changes the plan only while there is no exit:
// with one, the tunnel captures for the connection either way.
var tunnelLocalRoutesModes = []tunnelLocalRoutesMode{
	{name: "connected", capture: true, dnsClaimed: true},
	{name: "connecting before the exit is up", capture: true, dnsClaimed: false},
	{name: "kill switch on, connected", capture: true, dnsClaimed: true},
	{name: "kill switch on, no exit", capture: true, dnsClaimed: true},
	{name: "kill switch off, connected", capture: true, dnsClaimed: true},
	{name: "per-app split tunnel (macOS), connected", capture: true, dnsClaimed: true, excludedApps: []string{"com.example.excluded"}},
	{name: "provide only", capture: false, dnsClaimed: false},
}

// The tunnel's own addresses in every plan: a private address on its /24 and
// the tunnel's ULA on its /64, as the sdk draws them.
const (
	tunnelLocalRoutesIpv4Address      = "10.0.2.1"
	tunnelLocalRoutesIpv6Address      = "fd00:7572:6e65:1234::1"
	tunnelLocalRoutesIpv6PrefixLength = 64
	tunnelLocalRoutesMtu              = 1280
)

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

// The sdk's tunnel_local_routes.go: URNETWORK_SDK_SOURCE (a directory), or
// the sdk beside this repository. Empty without one.
func tunnelLocalRoutesSdkFile(appleRoot string) string {
	sdkFile := filepath.Join(filepath.Dir(appleRoot), "sdk", "tunnel_local_routes.go")
	if dir := os.Getenv("URNETWORK_SDK_SOURCE"); dir != "" {
		sdkFile = filepath.Join(dir, "tunnel_local_routes.go")
	}
	if _, err := os.Stat(sdkFile); err != nil {
		return ""
	}
	return sdkFile
}

// One of the sdk's lists (tunnelExcludedRoutesIpv4 or tunnelExcludedRoutesIpv6),
// in its order, as the sdk's GetTunnelExcludedRoutesIpv4/Ipv6 hand it out.
func tunnelLocalRoutesSdkList(t *testing.T, sdkFile string, name string) []string {
	t.Helper()
	sdk := tunnelLocalRoutesCode(t, sdkFile)
	block := regexp.MustCompile(`(?s)var ` + name + ` = \[\]netip\.Prefix\{(.*?)\n\}`).FindStringSubmatch(sdk)
	if block == nil {
		t.Fatalf("%s has no %s; update this contract", sdkFile, name)
	}
	routes := []string{}
	for _, match := range regexp.MustCompile(`netip\.MustParsePrefix\("([^"]+)"\)`).FindAllStringSubmatch(block[1], -1) {
		routes = append(routes, match[1])
	}
	if len(routes) == 0 {
		t.Fatalf("%s's %s holds no routes; update this contract", sdkFile, name)
	}
	return routes
}

// The lists the provider reads from the sdk at run time
// (SdkGetTunnelExcludedRoutesIpv4/Ipv6): the sdk's own, or this file's copy
// when there is no sdk to read.
func tunnelLocalRoutesSdkLists(t *testing.T) ([]string, []string) {
	t.Helper()
	appleRoot, _ := tunnelLocalRoutesRoots(t)
	sdkFile := tunnelLocalRoutesSdkFile(appleRoot)
	if sdkFile == "" {
		t.Logf("no sdk tunnel_local_routes.go beside this repository (set URNETWORK_SDK_SOURCE): building from this file's copy")
		return tunnelLocalRoutesExcludedIpv4, tunnelLocalRoutesExcludedIpv6
	}
	return tunnelLocalRoutesSdkList(t, sdkFile, "tunnelExcludedRoutesIpv4"), tunnelLocalRoutesSdkList(t, sdkFile, "tunnelExcludedRoutesIpv6")
}

// Builds a program from the real settings builder, the route conversion,
// the provider's DNS gate and the split-tunnel proxy's flow decision,
// compiled against the real NetworkExtension. Lines in, fields split by "|":
//
//	plan|<mode>|<capture 0|1>|<dns claimed 0|1>|<ipv4 address>|<ipv6 address>|<ipv6 prefix length>|<mtu>|<sdk ipv4 list>|<sdk ipv6 list>|<advertised dns>|<provider|handed>
//	flow|<excluded apps>|<signing identifier>|<address>|<sdk ipv4 list>|<sdk ipv6 list>
//
// with lists comma separated. A "provider" plan hands the builder what
// makeTunnelNetworkSettingsPlan does (the sdk's lists and the device's DNS
// only when it captures, the DNS only while the sdk claims it); a
// "handed" plan hands it the lists and the DNS as they are. Each plan is
// answered with what the settings object holds, read back from
// NetworkExtension, and "end"; each flow with the proxy's verdict. A flow
// is decided as the split tunnel extension decides it: against the
// configuration the app writes (the excluded apps and the sdk's lists,
// SplitTunnelProxyController), read back as the extension reads its
// providerConfiguration, with the destination and the matcher
// SplitTunnelProxyProvider.apply makes of it.
func tunnelLocalRoutesProbe(t *testing.T) string {
	t.Helper()
	if runtime.GOOS != "darwin" {
		t.Fatal("the tunnel settings checks require the Apple SDK")
	}
	_, sourceRoot := tunnelLocalRoutesRoots(t)
	temporary := t.TempDir()
	main := `import Foundation
import Network
import NetworkExtension

func fields(_ text: String) -> [String] {
    text.isEmpty ? [] : text.split(separator: ",", omittingEmptySubsequences: false).map(String.init)
}

while let line = readLine() {
    let parts = line.split(separator: "|", omittingEmptySubsequences: false).map(String.init)
    switch parts.first {
    case "plan" where parts.count == 12:
        let capture = parts[2] == "1"
        var excludedRoutesIpv4 = fields(parts[8])
        var excludedRoutesIpv6 = fields(parts[9])
        var dnsServers = fields(parts[10])
        if parts[11] == "provider" {
            // makeTunnelNetworkSettingsPlan: the sdk's lists and the device's
            // DNS only when the plan captures, and the DNS only while the
            // sdk claims it (getTunnelDnsClaimed)
            excludedRoutesIpv4 = capture ? excludedRoutesIpv4 : []
            excludedRoutesIpv6 = capture ? excludedRoutesIpv6 : []
            dnsServers = capture ? tunnelOwnedDnsServers(dnsClaimed: parts[3] == "1", advertised: dnsServers) : []
        }
        let build = tunnelNetworkSettings(
            capture: capture,
            ipv4Address: parts[4],
            ipv6Address: parts[5],
            ipv6PrefixLength: Int(parts[6])!,
            excludedRoutesIpv4: excludedRoutesIpv4,
            excludedRoutesIpv6: excludedRoutesIpv6,
            dnsServers: dnsServers,
            mtu: Int32(parts[7])!
        )
        let settings = build.settings
        print("plan \(parts[1])")
        print("remote \(settings.tunnelRemoteAddress)")
        if let ipv4 = settings.ipv4Settings {
            for (address, mask) in zip(ipv4.addresses, ipv4.subnetMasks) {
                print("ipv4 address \(address) \(mask)")
            }
            for route in ipv4.includedRoutes ?? [] {
                print("ipv4 included \(route.destinationAddress) \(route.destinationSubnetMask)")
            }
            for route in ipv4.excludedRoutes ?? [] {
                print("ipv4 excluded \(route.destinationAddress) \(route.destinationSubnetMask)")
            }
        }
        if let ipv6 = settings.ipv6Settings {
            for (address, length) in zip(ipv6.addresses, ipv6.networkPrefixLengths) {
                print("ipv6 address \(address) \(length.intValue)")
            }
            for route in ipv6.includedRoutes ?? [] {
                print("ipv6 included \(route.destinationAddress) \(route.destinationNetworkPrefixLength.intValue)")
            }
            for route in ipv6.excludedRoutes ?? [] {
                print("ipv6 excluded \(route.destinationAddress) \(route.destinationNetworkPrefixLength.intValue)")
            }
        }
        if let dns = settings.dnsSettings {
            print("dns settings")
            for server in dns.servers {
                print("dns server \(server)")
            }
            for domain in dns.matchDomains ?? [] {
                print("dns match [\(domain)]")
            }
        }
        print("mtu \(settings.mtu?.intValue ?? -1)")
        for entry in build.droppedRoutesIpv4 {
            print("dropped ipv4 \(entry)")
        }
        for entry in build.droppedRoutesIpv6 {
            print("dropped ipv6 \(entry)")
        }
        print("end")
    case "flow" where parts.count == 6:
        // the configuration the app writes, as the extension reads it back
        let written = SplitTunnelProxyConfiguration(
            excludedApps: fields(parts[1]),
            localRoutesIpv4: fields(parts[4]),
            localRoutesIpv6: fields(parts[5])
        )
        let configuration = SplitTunnelProxyConfiguration(providerConfiguration: written.providerConfiguration) ?? .empty
        // SplitTunnelProxyProvider.apply: no local destinations, no excluded app
        let destination = configuration.destination
        let matcher = SplitTunnelAppMatcher(excludedApps: destination.isEmpty ? [] : configuration.excludedApps)
        // the proxy's destinationTunneled, from the address's bytes
        var tunneled: Bool? = nil
        if let address = IPv4Address(parts[3]) {
            tunneled = destination.isTunneled(ipv4: Array(address.rawValue))
        } else if let address = IPv6Address(parts[3]) {
            tunneled = destination.isTunneled(ipv6: Array(address.rawValue))
        }
        let verdict = SplitTunnelFlowDecision.verdict(
            signingIdentifier: parts[2],
            destinationTunneled: tunneled,
            isBound: false,
            matcher: matcher
        )
        print("flow \(parts[2]) \(parts[3]) tunneled=\(tunneled.map { String($0) } ?? "nil") verdict=\(verdict == .relay ? "relay" : "decline")")
    default:
        print("? \(line)")
    }
}
`
	if err := os.WriteFile(filepath.Join(temporary, "main.swift"), []byte(main), 0600); err != nil {
		t.Fatal(err)
	}
	program := filepath.Join(temporary, "tunnel-settings")
	tunnelLocalRoutesRun(t, "", "/usr/bin/swiftc", "-swift-version", "5", "-j", "2", "-num-threads", "2",
		"-module-cache-path", filepath.Join(temporary, "module-cache"),
		filepath.Join(sourceRoot, "app/extension/TunnelNetworkSettingsBuilder.swift"),
		filepath.Join(sourceRoot, "app/extension/TunnelIpv6Routes.swift"),
		filepath.Join(sourceRoot, "app/extension/TunnelLocalStateIdentity.swift"),
		filepath.Join(sourceRoot, "app/network/Shared/SplitTunnel/SplitTunnelFlowDecision.swift"),
		filepath.Join(sourceRoot, "app/network/Shared/SplitTunnel/SplitTunnelProxyConfiguration.swift"),
		filepath.Join(temporary, "main.swift"), "-o", program)
	return program
}

// What one plan's NEPacketTunnelNetworkSettings holds.
type tunnelLocalRoutesPlan struct {
	mode            string
	remote          string
	ipv4Addresses   []string
	ipv6Addresses   []string
	ipv4Included    []netip.Prefix
	ipv4Excluded    []netip.Prefix
	ipv6Included    []netip.Prefix
	ipv6Excluded    []netip.Prefix
	dnsSettings     bool
	dnsServers      []string
	matchDomains    []string
	mtu             int
	droppedIpv4     []string
	droppedIpv6     []string
	unexpectedLines []string
}

// A dotted IPv4 route and mask, or an IPv6 route and prefix length, as a
// prefix; false for a mask that is not contiguous or a route with host bits.
func tunnelLocalRoutesPrefix(address string, maskOrLength string) (netip.Prefix, bool) {
	addr, err := netip.ParseAddr(address)
	if err != nil {
		return netip.Prefix{}, false
	}
	length := 0
	if addr.Is4() {
		mask, err := netip.ParseAddr(maskOrLength)
		if err != nil || !mask.Is4() {
			return netip.Prefix{}, false
		}
		maskBytes := mask.As4()
		value := uint32(maskBytes[0])<<24 | uint32(maskBytes[1])<<16 | uint32(maskBytes[2])<<8 | uint32(maskBytes[3])
		for value&0x80000000 != 0 {
			length += 1
			value <<= 1
		}
		if value != 0 {
			return netip.Prefix{}, false
		}
	} else {
		length, err = strconv.Atoi(maskOrLength)
		if err != nil {
			return netip.Prefix{}, false
		}
	}
	prefix := netip.PrefixFrom(addr, length)
	return prefix, prefix.IsValid() && prefix == prefix.Masked()
}

// Runs the probe for the given modes, each built from the sdk's lists and
// gated as the provider gates them ("provider") or handed as they are
// ("handed"), and reads back their plans in order.
func tunnelLocalRoutesPlans(t *testing.T, program string, modes []tunnelLocalRoutesMode, excludedIpv4 []string, excludedIpv6 []string, dnsServers []string, gate string) []tunnelLocalRoutesPlan {
	t.Helper()
	bit := func(value bool) string {
		if value {
			return "1"
		}
		return "0"
	}
	inputs := []string{}
	for _, mode := range modes {
		inputs = append(inputs, strings.Join([]string{
			"plan", mode.name, bit(mode.capture), bit(mode.dnsClaimed),
			tunnelLocalRoutesIpv4Address, tunnelLocalRoutesIpv6Address,
			strconv.Itoa(tunnelLocalRoutesIpv6PrefixLength), strconv.Itoa(tunnelLocalRoutesMtu),
			strings.Join(excludedIpv4, ","), strings.Join(excludedIpv6, ","), strings.Join(dnsServers, ","), gate,
		}, "|"))
	}
	output := tunnelLocalRoutesRun(t, strings.Join(inputs, "\n")+"\n", program)
	plans := []tunnelLocalRoutesPlan{}
	var plan *tunnelLocalRoutesPlan
	for _, line := range strings.Split(strings.TrimSpace(output), "\n") {
		fields := strings.Fields(line)
		switch {
		case len(fields) == 0:
		case fields[0] == "plan":
			plans = append(plans, tunnelLocalRoutesPlan{mode: strings.TrimPrefix(line, "plan ")})
			plan = &plans[len(plans)-1]
		case plan == nil:
			t.Fatalf("output outside a plan: %q", line)
		case fields[0] == "end":
			plan = nil
		case fields[0] == "remote" && len(fields) == 2:
			plan.remote = fields[1]
		case (fields[0] == "ipv4" || fields[0] == "ipv6") && len(fields) == 4 && fields[1] == "address":
			if fields[0] == "ipv4" {
				plan.ipv4Addresses = append(plan.ipv4Addresses, fields[2]+" "+fields[3])
			} else {
				plan.ipv6Addresses = append(plan.ipv6Addresses, fields[2]+" "+fields[3])
			}
		case (fields[0] == "ipv4" || fields[0] == "ipv6") && len(fields) == 4 && (fields[1] == "included" || fields[1] == "excluded"):
			prefix, ok := tunnelLocalRoutesPrefix(fields[2], fields[3])
			if !ok {
				t.Fatalf("%s: the settings hold a route that is not a network prefix: %q", plan.mode, line)
			}
			switch fields[0] + " " + fields[1] {
			case "ipv4 included":
				plan.ipv4Included = append(plan.ipv4Included, prefix)
			case "ipv4 excluded":
				plan.ipv4Excluded = append(plan.ipv4Excluded, prefix)
			case "ipv6 included":
				plan.ipv6Included = append(plan.ipv6Included, prefix)
			case "ipv6 excluded":
				plan.ipv6Excluded = append(plan.ipv6Excluded, prefix)
			}
		case line == "dns settings":
			plan.dnsSettings = true
		case fields[0] == "dns" && len(fields) == 3 && fields[1] == "server":
			plan.dnsServers = append(plan.dnsServers, fields[2])
		case strings.HasPrefix(line, "dns match [") && strings.HasSuffix(line, "]"):
			plan.matchDomains = append(plan.matchDomains, strings.TrimSuffix(strings.TrimPrefix(line, "dns match ["), "]"))
		case fields[0] == "mtu" && len(fields) == 2:
			plan.mtu, _ = strconv.Atoi(fields[1])
		case fields[0] == "dropped" && len(fields) == 3 && fields[1] == "ipv4":
			plan.droppedIpv4 = append(plan.droppedIpv4, fields[2])
		case fields[0] == "dropped" && len(fields) == 3 && fields[1] == "ipv6":
			plan.droppedIpv6 = append(plan.droppedIpv6, fields[2])
		default:
			plan.unexpectedLines = append(plan.unexpectedLines, line)
		}
	}
	if len(plans) != len(modes) {
		t.Fatalf("%d plans for %d modes:\n%s", len(plans), len(modes), output)
	}
	for i, plan := range plans {
		if plan.mode != modes[i].name {
			t.Fatalf("plan %d is %q for mode %q", i, plan.mode, modes[i].name)
		}
		if len(plan.unexpectedLines) != 0 {
			t.Fatalf("%s: unexpected lines %q", plan.mode, plan.unexpectedLines)
		}
	}
	return plans
}

// Where the plan sends a destination, by the longest route that holds it, as
// the system installs NetworkExtension routes: "tunnel" for an included
// route, "off-tunnel" for an excluded one (the device's own routes: the lan,
// a carrier's nat), "native" when the plan holds no route for it.
func (self tunnelLocalRoutesPlan) path(addr netip.Addr) string {
	included, excluded := self.ipv4Included, self.ipv4Excluded
	if addr.Is6() {
		included, excluded = self.ipv6Included, self.ipv6Excluded
	}
	bits := -1
	path := "native"
	for _, prefix := range included {
		if prefix.Contains(addr) && bits < prefix.Bits() {
			bits = prefix.Bits()
			path = "tunnel"
		}
	}
	for _, prefix := range excluded {
		if prefix.Contains(addr) && bits <= prefix.Bits() {
			bits = prefix.Bits()
			path = "off-tunnel"
		}
	}
	return path
}

// The sdk's list as prefixes.
func tunnelLocalRoutesPrefixes(t *testing.T, routes []string) []netip.Prefix {
	t.Helper()
	prefixes := []netip.Prefix{}
	for _, route := range routes {
		prefix, err := netip.ParsePrefix(route)
		if err != nil {
			t.Fatalf("the sdk's route %q does not parse: %v", route, err)
		}
		prefixes = append(prefixes, prefix)
	}
	return prefixes
}

// The proxy's answer for each flow, with the sdk's lists in its
// configuration: "<identifier> <address>" to
// "tunneled=<true|false|nil> verdict=<relay|decline>".
func tunnelLocalRoutesFlows(t *testing.T, program string, excludedIpv4 []string, excludedIpv6 []string, excludedApps []string, signingIdentifiers []string, addrs []string) map[string]string {
	t.Helper()
	inputs := []string{}
	for _, signingIdentifier := range signingIdentifiers {
		for _, addr := range addrs {
			inputs = append(inputs, strings.Join([]string{"flow", strings.Join(excludedApps, ","), signingIdentifier, addr, strings.Join(excludedIpv4, ","), strings.Join(excludedIpv6, ",")}, "|"))
		}
	}
	output := tunnelLocalRoutesRun(t, strings.Join(inputs, "\n")+"\n", program)
	answers := map[string]string{}
	for _, line := range strings.Split(strings.TrimSpace(output), "\n") {
		fields := strings.Fields(line)
		if len(fields) != 5 || fields[0] != "flow" {
			t.Fatalf("unexpected flow answer %q", line)
		}
		answers[fields[1]+" "+fields[2]] = fields[3] + " " + fields[4]
	}
	if len(answers) != len(inputs) {
		t.Fatalf("%d flow answers for %d flows:\n%s", len(answers), len(inputs), output)
	}
	return answers
}

// The provider hands the real builder the sdk's two lists, only when the plan
// captures, and applies only the settings the builder made. No literal route
// is left in the provider, the builder or the route file. Fails on the
// pre-fix provider, which spelled out the three private IPv4 networks.
func TestTunnelLocalRoutesComeFromTheSdk(t *testing.T) {
	_, sourceRoot := tunnelLocalRoutesRoots(t)
	provider := tunnelLocalRoutesCode(t, filepath.Join(sourceRoot, "app/extension/PacketTunnelProvider.swift"))
	start := strings.Index(provider, "private func makeTunnelNetworkSettingsPlan(")
	end := strings.Index(provider, "let signature = tunnelNetworkSettingsSignature(")
	if start < 0 || end < start {
		t.Fatal("PacketTunnelProvider.swift no longer has makeTunnelNetworkSettingsPlan; update this contract")
	}
	plan := provider[start:end]
	for _, want := range []string{
		"let capture = device.tunnelCapturesTraffic(connectIntended)",
		"let excludedRoutesIpv4 = capture ? sdkRouteStrings(SdkGetTunnelExcludedRoutesIpv4()) : []",
		"let excludedRoutesIpv6 = capture ? sdkRouteStrings(SdkGetTunnelExcludedRoutesIpv6()) : []",
		// the device's DNS only when the plan captures; the stand-ins while a
		// connect hold captures with none claimed (owner 2026-12-18,
		// tunnelPlanDnsServers, ConnectStartHoldTests)
		"let dnsServers = tunnelPlanDnsServers(",
		"deviceServers: capture ? self.tunnelDnsServers(device: device) : [],",
		"capture: capture,",
		"excludedRoutesIpv4: excludedRoutesIpv4,",
		"excludedRoutesIpv6: excludedRoutesIpv6,",
		"dnsServers: dnsServers,",
	} {
		if !strings.Contains(plan, want) {
			t.Errorf("makeTunnelNetworkSettingsPlan no longer has %q", want)
		}
	}
	if count := strings.Count(plan, "tunnelNetworkSettings("); count != 1 {
		t.Errorf("makeTunnelNetworkSettingsPlan calls the settings builder %d times, want 1", count)
	}
	if !strings.Contains(provider[end:], "settings: build.settings,") {
		t.Error("the plan does not carry the settings the builder made")
	}
	// the one settings apply, with the plan's settings, and no settings built
	// outside the builder
	if count := strings.Count(provider, ".setTunnelNetworkSettings("); count != 1 || !strings.Contains(provider, ".setTunnelNetworkSettings(plan.settings)") {
		t.Errorf("PacketTunnelProvider.swift applies settings %d times, want once, with plan.settings", count)
	}
	for _, literal := range []string{"NEPacketTunnelNetworkSettings(", "NEIPv4Settings(", "NEIPv6Settings(", "NEIPv4Route(destinationAddress:", "NEIPv6Route(destinationAddress:", "excludedRoutes ="} {
		if strings.Contains(provider, literal) {
			t.Errorf("PacketTunnelProvider.swift builds settings of its own (%s)", literal)
		}
	}

	// the builder sets the exclusions from the lists it is handed, inside the
	// capture blocks, beside the default routes
	builder := tunnelLocalRoutesCode(t, filepath.Join(sourceRoot, "app/extension/TunnelNetworkSettingsBuilder.swift"))
	for _, want := range []string{
		"ipv4Settings.includedRoutes = [NEIPv4Route.default()]\n        ipv4Settings.excludedRoutes = tunnelIpv4Routes(excludedRoutesIpv4).map { $0.neRoute }",
		"ipv6Settings.includedRoutes = [NEIPv6Route.default()]\n        ipv6Settings.excludedRoutes = tunnelIpv6Routes(excludedRoutesIpv6).map { $0.neRoute }",
	} {
		if !strings.Contains(builder, want) {
			t.Errorf("TunnelNetworkSettingsBuilder.swift no longer sets %q", want)
		}
	}
	// the builder's only literals are the tunnel's own interface: its remote
	// address and its /24
	for _, file := range []string{"TunnelNetworkSettingsBuilder.swift", "TunnelIpv6Routes.swift"} {
		code := tunnelLocalRoutesCode(t, filepath.Join(sourceRoot, "app/extension", file))
		for _, match := range regexp.MustCompile(`"([^"\\]*)"`).FindAllStringSubmatch(code, -1) {
			if file == "TunnelNetworkSettingsBuilder.swift" && (match[1] == "127.0.0.1" || match[1] == "255.255.255.0") {
				continue
			}
			if _, err := netip.ParsePrefix(match[1]); err == nil {
				t.Errorf("%s spells a route of its own: %q", file, match[1])
			}
			if _, err := netip.ParseAddr(match[1]); err == nil {
				t.Errorf("%s spells an address of its own: %q", file, match[1])
			}
		}
	}
}

// The route file compiled against the real NetworkExtension turns each of the
// sdk's routes into the NEIPv4Route or NEIPv6Route the tunnel installs, drops
// anything that is not a canonical network prefix, and leaves local addresses
// off the tunnel while public ones and the tunnel's own resolvers stay on it.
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
		"4 100.64.0.0/10":      "100.64.0.0 255.192.0.0",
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
		"100.64.0.1": "excluded", "100.127.255.254": "excluded",
		"169.254.1.1": "excluded", "169.254.169.254": "excluded", "224.0.0.251": "excluded",
		"239.255.255.250": "excluded", "255.255.255.255": "excluded",
		"fe80::1": "excluded", "fd00:7572:6e65:1234::abcd": "excluded", "ff02::fb": "excluded", "ff05::c": "excluded",
		"65.49.70.65": "captured", "203.0.113.1": "captured", "100.63.255.255": "captured", "100.128.0.0": "captured",
		"169.255.0.1": "captured", "172.32.0.1": "captured", "223.255.255.255": "captured", "255.255.255.254": "captured",
		"127.0.0.1":             "captured",
		"2001:db8::65:49:70:65": "captured", "2001:db8:ffff::1": "captured", "fec0::1": "captured", "::1": "captured",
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
// read from the sdk beside this repository, and this file's DNS stand-ins are
// connect's. Skipped without an sdk.
func TestTunnelLocalRoutesFixturesAgreeWithTheSdk(t *testing.T) {
	appleRoot, sourceRoot := tunnelLocalRoutesRoots(t)
	sdkFile := tunnelLocalRoutesSdkFile(appleRoot)
	if sdkFile == "" {
		t.Skip("no sdk tunnel_local_routes.go beside this repository (set URNETWORK_SDK_SOURCE)")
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
		want := tunnelLocalRoutesSdkList(t, sdkFile, f.sdkName)
		if !slices.Equal(f.goFixture, want) {
			t.Errorf("this test's %s fixture is %v, the sdk's list is %v", f.sdkName, f.goFixture, want)
		}
		if got := swiftRoutes(f.swiftName); !slices.Equal(got, want) {
			t.Errorf("TunnelIpv6RoutesTests.swift's %s is %v, the sdk's list is %v", f.swiftName, got, want)
		}
	}

	connectFile := filepath.Join(filepath.Dir(filepath.Dir(sdkFile)), "connect", "net_http_doh.go")
	if _, err := os.Stat(connectFile); err != nil {
		t.Logf("no connect net_http_doh.go beside the sdk: the DNS stand-ins are not checked")
		return
	}
	connect := tunnelLocalRoutesCode(t, connectFile)
	standIns := []string{}
	for _, name := range []string{"DefaultDnsUpgradeMaskAddress", "DefaultDnsUpgradeMaskAddressIpv6"} {
		match := regexp.MustCompile(`const ` + name + ` = "([^"]+)"`).FindStringSubmatch(connect)
		if match == nil {
			t.Fatalf("%s has no %s; update this contract", connectFile, name)
		}
		standIns = append(standIns, match[1])
	}
	if !slices.Equal(tunnelLocalRoutesDnsStandIns, standIns) {
		t.Errorf("this test's DNS stand-ins are %v, connect's are %v", tunnelLocalRoutesDnsStandIns, standIns)
	}
}

// The matrix: in every mode the tunnel has, built by the real builder from
// the sdk's list, a probe in every excluded range stays off the tunnel, both
// families' default routes still capture everything else, the tunnel keeps
// its own addresses, and DNS goes to the tunnel resolver. A tunnel up only to
// provide installs no routes and no DNS, so everything keeps its native path.
// The tunnel claims DNS whenever the sdk does (TunnelLocalStateIdentity.swift
// tunnelOwnedDnsServers): with an exit, and with the kill switch holding
// traffic and no exit, so a lookup is held in the tunnel and never reaches the
// local network's resolver. Only while connecting with the kill switch off,
// routed locally, does the system's own configuration answer.
func TestTunnelLocalRoutesEveryModeKeepsTheLocalNetworkOffTheTunnel(t *testing.T) {
	excludedIpv4, excludedIpv6 := tunnelLocalRoutesSdkLists(t)
	program := tunnelLocalRoutesProbe(t)
	plans := tunnelLocalRoutesPlans(t, program, tunnelLocalRoutesModes, excludedIpv4, excludedIpv6, tunnelLocalRoutesDnsStandIns, "provider")
	for i, plan := range plans {
		mode := tunnelLocalRoutesModes[i]
		if plan.remote != "127.0.0.1" || plan.mtu != tunnelLocalRoutesMtu {
			t.Errorf("%s: remote %q mtu %d, want 127.0.0.1 and %d", mode.name, plan.remote, plan.mtu, tunnelLocalRoutesMtu)
		}
		wantIpv4Addresses := []string{tunnelLocalRoutesIpv4Address + " 255.255.255.0"}
		wantIpv6Addresses := []string{tunnelLocalRoutesIpv6Address + " " + strconv.Itoa(tunnelLocalRoutesIpv6PrefixLength)}
		if !slices.Equal(plan.ipv4Addresses, wantIpv4Addresses) || !slices.Equal(plan.ipv6Addresses, wantIpv6Addresses) {
			t.Errorf("%s: addresses %v %v, want %v %v", mode.name, plan.ipv4Addresses, plan.ipv6Addresses, wantIpv4Addresses, wantIpv6Addresses)
		}
		if len(plan.droppedIpv4) != 0 || len(plan.droppedIpv6) != 0 {
			t.Errorf("%s: the parsers dropped the sdk's %v %v", mode.name, plan.droppedIpv4, plan.droppedIpv6)
		}
		if mode.capture && (!slices.Equal(plan.ipv4Included, []netip.Prefix{netip.MustParsePrefix("0.0.0.0/0")}) || !slices.Equal(plan.ipv6Included, []netip.Prefix{netip.MustParsePrefix("::/0")})) {
			t.Errorf("%s: included routes %v %v, want the default routes", mode.name, plan.ipv4Included, plan.ipv6Included)
		}
		for _, probe := range tunnelLocalRoutesLocalProbes {
			want := "off-tunnel"
			if !mode.capture {
				want = "native"
			}
			if path := plan.path(netip.MustParseAddr(probe)); path != want {
				t.Errorf("%s: local %s goes %s, want %s", mode.name, probe, path, want)
			}
		}
		for _, probe := range tunnelLocalRoutesCapturedProbes {
			want := "tunnel"
			if !mode.capture {
				want = "native"
			}
			if path := plan.path(netip.MustParseAddr(probe)); path != want {
				t.Errorf("%s: %s goes %s, want %s", mode.name, probe, path, want)
			}
		}
		if mode.capture && mode.dnsClaimed {
			if !plan.dnsSettings || !slices.Equal(plan.dnsServers, tunnelLocalRoutesDnsStandIns) || !slices.Equal(plan.matchDomains, []string{""}) {
				t.Errorf("%s: dns %t %v match %q, want the tunnel's %v for every domain", mode.name, plan.dnsSettings, plan.dnsServers, plan.matchDomains, tunnelLocalRoutesDnsStandIns)
			}
			for _, server := range plan.dnsServers {
				if path := plan.path(netip.MustParseAddr(server)); path != "tunnel" {
					t.Errorf("%s: dns server %s goes %s, want tunnel", mode.name, server, path)
				}
			}
		} else if plan.dnsSettings {
			t.Errorf("%s: dns %v, want none while no stand-in answers or holds it", mode.name, plan.dnsServers)
		}
	}

	// the per-app split tunnel: the proxy declines every local destination for
	// an excluded app and another app alike, so the plan's excluded routes
	// send it to the lan; it relays only an excluded app's captured
	// destinations, around the tunnel
	for _, mode := range tunnelLocalRoutesModes {
		if len(mode.excludedApps) == 0 {
			continue
		}
		signingIdentifiers := []string{mode.excludedApps[0], "com.example.other"}
		flows := tunnelLocalRoutesFlows(t, program, excludedIpv4, excludedIpv6, mode.excludedApps, signingIdentifiers, append(slices.Clone(tunnelLocalRoutesLocalProbes), "192.0.2.1", "2001:db8::1"))
		for _, probe := range tunnelLocalRoutesLocalProbes {
			for _, signingIdentifier := range signingIdentifiers {
				if answer := flows[signingIdentifier+" "+probe]; answer != "tunneled=false verdict=decline" {
					t.Errorf("%s: %s to local %s is %q, want tunneled=false verdict=decline", mode.name, signingIdentifier, probe, answer)
				}
			}
		}
		for _, probe := range []string{"192.0.2.1", "2001:db8::1"} {
			if answer := flows[mode.excludedApps[0]+" "+probe]; answer != "tunneled=true verdict=relay" {
				t.Errorf("%s: the excluded app to %s is %q, want relayed around the tunnel", mode.name, probe, answer)
			}
			if answer := flows["com.example.other "+probe]; answer != "tunneled=true verdict=decline" {
				t.Errorf("%s: another app to %s is %q, want declined into the tunnel", mode.name, probe, answer)
			}
		}
	}
}

// The root cause of the owner's report (2026-12-05): link-local, multicast and
// the limited broadcast address went into the tunnel in every capturing mode,
// because the provider excluded only the three private IPv4 networks. Fails
// on the pre-fix provider (6051bbcd).
func TestTunnelLocalRoutesLinkLocalMulticastAndBroadcastStayOffTheTunnel(t *testing.T) {
	excludedIpv4, excludedIpv6 := tunnelLocalRoutesSdkLists(t)
	plans := tunnelLocalRoutesPlans(t, tunnelLocalRoutesProbe(t), tunnelLocalRoutesModes, excludedIpv4, excludedIpv6, tunnelLocalRoutesDnsStandIns, "provider")
	for i, plan := range plans {
		if !tunnelLocalRoutesModes[i].capture {
			continue
		}
		for _, probe := range []string{"169.254.1.1", "169.254.169.254", "224.0.0.251", "224.0.0.252", "239.255.255.250", "255.255.255.255"} {
			if path := plan.path(netip.MustParseAddr(probe)); path != "off-tunnel" {
				t.Errorf("%s: %s goes %s, want off-tunnel", plan.mode, probe, path)
			}
		}
	}
}

// Whether the IPv4 exclusions were ever conditional (asked 2026-12-05): never
// apart from the capture itself. Every version of the provider set them right
// after the default route, and since the tunnel stopped capturing while only
// providing (2026-11-30) both sit in the one capture block. Pinned here:
// every capturing mode carries both families' full lists beside the default
// routes, whatever its DNS, and a plan that does not capture carries no route
// of either kind and no DNS, even when it is handed the lists and the
// servers. Fails on the pre-fix provider, whose IPv4 list was the three
// private networks.
func TestTunnelLocalRoutesExclusionsRideWithTheDefaultRoutes(t *testing.T) {
	excludedIpv4, excludedIpv6 := tunnelLocalRoutesSdkLists(t)
	wantIpv4, wantIpv6 := tunnelLocalRoutesPrefixes(t, excludedIpv4), tunnelLocalRoutesPrefixes(t, excludedIpv6)
	program := tunnelLocalRoutesProbe(t)
	plans := tunnelLocalRoutesPlans(t, program, tunnelLocalRoutesModes, excludedIpv4, excludedIpv6, tunnelLocalRoutesDnsStandIns, "provider")
	for i, plan := range plans {
		if !tunnelLocalRoutesModes[i].capture {
			continue
		}
		if len(plan.ipv4Included) != 1 || !slices.Equal(plan.ipv4Excluded, wantIpv4) {
			t.Errorf("%s: ipv4 included %v excluded %v, want the default route and the sdk's %v", plan.mode, plan.ipv4Included, plan.ipv4Excluded, wantIpv4)
		}
		if len(plan.ipv6Included) != 1 || !slices.Equal(plan.ipv6Excluded, wantIpv6) {
			t.Errorf("%s: ipv6 included %v excluded %v, want the default route and the sdk's %v", plan.mode, plan.ipv6Included, plan.ipv6Excluded, wantIpv6)
		}
	}
	// a plan that does not capture, handed everything a capturing one gets
	handed := []tunnelLocalRoutesMode{{name: "provide only, handed the lists and claimed dns", capture: false, dnsClaimed: true}}
	for _, plan := range tunnelLocalRoutesPlans(t, program, handed, excludedIpv4, excludedIpv6, tunnelLocalRoutesDnsStandIns, "handed") {
		if len(plan.ipv4Included)+len(plan.ipv4Excluded)+len(plan.ipv6Included)+len(plan.ipv6Excluded) != 0 || plan.dnsSettings {
			t.Errorf("%s: routes %v %v %v %v dns %v, want none", plan.mode, plan.ipv4Included, plan.ipv4Excluded, plan.ipv6Included, plan.ipv6Excluded, plan.dnsServers)
		}
	}
}

// The shared address space 100.64.0.0/10 (RFC 6598) stays off the tunnel in
// every capturing mode: the Cure53 audit found the tunnel capturing it, and
// the owner decided on 2026-12-05 that it must bypass, as the macOS
// split-tunnel proxy already let it. It is a carrier's nat or another overlay
// vpn on the device. Its neighbors stay captured. Fails on today's main with
// today's sdk list, which left it out.
func TestTunnelLocalRoutesSharedAddressSpaceStaysOffTheTunnel(t *testing.T) {
	excludedIpv4, excludedIpv6 := tunnelLocalRoutesSdkLists(t)
	program := tunnelLocalRoutesProbe(t)
	plans := tunnelLocalRoutesPlans(t, program, tunnelLocalRoutesModes, excludedIpv4, excludedIpv6, tunnelLocalRoutesDnsStandIns, "provider")
	probes := []struct {
		addr string
		path string
	}{
		{addr: "100.64.0.1", path: "off-tunnel"},
		{addr: "100.96.0.1", path: "off-tunnel"},
		{addr: "100.127.255.254", path: "off-tunnel"},
		{addr: "100.63.255.255", path: "tunnel"},
		{addr: "100.128.0.0", path: "tunnel"},
	}
	for i, plan := range plans {
		if !tunnelLocalRoutesModes[i].capture {
			continue
		}
		for _, probe := range probes {
			if path := plan.path(netip.MustParseAddr(probe.addr)); path != probe.path {
				t.Errorf("%s: %s goes %s, want %s", plan.mode, probe.addr, path, probe.path)
			}
		}
	}
	// the proxy declines it too, so an excluded app's flow there follows the
	// same excluded route
	flows := tunnelLocalRoutesFlows(t, program, excludedIpv4, excludedIpv6, []string{"com.example.excluded"}, []string{"com.example.excluded"}, []string{"100.64.0.1", "100.127.255.254"})
	for flow, answer := range flows {
		if answer != "tunneled=false verdict=decline" {
			t.Errorf("the proxy answers %s with %q, want tunneled=false verdict=decline", flow, answer)
		}
	}
}

// The macOS split-tunnel proxy's idea of what the tunnel captures
// (SplitTunnelDestination) is the sdk's list, as the app hands it in the
// proxy's configuration: it declines the first and last address of every
// excluded range, so an excluded app's local flow takes the excluded route
// like any other app's, and it relays the documentation addresses and the DNS
// stand-ins, which the tunnel captures. The proxy also declines 0.0.0.0/8,
// 127.0.0.0/8 and the unspecified and loopback IPv6 addresses, which the
// system never routes; those are not checked here.
func TestTunnelLocalRoutesSplitTunnelProxyDeclinesEveryLocalDestination(t *testing.T) {
	excludedIpv4, excludedIpv6 := tunnelLocalRoutesSdkLists(t)
	probes := []string{}
	for _, prefix := range tunnelLocalRoutesPrefixes(t, append(slices.Clone(excludedIpv4), excludedIpv6...)) {
		first := prefix.Masked().Addr()
		last := first.AsSlice()
		for bit := prefix.Bits(); bit < first.BitLen(); bit += 1 {
			last[bit/8] |= 0x80 >> (bit % 8)
		}
		lastAddr, _ := netip.AddrFromSlice(last)
		probes = append(probes, first.String())
		// a single address is its own last
		if lastAddr != first {
			probes = append(probes, lastAddr.String())
		}
	}
	captured := []string{"192.0.2.1", "198.51.100.1", "203.0.113.1", "2001:db8::1", "2001:db8:ffff::1", "65.49.70.65", "2001:db8::65:49:70:65"}
	flows := tunnelLocalRoutesFlows(t, tunnelLocalRoutesProbe(t), excludedIpv4, excludedIpv6, []string{"com.example.excluded"}, []string{"com.example.excluded"}, append(slices.Clone(probes), captured...))
	for _, probe := range probes {
		if answer := flows["com.example.excluded "+probe]; answer != "tunneled=false verdict=decline" {
			t.Errorf("the proxy answers %s, inside the sdk's excluded routes, with %q, want tunneled=false verdict=decline", probe, answer)
		}
	}
	for _, probe := range captured {
		if answer := flows["com.example.excluded "+probe]; answer != "tunneled=true verdict=relay" {
			t.Errorf("the proxy answers %s with %q, want tunneled=true verdict=relay", probe, answer)
		}
	}
}

// Before sign-in there is no tunnel to install routes: the app builds the VPN
// profile only from a signed-in device's jwt and removes every profile at
// logout, so VPN On Demand has nothing to start, and a start without the
// credentials is refused before any settings exist. The one settings apply
// takes the plan the builder made. Android's Always-on guard has no Apple
// counterpart.
func TestTunnelLocalRoutesNoTunnelBeforeSignIn(t *testing.T) {
	_, sourceRoot := tunnelLocalRoutesRoots(t)
	manager := tunnelLocalRoutesCode(t, filepath.Join(sourceRoot, "app/network/Shared/ViewModels/VPNManager.swift"))
	jwtGuard := regexp.MustCompile(`let byJwt = device\.getClientJwt\(\)\s*\n\s*guard !byJwt\.isEmpty else \{`).FindStringIndex(manager)
	profile := strings.Index(manager, "let tunnelProtocol = NETunnelProviderProtocol()")
	if jwtGuard == nil || profile < jwtGuard[0] {
		t.Error("VPNManager.swift no longer builds the profile only after the device's jwt; update this contract")
	}
	logout := regexp.MustCompile(`(?s)func stopVpnTunnelOnLogout\(.*?\n    \}`).FindString(manager)
	if !strings.Contains(logout, "VPNManager.clearTunnelLocalStateAndRemoveAllVpnProfiles(") {
		t.Error("stopVpnTunnelOnLogout no longer removes the VPN profiles")
	}
	cleanup := regexp.MustCompile(`(?s)static func clearTunnelLocalStateAndRemoveAllVpnProfiles\(.*?\n    \}`).FindString(manager)
	if !strings.Contains(cleanup, "removeProfiles: { removeAllVpnProfiles(settings: settings, completion: $0) }") {
		t.Error("clearTunnelLocalStateAndRemoveAllVpnProfiles no longer removes every profile")
	}

	provider := tunnelLocalRoutesCode(t, filepath.Join(sourceRoot, "app/extension/PacketTunnelProvider.swift"))
	start := regexp.MustCompile(`(?s)private func startTunnelHoldingClientLease\(.*?\n    \}\n`).FindString(provider)
	for _, refusal := range []string{
		`guard let configuredByJwt = providerConfiguration["by_jwt"] as? String else {`,
		`guard let configuredInstanceId =`,
	} {
		at := strings.Index(start, refusal)
		if at < 0 || !strings.Contains(start[at:], "completionHandler(NSError(") {
			t.Errorf("the start no longer refuses before any settings without %q", refusal)
		}
	}
	if strings.Contains(start, "setTunnelNetworkSettings(") || strings.Count(provider, ".setTunnelNetworkSettings(") != 1 {
		t.Error("the provider applies settings outside its one plan apply")
	}
}

// The provider's DNS gate asks the sdk's claim (getTunnelDnsClaimed), which
// also holds while the kill switch holds traffic with no exit, both where it
// builds the plan's DNS servers and where it notices a change of the claim to
// apply the settings again. Fails before: it asked
// getTunnelDnsInterceptorActive, so with the kill switch on and no exit the
// tunnel captured every packet but left the system on the local network's
// resolver, outside the tunnel, and every lookup went to the local network in
// the clear (support inbox 10136 sweep).
func TestTunnelDnsGateAsksTheSdkClaim(t *testing.T) {
	source, err := os.ReadFile(filepath.Join("app", "extension", "PacketTunnelProvider.swift"))
	if err != nil {
		t.Fatal(err)
	}
	text := string(source)
	if strings.Contains(text, "getTunnelDnsInterceptorActive()") {
		t.Error("the provider gates its DNS on the interceptor alone, not the sdk's claim")
	}
	if count := strings.Count(text, "device.getTunnelDnsClaimed()"); count != 2 {
		t.Errorf("the provider asks the sdk's claim %d times, want 2: the plan's DNS servers and the readiness reapply", count)
	}
	if !strings.Contains(text, "dnsClaimed: device.getTunnelDnsClaimed(),") {
		t.Error("the plan's DNS servers do not follow the sdk's claim")
	}
}
