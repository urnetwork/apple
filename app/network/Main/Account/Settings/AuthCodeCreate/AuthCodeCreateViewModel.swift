//
//  AuthCodeCreateViewModel.swift
//  URnetwork
//
//  Created by Stuart Kuentzel on 8/20/25.
//

import SwiftUI
import URnetworkSdk

extension AuthCodeCreate {
    
    @MainActor
    class ViewModel: ObservableObject {
        
        @Published var isPresented: Bool = false
        @Published var isLoading: Bool = false
        @Published var authCode: String?
        /// the line when no code came, shown in place of the code; nil while
        /// one may come. A failed create used to show nothing at all
        /// (support 10280).
        @Published var failureText: String?
        @Published var isFailurePresented: Bool = false
        
        let urApiService: UrApiServiceProtocol
        
        init(urApiService: UrApiServiceProtocol) {
            self.urApiService = urApiService
        }
        
        func createAuthCode() async {
            
            if isLoading {
                return
            }
            self.isLoading = true
            self.authCode = nil
            self.failureText = nil
            
            do {
                let createAuthCodeResult = try await urApiService.createAuthCode()
                self.isLoading = false
                if createAuthCodeResult.authCode.isEmpty {
                    self.failureText = Self.failureText(ApiFailure.failed)
                } else {
                    self.authCode = createAuthCodeResult.authCode
                }
            } catch (let error) {
                print("error creating auth code: \(error)")
                self.isLoading = false
                // the sdk's kind of the call's error, never its text: without
                // the network credential nothing was sent, and the person
                // signs in again
                self.failureText = Self.failureText(ApiFailure.of(error) ?? ApiFailure.failed)
            }
            
        }

        /// The auth code's line when no code came: couldn't confirm for an
        /// unknown outcome (a code the call may have made expires unused;
        /// another is safe), busy, sign in again, else the create failed
        /// (as android's authCodeCreateErrorRes).
        nonisolated static func failureText(_ failure: ApiFailure) -> String {
            failure.text(
                failed: String(localized: "We couldn't create an auth code. Try again."),
                outcomeUnknown: String(localized: "We couldn't confirm the code was created. Create another: a code that isn't used expires on its own.")
            )
        }
        
    }
    
}
