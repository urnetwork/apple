//
//  DashboardView.swift
//  URnetworkWidgets
//
//  Layout of the dashboard widget. Rendered once per timeline entry; the only
//  live elements are the relative-time texts, which WidgetKit advances on
//  screen without a reload.
//

import AppIntents
import SwiftUI
import WidgetKit

struct DashboardView: View {

    @Environment(\.widgetFamily) private var family

    let entry: SnapshotEntry

    var body: some View {
        Group {
            if family == .systemLarge {
                VStack(alignment: .leading, spacing: 10) {
                    DashboardHeader(entry: entry)
                    balances
                    charts
                    Spacer(minLength: 0)
                    footer
                }
            } else {
                // the short widget is exactly the large one's top section:
                // location, provider count, quick connect, balance bar
                // closer together where a small phone's hasn't the height for
                // two bars
                ViewThatFits(in: .vertical) {
                    short(spacing: 10)
                    short(spacing: 6)
                    short(spacing: 3)
                }
            }
        }
        // a tap anywhere else opens the app on the connect tab
        .widgetURL(WidgetDestination.connect.url)
    }

    private func short(spacing: CGFloat) -> some View {
        VStack(alignment: .leading, spacing: spacing) {
            DashboardHeader(entry: entry)
            balances
            Spacer(minLength: 0)
            footer
        }
    }

    // MARK: Balances

    /// The transfer balance, and under it the compute balance where the app
    /// shows one. A tap on that one opens its page.
    @ViewBuilder
    private var balances: some View {
        BalanceBarView(balance: entry.balance)
        if let compute = entry.compute {
            Link(destination: WidgetDestination.compute.url) {
                WidgetComputeBarView(compute: compute)
            }
        }
    }

    // MARK: Charts (large)

    private var charts: some View {
        let throughput = entry.tunnel.throughput
        return VStack(spacing: 8) {
            ThroughputChartView(
                title: "Client",
                color: WidgetTheme.byteSeries,
                points: throughput.buckets.map {
                    ThroughputChartView.Point(
                        start: $0.start,
                        egress: $0.clientEgress, ingress: $0.clientIngress,
                        egressPackets: $0.clientEgressPackets, ingressPackets: $0.clientIngressPackets
                    )
                },
                bucketSeconds: throughput.bucketSeconds,
                now: chartHorizon,
                placeholder: nil
            )
            ThroughputChartView(
                title: providerTitle,
                color: WidgetTheme.byteSeries,
                points: throughput.buckets.map {
                    ThroughputChartView.Point(
                        start: $0.start,
                        egress: $0.providerEgress, ingress: $0.providerIngress,
                        egressPackets: $0.providerEgressPackets, ingressPackets: $0.providerIngressPackets
                    )
                },
                bucketSeconds: throughput.bucketSeconds,
                now: chartHorizon,
                placeholder: entry.tunnel.providing ? nil : "Provider stats will appear when the provider is enabled."
            )
            // under it the unpaid data provided line, while there is some;
            // the charts give up its height
            if let unpaid = entry.tunnel.unpaid {
                UnpaidDataProvidedLine(unpaid: unpaid)
            }
        }
    }

    /// How far right the chart is allowed to plot.
    ///
    /// Every entry in a timeline carries the SAME snapshot at a later date, so
    /// a window anchored to the entry walks past the newest bucket the tunnel
    /// published. Out there `byStart[bucket] ?? 0` stops meaning "no traffic"
    /// and starts meaning "not measured yet" -- and the chart drew it as a
    /// flat zero line across up to a quarter of the plot while traffic was
    /// flowing. Reporting staleness is the footer's job; the chart's job is to
    /// be true.
    ///
    /// Clamped rather than simply swapped so that a future change to the entry
    /// count degrades to frozen-but-true instead of collapsing again.
    private var chartHorizon: Date {
        min(entry.date, entry.tunnel.updatedAt)
    }

    /// "Provider · Auto": the chart name with the current provide mode.
    private var providerTitle: LocalizedStringKey {
        guard let mode = entry.tunnel.provideMode, let label = Self.provideModeLabel(mode) else {
            return "Provider"
        }
        return "Provider · \(label)"
    }

    private static func provideModeLabel(_ mode: String) -> String? {
        switch mode {
        case "auto": return String(localized: "Auto")
        case "always": return String(localized: "Always")
        case "network": return String(localized: "Network")
        case "never": return String(localized: "Never")
        default: return nil
        }
    }

    // MARK: Footer

