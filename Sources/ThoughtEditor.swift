import SwiftUI

struct ThoughtEditor: View {
    let thought: Thought
    @EnvironmentObject private var vault: ThoughtVault
    @Environment(\.dismiss) private var dismiss
    @State private var title: String
    @State private var pocket: ThoughtPocket
    @State private var error: String?

    init(thought: Thought) {
        self.thought = thought
        _title = State(initialValue: thought.title)
        _pocket = State(initialValue: thought.pocket)
    }

    var body: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: 16) {
                Text("Pocket").font(.headline)
                Picker("Pocket", selection: $pocket) {
                    ForEach(ThoughtPocket.allCases) { item in Text(item.title).tag(item) }
                }
                .pickerStyle(.segmented).accessibilityIdentifier("editPocket")
                if thought.audioFilename == nil {
                    TextEditor(text: $title)
                        .scrollContentBackground(.hidden)
                        .padding(12).background(Studio.panel, in: RoundedRectangle(cornerRadius: 8))
                        .accessibilityLabel("Your thought").accessibilityIdentifier("editThoughtText")
                } else {
                    TextField("Recording title", text: $title)
                        .textFieldStyle(.roundedBorder).accessibilityIdentifier("editRecordingTitle")
                    Label("Your audio and recording date stay the same.", systemImage: "waveform")
                        .font(.subheadline).foregroundStyle(Studio.mute)
                    Spacer()
                }
                if let error { Text(error).font(.footnote).foregroundStyle(Studio.orange) }
            }
            .padding(24).background(Studio.paper)
            .navigationTitle(thought.audioFilename == nil ? "Edit thought" : "Edit recording")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        if vault.revise(thought, title: title, pocket: pocket) { dismiss() }
                        else { error = vault.statusMessage }
                    }
                    .accessibilityIdentifier("saveRevision")
                    .disabled(title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
        }
        .foregroundStyle(Studio.ink).tint(Studio.blue).preferredColorScheme(.light)
        #if targetEnvironment(macCatalyst)
        .frame(minWidth: 510, minHeight: 400)
        #endif
    }
}
