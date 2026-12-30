//
//  NetworkUserViewModel.swift
//  URnetwork
//
//  Created by Stuart Kuentzel on 2025/01/11.
//

import Foundation
import URnetworkSdk

/**
 * The network's user (GET /network/user): its sign-in methods, its seedphrase
 * and its email sign-in, for Settings.
 *
 * It loads once when the app's main screen starts. A load that failed used
 * to leave nothing behind: Settings drew "Loading sign-in methods..." with a
 * spinner for good, and nothing loaded again until a sign-in method changed
 * (support 10279/10280). A failed load now keeps its failure, by the sdk's
 * kind of the call's error (ApiFailure), so Settings says it couldn't load,
 * in the words of that kind, and offers Try again; and Settings loads again
 * each time it appears without a user (loadIfNeeded).
 */
@MainActor
class NetworkUserViewModel: ObservableObject {
    
    @Published private(set) var networkUser: SdkNetworkUser?
    
    @Published private(set) var isFetchingNetworkUser: Bool = false

    /// the last load's failure, by the sdk's kind of its error; nil while it
    /// loads, after a load that succeeded, and before the first answer
    @Published private(set) var loadFailure: ApiFailure?
    
    /// a recovery phrase that is being made, which neither Settings nor this
    /// sign-in may outlive
    let seedphraseChange: SeedphraseChange

    private var api: SdkApi
    
    /// `networkId` is the signed-in network's.
    init(api: SdkApi, networkId: String? = nil) {
        self.api = api
        self.seedphraseChange = SeedphraseChanges.shared.change(networkId: networkId)
        self.initializeNetworkUser()
    }
    
    func initializeNetworkUser() {
        Task {
            await refreshNetworkUser()
        }
    }

    /// Loads the user when none has loaded and no load is in flight: Settings
    /// appearing after a failed load, and its Try again.
    func loadIfNeeded() {
        guard networkUser == nil, !isFetchingNetworkUser else {
            return
        }
        initializeNetworkUser()
    }
    
    func refreshNetworkUser() async -> Result<Void, Error> {
        
        if isFetchingNetworkUser {
            return .failure(FetchNetworkUserError.isFetchingNetworkUser)
        }
        
        isFetchingNetworkUser = true
        loadFailure = nil
        
        do {
            let networkUser: SdkNetworkUser = try await withCheckedThrowingContinuation { continuation in
                
                let callback = GetNetworkUserCallback { result, err in
                    
                    if let err = err {
                        continuation.resume(throwing: err)
                        return
                    }
                    
                    guard let result = result else {
                        continuation.resume(throwing: FetchNetworkUserError.networkUserNotFound)
                        return
                    }

                    if result.error != nil {
                        continuation.resume(throwing: NetworkUserRefusedError())
                        return
                    }

                    guard let networkUser = result.networkUser else {
                        continuation.resume(throwing: FetchNetworkUserError.networkUserNotFound)
                        return
                    }
                    
                    continuation.resume(returning: networkUser)
                    
                }
                
                api.getNetworkUser(callback)
                
            }
            
            self.networkUser = networkUser
            self.isFetchingNetworkUser = false
            self.loadFailure = nil

            return .success(())

        } catch(let error) {
            self.isFetchingNetworkUser = false
            // the call's own error by its kind; an answer without a user, or
            // a refusal, is a plain failure. Never its text.
            self.loadFailure = Self.loadFailure(of: error)
            return .failure(error)
        }
        
    }
    
}

extension NetworkUserViewModel {

    /// A failed load's failure: the call's error by the sdk's kind; an
    /// answer without a user and a refusal are plain failures.
    nonisolated static func loadFailure(of error: Error) -> ApiFailure {
        if error is FetchNetworkUserError || error is NetworkUserRefusedError {
            return ApiFailure.failed
        }
        return ApiFailure.of(error) ?? ApiFailure.failed
    }

    /// Settings' line for a failed load: busy or sign in again, else that it
    /// couldn't load.
    nonisolated static func loadFailureText(_ failure: ApiFailure) -> String {
        failure.text(failed: String(localized: "Couldn't load. Check your connection and try again."))
    }
}

/// The server's refusal of GET /network/user: its words are never shown.
struct NetworkUserRefusedError: Error {}

class GetNetworkUserCallback: SdkCallback<SdkGetNetworkUserResult, SdkGetNetworkUserCallbackProtocol>, SdkGetNetworkUserCallbackProtocol {
    func result(_ result: SdkGetNetworkUserResult?, err: Error?) {
        handleResult(result, err: err)
    }
}

enum FetchNetworkUserError: Error {
    case networkUserNotFound
    case isFetchingNetworkUser
}
