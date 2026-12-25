//
//  GoAppWords.swift
//  URnetwork
//
//  What the pages of Go apps say (DESIGN-UI T13, T73 to T77). The sdk gives
//  ids, and the words are the store's. A name, an address, a message or a line
//  of a log is someone else's: it is shown as it is, and never as a link.
//

import Foundation
import URnetworkSdk

enum GoAppWords {
    // MARK: a read

    /// `none` is what the page says where there is no such Go app. What no
    /// core has yet, it says is not available yet.
    static func read(_ shown: KitShown, none: String, failed: String) -> KitReadWords {
        .page(
            empty: none, failed: failed,
            unavailable: shown.errorId == SdkSidecarViewNotBuilt ? sidecarText("not_available_yet") : none
        )
    }

    // MARK: how it goes

    static func state(_ stateId: String) -> String {
        switch stateId {
        case SdkSidecarGoAppStateNotRun: return sidecarText("go_app_state_not_run")
        case SdkSidecarGoAppStateRunning: return sidecarText("go_app_state_running")
        case SdkSidecarGoAppStateWaiting: return sidecarText("go_app_state_waiting")
        case SdkSidecarGoAppStateStopped: return sidecarText("go_app_state_stopped")
        case SdkSidecarGoAppStateFinished: return sidecarText("go_app_state_finished")
        case SdkSidecarGoAppStateFailed: return sidecarText("go_app_state_failed")
        default: return sidecarText("go_app_state_not_built")
        }
    }

    /// On one device, which waits for the device and not for the person.
    static func state(_ run: GoAppScreen.Run) -> String {
        run.stateId == SdkSidecarGoAppStateWaiting ? sidecarText("go_app_state_starting") : state(run.stateId)
    }

    /// `isAway`: a device that is off said it, so it is an old state.
    static func dot(_ stateId: String, isAway: Bool) -> KitDot {
        guard !isAway else { return .offline }
        switch stateId {
        case SdkSidecarGoAppStateRunning: return .good
        case SdkSidecarGoAppStateWaiting: return .waiting
        case SdkSidecarGoAppStateFailed: return .failed
        default: return .idle
        }
    }

    // MARK: the list

    static func group(_ groupId: String) -> String {
        switch groupId {
        case SdkSidecarGoAppGroupNeedsYou: return sidecarText("programs_group_needs_you")
        case SdkSidecarGoAppGroupRunning: return sidecarText("go_app_state_running")
        default: return sidecarText("programs_group_not_running")
        }
    }

    static func row(_ row: GoAppsScreen.Row) -> String? {
        let devices = (row.isOnThisDevice ? [sidecarText("bot_run_this_device")] : []) + row.deviceNames.map(sidecarName)
        return KitRules.facts([
            devices.isEmpty ? nil : names(devices),
            row.host.isEmpty ? nil : sidecarAddress(row.host),
            // the others are on its page
            row.moreHostCount == 0 ? nil : "+" + row.moreHostCount.formatted(),
            row.isBuilding ? sidecarText("go_app_building") : nil,
            seen(row.seenAt),
            row.agentName.isEmpty ? nil : sidecarText("go_app_built_by", sidecarName(row.agentName)),
            row.hasHole ? sidecarText("go_app_hole") : nil,
        ])
    }

    static func end(_ row: GoAppsScreen.Row) -> KitEnd {
        if row.stateId == SdkSidecarGoAppStateWaiting {
            return .chip(state(row.stateId), .caution)
        }
        if row.isIdle {
            return .chip(sidecarText("go_app_still_needed"), .caution)
        }
        return .status(dot(row.stateId, isAway: row.seenAt != nil), state(row.stateId))
    }

    /// The two ways a made one can't have its name, which its field says.
    static func badName(_ make: GoAppsScreen.Make) -> String? {
        switch make.errorId {
        case SdkSidecarGoAppErrorName: return sidecarText("go_app_new_name")
        case SdkSidecarGoAppErrorExists: return sidecarText("go_app_new_exists")
        default: return nil
        }
    }

    /// Why it wasn't made, for another reason than its name.
    static func notMade(_ make: GoAppsScreen.Make) -> String? {
        switch make.errorId {
        case "", SdkSidecarGoAppErrorName, SdkSidecarGoAppErrorExists: return nil
        case SdkSidecarGoAppErrorFull: return sidecarText("go_app_new_full")
        case SdkSidecarGoAppErrorTeamNotReady: return sidecarText("go_app_new_team")
        case SdkSidecarStaleOffline: return sidecarText("go_app_new_offline")
        case SdkSidecarViewNotBuilt: return sidecarText("not_available_yet")
        default: return failed(make.errorText)
        }
    }

