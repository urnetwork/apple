//
//  BotServiceAskTests.swift
//  networkTests
//

import Foundation
import Testing
import URnetworkSdk
@testable import URnetwork

/// A service that an agent asks for (PORTING-F-site.md): its card, and the page
/// that it opens.
struct BotServiceAskTests {

    private func ask(connection: String = "", tainted: Bool = false) -> BotServiceAsk {
        let ask = SdkSidecarRunRequestService()
        ask.serviceId = "calendar"
        ask.featureIds = "read write"
        ask.serviceName = "Calendar"
        ask.connection = connection
        ask.agentReason = "To find a free hour"
        ask.tainted = tainted
        return BotServiceAsk(ask)
    }

    @Test func aNewConnectionIsNamedByItsService() {
        let ask = ask()
        #expect(ask.title == sidecarText("bot_run_connect_title", sidecarName("Calendar")))
        #expect(ask.act == String(localized: "Connect"))
        #expect(ask.service == AskedService(serviceId: "calendar", featureIds: "read write", connection: ""))
        #expect(!ask.isTainted)
    }

    @Test func moreOfAConnectionIsNamedByItsLabel() {
        let ask = ask(connection: "Work", tainted: true)
        #expect(ask.title == sidecarText("bot_run_connect_more", sidecarName("Work")))
        #expect(ask.act == sidecarText("add"))
        #expect(ask.service.connection == "Work")
        #expect(ask.isTainted)
    }

    @Test func aRequestThatCannotBeReadHasNoService() {
        let request = SdkSidecarRunRequest()
        request.kind = SdkSidecarRunRequestConnect
        #expect(BotRequestsScreen.Request(request).connect == nil)
    }

    @Test func thePageFindsTheConnectionByItsLabelAlone() {
        let screen = ConnectedServicesScreen()
        #expect(screen.connection(askedAs: "") == nil)
        #expect(screen.connection(askedAs: "Work") == nil)
    }
}
