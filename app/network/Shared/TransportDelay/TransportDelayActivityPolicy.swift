//
//  TransportDelayActivityPolicy.swift
//  URnetwork
//
//  When the slow internet Live Activity starts, updates and ends
//  (apple/DELAY.md §5.5), as a pure value: whoever drives the activity feeds
//  it the device's readings, the tunnel and the clock, and performs the
//  action it returns. TransportDelayActivityPolicyTests pins it.
//
//  A notification surface must not flap, so it dwells: it appears only once
//  the level has been above 0 for 30 s of the last 60 s, then stays at
//  least 60 s, and a 3 s recovered state precedes its end. It says slow or
//  fallback by what most of the slow time in those 60 s was, not by the last
//  reading. The in-app pill follows the sdk's level directly and does not use
//  this; the dashboard widget's pill shows its content (§5.7). The notify
//  toggle gates only the notification (TransportDelayNotice), like the
//  Windows and Linux trays' balloon (§3).
//
//  A slow episode is over once the level has been normal for 60 s. An
//  activity that ends and appears again before that is in the same episode:
//  it resumes, and the notification does not alert again.
//
//  Nothing is measured while the phone sleeps, so that time counts as normal
//  (connect/DELAY.md D4). The driver says how long it was (TransportDelaySleep).
//
//  Compiled into the app, the packet tunnel extension and the widget
//  extension (for TransportDelaySharedState.swift).
//

import Foundation

struct TransportDelayActivityPolicy {
    typealias ContentState = TransportDelayAttributes.ContentState

    /// The window the dwell is measured over.
    static let dwellWindow: TimeInterval = 60
    /// Slow time within the window before the activity appears.
    static let dwellRequired: TimeInterval = 30
    /// Once up, the activity stays at least this long.
    static let minimumShown: TimeInterval = 60
    /// The recovered state shows this long, then the activity ends at once.
    static let recoveredHold: TimeInterval = 3
    /// An episode is over once the level has been normal this long: a whole
    /// window without a slow reading.
    static let quietTime: TimeInterval = dwellWindow
    /// The numbers refresh at most this often, and at least this often while
    /// the activity is up, which keeps it from going stale.
    static let refreshInterval: TimeInterval = 30
    /// Each start and update is stale this long after it, so a driver that
    /// stops (the extension killed) leaves the numbers muted.
    static let staleInterval: TimeInterval = 60
    /// The system ends an activity after eight hours.
    static let maximumDuration: TimeInterval = 8 * 60 * 60
    /// The soonest a dwell is checked again.
    static let minimumRecheck: TimeInterval = 1

    enum Phase: Equatable {
        /// No activity.
        case hidden
        /// Up since the date.
        case shown(since: Date)
        /// The recovered state, since the date.
        case recovered(since: Date)
    }

    enum Event: Equatable {
        /// The device's transport delay.
        case reading(TransportDelayReading)
        /// The tunnel is connected.
        case enabled(Bool)
        /// Time passed (the driver's deadline, `nextDeadline`).
        case tick
        /// The phone slept this long since the last step.
        case slept(TimeInterval)
        /// The activity went away without an end from here: the user
        /// dismissed it, or the system ended it (its eight hours).
        case gone(dismissedByUser: Bool)
    }

    enum Action: Equatable {
        /// Appears, in a new episode.
        case start(ContentState)
        /// Appears again, in the same episode.
        case resume(ContentState)
        case update(ContentState)
        /// With the dismissal policy immediate: the recovered state has
        /// already shown.
        case end
    }

    private(set) var phase: Phase = .hidden
    /// What the activity shows, nil while hidden.
    private(set) var content: ContentState? = nil
    private(set) var reading: TransportDelayReading = .normal
    private(set) var enabled = false
    /// An episode is open: from a start until nothing shows and the level has
    /// been normal for the quiet time.
    private(set) var episodeOpen = false
    /// The user dismissed the activity: it stays away until the episode is
    /// over.
    private(set) var suppressed = false
    /// The last start or update.
    private(set) var updatedAt: Date? = nil