    // MARK: names and times

    static func names(_ names: [String]) -> String { names.formatted(.list(type: .and)) }

    static func device(_ run: GoAppScreen.Run) -> String {
        run.isHere || run.deviceName.isEmpty ? sidecarText("bot_run_this_device") : run.deviceName
    }

    /// Why it is slow there.
    static func slow(_ run: GoAppScreen.Run) -> String {
        run.isHere || run.deviceName.isEmpty
            ? sidecarText("go_app_slow_here") : sidecarText("go_app_slow", sidecarName(run.deviceName))
    }

    /// "As of 3 hr. ago", nil for a device that is on.
    static func seen(_ at: Date?) -> String? { at.map { sidecarText("go_app_last_seen", sidecarWhen($0)) } }

    static func until(_ at: Date?) -> String? { at.map { sidecarText("go_app_until", BotProgramWords.time($0)) } }

    /// A newer one keeps its id: nothing may hide who can open an address.
    static func audience(_ id: String) -> String { BridgeSignInWords.audience(id) ?? id }

    static func money(_ nanoUsd: Int64) -> String { KitMoney.text(nanoUsd: nanoUsd, form: .balance) }

    // MARK: what it may do

    /// As a sentence. One that this app doesn't know is named all the same.
    static func area(_ area: GoAppScreen.Area) -> String {
        switch area.id {
        case SdkSidecarGoAppAreaTls: return sidecarText("go_app_area_tls")
        case SdkSidecarGoAppAreaEvs: return sidecarText("go_app_area_evs")
        case SdkSidecarGoAppAreaMail: return sidecarText("go_app_area_mail")
        case SdkSidecarGoAppAreaCalendars: return sidecarText("go_app_area_calendars")
        case SdkSidecarGoAppAreaSearch: return sidecarText("go_app_area_search")
        case SdkSidecarGoAppAreaFetch: return sidecarText("go_app_area_fetch")
        case SdkSidecarGoAppAreaRecord: return sidecarText("go_app_area_record")
        case SdkSidecarGoAppAreaDns: return sidecarText("go_app_area_dns")
        case SdkSidecarGoAppAreaAgents: return sidecarText("go_app_area_agents")
        case SdkSidecarGoAppAreaEnclaves: return sidecarText("go_app_area_enclaves")
        case SdkSidecarGoAppAreaModels: return sidecarText("go_app_area_models")
        case SdkSidecarGoAppAreaDial: return sidecarText("go_app_area_dial")
        default: break
        }
        switch networkArea(area) {
        case .internet: return sidecarText("go_app_area_internet")
        case .listen: return sidecarText("go_app_area_listen")
        case .net: return sidecarText("go_app_area_net")
        case .dial, nil:
            return sidecarText("go_app_area_other", sidecarName(area.name.isEmpty ? area.id : area.name))
        }
    }

    /// What a Go app connects with. The sdk has a name of its own for the
    /// network's devices alone, and gives the others by the core's.
    private enum NetworkArea: String {
        /// a host of the internet
        case internet
        /// a name of the network, to connect to
        case dial
        /// a name of the network, that others connect to
        case listen
        /// both directions, of a file's own list
        case net
    }

    private static func networkArea(_ area: GoAppScreen.Area) -> NetworkArea? {
        if area.id == SdkSidecarGoAppAreaDial { return .dial }
        return area.id == SdkSidecarGoAppAreaOther ? NetworkArea(rawValue: area.name) : nil
    }

    /// An answer, and what was answered. One that this app doesn't know keeps
    /// its own name: it is never taken for a no.
    static func access(_ accessId: String) -> String {
        switch accessId {
        case SdkSidecarGoAppAccessReadWrite: return sidecarText("go_app_read_and_write")
        case SdkSidecarGoAppAccessRead: return sidecarText("calendar_links_read_only")
        case SdkSidecarGoAppAccessAllow: return String(localized: "Allow")
        case SdkSidecarGoAppAccessDeny: return sidecarText("go_app_dont_allow")
        default: return accessId
        }
    }

    /// What a permission is for.
    static func title(_ permission: GoAppScreen.Permission) -> String {
        permission.thing.isEmpty ? area(permission.area) : permission.thing
    }

    /// A sentence as one fact of several, without its full stop.
    static func asFact(_ sentence: String) -> String {
        guard let last = sentence.last, ".。।".contains(last) else { return sentence }
        return String(sentence.dropLast())
    }

