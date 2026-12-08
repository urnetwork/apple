//
//  String.swift
//  app
//
//  Created by Stuart Kuentzel on 2025/05/16.
//
import Foundation
import URnetworkSdk

extension String {
    // an email address, by the login's one rule on every app (the sdk's
    // ClassifyUserAuth)
    func isEmail() -> Bool {
        return SdkClassifyUserAuth(self)?.kind == SdkUserAuthKindEmail
    }
}
