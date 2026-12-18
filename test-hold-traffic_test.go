package main

import (
	"os"
	"path/filepath"
	"regexp"
	"runtime"
	"strings"
	"testing"
)

// Connected apps hold traffic until a provider is available (connect
// CODESTYLE.md; owner rule 2026-12-16). On Apple the tunnel holds the device's
// traffic while it is up: its default routes take everything but the local
// destinations, and with no provider the sdk refuses what it cannot carry. The
// traffic took the ordinary route only when the app itself stopped a tunnel
// that held it, to recover it after a failed health check or to reconfigure
// it, until the next start had applied its settings. Now such a tunnel is
// recovered and reconfigured inside the running extension, and only the user's
// Disconnect stops it. The decisions are unit-tested in
// app/networkTests/HoldTrafficWhileConnectedTests.swift; Swift that cannot be
// compiled here, so this reads the wiring:
//   - the health check decides with vpnUnhealthyTunnelAction before any
//     recovery, and its in-place reconnect never stops the tunnel;
//   - the start decides with vpnRunningTunnelDecision before it prepares
//     (stops) a profile, and its in-place reconfiguration never stops it;
//   - the extension's in-place work never touches its network settings, and
//     its in-place session restart is its own start, never under a start in
//     flight;
//   - a connect's start applies its routes first, before its device and its
//     network work, through NetworkExtension's one settings call;
//   - a tunnel that rejected the app's rpc sync keeps holding, not replaced
//     (owner 2026-12-16: restarts the app starts on its own keep traffic
//     held);
//   - the message file is built into both packet tunnel targets.
// No includeAllNetworks or enforceRoutes (they would take the app's own API
// calls into the tunnel): TestNothingOnAppleTurnsTheKillSwitchOnByItself.
// Run: GOWORK=off go test -count=1 test-hold-traffic_test.go

func holdTrafficRoot(t *testing.T) string {
	t.Helper()
	_, source, _, ok := runtime.Caller(0)
	if !ok {
		t.Fatal("cannot locate the Apple source")
	}
	return filepath.Dir(source)
}

func holdTrafficRead(t *testing.T, rel string) string {
	t.Helper()
	data, err := os.ReadFile(filepath.Join(holdTrafficRoot(t), rel))
	if err != nil {
		t.Fatal(err)
	}
	return string(data)
}