    /// The slow spans that ended within the window, oldest first. Each was on
    /// the fallback connection from start to end, or not at all.
    private var slowSpans: [(start: Date, end: Date, fallback: Bool)] = []
    /// The start of the slow span still open, which is on the fallback when
    /// `reading` is.
    private var slowSince: Date? = nil
    /// When the level returned to normal, nil while it is slow.
    private var normalSince: Date? = nil

    /// Applies `event` at `now`, and returns what to do to the activity.
    mutating func step(_ event: Event, now: Date) -> Action? {
        // first, with the level as it has been until now
        endEpisodeIfQuiet(now: now)
        switch event {
        case .reading(let next):
            apply(next, now: now)
        case .enabled(let next):
            if next && !enabled {
                // connected again: an episode from before, and a dismissal in
                // it, do not hold
                endEpisode()
            }
            enabled = next
        case .tick:
            break
        case .slept(let duration):
            // normal while it slept, and from now on as it was before, until
            // the next reading
            let held = reading
            apply(.normal, now: now.addingTimeInterval(-duration))
            endEpisodeIfQuiet(now: now)
            apply(held, now: now)
        case .gone(let dismissedByUser):
            if phase != .hidden {
                hide()
                if dismissedByUser {
                    suppressed = true
                }
            }
        }
        return evaluate(now: now)
    }

    /// When to step again with `.tick` (or a fresh reading), nil when only a
    /// new event changes anything.
    func nextDeadline(now: Date) -> Date? {
        guard enabled else {
            return nil
        }
        switch phase {
        case .hidden:
            guard !suppressed, 0 < reading.level else {
                return nil
            }
            // the window gains at most the time that passes, so the dwell
            // cannot complete sooner than the slow time it lacks
            let missing = Self.dwellRequired - slowDuration(now: now)
            return now.addingTimeInterval(max(Self.minimumRecheck, missing))
        case .shown(let since):
            let refresh = (updatedAt ?? now).addingTimeInterval(Self.refreshInterval)
            if 0 < reading.level {
                return refresh
            }
            return min(refresh, since.addingTimeInterval(Self.minimumShown))
        case .recovered(let since):
            return since.addingTimeInterval(Self.recoveredHold)
        }
    }

    /// The stale date for a start or update made at `now`.
    static func staleDate(now: Date) -> Date {
        now.addingTimeInterval(staleInterval)
    }

    /// How long the activity has been up, nil while hidden.
    func shownDuration(now: Date) -> TimeInterval? {
        switch phase {
        case .shown(let since):
            return now.timeIntervalSince(since)
        case .hidden, .recovered:
            return nil
        }
    }

    /// The slow time within the window that ends at `now`.
    func slowDuration(now: Date) -> TimeInterval {
        slowDuration(now: now, fallback: false) + slowDuration(now: now, fallback: true)
    }

    /// The part of it that was on the fallback connection (`true`), or that
    /// was not (`false`).
    func slowDuration(now: Date, fallback: Bool) -> TimeInterval {
        let windowStart = now.addingTimeInterval(-Self.dwellWindow)
        var duration: TimeInterval = 0
        for span in slowSpans where span.fallback == fallback {
            let start = max(span.start, windowStart)
            if start < span.end {
                duration += span.end.timeIntervalSince(start)
            }
        }
        if let slowSince, reading.fallback == fallback {
            let start = max(slowSince, windowStart)
            if start < now {
                duration += now.timeIntervalSince(start)
            }
        }
        return duration
    }

    /// Whether to say fallback rather than slow at `now`: most of the slow
    /// time in the window was on the fallback connection. A few readings of
    /// the other kind do not change it. With equal times the last reading
    /// decides.
    func saysFallback(now: Date) -> Bool {
        let fallback = slowDuration(now: now, fallback: true)
        let other = slowDuration(now: now, fallback: false)
        return fallback == other ? reading.fallback : other < fallback
    }

