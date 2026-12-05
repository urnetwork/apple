//
//  TransferChartPoints.swift
//  URnetwork
//

import Foundation

/**
 * What a transfer chart draws: its points, oldest first, against a right edge
 * at `clock` (unix seconds).
 */
struct TransferChartPoints<Sample> {
    let clock: TimeInterval
    let points: [(time: TimeInterval, sample: Sample)]
}

// the shortest step of the zeros that fill the window, whatever the samples'
// cadence, so the zeros are at most the window over this many
private let transferChartMinimumStep: TimeInterval = 0.2

// the step of the zeros before a single sample, which has no cadence
private let transferChartSingleSampleStep: TimeInterval = 1

/**
 * The points a transfer chart draws for its samples (unix seconds, oldest
 * first): the newest eased in from the one before it over
 * `transitionDuration`, so the right edge of the curve glides rather than hops
 * on each update; a flat run of `zero` at the samples' cadence back to the
 * window start on the left (the not-yet-filled region); and a hold of the
 * newest value out to the right edge. The zeros are laid at the cadence rather
 * than as one far-left point, so the points feeding the spline stay evenly
 * spaced: a lone sample after one giant gap back to the window start makes the
 * curve loop on itself.
 *
 * The right edge is `now`, the chart's timeline date, or the newest sample's
 * time when that date is behind it. The chart pauses its timeline while
 * nothing moves, so the date it draws with need not follow the samples, and a
 * change of the device's clock moves the samples' times away from it too.
 * Drawn back from a clock that is never behind the samples,
 * the zeros stay inside the window: one at its start and at most `window` /
 * 0.2 s more, whatever the gap. Before, the zeros reached back from the first
 * sample to a window start taken from `now`, one per step of the gap, so a
 * day's gap built 86,400 points in a draw. The Android chart, which fills its
 * window the same way, ran out of memory in that loop (Play Android vitals,
 * 1105365180) and stopped responding in it and in the draw of its points.
 */
func transferChartPoints<Sample>(
    samples: [(time: TimeInterval, sample: Sample)],
    now: TimeInterval,
    window: TimeInterval,
    transitionDuration: TimeInterval,
    zero: Sample,
    lerp: (Sample, Sample, Double) -> Sample
) -> TransferChartPoints<Sample> {
    guard let newestTime = samples.map({ $0.time }).max() else {
        return TransferChartPoints(clock: now, points: [])
    }
    let clock = max(now, newestTime)

    var entries = samples
    let lastIndex = entries.count - 1
    let lastTime = entries[lastIndex].time
    let previous = 2 <= entries.count ? entries[lastIndex - 1].sample : zero
    let progress = min(max((clock - lastTime) / transitionDuration, 0), 1)
    // ease out cubic
    let eased = 1 - pow(1 - progress, 3)
    entries[lastIndex] = (time: lastTime, sample: lerp(previous, entries[lastIndex].sample, eased))
    let first = entries[0]
    let last = entries[lastIndex]

    var points = entries
    let windowStart = clock - window
    if windowStart < first.time {
        let step = 2 <= entries.count
            ? max(transferChartMinimumStep, entries[1].time - first.time)
            : transferChartSingleSampleStep
        // walk back from just before the first sample to the window start, one
        // step at a time, so the ramp in from zero is uniform
        var rampTimes: [TimeInterval] = []
        var t = first.time - step
        while windowStart < t {
            rampTimes.append(t)
            t -= step
        }
        // anchor the baseline exactly at the window start so it reaches the
        // left edge
        rampTimes.append(windowStart)
        points.insert(contentsOf: rampTimes.reversed().map { (time: $0, sample: zero) }, at: 0)
    }
    if last.time < clock {
        points.append((time: clock, sample: last.sample))
    }
    return TransferChartPoints(clock: clock, points: points)
}