// The code of a Swift source with its comments gone, every run of white space
// one space: a word in a comment is not code.
func holdTrafficCode(source string) string {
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

// The text from `from` to the first `to` after it.
func holdTrafficSection(t *testing.T, where, code, from, to string) string {
	t.Helper()
	start := strings.Index(code, from)
	if start < 0 {
		t.Fatalf("%s no longer has %q", where, from)
	}
	end := strings.Index(code[start:], to)
	if end < 0 {
		t.Fatalf("%s: no %q after %q", where, to, from)
	}
	return code[start : start+end]
}

// Each part occurs after the one before it.
func holdTrafficInOrder(t *testing.T, where, code string, parts ...string) {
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

func TestHoldTrafficHealthCheckNeverStopsAHeldTunnel(t *testing.T) {
	manager := holdTrafficCode(holdTrafficRead(t, "app/network/Shared/ViewModels/VPNManager.swift"))
	wait := holdTrafficSection(t, "VPNManager", manager,
		"private func waitForRecoverableTunnelHealth(", "private func reconnectHeldTunnelInPlace(")
	holdTrafficInOrder(t, "waitForRecoverableTunnelHealth", wait,
		"let action = vpnUnhealthyTunnelAction(",
		"holdsTraffic: vpnTunnelHoldsTraffic(",
		"capturesTraffic: desiredState.capturesTraffic",
		"case .reconnectInPlace:",
		"nextDeadline = reconnectHeldTunnelInPlace(",
		"case .recover:",
		"requestVpnRecovery(")
	if strings.Count(wait, "requestVpnRecovery(") != 2 {
		// a rejected rpc sync from a tunnel that holds nothing, and .recover
		t.Errorf("waitForRecoverableTunnelHealth requests recovery %d times, want 2", strings.Count(wait, "requestVpnRecovery("))
	}
	holdTrafficInOrder(t, "waitForRecoverableTunnelHealth, rejected sync", wait,
		"if expectedStarted, !syncError.isEmpty {",
		"if vpnTunnelHoldsTraffic(",
		"syncRejectedTunnelHeld = true",
		"return }",
		"requestVpnRecovery(")
	reconnect := holdTrafficSection(t, "VPNManager", manager,
		"private func reconnectHeldTunnelInPlace(", "private func sendInPlaceMessage(")
	for _, stop := range []string{"stopVPNTunnel", "isOnDemandEnabled", "requestVpnRecovery", "requestVpnServiceUpdate", "prepareTunnelManagerForConfiguration"} {
		if strings.Contains(reconnect, stop) {
			t.Errorf("the in-place reconnect reaches %s", stop)
		}
	}

	support := holdTrafficCode(holdTrafficRead(t, "app/network/Shared/ViewModels/VPNReconciliationSupport.swift"))
	holds := holdTrafficSection(t, "VPNReconciliationSupport", support,
		"func vpnTunnelHoldsTraffic(", "enum VPNRunningTunnelDecision")
	holdTrafficInOrder(t, "vpnTunnelHoldsTraffic", holds,
		"guard capturesTraffic else { return false }",
		"case .connected, .reasserting, .connecting: return true",
		"case .invalid, .disconnected, .disconnecting: return false")
	action := holdTrafficSection(t, "VPNReconciliationSupport", support,
		"func vpnUnhealthyTunnelAction(", "func vpnInPlaceReconnectSchedule(")
	holdTrafficInOrder(t, "vpnUnhealthyTunnelAction", action,
		"if recovering { return .keepWaiting }",
		"if expectedStarted && holdsTraffic { return .reconnectInPlace }",
		"return .recover")
}

func TestHoldTrafficStartNeverStopsAHeldTunnel(t *testing.T) {
	manager := holdTrafficCode(holdTrafficRead(t, "app/network/Shared/ViewModels/VPNManager.swift"))
	start := holdTrafficSection(t, "VPNManager", manager,
		"private func startVpnTunnel( managers: [NETunnelProviderManager],", "private func adoptRunningTunnel(")
	holdTrafficInOrder(t, "startVpnTunnel", start,
		"let decision = vpnRunningTunnelDecision(",
		"syncRejected: syncRejectedTunnelHeld,",
		"capturesTraffic: desiredState.capturesTraffic,",
		"case .adopt(let adoptionIndex):",
		"case .reconfigureInPlace(let heldIndex):",
		"case .restartSessionInPlace(let heldIndex):",
		"case .keep(let heldIndex):",
		"case .restart:",
		"self.prepareTunnelManagerForConfiguration(")
	if strings.Count(start, "prepareTunnelManagerForConfiguration(") != 1 {
		t.Error("startVpnTunnel prepares (stops) a profile somewhere other than after the decision")
	}
	reconfigure := holdTrafficSection(t, "VPNManager", manager,
		"private func reconfigureHeldTunnelInPlace(", "private func tunnelProviderConfiguration(")
	for _, stop := range []string{"stopVPNTunnel", "isOnDemandEnabled = false", "prepareTunnelManagerForConfiguration", "startVPNTunnel"} {
		if strings.Contains(reconfigure, stop) {
			t.Errorf("the in-place reconfiguration reaches %s", stop)
		}
	}
	holdTrafficInOrder(t, "reconfigureHeldTunnelInPlace", reconfigure,
		"TunnelSessionRestartRequest(",
		"guard reply == .restarted else {",
		"saveAndAdopt()",
		"TunnelRpcSessionRequest(",
		"case .rekeyed: saveAndAdopt()",
		"case .noSession where self.desiredState.connectEnabled:",
		"restartSessionThenSave()")

	support := holdTrafficCode(holdTrafficRead(t, "app/network/Shared/ViewModels/VPNReconciliationSupport.swift"))
	decision := holdTrafficSection(t, "VPNReconciliationSupport", support,
		"func vpnRunningTunnelDecision(", "func vpnUnhealthyTunnelAction(")
	holdTrafficInOrder(t, "vpnRunningTunnelDecision", decision,
		"if syncRejected, let holdingIndex { return .keep(holdingIndex) }",
		"guard let desiredIdentity, !vpnTunnelStartInFlight(holding.connectionState) else { return .keep(holdingIndex) }",
		"return .reconfigureInPlace(holdingIndex)",
		"guard connectEnabled else { return .keep(holdingIndex) }",
		"return .restartSessionInPlace(holdingIndex)")
	restarts := strings.Count(decision, "return .restart") - strings.Count(decision, "return .restartSessionInPlace")
	if restarts != 1 || !strings.Contains(decision, "guard let holdingIndex else { return .restart }") {
		// the one restart: no tunnel holds the traffic
		t.Errorf("vpnRunningTunnelDecision restarts in %d places, want only where nothing holds the traffic", restarts)
	}
}

func TestHoldTrafficExtensionReconnectsInPlace(t *testing.T) {
	provider := holdTrafficCode(holdTrafficRead(t, "app/extension/PacketTunnelProvider.swift"))
	holdTrafficInOrder(t, "handleAppMessage", provider,
		"override func handleAppMessage(",
		"if let request = TunnelReconnectRequest.decode(messageData) {",
		"completionHandler?(reconnectInPlace(request).encode())",
		"if let request = TunnelRpcSessionRequest.decode(messageData) {",
		"completionHandler?(serveRpcSessionInPlace(request).encode())")
	inPlace := holdTrafficSection(t, "PacketTunnelProvider", provider,
		"private func reconnectInPlace(", "private func beginPacketReads(")
	for _, forbidden := range []string{
		"setTunnelNetworkSettings", "applyTunnelNetworkSettings", "prepareTunnelSettingsSession",
		"cancelTunnelWithError", "stopPacketReads", "retireProviderSession", ".close()",
	} {
		if strings.Contains(inPlace, forbidden) {
			t.Errorf("the extension's in-place work reaches %s", forbidden)
		}
	}
	holdTrafficInOrder(t, "serveRpcSessionInPlace", inPlace,
		"guard tunnelRpcSessionRequestIsServed(",
		"return .refused",
		"setRpcServer(")
	holdTrafficInOrder(t, "restartSessionInPlace", inPlace,
		"private func restartSessionInPlace(",
		"guard tunnelSessionRestartConfigurationIsServed(",
		"providerSessions.startupInFlight",
		"guard !stopping, !startInFlight else {",
		"startSession(")
	holdTrafficInOrder(t, "handleAppMessage", provider,
		"if let request = TunnelSessionRestartRequest.decode(messageData) {",
		"restartSessionInPlace(request)")
}

func TestHoldTrafficStartCapturesFirst(t *testing.T) {
	provider := holdTrafficCode(holdTrafficRead(t, "app/extension/PacketTunnelProvider.swift"))
	// first in the session's start: before the client lease on macOS, which
	// waits up to 20 s for the app's provider (owner 2026-12-18)
	session := holdTrafficSection(t, "PacketTunnelProvider", provider,
		"private func startSession(", "private func startTunnelHoldingClientLease(")
	holdTrafficInOrder(t, "startSession", session,
		"applyEarlyCaptureIfIntended(providerConfiguration: providerConfiguration)",
		"#if os(macOS)",
		"lease.acquire(",
		"self.startTunnelHoldingClientLease(")
	start := holdTrafficSection(t, "PacketTunnelProvider", provider,
		"private func startTunnelHoldingClientLease(", "let documentsPath = FileManager.default.urls(")
	if strings.Contains(start, "applyEarlyCaptureIfIntended(") {
		t.Error("the early capture waits for the client lease again")
	}
	holdTrafficInOrder(t, "startTunnelHoldingClientLease", start,
		`guard let configuredByJwt = providerConfiguration["by_jwt"] as? String else {`,
		`guard let rpcListenHostPort = providerConfiguration["rpc_listen_hostport"] as? String else {`,
		"switch providerSessions.beginStartup(")
	if strings.Count(provider, ".setTunnelNetworkSettings(") != 1 {
		t.Error("the provider applies settings outside NetworkExtension's one serialized call")
	}
	serial := holdTrafficSection(t, "PacketTunnelProvider", provider,
		"private func applyNextToNetworkExtension(", "private func applyEarlyCaptureIfIntended(")
	holdTrafficInOrder(t, "applyNextToNetworkExtension", serial,
		"guard !networkExtensionApplyOutstanding",
		"networkExtensionApplyOutstanding = true",
		"self.setTunnelNetworkSettings(plan.settings)",
		"self.networkExtensionApplyOutstanding = false",
		"self.applyNextToNetworkExtension()")
	early := holdTrafficSection(t, "PacketTunnelProvider", provider,
		"private func applyEarlyCaptureIfIntended(", "private static func localIpv4Networks(")
	holdTrafficInOrder(t, "applyEarlyCaptureIfIntended", early,
		"let connectIntended = intent.map { $0.connect && $0.applies(to: owner) } ?? false",
		"guard tunnelEarlyCaptureApplies(",
		"let inputs = earlyCaptureInputs()",
		"self?.applyToNetworkExtension(plan)",
		"let earlyBuild = tunnelNetworkSettings( capture: true,")
	plan := holdTrafficSection(t, "PacketTunnelProvider", provider,
		"private func makeTunnelNetworkSettingsPlan(", "let signature = tunnelNetworkSettingsSignature(")
	holdTrafficInOrder(t, "makeTunnelNetworkSettingsPlan", plan,
		"if capture { TunnelEarlyCaptureStore.save(")
}

func TestHoldTrafficMessageIsInBothTunnelTargets(t *testing.T) {
	project := holdTrafficRead(t, "app/app.xcodeproj/project.pbxproj")
	buildFile := regexp.MustCompile(`(\w{24}) /\* network/Shared/TunnelInPlaceMessage\.swift in Sources \*/ = \{isa = PBXBuildFile;`)
	files := buildFile.FindAllStringSubmatch(project, -1)
	if len(files) != 2 {
		t.Fatalf("TunnelInPlaceMessage.swift has %d build files, want one per packet tunnel target", len(files))
	}
	for _, phase := range []string{
		"D1B95A7D2CEBE76400542E0E /* Sources */", // URnetworkVPN
		"A1D000242F0D000100000024 /* Sources */", // URnetworkVPNSystem
	} {
		start := strings.Index(project, phase+" = {")
		if start < 0 {
			t.Fatalf("no build phase %s", phase)
		}
		end := strings.Index(project[start:], "};")
		body := project[start : start+end]
		found := false
		for _, file := range files {
			if strings.Contains(body, file[1]+" /* network/Shared/TunnelInPlaceMessage.swift in Sources */") {
				found = true
			}
		}
		if !found {
			t.Errorf("%s does not build TunnelInPlaceMessage.swift", phase)
		}
	}
}
