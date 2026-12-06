//
//  AuthLoginResult.swift
//  URnetwork
//
//  Created by Stuart Kuentzel on 2024/12/04.
//

import Foundation
import URnetworkSdk

// NOTE: used in LoginInitial to check whether the user already exists or if they should create a new network
enum AuthLoginResult {
    case login(_ jwt: String)
    case promptPassword(SdkAuthLoginResult)
    /// A new account: the sign-up's args, and the network name the server
    /// suggests for it (a new X account: the X handle), "" for none.
    case create(SdkAuthLoginArgs, networkName: String = "")
    case failure(Error)
    case verificationRequired(_ userAuth: String)
    case incorrectAuth(_ authAllowed: String)
}

enum AuthLoginError: Error {
    case isInProgress
    case invalidResult
    case invalidArguments
}
