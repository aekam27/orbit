import SwiftUI
import UIKit

struct VentureDesk: View {
    @EnvironmentObject private var venture: VentureLab
    @EnvironmentObject private var parallel: ParallelYou
    @EnvironmentObject private var vault: ThoughtVault
    @Environment(\.horizontalSizeClass) private var sizeClass
    @Binding var evidenceDrafts: [String: VentureEvidence]
    let onManageKey: () -> Void
    let onRehearse: (String) -> Void
    let onSaveRehearsal: (VentureOpportunity) -> Bool
    let onOpenDesk: () -> Void
    let onStopAudio: () -> Void
    @State private var detail = 0
    @State private var contacted = 0
    @State private var replies = 0
    @State private var paidPilots = 0
    @State private var evidenceNotes = ""
    @State private var evidenceSaved = false
    @State private var rehearsalSaved = false
    @State private var localMessage: String?
    @State private var rehearsalRequested = false
    @State private var availableWidth: CGFloat = 0
    @State private var briefExpanded = true
    @FocusState private var focusedField: Field?

    private enum Field: Hashable { case profile, constraints, notes, contacted, replies, pilots }
    private var compactLayout: Bool {
        #if targetEnvironment(macCatalyst)
        false
        #else
        sizeClass == .compact || (availableWidth > 0 && availableWidth < 740)
        #endif
    }
    private var touchHeight: CGFloat {
        #if targetEnvironment(macCatalyst)
        0
        #else
        44
        #endif
    }

    var body: some View {
        GeometryReader { geometry in
            Group {
                if compactLayout {
                    compactDesk
                } else {
                    HStack(spacing: 0) {
                        ScrollView { inputContent.padding(24) }
                            .scrollDismissesKeyboard(.interactively)
                            .frame(width: 302).background(Studio.panel)
                        Rectangle().fill(Studio.line).frame(width: 1)
                        ScrollView { resultContent.padding(29) }
                            .scrollDismissesKeyboard(.interactively)
                            .background(Studio.paper)
                    }
                }
            }
            .onAppear { availableWidth = geometry.size.width }
            .onChange(of: geometry.size.width) { _, width in availableWidth = width }
        }
        .foregroundStyle(Studio.ink)
        .tint(Studio.blue)
        .controlSize(touchHeight > 0 ? .large : .regular)
        .onAppear { loadEvidence(); briefExpanded = venture.batch == nil }
        #if !targetEnvironment(macCatalyst)
        .toolbar {
            ToolbarItemGroup(placement: .keyboard) {
                Spacer()
                Button("Done") { focusedField = nil }
            }
        }
        #endif
        .onChange(of: venture.selectedID) { oldID, _ in
            if let oldID { evidenceDrafts[oldID] = currentEvidence }
            onStopAudio()
            loadEvidence(); rehearsalSaved = false; rehearsalRequested = false; localMessage = nil
        }
        .onChange(of: detail) { _, _ in onStopAudio(); localMessage = nil }
        .onDisappear {
            if let id = venture.selectedID { evidenceDrafts[id] = currentEvidence }
            onStopAudio()
        }
    }

