//
//  PageStack.swift
//  URnetwork
//

import SwiftUI

/// A page that is a tab's own, in its own stack, or one pushed over another
/// tab's pages, which are in that tab's stack: a stack in a stack has two bars.
struct PageStack<Content: View>: View {
    let isPushed: Bool
    @ViewBuilder let content: Content

    var body: some View {
        if isPushed {
            content
        } else {
            NavigationStack {
                content
            }
        }
    }
}
