//
//  TeamRuleEditorPage.swift
//  URnetwork
//
//  One access rule as a person makes or changes it (DESIGN-UI TM7): who, what
//  and which way, by choosing and never by writing the policy. What is kept goes
//  into the draft; nothing is saved here.
//

import SwiftUI
import URnetworkSdk

struct TeamRuleEditorPage: View {
    @Environment(\.sidecarIsLeaving) private var isLeaving

    let rule: TeamRuleEditor
    /// the list's words for the rule it changes, "" for a new one
    let title: String
    let controller: TeamRulesController?

    @State private var field: TeamRuleField?
    /// as they are typed: the sdk's come without the spaces at their ends
    @State private var name: String
    @State private var note: String

    init(rule: TeamRuleEditor, title: String, controller: TeamRulesController?) {
        self.rule = rule
        self.title = title
        self.controller = controller
        _name = State(initialValue: rule.name)
        _note = State(initialValue: rule.note)
    }

    var body: some View {
        KitScreen(title: title.isEmpty ? sidecarText("team_rules_new") : title) {
            KitPageNote(rule.isRequest ? sidecarText("team_role_rule_request") : nil)
            KitPageNote(rule.isChangedMeanwhile ? sidecarText("team_rule_meanwhile") : nil)
            KitSection {
                KitGroup {
                    ForEach(TeamRuleField.shown(isRequest: rule.isRequest)) { field in
                        KitRow(
                            title: TeamRuleEditorWords.title(field),
                            supporting: TeamRuleEditorWords.value(field, of: rule),
                            end: .go(),
                            isEnabled: controller != nil,
                            action: { open(field) }
                        )
                    }
                }
            }
            KitSection {
                TeamField(label: String(localized: "Name"), text: $name, kind: .words, isEnabled: controller != nil)
            }
            KitSection {
                TeamField(label: sidecarText("team_rule_note"), text: $note, kind: .words, isEnabled: controller != nil)
            }
            if !rule.comment.isEmpty {
                KitSection(title: sidecarText("team_rule_comment")) {
                    KitGroup { KitCardText(text: rule.comment, isCode: true) }
                }
            }
            KitPageNote(TeamRuleEditorWords.kept(rule.keptKeys, in: "team_rule_kept"))
        }
        .kitFoot {
            TeamFoot(
                note: rule.problem.map(TeamRuleEditorWords.problem),
                action: KitAction(
                    label: rule.isNew ? sidecarText("add") : String(localized: "Done"),
                    isEnabled: rule.canKeep && controller != nil
                ) { controller?.keepRule() }
            )
        }
        .privacySensitive()
        .onChange(of: name) { controller?.name(rule: $0) }
        .onChange(of: note) { controller?.note(rule: $0) }
        .sidecarSheet(field, id: { $0.id }, onClose: close) { field in
            TeamRuleFieldSheet(field: field, rule: rule, controller: controller, onClose: close)
        }
        .sidecarSheet(
            isLeaving.wrappedValue ? true : nil, id: { _ in "leave" }, onClose: { isLeaving.wrappedValue = false }
        ) { _ in
            TeamDiscardSheet(
                body: sidecarText("team_rules_discard_body"), onCancel: { isLeaving.wrappedValue = false }
            ) {
                isLeaving.wrappedValue = false
                controller?.closeRule()
            }
        }
    }

    private func open(_ field: TeamRuleField) {
        controller?.offer(for: field, query: "")
        self.field = field
    }

    private func close() {
        field = nil
        controller?.offerNothing()
    }
}

/// One field of the rule: what is in it, and what can be chosen for it.
private struct TeamRuleFieldSheet: View {
    let field: TeamRuleField
    let rule: TeamRuleEditor
    let controller: TeamRulesController?
    let onClose: () -> Void

    @State private var query = ""

    var body: some View {
        KitSheet(heading: TeamRuleEditorWords.title(field)) {
            switch field {
            case .from, .to, .ports, .via, .approvers: parts
            case .allow: ways
            case .approvals: approvals
            case .most: most
            case .until: TeamRuleUntil(until: rule.until, controller: controller)
            }
        } foot: {
            TeamDone(run: onClose)
        }
        .presentationDetents([.medium, .large])
        .privacySensitive()
    }

    // MARK: entries

    private var held: [TeamRulePart] { rule.parts(field) }

