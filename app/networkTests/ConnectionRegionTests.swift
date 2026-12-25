//
//  ConnectionRegionTests.swift
//  networkTests
//
//  The connection region (ingress country) picker: its rows, the one stored
//  value the login control and the DNS settings share, and the can't-reach
//  prompt. Fakes and a network space in a private directory; no network.
//

import Foundation
import Testing
import URnetworkSdk
@testable import URnetwork

/// One stored value, as a network space keeps it, behind any number of stores.
private final class FakeConnectionRegionSource: ConnectionRegionSource {
    let codes: [String]
    var stored = ""
    private(set) var storeCount = 0

    init(codes: [String]) {
        self.codes = codes
    }

    func regionCodes() -> [String] { codes }
    func dohUrls(_ code: String) -> [String] { code == "cn" ? ["https://223.5.5.5/dns-query"] : [] }
    func plainDnsServers(_ code: String) -> [String] { code == "cn" ? ["223.5.5.5"] : [] }
    func storedCode() -> String { stored }
    func store(_ code: String) -> String {
        storeCount += 1
        stored = codes.contains(code) ? code : ""
        return stored
    }
}

private let english = Locale(identifier: "en_US")

@MainActor
struct ConnectionRegionPickerTests {

    @Test func theRowsAreExactlyTheSdkRegionsAndUndisclosed() {
        let store = ConnectionRegionStore(locale: english)
        store.setup(FakeConnectionRegionSource(codes: ["ru", "cn", "ir"]) as ConnectionRegionSource)
        #expect(store.options.map(\.code) == ["", "cn", "ir", "ru"])
        // names come from the platform locale (e.g. "China mainland")
        let names = ["cn", "ir", "ru"].map { english.localizedString(forRegionCode: $0.uppercased())! }
        #expect(store.options.map(\.name) == ["Other / Undisclosed"] + names.sorted())
    }

    @Test func aSelectionIsTheStoredValueAndUndisclosedIsEmpty() {
        let source = FakeConnectionRegionSource(codes: ["cn", "ru"])
        let store = ConnectionRegionStore(locale: english)
        store.setup(source as ConnectionRegionSource)
        #expect(store.selectedCode == "")

        store.select("cn")
        #expect(source.stored == "cn")
        #expect(store.selectedCode == "cn")
        #expect(store.selectedName == english.localizedString(forRegionCode: "CN"))

        store.select("")
        #expect(source.stored == "")
        #expect(store.selectedName == "Other / Undisclosed")
    }

    @Test func theRowsShowTheResolversARegionUses() {
        let store = ConnectionRegionStore(locale: english)
        store.setup(FakeConnectionRegionSource(codes: ["cn", "ru"]) as ConnectionRegionSource)
        #expect(store.resolvers("cn") == ConnectionRegionResolvers(encrypted: ["https://223.5.5.5/dns-query"], plainFallback: ["223.5.5.5"]))
        #expect(store.resolvers("ru").usesDefaults)
        #expect(store.resolvers("").usesDefaults)
    }

    // the login control and the DNS settings picker are two stores over one value
    @Test func theLoginControlAndTheSettingsPickerShareOneValue() {
        let source = FakeConnectionRegionSource(codes: ["cn", "ru"])
        let login = ConnectionRegionStore(locale: english)
        let settings = ConnectionRegionStore(locale: english)
        login.setup(source as ConnectionRegionSource)
        login.select("ru")

        settings.setup(source as ConnectionRegionSource)
        #expect(settings.selectedCode == "ru")

        settings.select("cn")
        login.reload()
        #expect(login.selectedCode == "cn")
    }

    // the real sdk: the stored value persists in the network space and both
    // stores read it back; unknown is stored as ""
    @Test func theNetworkSpaceStoresTheRegion() throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("ConnectionRegionTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer {
            try? FileManager.default.removeItem(at: directory)
        }
        let key = try #require(SdkNewNetworkSpaceKey("connectionregion", "main"))
        let manager = try #require(SdkNewNetworkSpaceManager(directory.path))
        defer {
            manager.close()
        }
        let space = try #require(manager.updateNetworkSpaceValues(key, values: SdkNetworkSpaceValues()))

