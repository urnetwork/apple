package main

import (
	"os"
	"path/filepath"
	"regexp"
	"runtime"
	"strings"
	"testing"
)

// Capture as soon as possible after Connect (owner 2026-12-18, "Fix all
// closable"; connect CODESTYLE.md, "Capture starts at Connect"). The
// decisions are unit-tested in app/networkTests/ConnectStartHoldTests.swift;
// Swift that needs NetworkExtension cannot run here, so this reads the wiring:
//   - the extension's early capture comes before the macOS client lease;
//   - a start with no saved addresses captures with the sdk's defaults, whose
//     address rule and IPv6 address are connect's (read from the sibling
//     connect repo when it is checked out);
//   - a start that holds for a connect the start gate is deciding runs no
//     session; a held session drops its packets before the device;
//   - the connect view model tells the vpn manager of the gate's wait before
//     it awaits the answer, and of the answer before it connects or opens the
//     upgrade prompt.
// Run: GOWORK=off go test -count=1 test-connect-start-hold_test.go

func connectStartHoldRead(t *testing.T, rel string) string {
	t.Helper()
	data, err := os.ReadFile(filepath.Join(holdTrafficRootForConnectStartHold(t), rel))
	if err != nil {
		t.Fatal(err)
	}
	return string(data)
}

func holdTrafficRootForConnectStartHold(t *testing.T) string {
	t.Helper()
	_, source, _, ok := runtime.Caller(0)
	if !ok {
		t.Fatal("cannot locate the Apple source")
	}
	return filepath.Dir(source)
}