    /// What shows for the slow reading at `now`: its level and its numbers,
    /// and slow or fallback by the whole window.
    private func slowContent(previousLevel: Int, now: Date) -> ContentState {
        var next = ContentState(reading: reading, previousLevel: previousLevel)
        next.fallback = saysFallback(now: now)
        return next
    }

    private mutating func apply(_ next: TransportDelayReading, now: Date) {
        // with no network there is no connection to call slow: the slow time
        // before it does not count once the network is back
        if next.noNetwork {
            slowSpans = []
            slowSince = nil
            normalSince = normalSince ?? now
            reading = next
            return
        }
        let isSlow = 0 < next.level
        // a slow span ends when the level returns to normal, or when the
        // reading moves to or from the fallback
        if let since = slowSince, !isSlow || next.fallback != reading.fallback {
            slowSpans.append((start: since, end: now, fallback: reading.fallback))
            slowSince = nil
        }
        if isSlow {
            slowSince = slowSince ?? now
            normalSince = nil
        } else {
            normalSince = normalSince ?? now
        }
        reading = next
    }

    /// The episode ends once nothing shows and the level has been normal for
    /// the quiet time.
    private mutating func endEpisodeIfQuiet(now: Date) {
        guard phase == .hidden, let normalSince, Self.quietTime <= now.timeIntervalSince(normalSince) else {
            return
        }
        endEpisode()
    }

    private mutating func endEpisode() {
        episodeOpen = false
        suppressed = false
    }

    private mutating func evaluate(now: Date) -> Action? {
        prune(now: now)
        // no tunnel, or no network: the activity ends at once, with no
        // recovered state
        guard enabled, !reading.noNetwork else {
            if phase != .hidden {
                hide()
                return .end
            }
            return nil
        }
        switch phase {
        case .hidden:
            guard !suppressed, 0 < reading.level, Self.dwellRequired <= slowDuration(now: now) else {
                return nil
            }
            let next = slowContent(previousLevel: 0, now: now)
            let resumes = episodeOpen
            episodeOpen = true
            phase = .shown(since: now)
            content = next
            updatedAt = now
            return resumes ? .resume(next) : .start(next)

        case .shown(let since):
            let shown = content ?? slowContent(previousLevel: 0, now: now)
            if 0 < reading.level {
                // a change of level fades the squares that change; a refresh
                // moves only the numbers
                let next = slowContent(previousLevel: shown.level, now: now)
                let changed = next.level != shown.level || next.fallback != shown.fallback
                guard changed || refreshDue(now: now) else {
                    return nil
                }
                content = next
                updatedAt = now
                return .update(next)
            }
            // back to normal: the activity waits out its minimum showing the
            // last slow content, then shows the recovered state
            if Self.minimumShown <= now.timeIntervalSince(since) {
                let next = shown.recoveredState
                phase = .recovered(since: now)
                content = next
                updatedAt = now
                return .update(next)
            }
            guard refreshDue(now: now) else {
                return nil
            }
            let next = shown.settled
            content = next
            updatedAt = now
            return .update(next)

        case .recovered(let since):
            if 0 < reading.level {
                // slow again before the end: the same activity carries on, and
                // stays its minimum again
                let next = slowContent(previousLevel: 0, now: now)
                phase = .shown(since: now)
                content = next
                updatedAt = now
                return .update(next)
            }
            guard Self.recoveredHold <= now.timeIntervalSince(since) else {
                return nil
            }
            hide()
            // the next activity dwells on slow time after this one
            slowSpans = []
            return .end
        }
    }

    private func refreshDue(now: Date) -> Bool {
        guard let updatedAt else {
            return true
        }
        return Self.refreshInterval <= now.timeIntervalSince(updatedAt)
    }

    private mutating func hide() {
        phase = .hidden
        content = nil
        updatedAt = nil
    }