    /// What it lets the Go app do with that, where, and until when.
    static func allows(_ permission: GoAppScreen.Permission) -> String? {
        let what: String?
        if [SdkSidecarGoAppAccessReadWrite, SdkSidecarGoAppAccessRead].contains(permission.accessId) {
            what = access(permission.accessId)
        } else {
            what = permission.thing.isEmpty ? nil : asFact(area(permission.area))
        }
        return KitRules.facts([what, permission.deviceName, until(permission.expiresAt)])
    }

    /// Asked before a permission is withdrawn, which can stop the Go app.
    static func withdraw(
        _ permission: GoAppScreen.Permission, from screen: GoAppScreen, run: @escaping () -> Void
    ) -> KitConfirmation {
        let name = sidecarName(screen.name)
        return KitConfirmation(
            title: sidecarText("go_app_withdraw_title"),
            message: [
                KitRules.facts([asFact(title(permission)), allows(permission)]),
                screen.doesWithdrawStop
                    ? sidecarText("go_app_withdraw_stops", name) : sidecarText("go_app_withdraw_body", name),
            ].compactMap { $0 }.joined(separator: "\n\n"),
            action: KitAction(label: sidecarText("attached_withdraw"), isDanger: true, run: run)
        )
    }

    // MARK: what it asks

    static func asks(_ name: String, _ question: GoAppScreen.Question) -> String {
        let (app, thing) = (sidecarName(name), sidecarName(question.thing))
        if question.isPublish {
            return sidecarText("go_app_publish_title", sidecarAddress(question.host))
        }
        switch question.area.id {
        case SdkSidecarGoAppAreaEvs:
            return question.accessIds.contains(SdkSidecarGoAppAccessReadWrite)
                ? sidecarText("go_app_ask_folder_write", app, thing) : sidecarText("go_app_ask_folder_read", app, thing)
        case SdkSidecarGoAppAreaMail: return sidecarText("go_app_ask_mail", app, thing)
        default: break
        }
        switch networkArea(question.area) {
        case .internet, .dial: return sidecarText("go_app_ask_connect", app, thing)
        case .listen: return sidecarText("go_app_ask_listen", app, thing)
        case .net, nil: return sidecarText("go_app_ask_thing", app, thing)
        }
    }

    /// Where it asks, what the thing is where the question doesn't say it, and
    /// what stands between the person and an answer.
    static func about(_ question: GoAppScreen.Question) -> String? {
        let device = question.deviceName.isEmpty ? sidecarText("bot_run_this_device") : sidecarName(question.deviceName)
        let isSaid = question.isPublish || [SdkSidecarGoAppAreaEvs, SdkSidecarGoAppAreaMail].contains(question.area.id)
        let lines = [
            question.deviceName.isEmpty ? nil : sidecarText("go_app_asks_on", device),
            isSaid ? nil : area(question.area),
            question.approvalId.isEmpty ? nil : sidecarText("go_app_publish_left"),
            question.canAnswer || !question.approvalId.isEmpty ? nil : sidecarText("go_app_asks_offline", device),
        ].compactMap { $0 }
        return lines.isEmpty ? nil : lines.joined(separator: "\n")
    }

    // MARK: a build

    static func phase(_ build: GoAppScreen.Build) -> String? {
        switch build.phaseId {
        case "": return nil
        case SdkSidecarGoAppPhaseTools: return sidecarText("go_app_tools")
        case SdkSidecarGoAppPhaseModules:
            return build.totalCount == 0
                ? sidecarText("go_app_fetching_some") : sidecarText("go_app_fetching", Int(build.totalCount))
        default: return sidecarText("go_app_compiling")
        }
    }

    /// Why nothing can be built on this device, in the place of Build; nil
    /// where it can. A reason that this build doesn't know says that, too.
    static func cannotBuild(_ screen: GoAppScreen) -> String? {
        switch screen.build.cannotBuildId {
        case "": return nil
        case SdkSidecarGoAppCannotBuildEngine: return sidecarText("go_app_cannot_build_engine")
        default: return sidecarText("go_app_cannot_build_tools")
        }
    }

    static func build(_ file: GoAppScreen.File?) -> String {
        guard let file else { return sidecarText("go_app_build") }
        // nothing of the source changed: only its Go is older than this app's
        return !file.isSourceMoved && (file.hasHole || file.isOlderGo)
            ? sidecarText("go_app_rebuild") : sidecarText("go_app_build_again")
    }

    static func errors(_ count: Int) -> String {
        sidecarText("bot_sessions_group_count", sidecarText("go_app_errors"), count)
    }