// The code of a Swift source with its comment lines gone and every run of
// white space one space.
func connectStartHoldCode(source string) string {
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

func connectStartHoldSection(t *testing.T, where, code, from, to string) string {
	t.Helper()
	start := strings.Index(code, from)
	if start < 0 {
		t.Fatalf("%s no longer has %q", where, from)
	}
	end := strings.Index(code[start+len(from):], to)
	if end < 0 {
		t.Fatalf("%s: no %q after %q", where, to, from)
	}
	return code[start : start+len(from)+end]
}

func connectStartHoldInOrder(t *testing.T, where, code string, parts ...string) {
	t.Helper()
	at := 0
	for _, part := range parts {
		i := strings.Index(code[at:], part)
		if i < 0 {
			t.Errorf("%s: missing, or out of order: %q", where, part)
			return
		}
		at += i + len(part)
	}
}

func TestConnectStartHoldEarlyCaptureBeforeTheLease(t *testing.T) {
	provider := connectStartHoldCode(connectStartHoldRead(t, "app/extension/PacketTunnelProvider.swift"))
	session := connectStartHoldSection(t, "PacketTunnelProvider", provider,
		"private func startSession(", "private func startTunnelHoldingClientLease(")
	connectStartHoldInOrder(t, "startSession", session,
		"applyEarlyCaptureIfIntended(providerConfiguration: providerConfiguration)",
		"#if os(macOS)",
		"TunnelClientLeases.lease(instanceId: leaseInstanceId)",
		"hold = try lease.acquire(TunnelClientLeases.acquireTimeoutMilliseconds)",
		"self.startTunnelHoldingClientLease(")
	// no saved plan no longer skips it: the defaults stand in
	early := connectStartHoldSection(t, "PacketTunnelProvider", provider,
		"private func applyEarlyCaptureIfIntended(", "private static func localIpv4Networks(")
	connectStartHoldInOrder(t, "applyEarlyCaptureIfIntended", early,
		"guard tunnelEarlyCaptureApplies( connectIntended: connectIntended, settingsAlreadyApplied: settingsAlreadyApplied ) else {",
		"let inputs = earlyCaptureInputs()",
		"tunnelEarlyCaptureInputs( saved: TunnelEarlyCaptureStore.load(), localIpv4Networks: Self.localIpv4Networks(), ipv6PrefixLength: SdkGetTunnelLocalPrefixLengthIpv6(), defaultDnsServers: Self.tunnelDnsStandIns() )",
		"[SdkGetDefaultTunnelDnsAddressIpv4(), SdkGetDefaultTunnelDnsAddressIpv6()]")
}

// The defaults are connect's: the host of every tunnel IPv4 address, the
// smallest-free-/24 rule, and the fixed IPv6 address. The sdk exports them
// only through a device, which an early capture does not have yet.
func TestConnectStartHoldDefaultsAreConnects(t *testing.T) {
	identity := connectStartHoldRead(t, "app/extension/TunnelLocalStateIdentity.swift")
	tun, err := os.ReadFile(filepath.Join(holdTrafficRootForConnectStartHold(t), "../connect/tun.go"))
	if err != nil {
		t.Skipf("no sibling connect checkout to compare with: %v", err)
	}
	host := regexp.MustCompile(`(?m)^const tunnelLocalIpv4Host = (\d+)$`).FindSubmatch(tun)
	if host == nil {
		t.Fatal("connect tun.go no longer has tunnelLocalIpv4Host")
	}
	if !strings.Contains(identity, "let tunnelDefaultIpv4Host = "+string(host[1])+"\n") {
		t.Errorf("the early capture's IPv4 host is not connect's %s", host[1])
	}
	ipv6 := regexp.MustCompile(`var TunnelLocalAddressIpv6 = netip\.MustParseAddr\("([^"]+)"\)`).FindSubmatch(tun)
	if ipv6 == nil {
		t.Fatal("connect tun.go no longer has TunnelLocalAddressIpv6")
	}
	if !strings.Contains(identity, `let tunnelDefaultIpv6Address = "`+string(ipv6[1])+`"`) {
		t.Errorf("the early capture's IPv6 address is not connect's %s", ipv6[1])
	}
	rule := connectStartHoldCode(string(tun))
	connectStartHoldInOrder(t, "connect TunnelLocalIpv4", rule,
		"func TunnelLocalIpv4(avoid []netip.Prefix) netip.Addr {",
		"for a := 0; a < 256; a++ {",
		"for b := 0; b < 256; b++ {",
		"subnet := netip.PrefixFrom(netip.AddrFrom4([4]byte{10, byte(a), byte(b), 0}), 24)",
		"return netip.AddrFrom4([4]byte{10, 0, 0, h})")
}

func TestConnectStartHoldStartsNoSession(t *testing.T) {
	provider := connectStartHoldCode(connectStartHoldRead(t, "app/extension/PacketTunnelProvider.swift"))
	start := connectStartHoldSection(t, "PacketTunnelProvider", provider,
		"override func startTunnel(", "private func startHeldForConnect(")
	connectStartHoldInOrder(t, "startTunnel", start,
		"TunnelIntentStore.systemStopHoldsStart(",
		"if TunnelIntentStore.startHoldsForConnect(options: options) {",
		"startHeldForConnect(completionHandler: completionHandler) return }",
		"startSession(")
	held := connectStartHoldSection(t, "PacketTunnelProvider", provider,
		"private func startHeldForConnect(", "private var startIsHeldForConnect: Bool {")
	for _, never := range []string{"startSession(", "lease.", "SdkNewNetworkSpaceManager", "TunnelIntentStore.record("} {
		if strings.Contains(held, never) {
			t.Errorf("the hold start reaches %s", never)
		}
	}
	reads := connectStartHoldSection(t, "PacketTunnelProvider", provider,
		"private func readToDevice(", "private final class TunnelJwtRefreshListener")
	connectStartHoldInOrder(t, "readToDevice", reads,
		"if self.connectHold.isHolding { self.readToDevice(origin) return }",
		"origin.withActiveDevice(self.packetReads)")
}

func TestConnectStartHoldTheViewModelTellsTheWait(t *testing.T) {
	model := connectStartHoldCode(connectStartHoldRead(t, "app/network/Shared/ViewModels/ConnectViewModel.swift"))
	admit := connectStartHoldSection(t, "ConnectViewModel", model,
		"private func admitConnect(", "private func endConnectGateHold(admitted: Bool) {")
	connectStartHoldInOrder(t, "admitConnect", admit,
		"case StartGateValues.admitted: connectGateHold(.admittedAtOnce) apply(true)",
		"case StartGateValues.blocked: apply(false)",
		"connectGateHoldWaiting = true connectGateHold(.waiting)",
		"startConnectTask = Task { @MainActor [weak self] in",
		"let answered = await answer.value()",
		"case StartGateValues.admitted: self.endConnectGateHold(admitted: true) apply(true)",
		"case StartGateValues.blocked: self.endConnectGateHold(admitted: false) apply(false)",
		"default: self.endConnectGateHold(admitted: false)")
	cancel := connectStartHoldSection(t, "ConnectViewModel", model,
		"private func cancelStartConnect() {", "startGate()?.cancelStartWait()")
	if !strings.Contains(cancel, "endConnectGateHold(admitted: false)") {
		t.Error("a disconnect or sign out during the wait leaves the traffic held")
	}
	app := connectStartHoldCode(connectStartHoldRead(t, "app/network/NetworkApp.swift"))
	connectStartHoldInOrder(t, "NetworkApp", app,
		"connectViewModel.connectGateHold = { [weak deviceManager] event in",
		"deviceManager?.vpnManager?.connectGateHold(event)")
}