        let codes = controlDohStrings(SdkIngressCountryCodes())
        #expect(codes.contains("cn"))
        let login = ConnectionRegionStore(locale: english)
        login.setup(space)
        #expect(login.options.map(\.code) == [""] + login.options.dropFirst().map(\.code))
        #expect(Set(login.options.dropFirst().map(\.code)) == Set(codes))

        login.select("cn")
        let settings = ConnectionRegionStore(locale: english)
        settings.setup(manager.getNetworkSpace(key))
        #expect(settings.selectedCode == "cn")
        #expect(!settings.resolvers("cn").encrypted.isEmpty)

        settings.select("zz")
        #expect(settings.selectedCode == "")
        #expect(space.getIngressCountryCode() == "")
    }
}

@MainActor
struct CantReachUrnetworkTests {

    private func goError(_ message: String) -> Error {
        NSError(domain: "go", code: 1, userInfo: [NSLocalizedDescriptionKey: message])
    }

    // A failure that settles it raises the prompt at once, a Go failure and an
    // Apple URL loading error alike: the sdk's one rule decides for both (sdk
    // cant_reach.go). Any other can't-reach failure raises it only once
    // failures have lasted the rule's hold, so whether one more raises it here
    // depends on the failures this process saw before; the sdk's tests hold
    // those texts and the hold, with a clock they set.
    @Test func aFailureThatSettlesItIsCantReach() {
        #expect(isCantReachUrnetworkError(goError("Post \"https://api.bringyour.com/auth/login\": dial tcp: lookup api.bringyour.com: no such host")))
        #expect(isCantReachUrnetworkError(goError("tls: failed to verify certificate: x509: certificate signed by unknown authority")))
        #expect(isCantReachUrnetworkError(URLError(.cannotFindHost)))
        #expect(isCantReachUrnetworkError(URLError(.serverCertificateUntrusted)))
    }

    @Test func aStatusAnswerAboutAttemptsIsNot() {
        #expect(!isCantReachUrnetworkError(goError("429 Too Many Requests: http request attempts exhausted")))
    }

    @Test func anAnswerFromThePlatformIsNot() {
        #expect(!isCantReachUrnetworkError(goError("401 Unauthorized: invalid jwt")))
        #expect(!isCantReachUrnetworkError(goError("400 Bad Request: bad user auth")))
        #expect(!isCantReachUrnetworkError(NSError(domain: "UrApiService", code: -1, userInfo: [NSLocalizedDescriptionKey: "No result found"])))
        #expect(!isCantReachUrnetworkError(URLError(.userAuthenticationRequired)))
        #expect(!isCantReachUrnetworkError(CancellationError()))
    }

    // Signed in, Windows alone raised the prompt as the window's diagnosis
    // turned to the platform being unreachable (support inbox 7956, 7973);
    // apple now does too, by the sdk's rule (CantReachOnStall), reported by
    // ConnectViewModel's window status listener. Once per turn.
    @Test func aSignedInStallRaisesThePromptOncePerTurn() {
        let prompt = CantReachUrnetworkPrompt()

        #expect(!prompt.reportStall(previousStallReason: "", stallReason: "evaluating"))
        #expect(!prompt.visible)

        #expect(prompt.reportStall(previousStallReason: "evaluating", stallReason: "platform-unreachable"))
        #expect(prompt.visible)

        prompt.dismiss()
        #expect(!prompt.reportStall(previousStallReason: "platform-unreachable", stallReason: "platform-unreachable"))
        #expect(!prompt.visible)

        #expect(prompt.reportStall(previousStallReason: "providers-unresponsive", stallReason: "platform-unreachable"))
        #expect(prompt.visible)
    }