    private var compactDesk: some View {
        ScrollViewReader { reader in
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    VStack(alignment: .leading, spacing: 0) {
                        Button {
                            focusedField = nil
                            withAnimation(.easeInOut(duration: 0.2)) { briefExpanded.toggle() }
                        } label: {
                            HStack(alignment: .center, spacing: 16) {
                                VStack(alignment: .leading, spacing: 7) {
                                    eyebrow("YOUR NEXT EXPERIMENT")
                                    Text(briefExpanded ? "Start with your advantage." : "Edit your brief")
                                        .font(.system(size: 21, weight: .semibold)).tracking(-0.5)
                                }
                                Spacer(minLength: 0)
                                Image(systemName: briefExpanded ? "minus" : "plus")
                                    .font(.system(size: 17, weight: .medium)).foregroundStyle(Studio.blue)
                            }.frame(minHeight: 54).contentShape(Rectangle())
                        }.buttonStyle(.plain).accessibilityIdentifier("ventureBriefToggle")
                            .accessibilityValue(briefExpanded ? "Expanded" : "Collapsed")
                        if briefExpanded { inputContent.padding(.top, 23) }
                    }.padding(22).frame(maxWidth: .infinity, alignment: .leading).background(Studio.panel)
                    Rectangle().fill(Studio.line).frame(height: 1)
                    resultContent.padding(22).id("ventureResults")
                }
            }.scrollDismissesKeyboard(.interactively).background(Studio.paper)
                .onChange(of: venture.batch) { _, batch in
                    guard batch != nil else { return }
                    focusedField = nil
                    withAnimation(.easeInOut(duration: 0.25)) {
                        briefExpanded = false
                        reader.scrollTo("ventureResults", anchor: .top)
                    }
                }
        }
    }

    private var resultContent: some View {
        VStack(alignment: .leading, spacing: 24) {
            if !venture.history.isEmpty { runHistory }
            if let batch = venture.batch {
                ideaSelector(batch)
                if let idea = venture.selectedOpportunity { selectedIdea(idea) }
            } else { emptyDesk }
        }.frame(maxWidth: .infinity, alignment: .leading)
    }

    private var inputContent: some View {
            VStack(alignment: .leading, spacing: 20) {
                if !compactLayout {
                    eyebrow("START WITH YOUR ADVANTAGE")
                    Text("What could\nyou sell first?")
                        .font(.system(size: 29, weight: .semibold)).tracking(-0.9).lineSpacing(1)
                }
                Text("Skills, insider knowledge, useful tools—and people you could talk to this week.")
                    .font(.system(size: compactLayout ? 15 : 13)).foregroundStyle(Studio.mute).lineSpacing(3)
                VStack(alignment: .leading, spacing: 8) {
                    fieldTitle("YOUR EDGE + REACHABLE BUYERS")
                    TextEditor(text: $venture.profile).font(.system(size: compactLayout ? 16 : 14)).scrollContentBackground(.hidden)
                        .frame(height: 152).padding(10).background(Studio.paper, in: RoundedRectangle(cornerRadius: 7))
                        .focused($focusedField, equals: .profile)
                        .accessibilityIdentifier("ventureProfile").accessibilityLabel("Skills and reachable buyers")
                    Text("Include one problem you have actually seen. \(venture.profile.count)/4,000")
                        .font(.system(size: 11)).foregroundStyle(Studio.mute)
                }
                VStack(alignment: .leading, spacing: 8) {
                    fieldTitle("TIME, BUDGET + BOUNDARIES")
                    TextEditor(text: $venture.constraints).font(.system(size: compactLayout ? 16 : 14)).scrollContentBackground(.hidden)
                        .frame(height: 86).padding(10).background(Studio.paper, in: RoundedRectangle(cornerRadius: 7))
                        .focused($focusedField, equals: .constraints)
                        .accessibilityIdentifier("ventureConstraints").accessibilityLabel("Time budget and constraints")
                    Text("State your currency, weekly hours, and what you won’t do.").font(.system(size: 11)).foregroundStyle(Studio.mute)
                }
                if let error = venture.errorMessage {
                    Text(error).font(.system(size: 12)).lineSpacing(3).foregroundStyle(Studio.orange)
                        .accessibilityIdentifier("ventureError")
                }
                Button {
                    focusedField = nil
                    onStopAudio()
                    Task { await venture.generate() }
                } label: {
                    HStack {
                        if venture.isGenerating { ProgressView().controlSize(.small).tint(.white) }
                        Text(venture.isGenerating ? "Building three angles…" : "Find three opportunities")
                        Spacer(minLength: 0)
                        if !venture.isGenerating { Image(systemName: "arrow.up.right") }
                    }.font(.system(size: 13, weight: .semibold)).padding(16)
                        .foregroundStyle(.white).background(Studio.blue, in: RoundedRectangle(cornerRadius: 8))
                }.buttonStyle(.plain)
                    .disabled(venture.isGenerating || !parallel.hasAPIKey || venture.profile.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    .opacity(parallel.hasAPIKey ? 1 : 0.45).accessibilityIdentifier("generateOpportunities")
                if venture.isGenerating {
                    Button { venture.cancel() } label: { Text("Cancel request").frame(minHeight: touchHeight) }
                        .font(.system(size: 13))
                }
                Button(action: onManageKey) {
                    Text(parallel.hasAPIKey ? "Manage API key" : "Add your OpenAI API key")
                        .frame(minHeight: touchHeight).contentShape(Rectangle())
                }.font(.system(size: 13, weight: .semibold))
                    .accessibilityIdentifier("ventureAPIKey")
                Text("Sends these two fields to OpenAI. Uses your API credits. Your evidence notes stay on this device.")
                    .font(.system(size: 11)).foregroundStyle(Studio.mute).lineSpacing(3)
                Rectangle().fill(Studio.line).frame(height: 1)
                Text("Build the smallest offer.\nLearn from a real buyer.")
                    .font(.system(size: 13, weight: .medium)).foregroundStyle(Studio.ink).lineSpacing(4)
            }
    }

    private var emptyDesk: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack { eyebrow("VENTURE LAB / FIELD WORK"); Spacer(); Image(systemName: "scope").font(.system(size: 27, weight: .ultraLight)).foregroundStyle(Studio.blue) }
            Text("A first customer\nchanges the question.")
                .font(.system(size: compactLayout ? 31 : 37, weight: .semibold)).tracking(-1.1).lineSpacing(2)
                .padding(.top, compactLayout ? 25 : 35).padding(.bottom, 17)
            Text("Use AI to sharpen a business hypothesis, then find out whether someone will pay for it.")
                .font(.system(size: 15)).foregroundStyle(Studio.mute).lineSpacing(5).padding(.bottom, 33)
            emptyStep("01", "An offer you can deliver", "A specific buyer, a painful problem, a bounded pilot, and a price to test.")
            emptyStep("02", "A buyer who pushes back", "Hear a simulated customer challenge your pitch through your headphones.")
            emptyStep("03", "Seven days of evidence", "A small experiment, a reason to continue, and a clear reason to change course.")
            Text("AI suggestions are untested. Income is not guaranteed, and a simulation is not customer demand.")
                .font(.system(size: 12)).foregroundStyle(Studio.mute).lineSpacing(4).padding(.top, 30)
        }.accessibilityIdentifier("ventureEmptyState")
    }

    private func ideaSelector(_ batch: VentureBatch) -> some View {
        VStack(alignment: .leading, spacing: 13) {
            eyebrow("CHOOSE ONE EXPERIMENT")
            ForEach(Array(batch.opportunities.enumerated()), id: \.element.id) { index, idea in
                Button { venture.selectedID = idea.id } label: {
                    HStack(alignment: .firstTextBaseline, spacing: 12) {
                        Text(String(format: "%02d", index + 1)).font(.system(size: 11, weight: .medium, design: .monospaced))
                        Text(idea.title).font(.system(size: 15, weight: .semibold)).multilineTextAlignment(.leading)
                        Spacer(minLength: 0)
                        if venture.selectedID == idea.id { Image(systemName: "arrow.down.right").font(.system(size: 12)) }
                    }.padding(.horizontal, 13).padding(.vertical, 12).frame(minHeight: touchHeight)
                        .foregroundStyle(venture.selectedID == idea.id ? Studio.blue : Studio.mute)
                        .background(venture.selectedID == idea.id ? Studio.panel : .clear, in: RoundedRectangle(cornerRadius: 6))
                }.buttonStyle(.plain).accessibilityIdentifier("opportunity-\(index)")
            }
        }
    }

    private var runHistory: some View {
        HStack {
            eyebrow("\(venture.history.count) SAVED \(venture.history.count == 1 ? "SESSION" : "SESSIONS")")
            Spacer()
            Menu {
                ForEach(venture.history) { run in
                    Button {
                        onStopAudio()
                        venture.selectRun(run.id)
                    } label: {
                        if venture.activeRunID == run.id {
                            Label(historyTitle(run), systemImage: "checkmark")
                        } else { Text(historyTitle(run)) }
                    }
                }
            } label: {
                Label("History", systemImage: "clock.arrow.circlepath").font(.system(size: 12, weight: .medium))
                    .frame(minHeight: touchHeight).contentShape(Rectangle())
            }
                .accessibilityIdentifier("ventureHistory")
        }
    }

    private func historyTitle(_ run: VentureRun) -> String {
        "\(run.createdAt.formatted(date: .abbreviated, time: .shortened)) · \(run.batch.opportunities.first?.title ?? "Three experiments")"
    }

    private func selectedIdea(_ idea: VentureOpportunity) -> some View {
        VStack(alignment: .leading, spacing: 22) {
            Rectangle().fill(Studio.line).frame(height: 1)
            HStack {
                Text("UNTESTED HYPOTHESIS").font(.system(size: 10, weight: .semibold, design: .monospaced)).tracking(1).foregroundStyle(Studio.orange)
                Spacer()
                ShareLink(item: venture.exportBrief(for: idea)) {
                    Image(systemName: "square.and.arrow.up").frame(minWidth: touchHeight, minHeight: touchHeight)
                        .contentShape(Rectangle())
                }.accessibilityLabel("Export opportunity brief with saved evidence")
            }
            Text(idea.title).font(.system(size: 30, weight: .semibold)).tracking(-0.8)
            detailPicker
            switch detail {
            case 0:
                briefSection("THE BUYER", idea.buyer)
                briefSection("THE PAIN", idea.pain)
                briefSection("YOUR ADVANTAGE", idea.edge)
                briefSection("THE PAID PILOT", idea.offer)
                briefSection("SUGGESTED PRICE EXPERIMENT", idea.priceTest)
                Button("Plan the seven-day test") { detail = 1 }.buttonStyle(.borderedProminent)
            case 1:
                briefSection("THE EXPERIMENT", idea.testPlan)
                briefSection("SIGNAL TO CONTINUE", idea.successSignal)
                briefSection("STOP OR REVISE IF", idea.stopSignal)
                briefSection("OUTREACH DRAFT — REVIEW BEFORE USING", idea.outreachDraft)
                ViewThatFits(in: .horizontal) {
                    HStack {
                        Button("Copy draft", action: { copyDraft(idea) }).buttonStyle(.bordered)
                        Button("Rehearse the conversation") { detail = 2 }.buttonStyle(.borderedProminent)
                    }.fixedSize(horizontal: true, vertical: false)
                    VStack(alignment: .leading, spacing: 12) {
                        Button("Copy draft", action: { copyDraft(idea) }).buttonStyle(.bordered)
                        Button("Rehearse the conversation") { detail = 2 }.buttonStyle(.borderedProminent)
                    }
                }
            case 2:
                Text("A simulated buyer can expose weak claims. Actual customer conversations are the test.")
                    .font(.system(size: 13)).foregroundStyle(Studio.mute).lineSpacing(4)
                rehearsalSection("FOUNDER / YOUR OPENING PITCH", idea.founderPitch, introduction: "Founder pitch rehearsal. ")
                rehearsalSection("AI-SIMULATED BUYER / THE OBJECTION", idea.buyerObjection, introduction: "Simulated buyer, not a real customer. ")
                if rehearsalRequested {
                    Text(vault.isPlaying ? "Playing rehearsal…" : vault.statusMessage ?? "Rehearsal stopped or finished.")
                        .font(.system(size: 12)).foregroundStyle(Studio.blue).accessibilityIdentifier("rehearsalStatus")
                }
                Button(action: onStopAudio) { Text("Stop audio").frame(minHeight: touchHeight).contentShape(Rectangle()) }
                    .font(.system(size: 13))
                Button {
                    rehearsalSaved = onSaveRehearsal(idea)
                    localMessage = rehearsalSaved ? "Founder in Ideas. Buyer in Now. Demand test in Later." : "The scripts could not all be saved. Check the thought desk for details."
                } label: { Label(rehearsalSaved ? "Saved in your three pockets" : "Save the rehearsal to my pockets", systemImage: rehearsalSaved ? "checkmark" : "plus") }
                    .buttonStyle(.borderedProminent).disabled(rehearsalSaved)
                if rehearsalSaved {
                    Button(action: onOpenDesk) {
                        Text("Open the head-controlled desk").frame(minHeight: touchHeight).contentShape(Rectangle())
                    }.font(.system(size: 13, weight: .semibold))
                }
            default:
                evidenceEditor(idea)
            }
            if let localMessage { Text(localMessage).font(.system(size: 12)).foregroundStyle(Studio.blue).lineSpacing(3) }
        }
    }

    @ViewBuilder private var detailPicker: some View {
        if compactLayout {
            HStack(spacing: 3) {
                ForEach(Array(["Offer", "7-day test", "Rehearse", "Evidence"].enumerated()), id: \.offset) { index, title in
                    Button { focusedField = nil; detail = index } label: {
                        Text(title).font(.system(size: 12, weight: .semibold)).lineLimit(1).minimumScaleFactor(0.85)
                            .frame(maxWidth: .infinity, minHeight: 44)
                            .foregroundStyle(detail == index ? Color.white : Studio.mute)
                            .background(detail == index ? Studio.blue : .clear, in: RoundedRectangle(cornerRadius: 6))
                            .contentShape(Rectangle())
                    }.buttonStyle(.plain).accessibilityAddTraits(detail == index ? .isSelected : [])
                }
            }.padding(3).background(Studio.panel, in: RoundedRectangle(cornerRadius: 9))
                .accessibilityIdentifier("ventureDetailPicker")
        } else {
            Picker("Opportunity details", selection: $detail) {
                Text("Offer").tag(0); Text("7-day test").tag(1); Text("Rehearse").tag(2); Text("Evidence").tag(3)
            }.pickerStyle(.segmented).accessibilityIdentifier("ventureDetailPicker")
        }
    }

    private func copyDraft(_ idea: VentureOpportunity) {
        UIPasteboard.general.string = idea.outreachDraft
        localMessage = "Draft copied. Nothing has been sent."
    }

    private func evidenceEditor(_ idea: VentureOpportunity) -> some View {
        VStack(alignment: .leading, spacing: 20) {
            Text("What actually happened?").font(.system(size: 23, weight: .semibold)).tracking(-0.5)
            Text("Enter your own observations and press Save evidence before leaving the lab. AI-generated plans and rehearsals never count as evidence.")
                .font(.system(size: 13)).foregroundStyle(Studio.mute).lineSpacing(4)
            if compactLayout {
                VStack(spacing: 10) {
                    countField("CONTACTED", $contacted, focus: .contacted)
                    countField("REPLIES", $replies, focus: .replies)
                    countField("PAID PILOTS", $paidPilots, focus: .pilots)
                }
            } else {
                HStack(spacing: 12) {
                    countField("CONTACTED", $contacted, focus: .contacted)
                    countField("REPLIES", $replies, focus: .replies)
                    countField("PAID PILOTS", $paidPilots, focus: .pilots)
                }
            }
            fieldTitle("CUSTOMER WORDS, COMMITMENTS + WHAT CHANGED")
            TextEditor(text: $evidenceNotes).font(.system(size: compactLayout ? 16 : 14)).scrollContentBackground(.hidden)
                .frame(height: 125).padding(12).background(Studio.panel, in: RoundedRectangle(cornerRadius: 7))
                .focused($focusedField, equals: .notes)
                .accessibilityIdentifier("ventureEvidenceNotes")
            Button {
                focusedField = nil
                evidenceSaved = venture.saveEvidence(for: idea.id, contacted: contacted, replies: replies, paidPilots: paidPilots, notes: evidenceNotes)
                if evidenceSaved { evidenceDrafts[idea.id] = currentEvidence }
                localMessage = evidenceSaved ? "Evidence saved on this device." : venture.errorMessage
            } label: { Label("Save evidence", systemImage: "checkmark") }.buttonStyle(.borderedProminent)
                .accessibilityIdentifier("saveVentureEvidence")
            Text("USER-REPORTED · PAID PILOTS ARE NOT PROFIT").font(.system(size: 9, weight: .medium, design: .monospaced)).tracking(0.6).foregroundStyle(Studio.mute)
        }
    }

    private func countField(_ label: String, _ value: Binding<Int>, focus: Field) -> some View {
        let layout = compactLayout ? AnyLayout(HStackLayout(spacing: 20)) : AnyLayout(VStackLayout(alignment: .leading, spacing: 10))
        return layout {
            Text(label).font(.system(size: 9, weight: .medium, design: .monospaced)).tracking(0.3).foregroundStyle(Studio.mute)
                .frame(maxWidth: compactLayout ? .infinity : nil, alignment: .leading)
            TextField("0", value: value, format: .number).font(.system(size: 31, weight: .light, design: .rounded)).textFieldStyle(.plain)
                .multilineTextAlignment(compactLayout ? .trailing : .leading).keyboardType(.numberPad)
                .focused($focusedField, equals: focus).frame(minHeight: touchHeight)
                .accessibilityLabel(label)
        }.padding(14).frame(maxWidth: .infinity, alignment: .leading).background(Studio.panel, in: RoundedRectangle(cornerRadius: 7))
    }

    private func rehearsalSection(_ title: String, _ script: String, introduction: String) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            fieldTitle(title)
            Text(script).font(.system(size: 15)).lineSpacing(5).textSelection(.enabled)
            Button {
                vault.dismissStatus(); rehearsalRequested = true
                onRehearse(introduction + script)
            } label: { Label("Play rehearsal", systemImage: "play.fill") }.font(.system(size: 12, weight: .semibold)).buttonStyle(.bordered)
        }.padding(20).frame(maxWidth: .infinity, alignment: .leading).background(Studio.panel, in: RoundedRectangle(cornerRadius: 8))
    }

    private func briefSection(_ title: String, _ content: String) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            fieldTitle(title)
            Text(content).font(.system(size: 15)).lineSpacing(5).textSelection(.enabled)
        }.frame(maxWidth: .infinity, alignment: .leading)
    }

    private func emptyStep(_ number: String, _ title: String, _ text: String) -> some View {
        HStack(alignment: .top, spacing: 17) {
            Text(number).font(.system(size: 12, weight: .medium, design: .monospaced)).foregroundStyle(Studio.blue).padding(.top, 3)
            VStack(alignment: .leading, spacing: 7) {
                Text(title).font(.system(size: 17, weight: .semibold)).tracking(-0.3)
                Text(text).font(.system(size: 13)).foregroundStyle(Studio.mute).lineSpacing(4)
            }
        }.padding(.vertical, 20).frame(maxWidth: .infinity, alignment: .leading)
            .overlay(alignment: .bottom) { Rectangle().fill(Studio.line).frame(height: 1) }
    }

    private func fieldTitle(_ title: String) -> some View {
        Text(title).font(.system(size: 10, weight: .semibold, design: .monospaced)).tracking(0.8).foregroundStyle(Studio.mute)
    }
    private func eyebrow(_ title: String) -> some View {
        Text(title).font(.system(size: 10, weight: .medium, design: .monospaced)).tracking(1).foregroundStyle(Studio.mute)
    }
    private func loadEvidence() {
        let saved = venture.selectedID.flatMap { evidenceDrafts[$0] ?? venture.evidence[$0] }
        contacted = saved?.contacted ?? 0; replies = saved?.replies ?? 0; paidPilots = saved?.paidPilots ?? 0
        evidenceNotes = saved?.notes ?? ""; evidenceSaved = false
    }
    private var currentEvidence: VentureEvidence {
        VentureEvidence(contacted: contacted, replies: replies, paidPilots: paidPilots, notes: evidenceNotes)
    }
}
