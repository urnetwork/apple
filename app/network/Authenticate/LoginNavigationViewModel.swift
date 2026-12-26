//
//  LoginNavigationViewModel.swift
//  URnetwork
//
//  Created by Stuart Kuentzel on 2024/11/21.
//

import Foundation
import URnetworkSdk

enum LoginInitialNavigationPath: Hashable {
    // case initial
    case password(_ userAuth: String)
    // `bittensorWalletId`: the Bittensor wallet that signed the create's wallet
    // auth, named when the server refuses a signature from another account.
    // `networkName`: the name the sign-up's network name field starts with,
    // the server's suggestion (a new X account: the X handle), "" for none
    case createNetwork(_ authLoginArgs: SdkAuthLoginArgs, bittensorWalletId: String? = nil, networkName: String = "")
    // `sendNotice` is whether the server sent the code
    case verify(_ userAuth: String, sendNotice: VerifySendNotice)
    case resetPassword(_ userAuth: String)
    case seedphrase
    case authCode
    case createInstant
    /// what came of the sign-in through the person's Team, to read first
    case teamNotice
    /// the sign-in of a Team whose own provider keeps its Owner out
    case teamRepair

    /// Whether the page makes an account.
    var makesAccount: Bool {
        switch self {
        case .createNetwork, .createInstant:
            return true
        case .password, .verify, .resetPassword, .seedphrase, .authCode, .teamNotice, .teamRepair:
            return false
        }
    }
}

extension LoginNavigationView {
    
    @MainActor
    class ViewModel: ObservableObject {
        
        @Published var navigationPath: [LoginInitialNavigationPath] = []
        
        func navigate(_ path: LoginInitialNavigationPath) {
            navigationPath.append(path)
        }

        // can be used in custom back button        
        func back() {
            if !navigationPath.isEmpty {
                navigationPath.removeLast()
            }
        }
        
        func backToRoot() {
            navigationPath.removeAll()
        }

        /// Shows the page over the others, once, or takes it away.
        func set(_ path: LoginInitialNavigationPath, isShown: Bool) {
            if !isShown {
                navigationPath.removeAll { $0 == path }
            } else if !navigationPath.contains(path) {
                navigationPath.append(path)
            }
        }
    }
}
