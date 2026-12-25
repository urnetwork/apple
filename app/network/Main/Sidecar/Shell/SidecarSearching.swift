//
//  SidecarSearching.swift
//  URnetwork
//
//  A page's search and its controller.
//

import SwiftUI

extension View {
    /// Gives `tell` what the person types in the page's search. The page keeps
    /// the words while the person is away, and a controller that is opened when
    /// they come back begins without them, so it is told again.
    func sidecarSearch(
        _ query: String, in controller: AnyObject?, tell: @escaping (String) -> Void
    ) -> some View {
        kitOnChange(of: query, perform: tell)
            .kitOnChange(of: controller.map { ObjectIdentifier($0) }) { controllerId in
                if controllerId != nil, !query.isEmpty {
                    tell(query)
                }
            }
    }
}