    /// How its source stands, on its page: "Errors (3)", or why the last build
    /// ended.
    static func source(_ screen: GoAppScreen) -> String? {
        if screen.build.isOut {
            // the page says what it does now
            return nil
        }
        if 0 < screen.faults.count {
            return errors(screen.faults.count)
        }
        if screen.build.hasFailed {
            return sidecarText("go_app_build_failed")
        }
        return screen.file?.isSourceMoved == true ? sidecarText("go_app_source_moved") : nil
    }

    /// The errors of no file have a name too.
    static func file(_ path: String) -> String {
        path.isEmpty ? sidecarText("go_app_errors_no_file") : sidecarAddress(path)
    }

    /// Asked before modules are added. The core adds one for each package that
    /// has none, whichever error was pressed, so each is named.
    static func addModules(_ screen: GoAppScreen, run: @escaping () -> Void) -> KitConfirmation {
        let packages = screen.build.missingImports.map(sidecarAddress)
        return KitConfirmation(
            title: sidecarText("go_app_add_module"),
            message: packages.count == 1
                ? sidecarText("go_app_add_module_body", packages[0])
                : sidecarText("go_app_add_modules_body", packages.joined(separator: ", ")),
            action: KitAction(label: sidecarText("go_app_add_module"), run: run)
        )
    }

    /// "main.go:14", nil for an error of no file.
    static func place(_ fault: GoAppScreen.Fault) -> String? {
        guard !fault.path.isEmpty else { return nil }
        return sidecarAddress(fault.line == 0 ? fault.path : "\(fault.path):\(fault.line)")
    }

    /// "Changed · +12 · −3".
    static func changed(_ change: GoAppScreen.Change) -> String? {
        let kind: String
        switch change.kindId {
        case SdkSidecarGoAppChangeAdded: kind = sidecarText("programs_diff_added")
        case SdkSidecarGoAppChangeRemoved: kind = sidecarText("programs_diff_removed")
        default: kind = sidecarText("go_app_changed")
        }
        return KitRules.facts([
            kind,
            change.addedCount == 0 ? nil : "+" + change.addedCount.formatted(),
            change.removedCount == 0 ? nil : "−" + change.removedCount.formatted(),
        ])
    }

    // MARK: what it did

    static func end(_ act: GoAppScreen.Act) -> KitEnd {
        switch act.outcomeId {
        case SdkSidecarGoAppActRefused: return .status(.failed, sidecarText("go_app_refused"))
        case SdkSidecarGoAppActWaiting: return .status(.waiting, sidecarText("program_status_waiting"))
        case SdkSidecarGoAppActFailed: return .status(.failed, sidecarText("program_status_failed"))
        case SdkSidecarGoAppActUncertain: return .status(.waiting, sidecarText("go_app_uncertain"))
        default: return .none
        }
    }

    // MARK: what went wrong

    /// Why the last thing that was asked for wasn't done. The core's own words
    /// stand beside the one sentence that says no more than that.
    static func problem(_ problem: GoAppScreen.Problem?) -> String? {
        guard let problem else { return nil }
        switch problem.errorId {
        // the field says it
        case SdkSidecarGoAppErrorAmount: return nil
        case SdkSidecarGoAppErrorChanged: return sidecarText("go_app_error_changed")
        case SdkSidecarGoAppErrorGone: return sidecarText("go_app_error_gone")
        case SdkSidecarGoAppErrorDeviceOffline: return sidecarText("go_app_error_offline")
        case SdkSidecarGoAppErrorNameTaken: return sidecarText("go_app_error_name")
        case SdkSidecarGoAppErrorNotAllowed: return sidecarText("go_app_error_rules")
        case SdkSidecarGoAppErrorNewerApp: return sidecarText("go_app_error_newer")
        case SdkSidecarStaleOffline: return sidecarText("connected_apps_unconfirmed")
        // this device can't build or run one
        case SdkSidecarViewNotBuilt: return sidecarText("not_available_yet")
        default: return failed(problem.text)
        }
    }

    static func failed(_ text: String) -> String {
        [sidecarText("go_app_error_failed"), text].filter { !$0.isEmpty }.joined(separator: "\n")
    }

    // MARK: the log

    /// Why it can't be read.
    static func noLog(_ shown: KitShown, deviceName: String) -> String {
        if shown.errorId == SdkSidecarViewNotBuilt {
            return sidecarText("not_available_yet")
        }
        return deviceName.isEmpty
            ? sidecarText("go_app_log_failed") : sidecarText("go_app_log_elsewhere", sidecarName(deviceName))
    }
}
