//
//  SidecarBrowserPageTests.swift
//  networkTests
//

import Foundation
import Testing
@testable import URnetwork

/**
 * The pages the sidecar asks this app to open, as the sdk's
 * sidecar_connections_acts.go asks, with Android's rules
 * (AndroidConnectHostTest.kt).
 */
struct SidecarBrowserPageTests {
    private let now = Date(timeIntervalSince1970: 1)

    private func page(_ url: String, redirect: String = "", expiresAt: Int = 0) -> SidecarBrowserPage? {
        SidecarBrowserPage(
            requestJson: #"{"url":"\#(url)","redirect_uri":"\#(redirect)","expires_at_ms":\#(expiresAt),"id":"a-plan"}"#,
            now: now
        )
    }

    @Test func aPageComesBackByItsOwnScheme() {
        let page = page("https://service.example/authorize", redirect: "network.ur:/cb/service", expiresAt: 61_000)
        #expect(page?.url.absoluteString == "https://service.example/authorize")
        #expect(page?.returnScheme == "network.ur")
        #expect(page?.seconds == 60)
    }

    @Test func aPageThatComesBackToTheCoreIsOnlyOpened() {
        #expect(page("https://cloud.example/authorize", redirect: "http://127.0.0.1:4321/cb")?.returnScheme == nil)
        let device = page("https://cloud.example/device")
        #expect(device != nil)
        #expect(device?.returnScheme == nil)
    }

    @Test func noPageIsWaitedForLongerThanAQuarterOfAnHour() {
        #expect(page("https://service.example")?.seconds == 900)
        #expect(page("https://service.example", expiresAt: 100_000_000)?.seconds == 900)
    }

    @Test func whatIsNoSecurePageOrIsOverIsRefused() {
        #expect(SidecarBrowserPage(requestJson: "", now: now) == nil)
        #expect(SidecarBrowserPage(requestJson: "{}", now: now) == nil)
        #expect(page("http://service.example") == nil)
        #expect(page("service:open") == nil)
        #expect(page("https://service.example", redirect: "https://service.example/cb") == nil)
        #expect(page("https://service.example", redirect: "network.ur:/cb", expiresAt: 1_000) == nil)
    }
}
