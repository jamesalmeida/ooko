import AVFoundation
import GSVAbout
import SwiftUI
import UIKit

struct SettingsView: View {
    @AppStorage(KidProfile.nameKey) private var kidName = ""
    @AppStorage(KidProfile.ageKey) private var kidAge = KidProfile.defaultAge
    @AppStorage(TalkModelSettings.selectedModelKey) private var selectedTalkModelRaw = TalkModelSettings.Model.geminiLive.rawValue
    @AppStorage(TalkVoiceSettings.selectedVoiceIDKey) private var selectedVoiceID = ""
    @AppStorage(TalkPromptSettings.customPromptKey) private var storedTalkPrompt = ""
    @EnvironmentObject private var conversationStore: ConversationStore
    @State private var voices: [AVSpeechSynthesisVoice] = []
    @State private var lastTalkProblem = TalkDiagnostics.last()
    /// Bumped after a permission answer so the rows re-read the system state.
    @State private var permissionRefresh = 0
    @State private var previewSpeaker = TalkReplySpeaker()
    @State private var talkPromptText = TalkPromptSettings.editablePrompt
    @State private var confirmResetPrompt = false

    private var selectedTalkModel: TalkModelSettings.Model {
        TalkModelSettings.Model(rawValue: selectedTalkModelRaw) ?? .geminiLive
    }

