//
//  NetworkReliabilityView.swift
//  URnetwork
//
//  Created by Stuart Kuentzel on 8/26/25.
//

import SwiftUI
import URnetworkSdk
import Charts

struct NetworkReliabilityView: View {
    
    @EnvironmentObject var themeManager: ThemeManager
    
    var reliabilityWindow: SdkReliabilityWindow?
    
    let reliabilityWeights: [Double]
    let clientCounts: [Int]
//    let totalClientCounts: EnumeratedSequence<[Int]>
    let mean: Double
    let countryMultipliers: [SdkCountryMultiplier]
    let reliabilityAverage: EnumeratedSequence<[Double]>

    /// How the window's buckets draw (sdk ReliabilityChart): the stretches each
    /// series draws as one line, and the excused ones, a network-wide event
    /// that counts against no one, which draw as a gap under a band.
    let drawRuns: [Range<Int>]
    let excusedBands: [ClosedRange<Double>]
    let showExcusedLegend: Bool
    
    
    init(reliabilityWindow: SdkReliabilityWindow?) {
        
        mean = reliabilityWindow?.meanReliabilityWeight ?? 0
        
        if let reliabilityWeightsList = reliabilityWindow?.reliabilityWeights {
            
            /**
             * Populate average weights array
             */
            var averageWeightsArr: [Double] = []
            
            for _ in 0..<reliabilityWeightsList.len() {
                averageWeightsArr.append(mean)
            }
            
            reliabilityAverage = averageWeightsArr.enumerated()
            
            reliabilityWeights = floatListToArray(reliabilityWeightsList)
        } else {
            reliabilityAverage = [Double]().enumerated()
            reliabilityWeights = []
        }
        
        
        if let clientCountsList = reliabilityWindow?.clientCounts {
            clientCounts = intListToArray(clientCountsList)
        } else {
            clientCounts = []
        }

        let chart = SdkReliabilityChartOf(reliabilityWindow)
        drawRuns = reliabilityChartRanges(chart?.drawRuns)
        showExcusedLegend = chart?.showExcusedLegend ?? false
        // a band fills the gap in the lines, from the last drawn bucket before
        // it to the first after it, and spans at least 1/120 of the axis, so it
        // shows when the buckets are a fraction of a point apart
        let lastIndex = max((reliabilityWindow?.reliabilityWeights?.len() ?? 0) - 1, 0)
        let minimumBandSpan = Double(lastIndex) / 120
        excusedBands = reliabilityChartRanges(chart?.excusedRuns).map { run in
            let gapStart = Double(max(run.lowerBound - 1, 0))
            let gapEnd = Double(min(run.upperBound, lastIndex))
            let span = max(gapEnd - gapStart, minimumBandSpan)
            let start = min(max((gapStart + gapEnd - span) / 2, 0), max(Double(lastIndex) - span, 0))
            return start...(start + span)
        }
        
//        if let totalCountList = reliabilityWindow?.totalClientCounts {
//            totalClientCounts = intListToArray(totalCountList).enumerated()
//        } else {
//            totalClientCounts = [Int]().enumerated()
//        }
        
        if let countryMultipliers = reliabilityWindow?.countryMultipliers {
            
            let n = countryMultipliers.len()
            var arr: [SdkCountryMultiplier] = []
            
            for i in 0..<n {
                
                guard let cm = countryMultipliers.get(i) else { continue }
                
                if (cm.reliabilityMultiplier > 1.0) {
                    arr.append(cm)
                }
                
            }
            
            self.countryMultipliers = arr
            
            
        } else {
            self.countryMultipliers = []
        }
        
        self.reliabilityWindow = reliabilityWindow
        
    }
    
    // the legend's entries, in the reader's language
    private var weightsLabel: String { String(localized: "Reliability Weight") }
    private var clientsLabel: String { String(localized: "Clients") }
    private var averageLabel: String { String(localized: "Average Reliability") }
    private var excusedLabel: String { String(localized: "Network-wide event, not counted") }

    // the legend explains the band only while the chart has one
    private var legendLabels: [String] {
        var labels = [weightsLabel, clientsLabel, averageLabel]
        if showExcusedLegend {
            labels.append(excusedLabel)
        }
        return labels
    }

    private var legendColors: [Color] {
        var colors: [Color] = [.urPink.opacity(0.6), .urGreen, themeManager.currentTheme.textMutedColor]
        if showExcusedLegend {
            // the band: the hairline, subtle in both appearances
            colors.append(themeManager.currentTheme.borderBaseColor)
        }
        return colors
    }

