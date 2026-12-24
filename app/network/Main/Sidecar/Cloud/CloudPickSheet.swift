//
//  CloudPickSheet.swift
//  URnetwork
//
//  A choice of one region, size or disk, closed once it is made.
//

import SwiftUI

struct CloudPickSheet<Value: Hashable, Extra: View>: View {
    let heading: String
    let values: [Value]
    let chosen: Value?
    let words: (Value) -> String
    var about: (Value) -> String? = { _ in nil }
    let onPick: (Value) -> Void
    let onClose: () -> Void
    /// what stands over Cancel
    @ViewBuilder let extra: Extra

    var body: some View {
        KitSheet(heading: heading) {
            KitSection {
                KitGroup {
                    ForEach(values, id: \.self) { value in
                        KitRow(
                            title: words(value), supporting: about(value), end: .choice(isChosen: value == chosen),
                            isWhole: true
                        ) {
                            onPick(value)
                            onClose()
                        }
                    }
                }
            }
        } foot: {
            VStack(alignment: .leading, spacing: KitSpace.m) {
                extra
                KitButton(
                    action: KitAction(label: String(localized: "Cancel"), run: onClose), weight: .secondary,
                    isFullWidth: true
                )
            }
        }
    }
}

extension CloudPickSheet where Extra == EmptyView {
    init(
        heading: String, values: [Value], chosen: Value?, words: @escaping (Value) -> String,
        onPick: @escaping (Value) -> Void, onClose: @escaping () -> Void
    ) {
        self.init(
            heading: heading, values: values, chosen: chosen, words: words, onPick: onPick, onClose: onClose
        ) { EmptyView() }
    }
}
