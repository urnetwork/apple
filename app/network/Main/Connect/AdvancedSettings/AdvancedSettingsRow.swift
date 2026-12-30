//
//  AdvancedSettingsRow.swift
//  URnetwork
//
//  The connect drawer's Advanced row, under its provider options (owner,
//  2026-12-07): "Advanced", a chip for each advanced provider setting that
//  differs from its default, as the sdk's summary lists them, and a chevron.
//  Under them, with nearby locations off, that the chosen place has no provider
//  right now. It opens the editor (AdvancedSettingsEditor), which the connect
//  view presents.
//

import SwiftUI
import URnetworkSdk

struct AdvancedSettingsRow: View {

    @EnvironmentObject var themeManager: ThemeManager
    @EnvironmentObject var advancedSettingsStore: AdvancedSettingsStore

    let open: () -> Void

    var body: some View {
        Button(action: open) {
            HStack(spacing: KitSpace.m) {
                VStack(alignment: .leading, spacing: KitSpace.s) {
                    Text("Advanced")
                        .font(themeManager.currentTheme.bodyFont)
                        .foregroundColor(themeManager.currentTheme.textColor)

                    let chips = advancedSettingsStore.panel?.chips ?? []
                    if !chips.isEmpty {
                        AdvancedChipFlow(spacing: KitSpace.s) {
                            ForEach(chips, id: \.self) { chip in
                                AdvancedSummaryChipView(chip: chip)
                            }
                        }
                    }
                    if advancedSettingsStore.panel?.exitFilterStatus == SdkExitFilterStatusNoLocationSupply {
                        Text("No provider is available here right now.")
                            .font(themeManager.currentTheme.secondaryBodyFont)
                            .foregroundColor(.urAmber)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)

                Image(systemName: "chevron.right")
                    .foregroundColor(themeManager.currentTheme.textMutedColor)
                    .accessibilityHidden(true)
            }
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("connect.advanced.row")
    }
}

/// One chip: the setting in a few words, in the strings every platform uses
/// (localizations advanced_chip_*): the providers as a range, or as a count
/// when the fewest and the most are one number.
struct AdvancedSummaryChipView: View {

    @EnvironmentObject var themeManager: ThemeManager

    let chip: AdvancedSummaryChip

    var body: some View {
        label
            .font(themeManager.currentTheme.kitCaptionFont)
            .foregroundColor(.urLightBlue)
            .lineLimit(1)
            .padding(.horizontal, KitSpace.s)
            .padding(.vertical, KitSpace.xs)
            .background(ThemePalette.chipColor)
            .cornerRadius(KitRadius.group)
    }

    private var label: Text {
        switch chip {
        case .providers(let min, let max):
            if min == max {
                return Text("\(min) providers")
            }
            return Text("\(min)–\(max) providers")
        case .residentialOnly:
            return Text("Residential only")
        case .uniqueIp:
            return Text("Unique IP")
        case .carrier(let name):
            return Text("Carrier: \(name)")
        case .excludedLocations(let count):
            return Text("\(count) regions excluded")
        case .fixedIpBackup:
            return Text("Fixed IP backup")
        case .nearbyLocationsOff:
            return Text("Nearby locations off")
        case .postQuantumOff:
            return Text("Post-quantum off")
        }
    }
}

/// Lays its subviews out in rows, a new row when the next one would overflow
/// the width, as the chips wrap.
struct AdvancedChipFlow: Layout {

    var spacing: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let maxWidth = proposal.width ?? .infinity
        var x: CGFloat = 0
        var y: CGFloat = 0
        var rowHeight: CGFloat = 0
        var width: CGFloat = 0
        for subview in subviews {
            let size = subview.sizeThatFits(.unspecified)
            if 0 < x && maxWidth < x + size.width {
                x = 0
                y += rowHeight + spacing
                rowHeight = 0
            }
            width = max(width, x + size.width)
            x += size.width + spacing
            rowHeight = max(rowHeight, size.height)
        }
        return CGSize(width: width, height: y + rowHeight)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x = bounds.minX
        var y = bounds.minY
        var rowHeight: CGFloat = 0
        for subview in subviews {
            let size = subview.sizeThatFits(.unspecified)
            if bounds.minX < x && bounds.maxX < x + size.width {
                x = bounds.minX
                y += rowHeight + spacing
                rowHeight = 0
            }
            subview.place(at: CGPoint(x: x, y: y), anchor: .topLeading, proposal: ProposedViewSize(size))
            x += size.width + spacing
            rowHeight = max(rowHeight, size.height)
        }
    }
}