    /// A series draws one line per draw run, so an excused bucket is a gap and
    /// never a point; a run of one bucket is a dot.
    @ChartContentBuilder
    private func seriesMarks<Value: Plottable>(_ values: [Value], yLabel: LocalizedStringKey, key: String, series: String) -> some ChartContent {
        ForEach(Array(drawRuns.enumerated()), id: \.offset) { runIndex, run in
            ForEach(Array(run.clamped(to: 0..<values.count)), id: \.self) { index in
                LineMark(
                    x: .value("", index),
                    y: .value(yLabel, values[index]),
                    series: .value("", "\(series) \(runIndex)")
                )
                .foregroundStyle(by: .value("key", key))
            }
        }
        ForEach(drawRuns.filter { $0.count == 1 && $0.lowerBound < values.count }, id: \.lowerBound) { run in
            PointMark(
                x: .value("", run.lowerBound),
                y: .value(yLabel, values[run.lowerBound])
            )
            .foregroundStyle(by: .value("key", key))
            .symbolSize(12)
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            
            HStack {
                UrLabel(text: "Average reliability")
                Spacer()
            }
            
            HStack {
                Text(reliabilityWindow == nil ? "-" : String(format: "%.2f", mean))
                    .font(themeManager.currentTheme.titleCondensedFont)
                    .foregroundColor(themeManager.currentTheme.textColor)

                Spacer()
            }
            
            Chart {
                
                // each excused stretch: a band behind the lines
                ForEach(Array(excusedBands.enumerated()), id: \.offset) { _, band in
                    RectangleMark(
                        xStart: .value("", band.lowerBound),
                        xEnd: .value("", band.upperBound)
                    )
                    .foregroundStyle(by: .value("key", excusedLabel))
                }

                ForEach(Array(reliabilityAverage), id: \.self.offset) { index, avg in
                    LineMark(
                        x: .value("", index),
                        y: .value("Average Reliability", avg),
                        series: .value("", "average")
                    )
                    .foregroundStyle(by: .value("key", averageLabel))
                    .lineStyle(StrokeStyle(lineWidth: 2, dash: [5, 3])) // Dashed line
                }
                
                seriesMarks(clientCounts, yLabel: "Clients", key: clientsLabel, series: "clients")

                seriesMarks(reliabilityWeights, yLabel: "Reliability Weight", key: weightsLabel, series: "weights")

            }
            .chartXAxis(.hidden)
            .chartForegroundStyleScale(
                domain: legendLabels,
                range: legendColors
            )
            
            if countryMultipliers.count > 0 {
                
                Spacer().frame(height: 12)
             
                Divider()
                
                Spacer().frame(height: 12)
                
                CountryMultiplierList(countryMultipliers: countryMultipliers)
                
            }
            
        }
        .padding(.bottom)
    }
}

/// The runs of a reliability chart (sdk ReliabilityChartRunList) as ranges of
/// bucket indexes.
private func reliabilityChartRanges(_ runs: SdkReliabilityChartRunList?) -> [Range<Int>] {
    guard let runs else {
        return []
    }
    var ranges: [Range<Int>] = []
    for i in 0..<runs.len() {
        if let run = runs.get(i), run.startIndex < run.endIndex {
            ranges.append(run.startIndex..<run.endIndex)
        }
    }
    return ranges
}

struct CountryMultiplierList: View {
    
    @EnvironmentObject var themeManager: ThemeManager
    
    var countryMultipliers: [SdkCountryMultiplier]
    
    let highlightThreshold = 2.0
    
    var body: some View {
        VStack() {
            
            HStack {
                Text("Country multipliers")
                    .font(themeManager.currentTheme.toolbarTitleFont)
                Spacer()
            }
            
            Spacer().frame(height: 12)
            
            HStack {
                UrLabel(text: "Country")
                Spacer()
                UrLabel(text: "Multiplier")
            }
            
            ForEach(countryMultipliers, id: \.countryLocationId) { countryMultiplier in
                
                Spacer().frame(height: 4)
                
                HStack {
                    Text(countryMultiplier.country)
                        .font(themeManager.currentTheme.bodyFont)
                        .foregroundColor(countryMultiplier.reliabilityMultiplier >= highlightThreshold ? .urGreen : themeManager.currentTheme.textColor)
                    
                    Spacer()
                    
                    Text(String(format: "x%.2f", countryMultiplier.reliabilityMultiplier))
                        .font(themeManager.currentTheme.bodyFont)
                        .foregroundColor(countryMultiplier.reliabilityMultiplier >= highlightThreshold ? .urGreen : themeManager.currentTheme.textColor)
                }
                
            }
            
        }
    }
}

#Preview {
    NetworkReliabilityView(
        reliabilityWindow: SdkReliabilityWindow()
    )
}
