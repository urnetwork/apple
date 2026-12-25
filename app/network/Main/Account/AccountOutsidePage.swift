//
//  AccountOutsidePage.swift
//  URnetwork
//
//  The pages outside the app that Account's list opens, or Settings while the
//  sidecar's tabs show.
//

import Foundation

enum AccountOutsidePage {
    /// writes a review in the App Store
    case review
    /// the app in the App Store, for its update
    case update
    /// the address this device shows the web
    case checkIp

    var url: URL? {
        switch self {
        case .review:
            #if os(macOS)
            // Opens Mac App Store directly on macOS
            return URL(string: "macappstore://itunes.apple.com/app/id6741000606?action=write-review")
            #else
            // Opens App Store app directly on iOS
            return URL(string: "itms-apps://itunes.apple.com/app/id6741000606?action=write-review")
            #endif
        case .update:
            #if os(macOS)
            return URL(string: "macappstore://itunes.apple.com/app/id6741000606")
            #else
            return URL(string: "itms-apps://itunes.apple.com/app/id6741000606")
            #endif
        case .checkIp:
            return URL(string: "https://ur.io/ip")
        }
    }
}
