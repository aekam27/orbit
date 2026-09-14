import SwiftUI

struct ParallelDesk: View {
    @EnvironmentObject private var parallel: ParallelYou
    @EnvironmentObject private var vault: ThoughtVault
    @State private var showKey = false
    @State private var keyDraft = ""
    @State private var keyError: String?
    @State private var saved = false
    @State private var savedParts: Set<String> = []
    @FocusState private var thoughtIsFocused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 24) {
            VStack(alignment: .leading, spacing: 10) {
                caption("04 / PARALLEL YOU")
                Text("Give that thought\nthree directions.")
                    .font(.system(size: 34, weight: .semibold)).tracking(-1.2)
                    .fixedSize(horizontal: false, vertical: true)
                Text("A bold possibility. A ten-minute step. An assumption worth questioning.")
                    .font(.subheadline).foregroundStyle(Studio.mute)
            }
            HStack(spacing: 0) {
                miniPerspective("01", "Spark", "arrow.up.right")
                Rectangle().fill(Studio.line).frame(width: 1, height: 54)
                miniPerspective("02", "Step", "arrow.right")
                Rectangle().fill(Studio.line).frame(width: 1, height: 54)
                miniPerspective("03", "Check", "scope")
            }.padding(.vertical, 18).background(Studio.panel, in: RoundedRectangle(cornerRadius: 8))
                .overlay(RoundedRectangle(cornerRadius: 8).stroke(Studio.line))
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    caption("THE THOUGHT")
                    Spacer()
                    Text("\(parallel.input.count) / \(ParallelAPI.inputLimit)")
                        .font(.system(size: 10, design: .monospaced))
                        .foregroundStyle(parallel.input.count > ParallelAPI.inputLimit ? Studio.orange : Studio.mute)
                }
                TextEditor(text: $parallel.input).font(.body).frame(minHeight: 145)
                    .padding(10).scrollContentBackground(.hidden).focused($thoughtIsFocused)
                    .background(Studio.panel, in: RoundedRectangle(cornerRadius: 8))
                    .overlay(RoundedRectangle(cornerRadius: 8).stroke(thoughtIsFocused ? Studio.blue : Studio.line))
                    .overlay(alignment: .topLeading) {
                        if parallel.input.isEmpty {
                            Text("What’s circling your mind?").font(.body).foregroundStyle(Studio.mute)
                                .padding(.horizontal, 15).padding(.vertical, 18).allowsHitTesting(false)
                        }
                    }
                    .accessibilityLabel("Thought for AI").accessibilityIdentifier("aiInput")
                    .disabled(parallel.isGenerating)
            }
            if !parallel.hasAPIKey {
                VStack(alignment: .leading, spacing: 8) {
                    Label("Bring your own AI connection", systemImage: "key")
                        .font(.subheadline.weight(.semibold))
                    Text("Connect an OpenAI API key to explore this thought.")
                        .font(.subheadline).foregroundStyle(Studio.mute).accessibilityIdentifier("aiNoKeyState")
                    Button { openKeySheet() } label: {
                        HStack {
                            Text("Add API key privately")
                            Spacer()
                            Image(systemName: "arrow.up.right")
                        }.font(.subheadline.weight(.semibold)).frame(minHeight: 44)
                    }.accessibilityIdentifier("addAPIKey")
                }.padding(17).frame(maxWidth: .infinity, alignment: .leading)
                    .background(Studio.blue.opacity(0.055), in: RoundedRectangle(cornerRadius: 8))
            }
            VStack(alignment: .leading, spacing: 10) {
                Button {
                    thoughtIsFocused = false
                    saved = false; savedParts = []
                    Task { await parallel.generate() }
                } label: {
                    HStack(spacing: 10) {
                        if parallel.isGenerating { ProgressView().tint(.white) }
                        else { Image(systemName: "arrow.triangle.branch") }
                        Text(parallel.isGenerating ? "Finding three angles…" : "Explore this thought")
                        Spacer(minLength: 0)
                        if !parallel.isGenerating { Image(systemName: "arrow.right") }
                    }.font(.subheadline.weight(.semibold)).padding(.horizontal, 18)
                        .frame(maxWidth: .infinity).frame(minHeight: 54)
                        .foregroundStyle(.white)
                        .background(Studio.blue.opacity(canGenerate ? 1 : 0.4), in: RoundedRectangle(cornerRadius: 8))
                }.buttonStyle(.plain).disabled(!canGenerate).accessibilityIdentifier("generatePerspectives")
                Text("Sends this text to OpenAI. Uses your API credits.")
                    .font(.footnote).foregroundStyle(Studio.mute)
                HStack {
                    if parallel.isGenerating {
                        Button("Cancel request") { parallel.cancel() }.font(.subheadline).frame(minHeight: 44)
                    } else if parallel.hasAPIKey {
                        Button("Manage API key") { openKeySheet() }.font(.subheadline).frame(minHeight: 44)
                    }
                    Spacer(minLength: 8)
                    Text(parallel.modelName).font(.system(size: 10, design: .monospaced)).foregroundStyle(Studio.mute)
                }
            }
            if let error = parallel.errorMessage {
                VStack(alignment: .leading, spacing: 9) {
                    Label("Couldn’t complete that", systemImage: "exclamationmark.circle")
                        .font(.subheadline.weight(.semibold)).foregroundStyle(Studio.orange)
                    Text(error).font(.subheadline).fixedSize(horizontal: false, vertical: true)
                    Button("Dismiss") { parallel.dismissError() }.font(.subheadline).frame(minHeight: 44)
                }.padding(16).frame(maxWidth: .infinity, alignment: .leading)
                    .background(Studio.panel, in: RoundedRectangle(cornerRadius: 8))
            }
            if let result = parallel.result {
                VStack(alignment: .leading, spacing: 12) {
                    caption("THREE POSSIBILITIES / NOT PREDICTIONS")
                    perspective("01", "Spark", "A bold possibility", result.spark, "arrow.up.right")
                    perspective("02", "Step", "Your next ten minutes", result.step, "arrow.right")
                    perspective("03", "Check", "An assumption to test", result.check, "scope")
                }
                VStack(alignment: .leading, spacing: 10) {
                    Button { savePerspectives(result) } label: {
                        Label(saved ? "Saved to your three pockets" : "Save to thought pockets", systemImage: saved ? "checkmark" : "square.and.arrow.down")
                            .font(.subheadline.weight(.semibold)).frame(maxWidth: .infinity).frame(minHeight: 54)
                            .background(Studio.panel, in: RoundedRectangle(cornerRadius: 8))
                            .overlay(RoundedRectangle(cornerRadius: 8).stroke(Studio.line))
                    }.buttonStyle(.plain).disabled(saved)
                    if !saved && !savedParts.isEmpty {
                        Text("Some perspectives are saved. Tap again to save the remaining ones.")
                            .font(.footnote).foregroundStyle(Studio.orange)
                    }
                    Text("Return to Desk to hear each perspective. AI suggestions can be mistaken; use your judgment.")
                        .font(.footnote).foregroundStyle(Studio.mute)
                }
            }
        }
        .foregroundStyle(Studio.ink).tint(Studio.blue)
        .sheet(isPresented: $showKey) { keySheet }
        .onChange(of: parallel.result) { _, _ in saved = false; savedParts = [] }
    }

    private var canGenerate: Bool {
        parallel.hasAPIKey && !parallel.isGenerating
        && !parallel.input.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        && parallel.input.count <= ParallelAPI.inputLimit
    }

    private func caption(_ text: String) -> some View {
        Text(text).font(.system(size: 10, weight: .medium, design: .monospaced)).tracking(1.3).foregroundStyle(Studio.mute)
    }

    private func miniPerspective(_ number: String, _ title: String, _ symbol: String) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text(number).font(.system(size: 10, design: .monospaced)).foregroundStyle(Studio.mute)
                Spacer(minLength: 8)
                Image(systemName: symbol).foregroundStyle(Studio.blue)
            }
            Text(title).font(.subheadline.weight(.semibold))
        }.padding(.horizontal, 16).frame(maxWidth: .infinity, alignment: .leading)
    }

    private func perspective(_ number: String, _ title: String, _ subtitle: String, _ text: String, _ symbol: String) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 10) {
                Text(number).font(.system(size: 12, design: .monospaced)).foregroundStyle(Studio.mute)
                Text(title).font(.title3.weight(.semibold))
                Spacer()
                Image(systemName: symbol).font(.title3).foregroundStyle(Studio.blue)
            }
            Rectangle().fill(Studio.line).frame(height: 1)
            Text(subtitle).font(.subheadline.weight(.medium)).foregroundStyle(Studio.mute)
            Text(text).font(.body).textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
        }.padding(18).frame(maxWidth: .infinity, alignment: .leading)
            .background(Studio.panel, in: RoundedRectangle(cornerRadius: 8))
            .overlay(RoundedRectangle(cornerRadius: 8).stroke(Studio.line))
    }

    private func savePerspectives(_ result: ParallelResult) {
        let original = vault.selectedPocket
        let parts: [(String, ThoughtPocket, String)] = [("spark", .ideas, "Spark: " + result.spark), ("step", .now, "Step: " + result.step), ("check", .later, "Check: " + result.check)]
        for (id, pocket, text) in parts where !savedParts.contains(id) {
            vault.selectedPocket = pocket
            if vault.addText(text) { savedParts.insert(id) }
        }
        vault.selectedPocket = original
        saved = savedParts.count == 3
    }

    private func openKeySheet() {
        thoughtIsFocused = false
        keyDraft = ""; keyError = nil; showKey = true
    }

    private var keySheet: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 22) {
                    Image(systemName: "key.horizontal").font(.system(size: 34, weight: .light)).foregroundStyle(Studio.blue).padding(.top, 10)
                    Text("Your key.\nYour connection.").font(.system(size: 31, weight: .semibold)).tracking(-1)
                    Text("Stored in this device’s Keychain. Sent only to OpenAI to authenticate requests you start. Your ChatGPT subscription is separate from API billing.")
                        .font(.subheadline).foregroundStyle(Studio.mute)
                    VStack(alignment: .leading, spacing: 10) {
                        caption("OPENAI API KEY")
                        SecureField("Paste your API key", text: $keyDraft)
                            .textContentType(.password).textInputAutocapitalization(.never).autocorrectionDisabled()
                            .padding(16).frame(minHeight: 54).background(Studio.panel, in: RoundedRectangle(cornerRadius: 8))
                            .overlay(RoundedRectangle(cornerRadius: 8).stroke(Studio.line))
                            .accessibilityIdentifier("apiKeyField")
                    }
                    if let keyError { Text(keyError).font(.subheadline).foregroundStyle(Studio.orange) }
                    Button {
                        do { try parallel.saveAPIKey(keyDraft); keyDraft = ""; showKey = false }
                        catch { keyError = error.localizedDescription }
                    } label: {
                        HStack {
                            Text("Save key on this device")
                            Spacer(minLength: 0)
                            Image(systemName: "lock")
                        }.font(.subheadline.weight(.semibold)).padding(.horizontal, 17)
                            .frame(maxWidth: .infinity).frame(minHeight: 54)
                            .foregroundStyle(.white).background(Studio.blue, in: RoundedRectangle(cornerRadius: 8))
                    }.buttonStyle(.plain).disabled(keyDraft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    if parallel.hasAPIKey {
                        Button("Remove saved key", role: .destructive) {
                            parallel.deleteAPIKey()
                            keyDraft = ""
                            if parallel.hasAPIKey { keyError = parallel.errorMessage }
                            else { showKey = false }
                        }.font(.subheadline).frame(minHeight: 44)
                    }
                }.padding(22).frame(maxWidth: 520, alignment: .leading).frame(maxWidth: .infinity)
            }.scrollDismissesKeyboard(.interactively).background(Studio.paper)
                .navigationTitle("OpenAI connection").navigationBarTitleDisplayMode(.inline)
                .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Done") { keyDraft = ""; showKey = false }.frame(minHeight: 44) } }
        }.foregroundStyle(Studio.ink).tint(Studio.blue).presentationDetents([.large]).preferredColorScheme(.light)
            .onDisappear { keyDraft = "" }
    }
}
