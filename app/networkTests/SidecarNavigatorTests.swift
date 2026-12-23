//
//  SidecarNavigatorTests.swift
//  networkTests
//

import Foundation
import Testing
@testable import URnetwork

/**
 * An area's one path, and the columns each window shows it in: the same place
 * through a resize or a fold, and nothing pushed twice.
 */
struct SidecarNavigatorTests {

    private enum Route: SidecarRoute {
        case folder(String)
        case message(String)
        case headers(String)

        var pane: SidecarPane {
            if case .folder = self {
                return .list
            }
            return .detail
        }

        init?(screenId: String) {
            switch screenId {
            case "inbox":
                self = .folder("in")
            case "newest":
                self = .message("7")
            default:
                return nil
            }
        }
    }

    private typealias Columns = SidecarColumns<Route>

    // MARK: columns

    @Test func oneColumnHasTheWholePath() {
        let path: [Route] = [.folder("in"), .message("1"), .headers("1")]
        let columns = Columns(path: path, count: 1)
        #expect(columns.leading == path)
        #expect(columns.middle == nil)
        #expect(columns.trailing.isEmpty)
    }

    @Test func twoColumnsShowTheHomeAndTheListThenTheListAndTheMessage() {
        let list = Columns(path: [.folder("in")], count: 2)
        #expect(list.leading.isEmpty)
        #expect(list.trailing == [.folder("in")])
        let message = Columns(path: [.folder("in"), .message("1"), .headers("1")], count: 2)
        #expect(message.leading == [.folder("in")])
        #expect(message.trailing == [.message("1"), .headers("1")])
        let direct = Columns(path: [.message("1")], count: 2)
        #expect(direct.leading.isEmpty)
        #expect(direct.trailing == [.message("1")])
    }

    @Test func threeColumnsNeedAList() {
        let columns = Columns(path: [.folder("in"), .message("1")], count: 3)
        #expect(columns.leading.isEmpty)
        #expect(columns.middle == [.folder("in")])
        #expect(columns.trailing == [.message("1")])
        #expect(Columns(path: [.message("1")], count: 3) == Columns(path: [.message("1")], count: 2))
    }

    @Test func everyWindowKeepsThePathInOrder() {
        let paths: [[Route]] = [
            [], [.folder("a")], [.message("1")], [.folder("a"), .message("1")],
            [.folder("a"), .folder("b"), .message("1"), .headers("1")],
            // a list opened from a thing stays over it
            [.message("1"), .folder("a"), .message("2")],
        ]
        for path in paths {
            for count in 1...3 {
                #expect(Columns(path: path, count: count).path == path)
            }
        }
    }

    // MARK: the path

    @Test func openingFromAScreenReplacesWhatThatScreenHadOpen() {
        let navigator = SidecarNavigator<Route>()
        navigator.open(.folder("in"), from: nil)
        navigator.open(.message("1"), from: .folder("in"))
        navigator.open(.headers("1"), from: .message("1"))
        #expect(navigator.path == [.folder("in"), .message("1"), .headers("1")])
        navigator.open(.message("2"), from: .folder("in"))
        #expect(navigator.path == [.folder("in"), .message("2")])
        navigator.open(.folder("sent"), from: nil)
        #expect(navigator.path == [.folder("sent")])
    }

    @Test func aSecondTapAndALateTapChangeNothing() {
        let navigator = SidecarNavigator<Route>()
        navigator.open(.folder("in"), from: nil)
        navigator.open(.message("1"), from: .folder("in"))
        navigator.open(.message("1"), from: .folder("in"))
        #expect(navigator.path == [.folder("in"), .message("1")])
        navigator.popToHome()
        navigator.open(.message("2"), from: .folder("in"))
        #expect(navigator.path.isEmpty)
    }

    @Test func closingAScreenLeavesWhatWasUnderIt() {
        let navigator = SidecarNavigator<Route>()
        navigator.set([.folder("in"), .message("1"), .headers("1")])
        navigator.close(.message("1"))
        #expect(navigator.path == [.folder("in")])
        navigator.close(.message("1"))
        #expect(navigator.path == [.folder("in")])
    }

    @Test func aLinkLandsAsFarAsThisAppHasScreensForIt() {
        let navigator = SidecarNavigator<Route>()
        navigator.set([.message("old")])
        navigator.land(["inbox", "newest"])
        #expect(navigator.path == [.folder("in"), .message("7")])
        navigator.land(["inbox", "later"])
        #expect(navigator.path == [.folder("in")])
        navigator.land(["later"])
        #expect(navigator.path.isEmpty)
    }

    @Test func aLinkToTheScreenThatShowsKeepsThePlaceUnderIt() {
        let navigator = SidecarNavigator<Route>()
        navigator.set([.folder("sent"), .message("7")])
        navigator.land(["newest"], isOnce: true)
        #expect(navigator.path == [.folder("sent"), .message("7")])
        navigator.land(["newest"])
        #expect(navigator.path == [.message("7")])
        navigator.land(["inbox"], isOnce: true)
        #expect(navigator.path == [.folder("in")])
    }

    // MARK: window classes

    @Test func aWindowsWidthAndItsFoldSayHowManyColumns() {
        let settings = SidecarPaneSettings.touch()
        #expect(settings.count(width: 599, hasVerticalFold: false, hasLists: true) == 1)
        #expect(settings.count(width: 600, hasVerticalFold: false, hasLists: true) == 2)
        #expect(settings.count(width: 959, hasVerticalFold: false, hasLists: true) == 2)
        #expect(settings.count(width: 960, hasVerticalFold: false, hasLists: true) == 3)
        #expect(settings.count(width: 1400, hasVerticalFold: false, hasLists: false) == 2)
        #expect(settings.count(width: 560, hasVerticalFold: true, hasLists: true) == 2)
        #expect(settings.count(width: 1400, hasVerticalFold: true, hasLists: true) == 2)
    }

    @Test func aMacsColumnsLeaveItsPagesTheirWidth() {
        let settings = SidecarPaneSettings.desktop()
        #expect(settings.count(width: 679, hasVerticalFold: false, hasLists: true) == 1)
        #expect(settings.count(width: 680, hasVerticalFold: false, hasLists: true) == 2)
        #expect(settings.count(width: 959, hasVerticalFold: false, hasLists: true) == 2)
        #expect(settings.count(width: 960, hasVerticalFold: false, hasLists: true) == 3)
        #expect(settings.isHomeFixed)
        #expect(settings.homeWidth == 280)
        #expect(settings.listWidth(width: 960) == 280)
        #expect(settings.listWidth(width: 3000) == 280)
        #expect(400 <= 680 - settings.homeWidth)
        #expect(400 <= 960 - settings.homeWidth - settings.listWidth(width: 960))
    }

    @Test func theListKeepsItsBoundsAndLeavesTheMessageRoom() {
        let settings = SidecarPaneSettings.touch()
        #expect(settings.listWidth(width: 960) == 300)
        #expect(settings.listWidth(width: 1200) == 360)
        #expect(settings.listWidth(width: 3000) == 400)
        #expect(360 <= 960 - settings.homeWidth - settings.listWidth(width: 960))
    }
}