    @ViewBuilder
    private var footer: some View {
        if entry.isPreview {
            Text("Updated just now")
                .font(WidgetTheme.caption)
                .foregroundStyle(WidgetTheme.textFaint)
        } else if entry.tunnel.tunnelActive || entry.balance != nil {
            let updatedAt = max(entry.tunnel.updatedAt, entry.balance?.updatedAt ?? .distantPast)
            WidgetRefreshButton {
                HStack(spacing: 4) {
                    Image(systemName: "arrow.clockwise")
                    // the age of the DATA, not of this render: a tap that
                    // reaches no tunnel leaves this counting up, so the button
                    // cannot report a refresh that did not happen
                    Text("Updated \(Text(updatedAt, style: .relative))")
                }
                .font(WidgetTheme.caption)
                .foregroundStyle(WidgetTheme.textFaint)
            }
        } else {
            Text("Connect once to see your traffic here")
                .font(WidgetTheme.caption)
                .foregroundStyle(WidgetTheme.textFaint)
        }
    }
}

/// The dashboard's header: the location's dot and title, the provider count
/// (or the slow internet pill) under the title, and quick connect. The
/// overview widget shares it.
struct DashboardHeader: View {

    let entry: SnapshotEntry
    /// "Connected · 12 providers" where it fits rather than "12 providers":
    /// the overview, which has no other line saying it is connected.
    var leadsWithConnected = false

    var body: some View {
        HStack(spacing: 10) {
            // the location's country color, as the in-app location list shows it
            LocationColorDot(location: entry.showsTunnelData ? entry.tunnel.location : nil)
            if let slowInternet = entry.slowInternet {
                // while the notice shows, the slow internet pill takes the
                // provider count's place (apple/DELAY.md §5.7). One element:
                // "Germany. Poor signal", with the numbers as its value
                VStack(alignment: .leading, spacing: 2) {
                    title
                    DashboardSlowInternetPill(pill: slowInternet)
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(
                    Text(locationTitle) + Text(verbatim: ". ")
                        + Text(DashboardSlowInternetPill.label(slowInternet.content.label))
                )
                .accessibilityValue(SlowInternetText.delaysValue(up: slowInternet.content.up, down: slowInternet.content.down))
            } else {
                VStack(alignment: .leading, spacing: 2) {
                    title
                    subtitle
                        .font(WidgetTheme.caption)
                        .foregroundStyle(WidgetTheme.textMuted)
                        .lineLimit(1)
                }
            }
            Spacer(minLength: 4)
            QuickConnectButton(entry: entry)
        }
    }

    private var title: some View {
        Text(locationTitle)
            .font(WidgetTheme.title)
            .foregroundStyle(WidgetTheme.text)
            .lineLimit(1)
            .widgetAccentable()
    }

    private var locationTitle: LocalizedStringKey {
        if !entry.isConfigured {
            return "Not signed in"
        }
        if !entry.isOn {
            return "Disconnected"
        }
        guard entry.showsTunnelData, let location = entry.tunnel.location else {
            return "Connected"
        }
        if location.bestAvailable {
            return "Best available provider"
        }
        return "\(location.name)"
    }

    @ViewBuilder
    private var subtitle: some View {
        if entry.showsTunnelData {
            if leadsWithConnected {
                ViewThatFits(in: .horizontal) {
                    Text("Connected") + Text(verbatim: " · ") + providerCount
                    providerCount
                }
            } else {
                providerCount
            }
        } else if entry.isConfigured {
            Text("URnetwork")
        } else {
            Text("Open URnetwork to set up")
        }
    }

    private var providerCount: Text {
        let count = entry.tunnel.providers.count
        if entry.tunnel.providing {
            return Text("\(count) providers · providing")
        }
        return Text("\(count) providers")
    }
}

/// The in-widget quick connect: the same intent as the Control Center
/// toggle, drawn as a bordered button carrying the connector mark. WidgetKit
/// flips a toggle optimistically before the timeline is re-rendered, and the
/// only toggle style it can archive is the button one (a switch renders as
/// the "unsupported view" marker), so the button's tint alone carries the
/// on/off state: the mark inside it is constant, while the header's mark and
/// title show the last rendered state until the reload. A device with no
/// tunnel configuration gets an "open the app" button instead, since only
/// the app can create the configuration.
struct QuickConnectButton: View {

    let entry: SnapshotEntry

    var body: some View {
        if entry.isConfigured {
            Toggle(
                isOn: entry.isOn,
                intent: ToggleTunnelIntent(value: !entry.isOn, source: TunnelIntentStore.sourceWidget)
            ) {
                Label {
                    Text(entry.isOn ? "Disconnect" : "Connect")
                } icon: {
                    Image(WidgetTheme.connectorSymbolFill)
                }
                .labelStyle(.iconOnly)
                .font(.system(size: 18))
                // white mark in both states; the capsule behind it is gray
                // when off and the tint (pink) when on
                .foregroundStyle(WidgetTheme.text)
            }
            .toggleStyle(.button)
            .tint(WidgetTheme.tint)
            .accessibilityLabel(entry.isOn ? Text("Disconnect") : Text("Connect"))
        } else {
            Button(intent: OpenURnetworkIntent()) {
                Text("Open")
                    .font(WidgetTheme.caption)
            }
            .buttonStyle(.bordered)
            .tint(WidgetTheme.tint)
        }
    }
}