    private mutating func prune(now: Date) {
        let windowStart = now.addingTimeInterval(-Self.dwellWindow)
        slowSpans.removeAll { $0.end <= windowStart }
    }
}

/// How long the phone slept between steps. Two system clocks tell it: one
/// keeps counting while the phone sleeps, the other stops. What the first gains
/// on the second is sleep. It is right at the first step after the phone wakes,
/// while iOS's sleep and wake calls to the extension can come after the first
/// reading. Setting the phone's time does not look like sleep.
struct TransportDelaySleep {

    /// A shorter sleep waits for the next time: the two clocks are read one
    /// after the other, a moment apart.
    static let minimum: Duration = .seconds(1)

    private let counting = ContinuousClock.now
    private let stopping = SuspendingClock.now
    /// The sleep returned so far.
    private var taken: Duration = .zero

    /// The sleep not returned yet, nil for less than the minimum.
    mutating func take() -> TimeInterval? {
        take(total: (ContinuousClock.now - counting) - (SuspendingClock.now - stopping))
    }

    /// The same, with `total` all the sleep so far.
    mutating func take(total: Duration) -> TimeInterval? {
        let slept = total - taken
        guard Self.minimum <= slept else {
            return nil
        }
        taken = total
        return slept / .seconds(1)
    }
}

/// The slow internet notification over the policy's episodes (apple/DELAY.md
/// §3, §5.5). Only an episode's first post alerts. When it then says something
/// else (slow, fallback, recovered), or comes back after its end, it updates
/// without alerting. A change of level or a refresh of the numbers posts
/// nothing.
///
/// "Notify me when my internet is slow" gates only the notification: the
/// dwell, and the dashboard widget's pill with it, run whatever it says. An
/// episode's notification moment is its start, spent whether or not the toggle
/// posts it, as the Windows balloon's is, so the toggle turned on mid-episode
/// posts nothing until the next one; turned off, it withdraws what is posted.
struct TransportDelayNotice {

    /// What the notification says.
    enum Kind: Equatable {
        case slow(fallback: Bool)
        case recovered

        init(_ content: TransportDelayAttributes.ContentState) {
            self = content.recovered ? .recovered : .slow(fallback: content.fallback)
        }

        var logName: String {
            switch self {
            case .slow(let fallback):
                return fallback ? "slow fallback" : "slow"
            case .recovered:
                return "recovered"
            }
        }
    }

    enum Change: Equatable {
        /// Posts the notification, which alerts: an episode's first post.
        case post(Kind)
        /// Posts it without alerting, in place of the one posted if any: every
        /// later post of the episode.
        case update(Kind)
        case withdraw
    }

    /// What the posted notification says, nil while none is posted.
    private(set) var posted: Kind? = nil
    /// The episode posts nothing more: the toggle was off at its start, or was
    /// turned off since.
    private var silenced = false

    /// What the notification does for the policy's `action`, with the toggle
    /// as it reads now.
    mutating func step(_ action: TransportDelayActivityPolicy.Action, enabled: Bool) -> Change? {
        switch action {
        case .start(let content):
            // the episode's moment: a toggle that is off spends it unposted
            silenced = !enabled
            guard enabled else {
                return withdraw()
            }
            let kind = Kind(content)
            posted = kind
            return .post(kind)
        case .resume(let content), .update(let content):
            return enabled ? update(Kind(content)) : setting(enabled: false)
        case .end:
            return withdraw()
        }
    }

    /// The toggle read again with no action from the policy: turned off, the
    /// notification goes, and the episode posts nothing more.
    mutating func setting(enabled: Bool) -> Change? {
        guard !enabled else {
            return nil
        }
        silenced = true
        return withdraw()
    }

    private mutating func update(_ kind: Kind) -> Change? {
        guard !silenced, kind != posted else {
            return nil
        }
        posted = kind
        return .update(kind)
    }

    private mutating func withdraw() -> Change? {
        guard posted != nil else {
            return nil
        }
        posted = nil
        return .withdraw
    }
}