    var body: some View {
        Form {
            Section {
                Text("For grown-ups. Kids usually stay in Guided Access on the home screen.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }

            Section("Child") {
                TextField("Name", text: $kidName)
                    .textInputAutocapitalization(.words)
                    .autocorrectionDisabled()

                Picker("Age", selection: $kidAge) {
                    ForEach(Array(KidProfile.ageRange), id: \.self) { age in
                        Text("\(age)").tag(age)
                    }
                }
                .pickerStyle(.menu)

                Text("Ooko uses this name and age when talking.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }

            Section {
                Picker("Model", selection: $selectedTalkModelRaw) {
                    ForEach(TalkModelSettings.Model.allCases) { model in
                        Text(model.title).tag(model.rawValue)
                    }
                }
                .pickerStyle(.menu)

                Text(selectedTalkModel.detail)
                    .font(.footnote)
                    .foregroundStyle(.secondary)

                if let provider = selectedTalkModel.liveProvider {
                    TalkAPIKeyRows(provider: provider)
                        .id(provider.keyName)
                }
            } header: {
                Text("Talk model")
            } footer: {
                Text("Kids always hold to talk. Re-enter Talk after changing the model. An API key you paste here is kept in this phone’s Keychain. It is not built into the app.")
            }

            talkAccessSection

            Section {
                NavigationLink {
                    ConversationsView()
                } label: {
                    LabeledContent("Conversations", value: conversationCountLabel)
                }
            } header: {
                Text("What your child and Ooko talked about")
            } footer: {
                Text("Saved on this phone as text for \(ConversationStore.retentionDays) days. No audio is kept and nothing here is sent anywhere.")
            }

            Section {
                TextEditor(text: $talkPromptText)
                    .font(.body.monospaced())
                    .frame(minHeight: 220)
                    .autocorrectionDisabled()
                    .textInputAutocapitalization(.never)

                if isUsingCustomTalkPrompt {
                    Button("Reset to original prompt", role: .destructive) {
                        confirmResetPrompt = true
                    }
                }
                DisclosureGroup("Safety rules (always on)") {
                    Text(TalkPromptSettings.safetyRules)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .textSelection(.enabled)
                }
            } header: {
                Text("Talk prompt")
            } footer: {
                Text(talkPromptFooter)
            }

            if selectedTalkModel.engine == .appleIntelligence {
                Section("Talk voice") {
                    Picker("Voice", selection: $selectedVoiceID) {
                        Text("Automatic (best available)").tag("")
                        ForEach(voices, id: \.identifier) { voice in
                            Text(TalkVoiceSettings.displayName(for: voice)).tag(voice.identifier)
                        }
                    }

                    Button("Preview voice") {
                        previewSelectedVoice()
                    }

                    Text("Used for Apple Intelligence replies. To get a better voice, open the Settings app → Accessibility → Read & Speak → Voices and download a Premium or Enhanced voice. Then come back here and choose it. End Guided Access first.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }

            Section {
                Text("Letter guides and kid text use Intern, a fully rounded version of Inter. Intern is by Luke. Inter is by Rasmus Andersson. Both are under the SIL Open Font License 1.1, bundled with this app as OFL.txt.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            } header: {
                Text("Acknowledgements")
            }

            GSVBuildSection()
        }
        .navigationTitle("Settings")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear {
            refreshVoices()
            talkPromptText = TalkPromptSettings.editablePrompt
            lastTalkProblem = TalkDiagnostics.last()
        }
        .onChange(of: selectedTalkModelRaw) { _, _ in
            // The on-device model also needs Speech Recognition. Ask now, while a parent is here.
            requestTalkAccess()
        }
        .onChange(of: talkPromptText) { _, newValue in
            TalkPromptSettings.saveEditablePrompt(newValue)
        }
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.willEnterForegroundNotification)) { _ in
            refreshVoices()
            permissionRefresh += 1
        }
        .confirmationDialog(
            "Reset Talk prompt?",
            isPresented: $confirmResetPrompt,
            titleVisibility: .visible
        ) {
            Button("Reset to original", role: .destructive) {
                TalkPromptSettings.resetToDefault()
                storedTalkPrompt = ""
                talkPromptText = TalkPromptSettings.defaultStylePrompt
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("This replaces your edits with the built-in Ooko prompt. Name and age lines stay automatic.")
        }
    }

    private var isUsingCustomTalkPrompt: Bool {
        !storedTalkPrompt.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private var talkPromptFooter: String {
        let customized = isUsingCustomTalkPrompt
            ? "Custom prompt saved. "
            : "Editing this changes how Ooko talks. "
        return customized
            + "Child name and age are added automatically, then the safety rules, which can’t be edited. Re-enter Talk after editing so the voice picks up changes."
    }

    private var conversationCountLabel: String {
        guard conversationStore.isHistoryEnabled else { return "Off" }
        let count = conversationStore.conversations.count
        return count == 0 ? "None yet" : "\(count)"
    }

    /// Microphone (and Speech Recognition for the on-device model), plus the
    /// last reason Talk couldn't work. Kids never see these details.
    @ViewBuilder
    private var talkAccessSection: some View {
        let engine = selectedTalkModel.engine
        // Re-evaluated when `permissionRefresh` changes.
        let _ = permissionRefresh
        let granted = TalkPermissions.isGranted(for: engine)
        let canAsk = TalkPermissions.microphoneNotAskedYet
            || (engine == .appleIntelligence && TalkPermissions.speechNotAskedYet)

        Section {
            if granted {
                Label("Ooko can use the microphone", systemImage: "checkmark.circle.fill")
                    .foregroundStyle(.green)
            } else if canAsk {
                Button {
                    requestTalkAccess()
                } label: {
                    Label("Allow microphone", systemImage: "mic.fill")
                }
            } else {
                Label("The microphone is off for Ooko", systemImage: "mic.slash.fill")
                    .foregroundStyle(.orange)
                Button("Open Ooko in the Settings app") {
                    if let url = URL(string: UIApplication.openSettingsURLString) {
                        UIApplication.shared.open(url)
                    }
                }
            }

            if let lastTalkProblem {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Last problem: \(lastTalkProblem.detail)")
                        .font(.footnote)
                    Text(lastTalkProblem.date.formatted(.relative(presentation: .named)))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Button("Clear") {
                    TalkDiagnostics.clear()
                    self.lastTalkProblem = nil
                }
                .font(.footnote)
            }
        } header: {
            Text("Talk access")
        } footer: {
            Text("Ooko only asks here and in setup, never while your child is talking. When Talk can’t work, your child sees “\(TalkDiagnostics.kidMessage). \(TalkDiagnostics.kidHint).” and the reason shows here.")
        }
    }

    private func requestTalkAccess() {
        let engine = selectedTalkModel.engine
        Task { @MainActor in
            await TalkPermissions.request(for: engine)
            permissionRefresh += 1
        }
    }

    private func refreshVoices() {
        voices = TalkVoiceSettings.availableVoices()
        // If a previously selected voice was removed, fall back to automatic.
        if !selectedVoiceID.isEmpty,
           !voices.contains(where: { $0.identifier == selectedVoiceID }) {
            selectedVoiceID = ""
        }
    }

    private func previewSelectedVoice() {
        previewSpeaker.stop()
        let name = kidName.trimmingCharacters(in: .whitespacesAndNewlines)
        let sample = name.isEmpty
            ? "Hi! I’m Ooko. Nice to talk with you."
            : "Hi \(name)! I’m Ooko. Nice to talk with you."
        previewSpeaker.speak(sample)
    }
}

/// Paste, see, or remove the cloud voice API key for one provider. The key
/// lives in this phone's Keychain (`TalkAPIKeyStore`), never in the app binary.
private struct TalkAPIKeyRows: View {
    let provider: TalkModelSettings.LiveProvider

    @State private var draft = ""
    @State private var hasSavedKey = false
    @State private var saveFailed = false

    private let store = TalkAPIKeyStore.shared

    var body: some View {
        Group {
            if hasSavedKey {
                Label("\(provider.displayName) API key saved on this phone", systemImage: "key.fill")
                    .foregroundStyle(.green)
                Button("Remove key", role: .destructive) {
                    store.remove(for: provider)
                    refresh()
                }
            } else {
                if store.isUsingDeveloperKey(for: provider) {
                    Label("Using the developer key from .env.local (Debug build only)", systemImage: "hammer")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                } else {
                    Label("No \(provider.displayName) API key yet. Talk can’t use this model without one.", systemImage: "key.slash")
                        .font(.footnote)
                        .foregroundStyle(.orange)
                }

                SecureField("Paste \(provider.displayName) API key", text: $draft)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()

                Button("Save key") {
                    saveFailed = !store.save(draft, for: provider)
                    draft = ""
                    refresh()
                }
                .disabled(draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)

                if saveFailed {
                    Text("Couldn’t save the key. Try again.")
                        .font(.footnote)
                        .foregroundStyle(.red)
                }
            }
        }
        .onAppear(perform: refresh)
    }

    private func refresh() {
        hasSavedKey = store.savedKey(for: provider) != nil
    }
}