    @ViewBuilder
    private var parts: some View {
        if held.isEmpty {
            KitPageNote(field == .ports ? sidecarText("team_rule_every_port") : nil)
        } else {
            KitSection {
                KitGroup {
                    ForEach(held) { part in
                        KitRow(
                            title: TeamRuleEditorWords.title(part),
                            supporting: TeamRuleEditorWords.facts(part),
                            end: .act(KitAction(label: String(localized: "Remove"), isEnabled: controller != nil) {
                                controller?.remove(part, from: field)
                            }),
                            isWhole: true
                        )
                    }
                }
            }
        }
        KitSection(note: refusal) {
            KitSearch(
                text: $query,
                label: sidecarText(field == .ports ? "team_rule_port_label" : "team_rule_search")
            )
            // a person who knows the policy writes it, and hears why it isn't
            // taken
            .onSubmit {
                if !query.isEmpty {
                    controller?.add(query, to: field)
                }
            }
        }
        .onChange(of: query) { controller?.offer(for: field, query: $0) }
        .onChange(of: held.count) { [count = held.count] now in
            // it was taken, so the field is free for the next one
            if count < now {
                query = ""
            }
        }
        offered
    }

    /// Of what was written; that the rule is not whole yet stands on its page.
    private var refusal: String? {
        rule.problem.flatMap { problem in
            problem.fieldId == field.fieldId && !problem.value.isEmpty ? TeamRuleEditorWords.problem(problem) : nil
        }
    }

    @ViewBuilder
    private var offered: some View {
        // the sdk may still answer for another field
        let choices = rule.choiceFieldId == field.fieldId ? rule.choices : []
        if !choices.isEmpty {
            KitSection(note: rule.hasMoreChoices ? sidecarText("team_rules_more") : nil) {
                KitGroup {
                    ForEach(choices) { part in
                        KitRow(
                            title: TeamRuleEditorWords.title(part),
                            supporting: TeamRuleEditorWords.facts(part),
                            end: .act(KitAction(label: sidecarText("add"), isEnabled: controller != nil) {
                                controller?.add(part.id, to: field)
                            }),
                            isWhole: true
                        )
                    }
                }
            }
        } else if !query.isEmpty, refusal == nil {
            KitSection { KitPlainText(text: sidecarText("bot_agents_no_match")) }
        }
    }

    // MARK: what is no list

    private var ways: some View {
        KitSection {
            KitGroup {
                ForEach(rule.ways) { way in
                    KitRow(
                        title: TeamRuleEditorWords.way(way.id),
                        end: .toggle(isOn: way.isOn) { controller?.allow(way, isOn: $0) },
                        isEnabled: controller != nil,
                        isWhole: true
                    )
                }
            }
        }
    }

    private var approvals: some View {
        KitSection {
            KitGroup {
                ForEach([Int64(1), 2], id: \.self) { count in
                    KitRow(
                        title: count.formatted(),
                        end: .choice(isChosen: count == rule.approverCount),
                        isEnabled: controller != nil,
                        action: { controller?.need(approvals: count) }
                    )
                }
            }
        }
    }

    private var most: some View {
        KitSection {
            KitGroup {
                ForEach(TeamRuleEditorWords.mosts(with: rule.mostMillis), id: \.self) { millis in
                    KitRow(
                        title: TeamRuleEditorWords.most(millis),
                        end: .choice(isChosen: millis == rule.mostMillis),
                        isEnabled: controller != nil,
                        action: { controller?.allow(atMost: millis) }
                    )
                }
            }
        }
    }
}

/// When the rule ends: never, or at a time of the person's own.
private struct TeamRuleUntil: View {
    let until: Date?
    let controller: TeamRulesController?

    var body: some View {
        KitSection {
            KitGroup {
                KitRow(
                    title: String(localized: "Never"),
                    end: .choice(isChosen: until == nil),
                    isEnabled: controller != nil,
                    action: { controller?.end(rule: nil) }
                )
                KitRow(
                    title: sidecarText("team_rule_date"),
                    end: .choice(isChosen: until != nil),
                    isEnabled: controller != nil,
                    action: {
                        if until == nil {
                            controller?.end(rule: Calendar.current.date(byAdding: .day, value: 7, to: Date()))
                        }
                    }
                )
            }
        }
        if let until {
            KitSection {
                DatePicker(
                    selection: Binding(get: { until }, set: { controller?.end(rule: $0) }),
                    // one that has ended already shows its own date
                    in: min(until, Date())...,
                    displayedComponents: [.date, .hourAndMinute]
                ) {
                    Text(verbatim: sidecarText("team_rule_date"))
                }
                .datePickerStyle(.graphical)
                .labelsHidden()
            }
        }
    }
}