    // It stayed up over a working connection (CantReachPromptState has the
    // rule). The window's goes with its diagnosis, and a failed call's when a
    // connection reaches URnetwork.
    @Test func thePromptGoesOnceItIsOver() {
        let prompt = CantReachUrnetworkPrompt()
        prompt.reportStall(previousStallReason: "", stallReason: "platform-unreachable")
        prompt.reportStall(previousStallReason: "platform-unreachable", stallReason: "platform-unreachable")
        #expect(prompt.visible)
        prompt.reportStall(previousStallReason: "platform-unreachable", stallReason: "evaluating")
        #expect(!prompt.visible)

        prompt.report(goError("dial tcp: lookup api.bringyour.com: no such host"))
        prompt.reportStall(previousStallReason: "evaluating", stallReason: "")
        prompt.noteConnection(connected: false, stallReason: "")
        #expect(prompt.visible)
        prompt.noteConnection(connected: true, stallReason: "platform-unreachable")
        #expect(prompt.visible)
        prompt.noteConnection(connected: true, stallReason: "")
        #expect(!prompt.visible)
    }

    // Only the user's Close is the sdk's to keep; what else takes the prompt
    // away is no Close. The sdk is not told here: its rule is the process's,
    // and the other tests ask it.
    @Test func onlyTheUsersCloseIsToldToTheSdk() {
        var closed = 0
        let prompt = CantReachUrnetworkPrompt(noteClosed: { closed += 1 })

        #expect(prompt.reportStall(previousStallReason: "", stallReason: "platform-unreachable"))
        prompt.dismiss()
        #expect(!prompt.visible)
        prompt.noteConnection(connected: true, stallReason: "")
        #expect(closed == 0)

        #expect(prompt.reportStall(previousStallReason: "", stallReason: "platform-unreachable"))
        prompt.close()
        #expect(!prompt.visible)
        #expect(closed == 1)
    }

    @Test func thePromptShowsOnlyForCantReachAndNeverChangesTheRegion() {
        let source = FakeConnectionRegionSource(codes: ["cn"])
        source.stored = "cn"
        let store = ConnectionRegionStore(locale: english)
        store.setup(source as ConnectionRegionSource)
        let prompt = CantReachUrnetworkPrompt()

        #expect(!prompt.report(goError("401 Unauthorized: invalid jwt")))
        #expect(!prompt.visible)

        #expect(prompt.report(goError("dial tcp: lookup api.bringyour.com: no such host")))
        #expect(prompt.visible)

        prompt.dismiss()
        #expect(!prompt.visible)
        #expect(source.storeCount == 0)
        #expect(source.stored == "cn")
        #expect(store.selectedCode == "cn")
    }
}

/// The location list names a country in the app's language with the lookup
/// the connection region picker uses, and keeps the server's English name as
/// the fallback and for every other kind of location (support inbox 8621).
struct LocationDisplayNameTests {

    private let turkish = Locale(identifier: "tr_TR")

    @Test func aCountryReadsInTheAppLanguage() {
        let name = locationDisplayName(isCountry: true, countryCode: "de", serverName: "Germany", locale: turkish)
        #expect(name == turkish.localizedString(forRegionCode: "DE"))
        #expect(name != "Germany")
    }

    @Test func theConnectionRegionPickerNamesItAlike() {
        #expect(locationDisplayName(isCountry: true, countryCode: "ir", serverName: "Iran", locale: turkish)
            == connectionRegionName("ir", locale: turkish))
    }

    @Test func aCodeThePlatformDoesNotNameKeepsTheServerName() {
        #expect(locationDisplayName(isCountry: true, countryCode: "", serverName: "Germany", locale: turkish) == "Germany")
        #expect(locationDisplayName(isCountry: true, countryCode: "deu", serverName: "Germany", locale: turkish) == "Germany")
    }

    @Test func aRegionCityGroupOrDeviceKeepsTheServerName() {
        // a city carries its country's code, which must not rename it
        #expect(locationDisplayName(isCountry: false, countryCode: "de", serverName: "Berlin", locale: turkish) == "Berlin")
        #expect(locationDisplayName(isCountry: false, countryCode: "", serverName: "Strong Privacy", locale: turkish) == "Strong Privacy")
    }
}
