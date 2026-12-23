//
//  SidecarComing.swift
//  URnetwork
//
//  The page of a part of the sidecar that this build doesn't have: what it
//  will be, never a sample of it. An area's screens take its place.
//

import SwiftUI

struct SidecarComing: View {
    let title: String
    /// what it is, in a sentence; nil where the shared words have none
    var line: String?

    var body: some View {
        KitScreen(title: title) {
            KitSection {
                KitMessage(text: [line, sidecarText("coming_soon")].compactMap { $0 }.joined(separator: "\n"))
            }
        }
    }
}
